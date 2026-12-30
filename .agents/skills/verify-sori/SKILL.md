---
name: verify-sori
description: Verify the Sori macOS app (local-only Cicada fork), its auto-managed mlx-whisper STT server (whisper-large-v3-turbo), and its local Ollama meeting-notes pipeline end to end. Works across Antigravity, OpenAI Codex, and any shell-capable agent harness.
---

# Verify Sori

This skill drives the local Sori stack — the `build/Sori.app` macOS bundle (`com.redforest.sori`), the local `mlx-whisper-server` OpenAI-compatible STT service, and the local Ollama OpenAI-compatible LLM endpoint — and captures durable proof artifacts without touching any live user session on port `8000`.

All commands below assume the working directory is the repository root (`sori/`). Paths inside the helper script are resolved relative to the repository root and can be overridden with environment variables.

## Surfaces & Isolation

- **macOS Desktop App:** `./build/Sori.app` (`com.redforest.sori`). Do **not** drive two release instances concurrently against the same `~/Library/Application Support/LiveSubs` directory. For automated UI state inspection, use a dev build with an isolated `CICADA_DEBUG_CHANNEL` and `./tools/lsctl.swift`.
- **Local MLX Whisper STT Server:** Default script path `./whisper-server/start.sh` (override via `SORI_WHISPER_SCRIPT`). Runs isolated on a disposable `SORI_VERIFY_PORT` (default `18000`) with its exact PID recorded in `$SORI_VERIFY_STATE_DIR/whisper.pid`. Never touch or kill the user's port `8000` process.
- **Local Ollama LLM Service:** Shared loopback endpoint at `http://127.0.0.1:11434/v1` (override via `SORI_OLLAMA_URL`) hosting `cicada-qwen` and `cicada-exaone`. Verification calls are read-only inference requests and never mutate models.

## Launch

Set a unique `RUN_ID` and keep disposable runtime state separate from proof artifacts:

```bash
export SORI_VERIFY_RUN_ID="run-$(date +%Y%m%d-%H%M%S)"
export SORI_VERIFY_PORT=18000
export SORI_VERIFY_STATE_DIR="/tmp/sori-verify-state-${SORI_VERIFY_RUN_ID}"
export SORI_VERIFY_EVIDENCE_DIR="/tmp/sori-verify-evidence-${SORI_VERIFY_RUN_ID}"

.agents/skills/verify-sori/scripts/verify-sori-ctl.sh launch
```

Ready means:
1. `$SORI_VERIFY_STATE_DIR/whisper.pid` exists and the recorded PID is alive.
2. `GET http://127.0.0.1:$SORI_VERIFY_PORT/health` returns HTTP `200` with `"status":"ok"` and `"model":"mlx-community/whisper-large-v3-turbo"`.
3. `GET http://127.0.0.1:$SORI_VERIFY_PORT/v1/models` lists `whisper-large-v3-turbo`.

To rebuild the macOS release bundle before verifying packaging:

```bash
RELEASE=1 ./scripts/build.sh
```

## Doctor

Run this single read-only check before driving any feature (and whenever anything looks off):

```bash
.agents/skills/verify-sori/scripts/verify-sori-ctl.sh doctor
```

Doctor verifies:
- The verification-managed `mlx-whisper-server` PID is alive and serves `/health` with `status=ok` on `$SORI_VERIFY_PORT`.
- `./build/Sori.app` exists, its `CFBundleIdentifier` is `com.redforest.sori`, `CFBundleName` is `Sori`, `Contents/Resources/AppIcon.icns` exists, and `codesign --verify --deep --strict` passes.
- Local Ollama (`$SORI_OLLAMA_URL/models`) is reachable and lists `cicada-qwen`.

## Drive

Run all checks through `.agents/skills/verify-sori/scripts/verify-sori-ctl.sh` following the recipes in [`features/README.md`](features/README.md):

- **Transcribe audio (STT):**
  ```bash
  .agents/skills/verify-sori/scripts/verify-sori-ctl.sh transcribe <audio_file> <feature_id>
  ```
- **Generate meeting notes (Ollama LLM):**
  ```bash
  .agents/skills/verify-sori/scripts/verify-sori-ctl.sh summarize <transcript_file> <model_name> <feature_id>
  ```
- **Audit loopback-only network hardening:**
  ```bash
  .agents/skills/verify-sori/scripts/verify-sori-ctl.sh audit-loopback <feature_id>
  ```
- **Verify built macOS app bundle & icon:**
  ```bash
  .agents/skills/verify-sori/scripts/verify-sori-ctl.sh verify-bundle <feature_id>
  ```

## Evidence

Proof artifacts are written to `$SORI_VERIFY_EVIDENCE_DIR/<feature_id>/` and **must survive cleanup**.

Proof standards:
- Exercise real HTTP/CLI/bundle boundaries, never internal private setters or mock stubs.
- Capture both the action and resulting state (HTTP status, response payload, timing, exit code, and written output files).
- Verify side effects (`Info.plist`, `codesign --verify`, `AppIcon.icns`, non-empty transcript/summary files) alongside primary output.
- Report unmet preconditions directly rather than weakening assertions.

## Cleanup

Always tear down after both passing and failing runs:

```bash
.agents/skills/verify-sori/scripts/verify-sori-ctl.sh cleanup
```

Cleanup:
- Sends `SIGTERM` (then `SIGKILL` only if still alive) **strictly to the PID recorded in `$SORI_VERIFY_STATE_DIR/whisper.pid`**. Never kills by process name.
- Removes only `$SORI_VERIFY_STATE_DIR` (PID file, temporary server log, and any temp files created inside it).
- **Never deletes `$SORI_VERIFY_EVIDENCE_DIR`.** Always confirm `ls -la "$SORI_VERIFY_EVIDENCE_DIR"` after cleanup.

## Helpers

- [`scripts/verify-sori-ctl.sh`](scripts/verify-sori-ctl.sh): Portable, tool-agnostic verification control script (`launch`, `doctor`, `transcribe`, `summarize`, `audit-loopback`, `verify-bundle`, `cleanup`).
- [`features/README.md`](features/README.md): Maintained index of user-facing features and verification recipes.
