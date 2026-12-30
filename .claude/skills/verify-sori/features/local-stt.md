# Local MLX Whisper STT

Local MLX Whisper STT transcribes Korean and English mixed technical audio locally on Apple Silicon using `mlx-community/whisper-large-v3-turbo` via an OpenAI-compatible `/v1/audio/transcriptions` endpoint without sending audio off the machine.

## Sub-features

- `stt-health` confirms the managed `mlx-whisper-server` responds on `/health` and lists `whisper-large-v3-turbo` on `/v1/models`.
- `stt-transcribe-ko` transcribes a Korean+IT speech audio file and preserves technical terms (`Kubernetes`, `Nginx`).
- `stt-teardown` stops only the verification-managed PID and leaves proof artifacts intact.

## How to get to it (user POV)

- Open `Sori` → `Settings` → `AI Service` → `음성 인식 (ASR)` dropdown and pick `MLX Whisper (whisper-large-v3-turbo)` (which auto-starts `127.0.0.1:8000`).
- Run `python3 /Users/redforest/Documents/Ollama/mlx-whisper-server/transcribe_file.py <audio_path>` in a terminal for batch re-transcription.
- POST audio to `http://127.0.0.1:<port>/v1/audio/transcriptions`.

## Driving it with verify-sori-ctl

Preconditions:

- `mlx-whisper-server` dependencies are installed under `/Users/redforest/Documents/Ollama/mlx-whisper-server/.venv`.
- `mlx-community/whisper-large-v3-turbo` is cached in `~/.cache/huggingface/hub/`.
- A readable `.wav` or `.m4a` sample file exists (for example `Resources/sample/sample.m4a` or a generated Korean WAV clip).

- **Start isolated server.** Run `.claude/skills/verify-sori/scripts/verify-sori-ctl.sh launch`. Output prints `READY: mlx-whisper-server pid=<pid> port=18000`.
- **Confirm readiness.** Run `.claude/skills/verify-sori/scripts/verify-sori-ctl.sh doctor`. The `[1/3]` section prints `OK: pid=<pid> health={"status":"ok",...}`.
- **Transcribe sample audio.** Run `.claude/skills/verify-sori/scripts/verify-sori-ctl.sh transcribe <audio_file> local-stt`. Exit code is `0`, stdout prints `TRANSCRIBED (<N> chars): ...`, and `$SORI_VERIFY_EVIDENCE_DIR/local-stt/` contains `transcription.json`, `transcription.txt`, and `meta.txt` with `http_code=200`.
- **Clean up and confirm proof survives.** Run `.claude/skills/verify-sori/scripts/verify-sori-ctl.sh cleanup`, then `ls -la "$SORI_VERIFY_EVIDENCE_DIR/local-stt"`. The managed PID is terminated and all three evidence files remain present.

## Gotchas

- Never use port `8000` for verification if the user's live `Sori.app` or manual server is running; `verify-sori-ctl.sh launch` refuses to hijack an occupied port.
- The first transcription request after cold start takes ~5s while MLX loads weights onto Metal GPU; subsequent requests take <1s for short clips.
- Long silent intros (20–30s of pure silence) can trigger `initial_prompt` repetition in Whisper; use speech-bearing clips for accuracy checks.
