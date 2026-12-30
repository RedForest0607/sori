# Sori app bundle and launch

Sori app bundle and launch verifies that the release macOS application compiles cleanly via `RELEASE=1 scripts/build.sh`, carries the `Sori` display name and `com.redforest.sori` bundle identifier, embeds the custom acoustic-waveform `AppIcon.icns`, and passes strict `codesign` verification.

## Sub-features

- `bundle-identity` confirms `CFBundleIdentifier == com.redforest.sori` and `CFBundleName == Sori`.
- `bundle-icon` confirms `build/Sori.app/Contents/Resources/AppIcon.icns` exists and is non-empty.
- `bundle-signature` confirms `codesign --verify --deep --strict` succeeds on `build/Sori.app`.

## How to get to it (user POV)

- Build the app with `RELEASE=1 scripts/build.sh` in `/Users/redforest/Documents/Ollama/sori`.
- Open `build/Sori.app` (or copy it to `/Applications/Sori.app` and launch from Spotlight/Finder).

## Driving it with verify-sori-ctl

Preconditions:

- Xcode and Swift toolchain are installed (`xcode-select -p` points to `/Applications/Xcode.app/Contents/Developer`).
- `build/Sori.app` has been built via `RELEASE=1 scripts/build.sh`.

- **Verify bundle metadata and signature.** Run `.claude/skills/verify-sori/scripts/verify-sori-ctl.sh verify-bundle sori-app-build-and-launch`. Exit code is `0` and `$SORI_VERIFY_EVIDENCE_DIR/sori-app-build-and-launch/bundle-verification.txt` shows `CFBundleIdentifier=com.redforest.sori`, `CFBundleName=Sori`, `AppIcon.icns`, and `valid on disk`.

## Gotchas

- Running `scripts/build.sh` without `RELEASE=1` produces a `Sori Dev` bundle (`com.redforest.sori.dev`) with a `DEV` banner on the icon, which will intentionally fail the release `doctor` and `verify-bundle` checks.
- SwiftPM needs write access to Xcode's clang `ModuleCache` outside strict sandboxes when compiling from scratch.
