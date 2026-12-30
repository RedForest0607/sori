#!/usr/bin/env zsh
# ==============================================================================
# MLX Whisper 로컬 STT 서버 실행 스크립트 (번들 내장 & 소스 실행 공용)
# - 기본 포트: 8000 (PORT 환경변수로 변경 가능)
# - 기본 모델: mlx-community/whisper-large-v3-turbo
# - .app 번들 내부에서 실행될 때는 읽기 전용 번들을 수정하지 않고
#   ~/Library/Application Support/Sori/whisper-venv 를 가상환경으로 사용
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR"

# zsh 내장 변수 $HOST(호스트명)와 충돌하지 않도록 전용 변수명 사용
BIND_HOST="${WHISPER_HOST:-127.0.0.1}"
BIND_PORT="${WHISPER_PORT:-${PORT:-8000}}"

export HF_HUB_OFFLINE="${HF_HUB_OFFLINE:-1}"
export HF_HUB_DISABLE_TELEMETRY="${HF_HUB_DISABLE_TELEMETRY:-1}"

# .app 번들 내부 실행 시 쓰기 가능한 사용자 Application Support 경로에 venv 배치
if [[ -z "${UV_PROJECT_ENVIRONMENT:-}" && "$SCRIPT_DIR" == *".app/Contents/Resources/"* ]]; then
  export UV_PROJECT_ENVIRONMENT="${HOME}/Library/Application Support/Sori/whisper-venv"
fi

# 로컬 uv 캐시만으로 오프라인 실행 (외부 PyPI 네트워크 접속 차단)
exec uv run --offline --project "$SCRIPT_DIR" uvicorn server:app --host "$BIND_HOST" --port "$BIND_PORT"
