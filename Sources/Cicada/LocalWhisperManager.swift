import Foundation

/// 앱 내부에서 로컬 `mlx-whisper-server` (`whisper-large-v3-turbo`) 프로세스를
/// 자동으로 시작·헬스체크·종료하는 매니저.
///
/// 사용자가 별도 터미널에서 Python 서버를 띄우지 않아도,
/// ASR 엔진을 MLX Whisper로 선택하면 자동으로 `127.0.0.1:8000` 서버를 기동한다.
@MainActor
final class LocalWhisperManager: ObservableObject {
    enum Status: Equatable {
        case stopped
        case starting
        case running
        case failed(String)

        var label: String {
            switch self {
            case .stopped: return "중지됨"
            case .starting: return "MLX Whisper 서버 시작 중..."
            case .running: return "실행 중 (127.0.0.1:8000 · MLX Whisper)"
            case .failed(let msg): return "실행 실패: \(msg)"
            }
        }
    }

    static let shared = LocalWhisperManager()

    static let defaultBaseURL = "http://127.0.0.1:8000/v1"
    static let defaultHealthURL = URL(string: "http://127.0.0.1:8000/health")!
    static let defaultModel = "whisper-large-v3-turbo-q4"
    static let fp16Model = "whisper-large-v3-turbo"
    static let defaultScriptPath = "/Users/redforest/Documents/Ollama/sori/whisper-server/start.sh"

    @Published private(set) var status: Status = .stopped

    private var process: Process?
    private var startTask: Task<Void, Never>?

    private var scriptPath: String {
        if let env = ProcessInfo.processInfo.environment["SORI_WHISPER_SCRIPT"], !env.isEmpty {
            return env
        }
        if let bundled = Bundle.main.resourceURL?
            .appendingPathComponent("whisper-server/start.sh").path,
           FileManager.default.isExecutableFile(atPath: bundled) {
            return bundled
        }
        return Self.defaultScriptPath
    }

    /// MLX Whisper 서버가 `127.0.0.1:8000`에서 응답하도록 보장한다.
    /// 이미 외부/이전 실행으로 떠 있는 경우 중복 실행하지 않고 그대로 연결한다.
    func ensureRunning(onReady: (() -> Void)? = nil) {
        startTask?.cancel()
        startTask = Task { [weak self] in
            guard let self else { return }
            if await self.isHealthy() {
                self.status = .running
                onReady?()
                return
            }

            let path = self.scriptPath
            guard FileManager.default.isExecutableFile(atPath: path) else {
                self.status = .failed("스크립트를 찾을 수 없음: \(path)")
                debugLog("sori whisper: missing script at \(path)")
                return
            }

            self.status = .starting
            self.launchProcess(scriptPath: path)

            // 최대 25초 동안 0.5초 간격으로 /health 응답 대기
            for _ in 0..<50 {
                if Task.isCancelled { return }
                if await self.isHealthy() {
                    self.status = .running
                    debugLog("sori whisper: server ready at 127.0.0.1:8000")
                    onReady?()
                    return
                }
                if let proc = self.process, !proc.isRunning {
                    self.status = .failed("프로세스가 예기치 않게 종료됨 (code \(proc.terminationStatus))")
                    return
                }
                try? await Task.sleep(for: .milliseconds(500))
            }

            self.status = .failed("서버 응답 시간 초과 (127.0.0.1:8000)")
        }
    }

    /// MLX Whisper 서버가 요청을 처리할 수 있는 상태가 될 때까지 최대 26초간 대기한다.
    func waitUntilReady() async -> Bool {
        if await isHealthy() {
            status = .running
            return true
        }
        ensureRunning()
        for _ in 0..<104 {
            if Task.isCancelled { return false }
            switch status {
            case .running:
                return true
            case .failed:
                return false
            case .stopped, .starting:
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        return status == .running
    }

    /// 앱 종료 또는 Apple Speech 전환 시 관리 중인 자식 Whisper 서버를 정상 종료한다.
    func stop() {
        startTask?.cancel()
        startTask = nil
        guard let proc = process else {
            status = .stopped
            return
        }
        if proc.isRunning {
            proc.terminate()
            debugLog("sori whisper: terminated managed server (pid \(proc.processIdentifier))")
        }
        process = nil
        status = .stopped
    }

    private func launchProcess(scriptPath: String) {
        if let existing = process, existing.isRunning { return }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
        proc.arguments = [scriptPath]
        var env = ProcessInfo.processInfo.environment
        // Homebrew(uv, ffmpeg) 경로 보장
        let basePath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        if !basePath.contains("/opt/homebrew/bin") {
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + basePath
        }
        // HuggingFace 외부 네트워크 요청 및 텔레메트리 차단
        env["WHISPER_HOST"] = "127.0.0.1"
        env["WHISPER_PORT"] = "8000"
        env["HF_HUB_OFFLINE"] = env["HF_HUB_OFFLINE"] ?? "1"
        env["HF_HUB_DISABLE_TELEMETRY"] = env["HF_HUB_DISABLE_TELEMETRY"] ?? "1"
        proc.environment = env
        let logURL = URL(fileURLWithPath: "/tmp/sori-whisper.log")
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        if let fh = try? FileHandle(forWritingTo: logURL) {
            try? fh.seekToEnd()
            proc.standardOutput = fh
            proc.standardError = fh
        } else {
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
        }
        proc.terminationHandler = { [weak self] terminated in
            Task { @MainActor in
                guard let self, self.process === terminated else { return }
                self.process = nil
                if case .running = self.status {
                    self.status = .stopped
                }
            }
        }
        do {
            try proc.run()
            self.process = proc
            debugLog("sori whisper: launched \(scriptPath) (pid \(proc.processIdentifier))")
        } catch {
            self.status = .failed(error.localizedDescription)
            debugLog("sori whisper: failed to launch: \(error.localizedDescription)")
        }
    }

    private func isHealthy() async -> Bool {
        var req = URLRequest(url: Self.defaultHealthURL)
        req.timeoutInterval = 1.5
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            return (resp as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }
}
