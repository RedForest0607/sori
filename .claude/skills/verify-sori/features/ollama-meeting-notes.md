# Ollama meeting notes

Ollama meeting notes converts a Korean meeting transcript into structured Markdown notes (summary, agenda, decisions, action items) via the local Ollama OpenAI-compatible API (`http://127.0.0.1:11434/v1/chat/completions`) using the custom `cicada-exaone` and `cicada-qwen` models.

## Sub-features

- `notes-exaone` generates structured Korean business meeting notes via `cicada-exaone`.
- `notes-qwen` generates structured technical meeting notes via `cicada-qwen` with `/no_think` (no `<think>` tags in output).
- `notes-model-discovery` confirms both custom models appear in Ollama's `/v1/models` catalog.

## How to get to it (user POV)

- Open `Sori` → `Settings` → `AI Service`, keep `Local AI (Ollama)` at `http://127.0.0.1:11434/v1`, pick `cicada-qwen` or `cicada-exaone`, and generate meeting notes after a session.
- Send a transcript to `http://127.0.0.1:11434/v1/chat/completions` with `model: "cicada-qwen"` or `"cicada-exaone"`.

## Driving it with verify-sori-ctl

Preconditions:

- Local Ollama daemon is running at `http://127.0.0.1:11434`.
- `cicada-exaone:latest` and `cicada-qwen:latest` are built from `/Users/redforest/Documents/Ollama/modelfile/`.
- A non-empty UTF-8 transcript file exists (such as `$SORI_VERIFY_EVIDENCE_DIR/local-stt/transcription.txt`).

- **Confirm Ollama catalog.** Run `.claude/skills/verify-sori/scripts/verify-sori-ctl.sh doctor`. The `[3/3]` section prints `OK: Ollama reachable and cicada-qwen registered`.
- **Summarize with EXAONE.** Run `.claude/skills/verify-sori/scripts/verify-sori-ctl.sh summarize <transcript_file> cicada-exaone ollama-meeting-notes`. Exit code is `0` and `$SORI_VERIFY_EVIDENCE_DIR/ollama-meeting-notes/summary-cicada-exaone.md` contains non-empty Markdown.
- **Summarize with Qwen3.** Run `.claude/skills/verify-sori/scripts/verify-sori-ctl.sh summarize <transcript_file> cicada-qwen ollama-meeting-notes`. Exit code is `0`, `summary-cicada-qwen.md` contains structured Markdown, and no `<think>` block appears.

## Gotchas

- Cold-loading `cicada-qwen` (9.3 GB with `num_ctx 16384`) takes ~30–50 seconds on M1 Max 32GB; allow the full 120s timeout.
- Both custom models enforce `num_ctx 16384`; if a 1-hour+ transcript exceeds ~16K tokens, chunking is required.
- If Ollama was not started via the macOS app or `ollama serve`, `doctor` reports `WARN` and this feature cannot be proved until Ollama is running.
