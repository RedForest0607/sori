#!/usr/bin/env bash
# ==============================================================================
# verify-sori-ctl.sh
# Antigravity / OpenAI Codex 공용 Sori 로컬 스택 검증 하네스.
# - 프로젝트 루트(REPO_ROOT) 기준 상대 경로만 사용 (환경변수로 재정의 가능)
# - 격리 포트(기본 18000)에서 mlx-whisper-server 기동 및 PID 추적
# - cleanup 시 본 실행에서 생성한 PID와 임시 상태 디렉터리만 안전하게 제거
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../../.." && pwd)"

WHISPER_START="${SORI_WHISPER_SCRIPT:-${REPO_ROOT}/whisper-server/start.sh}"
APP_BUNDLE="${SORI_APP_BUNDLE:-${REPO_ROOT}/build/Sori.app}"

PORT="${SORI_VERIFY_PORT:-18000}"
RUN_ID="${SORI_VERIFY_RUN_ID:-default}"
STATE_DIR="${SORI_VERIFY_STATE_DIR:-/tmp/sori-verify-state-${RUN_ID}}"
EVIDENCE_DIR="${SORI_VERIFY_EVIDENCE_DIR:-/tmp/sori-verify-evidence-${RUN_ID}}"
PID_FILE="${STATE_DIR}/whisper.pid"
LOG_FILE="${STATE_DIR}/whisper.log"
OLLAMA_URL="${SORI_OLLAMA_URL:-http://127.0.0.1:11434/v1}"

# 격리된 포트에 mlx-whisper-server를 기동하고 /health + /v1/models 준비 완료까지 대기한다.
cmd_launch() {
  mkdir -p "$STATE_DIR" "$EVIDENCE_DIR"

  if [[ -f "$PID_FILE" ]] && kill -0 "$(cat "$PID_FILE")" 2>/dev/null; then
    echo "Managed mlx-whisper-server already running (pid $(cat "$PID_FILE")) on port ${PORT}"
    return 0
  fi

  if curl -sf "http://127.0.0.1:${PORT}/health" >/dev/null 2>&1; then
    echo "ERROR: Port ${PORT} is already serving an unmanaged process. Pick a free SORI_VERIFY_PORT." >&2
    return 1
  fi

  if [[ ! -x "$WHISPER_START" ]]; then
    echo "ERROR: Whisper start script not executable: ${WHISPER_START}" >&2
    return 1
  fi

  PORT="$PORT" HOST="127.0.0.1" "$WHISPER_START" >"$LOG_FILE" 2>&1 &
  local pid=$!
  echo "$pid" >"$PID_FILE"

  for _ in $(seq 1 50); do
    if ! kill -0 "$pid" 2>/dev/null; then
      echo "ERROR: Managed mlx-whisper-server exited early. Log:" >&2
      tail -n 30 "$LOG_FILE" >&2 || true
      return 1
    fi
    if curl -sf "http://127.0.0.1:${PORT}/health" >/dev/null 2>&1 &&
       curl -sf "http://127.0.0.1:${PORT}/v1/models" | grep -q "whisper-large-v3-turbo"; then
      echo "READY: mlx-whisper-server pid=${pid} port=${PORT}"
      return 0
    fi
    sleep 0.5
  done

  echo "ERROR: Timed out waiting for mlx-whisper-server on port ${PORT}" >&2
  return 1
}

# 읽기 전용 상태 점검: 격리된 STT 서버, ./build/Sori.app 번들 서명/식별자, 로컬 Ollama 가용성을 검증한다.
cmd_doctor() {
  local ok=0

  echo "=== [1/3] Managed mlx-whisper-server (port ${PORT}) ==="
  if [[ -f "$PID_FILE" ]] && kill -0 "$(cat "$PID_FILE")" 2>/dev/null; then
    local pid
    pid="$(cat "$PID_FILE")"
    local health
    health="$(curl -sf "http://127.0.0.1:${PORT}/health" || true)"
    if echo "$health" | grep -q '"status":"ok"'; then
      echo "OK: pid=${pid} health=${health}"
    else
      echo "FAIL: pid=${pid} running but /health failed: ${health}" >&2
      ok=1
    fi
  else
    echo "FAIL: No managed whisper server PID alive at ${PID_FILE}" >&2
    ok=1
  fi

  echo "=== [2/3] Sori.app bundle ==="
  if [[ -d "$APP_BUNDLE" ]]; then
    local bid bname
    bid="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_BUNDLE/Contents/Info.plist" 2>/dev/null || echo "")"
    bname="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleName' "$APP_BUNDLE/Contents/Info.plist" 2>/dev/null || echo "")"
    if [[ "$bid" == "com.redforest.sori" && "$bname" == "Sori" && -f "$APP_BUNDLE/Contents/Resources/AppIcon.icns" ]]; then
      if codesign --verify --deep --strict "$APP_BUNDLE" 2>/dev/null; then
        echo "OK: bundle=build/Sori.app id=${bid} name=${bname} codesign=valid"
      else
        echo "FAIL: codesign verification failed for ${APP_BUNDLE}" >&2
        ok=1
      fi
    else
      echo "FAIL: unexpected bundle metadata id=${bid} name=${bname}" >&2
      ok=1
    fi
  else
    echo "FAIL: Missing ${APP_BUNDLE} (run RELEASE=1 ./scripts/build.sh)" >&2
    ok=1
  fi

  echo "=== [3/3] Local Ollama (${OLLAMA_URL}) ==="
  local models
  models="$(curl -sf "${OLLAMA_URL}/models" || true)"
  if echo "$models" | grep -q "cicada-qwen"; then
    echo "OK: Ollama reachable and cicada-qwen registered"
  else
    echo "WARN: Ollama unreachable or cicada-qwen not listed" >&2
    ok=1
  fi

  return "$ok"
}

