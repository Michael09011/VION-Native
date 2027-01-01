# VION Native
**Watch beyond.** · Swift 6 · macOS 26+ · Apple Silicon · 1.0.0-alpha.2 development

Private native development separate from the stable [VION](https://github.com/Michael09011/VION) Python/Windows project. Stable base c70015833dc76428a7c0163db49b6ab66786c94b. Original VION is unchanged.

- Linux core: 20 tests passed (M3U/JSON/XMLTV, synthetic legacy migration, profile, captions and retry policy).
- macOS: SwiftUI/AppKit dashboard, libmpv C bridge and Apple-only caption pipeline implemented in source; native macOS 27.2 ARM64 release build, SwiftUI window launch, 22 Swift Testing cases, local ad-hoc app and verified DMG passed on owner's M1. Owner confirmed video playback on alpha.1. Alpha.2 fixes a confirmed TCC callback crash, adds URL/file import choice and per-channel headers. Actual caption capture/translation and alpha.2 live stream playback remain to be re-tested. Homebrew dylibs used in this local package require macOS 27.2. **Not a finished release.**
- No cloud AI, Whisper, Ollama, GitHub Actions or paid services. No bundled channels. User imports sources they are authorized to view.
- No user data, credentials, actual streams or media stored in this repository.

[Feature status](docs/swift-native/STATUS.md) · [Build/test guide](docs/swift-native/BUILD.md) · [Caption research](docs/swift-native/CAPTION-RESEARCH.md) · [Design](docs/swift-native/DESIGN.md)

For local Mac builds see scripts/check-env.sh, scripts/setup.sh, scripts/test.sh, scripts/build.sh and scripts/package.sh. Local packaging only pending exact native dependency redistribution review. GPL-3.0-or-later. MIT notice for adapted vo code included.
