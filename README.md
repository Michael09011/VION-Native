# VION Native
**Watch beyond.** · Swift 6 · macOS 26+ · Apple Silicon · 1.0.0-alpha.8 development

Private native development separate from the stable [VION](https://github.com/Michael09011/VION) Python/Windows project. Stable base c70015833dc76428a7c0163db49b6ab66786c94b. Original VION is unchanged.

- Linux core: 20 tests passed (M3U/JSON/XMLTV, synthetic legacy migration, profile, captions and retry policy).
- macOS: SwiftUI/AppKit dashboard, libmpv C bridge and Apple-only caption pipeline implemented in source; native macOS 27.2 ARM64 release build, SwiftUI window launch, 25 Swift Testing cases, local ad-hoc app and verified DMG passed on owner's M1. Owner confirmed video playback on alpha.1. Alpha.2 fixes a confirmed TCC callback crash, adds URL/file import choice and per-channel headers. Actual caption capture/translation and alpha.2 live stream playback remain to be re-tested. Homebrew dylibs used in this local package require macOS 27.2. **Not a finished release.**
- Alpha.3 removes interactive Keychain access at the owner's request; channel URLs/headers are stored in a local JSON profile under owner-only permissions (not app-level encryption). The old profile and Keychain entries remain unchanged. Existing missing endpoints recover from previously registered source where identities match uniquely.
- Alpha.4 implements video-only fullscreen with auto-hiding overlay controls and actual caption state plus explicit on-device speech model installation. M1 probe confirmed Apple Foundation Models available and synthetic response succeeded, ja→ko Translation installed, Japanese SpeechTranscriber asset not installed. Real Japanese transcription remains unverified.
- Alpha.5 owner confirmed real Japanese speech recognition on alpha.4. A finalized translation is paired with its own original and remains visible while the next draft arrives; actual installed Apple Japanese→Korean translator exercised by an opt-in integration test. Original VION 1024px icon embedded.
- Alpha.6 keeps the libmpv video surface mounted across route changes; uses actual installed-source translation requests rather than hard-gating on a potentially stale availability probe; explicit system translation preparation; app delegate explicitly sets the VION icon.
- Alpha.7 aligns the macOS ICNS with the current violet V design, exposes actual translation model preparation phase and elapsed time/cancel (Apple does not expose byte progress), and adds click-to-return-to-video in the bottom controls.
- No cloud AI, Whisper, Ollama, GitHub Actions or paid services. No bundled channels. User imports sources they are authorized to view.
- No user data, credentials, actual streams or media stored in this repository.

[Feature status](docs/swift-native/STATUS.md) · [Build/test guide](docs/swift-native/BUILD.md) · [Caption research](docs/swift-native/CAPTION-RESEARCH.md) · [Design](docs/swift-native/DESIGN.md)

For local Mac builds see scripts/check-env.sh, scripts/setup.sh, scripts/test.sh, scripts/build.sh and scripts/package.sh. Local packaging only pending exact native dependency redistribution review. GPL-3.0-or-later. MIT notice for adapted vo code included.