# 오디오 파일을 격리된 mlx-whisper-server로 전송해 전사 결과와 소요 시간을 증거 디렉터리에 저장한다.
cmd_transcribe() {
  local audio_file="${1:?usage: verify-sori-ctl.sh transcribe <audio_file> <feature_id>}"
  local feature_id="${2:-local-stt}"
  local out_dir="${EVIDENCE_DIR}/${feature_id}"
  mkdir -p "$out_dir"

  if [[ ! -f "$audio_file" ]]; then
    echo "ERROR: Audio file not found: ${audio_file}" >&2
    return 1
  fi

  local start_ts end_ts http_code
  start_ts="$(python3 -c 'import time; print(f"{time.time():.3f}")')"
  http_code="$(curl -sS -o "${out_dir}/transcription.json" -w "%{http_code}" \
    -X POST "http://127.0.0.1:${PORT}/v1/audio/transcriptions" \
    -F "file=@${audio_file}" \
    -F "model=whisper-large-v3-turbo" \
    -F "language=ko" \
    -F "response_format=verbose_json")"
  end_ts="$(python3 -c 'import time; print(f"{time.time():.3f}")')"

  local elapsed
  elapsed="$(python3 -c "print(f'{${end_ts} - ${start_ts}:.2f}')")"
  {
    echo "feature_id=${feature_id}"
    echo "endpoint=http://127.0.0.1:${PORT}/v1/audio/transcriptions"
    echo "audio_file=${audio_file}"
    echo "http_code=${http_code}"
    echo "elapsed_sec=${elapsed}"
  } >"${out_dir}/meta.txt"

  python3 -c '
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
text = (data.get("text") or "").strip()
assert text, "Empty transcription text"
open(sys.argv[2], "w", encoding="utf-8").write(text + "\n")
print(f"TRANSCRIBED ({len(text)} chars): {text[:160]}")
' "${out_dir}/transcription.json" "${out_dir}/transcription.txt"

  [[ "$http_code" == "200" ]]
}

# 전사본 텍스트를 로컬 Ollama OpenAI 호환 엔드포인트로 요약하고 결과를 증거 디렉터리에 저장한다.
cmd_summarize() {
  local transcript_file="${1:?usage: verify-sori-ctl.sh summarize <transcript_file> <model> <feature_id>}"
  local model="${2:-cicada-exaone}"
  local feature_id="${3:-ollama-meeting-notes}"
  local out_dir="${EVIDENCE_DIR}/${feature_id}"
  mkdir -p "$out_dir"

  python3 - "$transcript_file" "$model" "$OLLAMA_URL" "$out_dir" <<'PY'
import json, sys, time, urllib.request
from pathlib import Path

transcript_path, model, base_url, out_dir = Path(sys.argv[1]), sys.argv[2], sys.argv[3], Path(sys.argv[4])
text = transcript_path.read_text(encoding="utf-8").strip()
payload = json.dumps({"model": model, "messages": [{"role": "user", "content": text}]}).encode("utf-8")
req = urllib.request.Request(
    f"{base_url.rstrip('/')}/chat/completions",
    data=payload,
    headers={"Content-Type": "application/json", "Authorization": "Bearer ollama"},
    method="POST",
)
t0 = time.time()
with urllib.request.urlopen(req, timeout=120) as resp:
    status = resp.status
    body = json.loads(resp.read().decode("utf-8"))
elapsed = time.time() - t0
content = (body["choices"][0]["message"]["content"] or "").strip()
assert status == 200 and content, "Empty LLM response"
assert "<think>" not in content, "Unexpected <think> tag leaked in output"
(out_dir / f"summary-{model}.md").write_text(content + "\n", encoding="utf-8")
(out_dir / f"meta-{model}.txt").write_text(
    f"model={model}\nstatus={status}\nelapsed_sec={elapsed:.2f}\nchars={len(content)}\n",
    encoding="utf-8",
)
print(f"SUMMARIZED model={model} elapsed={elapsed:.2f}s chars={len(content)}")
PY
}

