# Loopback-only security

Loopback-only security ensures Sori never phones home to GitHub releases, Google Translate, upstream share servers, external driver downloads, or cloud AI APIs, permitting HTTP traffic exclusively to `127.0.0.1`, `localhost`, and `::1`.

## Sub-features

- `sec-no-updater` confirms `Updates.swift` disables automatic GitHub release checks and installs.
- `sec-no-google-translate` confirms `GoogleTranslator.translate` always throws without contacting `translate.googleapis.com`.
- `sec-no-share-upload` confirms `ShareClient.send` always throws `"disabled"` without contacting `cicada.indaloop.app`.
- `sec-no-external-download` confirms `VirtualMicInstaller.download` refuses external package downloads.
- `sec-loopback-guard` confirms `AIProviders.swift` exposes only `.custom` and `Ling.swift` blocks any non-loopback host before sending.

## How to get to it (user POV)

- Launch `Sori.app` and open `Settings` → `AI Service`: only `Local AI (Ollama)` is available and entering any non-loopback URL is rejected.
- Inspect the compiled fork sources for any regression reintroducing external endpoints.

## Driving it with verify-sori-ctl

Preconditions:

- Checked out repository at `/Users/redforest/Documents/Ollama/sori`.
- `$SORI_VERIFY_EVIDENCE_DIR` is set.

- **Run loopback security audit.** Run `.claude/skills/verify-sori/scripts/verify-sori-ctl.sh audit-loopback loopback-security`. Exit code is `0` and every line in `$SORI_VERIFY_EVIDENCE_DIR/loopback-security/loopback-audit.txt` starts with `PASS`.

## Gotchas

- Merging upstream `wquguru/cicada` changes can silently reintroduce `UpdateChecker`, `GoogleTranslator`, or cloud provider entries; always re-run `audit-loopback` after any upstream rebase or merge.
- `audit-loopback` checks the six known egress points; if new files with `URLSession` or `NWConnection` are added, audit them manually with `grep -rn "URLSession\|https://" Sources/Cicada/` before trusting a pass.
