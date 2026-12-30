#!/usr/bin/env zsh
# ==============================================================================
# MLX Whisper 로컬 STT 서버 실행 스크립트
# - 기본 포트: 8000 (PORT 환경변수로 변경 가능)
# - 기본 모델: mlx-community/whisper-large-v3-turbo
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR"

HOST="${HOST:-127.0.0.1}"
PORT="${PORT:-8000}"

export HF_HUB_OFFLINE="${HF_HUB_OFFLINE:-1}"
export HF_HUB_DISABLE_TELEMETRY="${HF_HUB_DISABLE_TELEMETRY:-1}"

exec uv run uvicorn server:app --host "$HOST" --port "$PORT"
