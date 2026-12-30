import Foundation
import Testing
@testable import Cicada

final class FakePackage: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var hit = false

    static func reset() { lock.withLock { hit = false } }
    static var wasRequested: Bool { lock.withLock { hit } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.lock.withLock { Self.hit = true }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("not the driver".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor @Suite struct VirtualMicTests {
    @Test func pinnedPackageIsHTTPSAndAFullHash() {
        #expect(VirtualMicInstaller.packageURL.scheme == "https")
        #expect(VirtualMicInstaller.packageSHA256.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil)
    }

    @Test func externalDownloadIsBlockedInLocalOnlyMode() async throws {
        FakePackage.reset()
        let pkg = FileManager.default.temporaryDirectory.appendingPathComponent("LiveSubsMic/BlackHole2ch.pkg")
        try? FileManager.default.removeItem(at: pkg)
        let installer = VirtualMicInstaller()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FakePackage.self]
        installer.session = URLSession(configuration: config)
        installer.install(verifyOnly: true)
        for _ in 0..<100 {
            if case .failed = installer.state { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        #expect(installer.state == .failed(L("로컬 전용 모드에서는 외부 다운로드를 차단합니다")))
        #expect(!FakePackage.wasRequested)
        #expect(!FileManager.default.fileExists(atPath: pkg.path))
    }
}
