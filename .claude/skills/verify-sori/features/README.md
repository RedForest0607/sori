# Sori verification map

This directory is the maintained source for verifying the user-facing behavior of Sori (the local-only macOS transcription and meeting-notes fork of Cicada) together with its local MLX Whisper STT server and Ollama LLM pipeline. Read this index before driving the stack, then follow the matching feature file.

## Baseline preconditions

- Export `SORI_VERIFY_RUN_ID`, `SORI_VERIFY_PORT=18000`, `SORI_VERIFY_STATE_DIR=/tmp/sori-verify-state-$SORI_VERIFY_RUN_ID`, and `SORI_VERIFY_EVIDENCE_DIR=/tmp/sori-verify-evidence-$SORI_VERIFY_RUN_ID`.
- Run `.claude/skills/verify-sori/scripts/verify-sori-ctl.sh launch` to start an isolated `mlx-whisper-server` on port `18000`.
- Run `.claude/skills/verify-sori/scripts/verify-sori-ctl.sh doctor` and require `OK` for the managed STT server, `build/Sori.app` bundle, and local Ollama service.
- Never drive or terminate the user's live port `8000` Whisper server or live `Sori.app` session.

## Driving conventions

- Start every recipe from the baseline state unless its preconditions say otherwise.
- Treat every command as literal and keep quoted paths and flags unchanged.
- Run all scripted checks through `.claude/skills/verify-sori/scripts/verify-sori-ctl.sh`.
- Always run `verify-sori-ctl.sh cleanup` after both passing and failing runs; never delete `$SORI_VERIFY_EVIDENCE_DIR`.

## Proof and skip reporting

- Capture both the action and the resulting state (HTTP status, response payload, timing, exit code, and saved output files).
- Record the feature ID with every artifact under `$SORI_VERIFY_EVIDENCE_DIR/<feature_id>/`.
- Report any unreachable path with the exact attempted command and unmet precondition.
- Do not report a skipped entry point as verified through a different path.

## Feature entry contract

Each feature file starts with an H1 title and one paragraph describing the user-visible behavior, followed by exactly four H2 sections in this order:

1. `Sub-features` lists short IDs with one line per behavior.
2. `How to get to it (user POV)` lists every user entry point.
3. `Driving it with verify-sori-ctl` starts with `Preconditions:` and pairs each action with an exact command and observable result.
4. `Gotchas` lists traps that can waste or invalidate a verification run.

## Features

- [Local MLX Whisper STT](./local-stt.md) covers isolated server startup, health/model discovery, Korean+IT audio transcription, and clean teardown.
- [Ollama meeting notes](./ollama-meeting-notes.md) covers local OpenAI-compatible summarization with `cicada-exaone` and `cicada-qwen` without `<think>` tag leakage.
- [Loopback-only security](./loopback-security.md) covers verifying that all external cloud providers, updaters, Google Translate, and share uploads remain disabled.
- [Sori app bundle and launch](./sori-app-build-and-launch.md) covers release packaging, `com.redforest.sori` bundle metadata, custom `AppIcon.icns`, and code signature verification.
