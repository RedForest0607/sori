---
name: verify-sori
description: Verify the Sori macOS app (local-only Cicada fork), its auto-managed mlx-whisper STT server (whisper-large-v3-turbo), and its local Ollama meeting-notes pipeline end to end. Use after changing ASR settings, LocalWhisperManager, loopback network guards, Modelfiles, build scripts, or icons to capture reproducible proof.
---

# Verify Sori

This skill drives the real local Sori stack — the `build/Sori.app` macOS bundle (`com.redforest.sori`), the local `mlx-whisper-server` OpenAI-compatible STT service, and the local Ollama OpenAI-compatible LLM endpoint — and captures durable proof artifacts without touching the user's live port `8000` session.

## Surfaces & Isolation

- **macOS Desktop App:** `/Users/redforest/Documents/Ollama/sori/build/Sori.app` (`com.redforest.sori`). Two release instances must **not** be driven simultaneously against the same `~/Library/Application Support/LiveSubs` folder. For automated UI state inspection, use a dev build with a dedicated `CICADA_DEBUG_CHANNEL` and `tools/lsctl.swift`.
- **Local MLX Whisper STT Server:** `/Users/redforest/Documents/Ollama/mlx-whisper-server/start.sh`. Supports full isolation by setting a disposable `PORT` (default verification port: `18000`) and tracking its exact PID in `$SORI_VERIFY_STATE_DIR/whisper.pid`. Never touch or kill the user's port `8000` process.
- **Local Ollama LLM Service:** Shared loopback daemon at `http://127.0.0.1:11434/v1` hosting `cicada-qwen` and `cicada-exaone`. Verification calls are read-only inference requests and never mutate models.

## Launch

Set a unique `RUN_ID` and keep scratch state separate from proof artifacts:

```bash
export SORI_VERIFY_RUN_ID="run-$(date +%Y%m%d-%H%M%S)"
export SORI_VERIFY_PORT=18000
export SORI_VERIFY_STATE_DIR="/tmp/sori-verify-state-${SORI_VERIFY_RUN_ID}"
export SORI_VERIFY_EVIDENCE_DIR="/tmp/sori-verify-evidence-${SORI_VERIFY_RUN_ID}"

.claude/skills/verify-sori/scripts/verify-sori-ctl.sh launch
```

Ready means:
1. `$SORI_VERIFY_STATE_DIR/whisper.pid` exists and the process is alive.
2. `GET http://127.0.0.1:$SORI_VERIFY_PORT/health` returns HTTP `200` with `"status":"ok"` and `"model":"mlx-community/whisper-large-v3-turbo"`.
3. `GET http://127.0.0.1:$SORI_VERIFY_PORT/v1/models` lists `whisper-large-v3-turbo`.

To rebuild the macOS app bundle from scratch before verifying app packaging:

```bash
RELEASE=1 scripts/build.sh
```

## Doctor

Run this single read-only check before driving any feature (and whenever anything looks off):

```bash
.claude/skills/verify-sori/scripts/verify-sori-ctl.sh doctor
```

Doctor verifies:
- Our managed `mlx-whisper-server` PID is alive and owns `$SORI_VERIFY_PORT`.
- `/health` reports `status=ok` and the expected `whisper-large-v3-turbo` repo.
- `build/Sori.app` exists, its `CFBundleIdentifier` is `com.redforest.sori`, `CFBundleName` is `Sori`, `AppIcon.icns` is present, and `codesign --verify` passes.
- Local Ollama (`http://127.0.0.1:11434/v1/models`) is reachable and lists `cicada-qwen:latest` and `cicada-exaone:latest`.

## Drive

Use the executable helper `.claude/skills/verify-sori/scripts/verify-sori-ctl.sh` and the feature map in [`features/README.md`](features/README.md):

- **Transcribe audio (STT):**
  ```bash
  .claude/skills/verify-sori/scripts/verify-sori-ctl.sh transcribe <audio_file> <feature_id>
  ```
- **Generate meeting notes (Ollama LLM):**
  ```bash
  .claude/skills/verify-sori/scripts/verify-sori-ctl.sh summarize <transcript_file> <model_name> <feature_id>
  ```
- **Audit loopback-only network hardening:**
  ```bash
  .claude/skills/verify-sori/scripts/verify-sori-ctl.sh audit-loopback <feature_id>
  ```
- **Verify built macOS app bundle & icon:**
  ```bash
  .claude/skills/verify-sori/scripts/verify-sori-ctl.sh verify-bundle <feature_id>
  ```

For driving a live dev-build window via the built-in distributed notification channel, compile `tools/lsctl.swift` (`swiftc tools/lsctl.swift -o "$SORI_VERIFY_STATE_DIR/lsctl"`) and pass `CICADA_DEBUG_CHANNEL="verify-${SORI_VERIFY_RUN_ID}"`.

## Evidence

All proof artifacts are written to `$SORI_VERIFY_EVIDENCE_DIR/<feature_id>/` and **must survive cleanup**.

Proof standards:
- Exercise the real user HTTP/CLI/app boundary, never internal private setters or mock stubs.
- Capture both the request/action and the resulting output (HTTP status, response JSON, timing, stdout/stderr, exit code).
- Verify side effects (bundle `Info.plist`, `codesign --verify`, `AppIcon.icns`, non-empty transcript/summary files) alongside primary output.
- Never weaken assertions when a precondition is missing; report the unmet precondition and add it to the feature's `Gotchas`.

## Cleanup

Always tear down after both passing and failing runs:

```bash
.claude/skills/verify-sori/scripts/verify-sori-ctl.sh cleanup
```

Cleanup:
- Sends `SIGTERM` **only** to the PID recorded in `$SORI_VERIFY_STATE_DIR/whisper.pid` (never kills by process name, so the user's own `Sori.app` or port `8000` server is untouched).
- Removes `$SORI_VERIFY_STATE_DIR` scratch files.
- **Never deletes `$SORI_VERIFY_EVIDENCE_DIR`.** Always confirm `ls -la "$SORI_VERIFY_EVIDENCE_DIR"` after cleanup.

## Helpers

- [scripts/verify-sori-ctl.sh](scripts/verify-sori-ctl.sh): Executable control harness (`launch`, `doctor`, `transcribe`, `summarize`, `audit-loopback`, `verify-bundle`, `cleanup`).
- [features/README.md](features/README.md): Maintained index of user-facing features and verification recipes.