# 외부 네트워크 호출이 코드 레벨에서 모두 차단되었는지 정적 감사 증거를 생성한다.
cmd_audit_loopback() {
  local feature_id="${1:-loopback-security}"
  local out_dir="${EVIDENCE_DIR}/${feature_id}"
  mkdir -p "$out_dir"

  python3 - "$REPO_ROOT" "$out_dir" <<'PY'
import sys
from pathlib import Path

root, out_dir = Path(sys.argv[1]), Path(sys.argv[2])
checks = {
    "Updates.swift": ("started = false", "GitHub auto-update disabled"),
    "Translator.swift": ("throw TranslateFailure.badURL", "Google Translate disabled"),
    "ShareClient.swift": ('throw Failure(code: "disabled"', "External share server disabled"),
    "VirtualMic.swift": ("로컬 전용 모드에서는 외부 다운로드를 차단합니다", "External BlackHole download disabled"),
    "AIProviders.swift": ("static let all: [AIProvider] = [.custom]", "Cloud AI providers removed"),
    "Ling.swift": ("guard let host = request.url?.host, AIProvider.isLocal(host)", "Transport loopback guard present"),
}

lines = []
failed = False
for fname, (needle, desc) in checks.items():
    content = (root / "Sources/Cicada" / fname).read_text(encoding="utf-8")
    ok = needle in content
    lines.append(f"{'PASS' if ok else 'FAIL'} | {fname} | {desc}")
    if not ok:
        failed = True

report = "\n".join(lines) + "\n"
(out_dir / "loopback-audit.txt").write_text(report, encoding="utf-8")
print(report, end="")
sys.exit(1 if failed else 0)
PY
}

# ./build/Sori.app 번들 메타데이터, 아이콘, 코드 서명 검증 결과를 증거로 저장한다.
cmd_verify_bundle() {
  local feature_id="${1:-sori-app-build-and-launch}"
  local out_dir="${EVIDENCE_DIR}/${feature_id}"
  mkdir -p "$out_dir"

  {
    echo "bundle=build/Sori.app"
    echo "CFBundleIdentifier=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_BUNDLE/Contents/Info.plist")"
    echo "CFBundleName=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleName' "$APP_BUNDLE/Contents/Info.plist")"
    echo "CFBundleDisplayName=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$APP_BUNDLE/Contents/Info.plist")"
    ls -lh "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
    codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE" 2>&1
  } >"${out_dir}/bundle-verification.txt"

  cat "${out_dir}/bundle-verification.txt"
}

# 본 검증 실행에서 시작한 PID와 임시 상태 디렉터리만 정확히 정리한다. 증거 디렉터리는 보존한다.
cmd_cleanup() {
  if [[ -f "$PID_FILE" ]]; then
    local pid
    pid="$(cat "$PID_FILE")"
    if kill -0 "$pid" 2>/dev/null; then
      kill -TERM "$pid" 2>/dev/null || true
      for _ in $(seq 1 20); do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.2
      done
      if kill -0 "$pid" 2>/dev/null; then
        kill -KILL "$pid" 2>/dev/null || true
      fi
      echo "CLEANUP: stopped managed whisper pid=${pid}"
    fi
  fi
  rm -rf "$STATE_DIR"
  echo "CLEANUP: removed scratch ${STATE_DIR}; preserved evidence at ${EVIDENCE_DIR}"
}

case "${1:-}" in
  launch) shift; cmd_launch "$@" ;;
  doctor) shift; cmd_doctor "$@" ;;
  transcribe) shift; cmd_transcribe "$@" ;;
  summarize) shift; cmd_summarize "$@" ;;
  audit-loopback) shift; cmd_audit_loopback "$@" ;;
  verify-bundle) shift; cmd_verify_bundle "$@" ;;
  cleanup) shift; cmd_cleanup "$@" ;;
  *)
    echo "Usage: $0 {launch|doctor|transcribe|summarize|audit-loopback|verify-bundle|cleanup}" >&2
    exit 2
    ;;
esac
