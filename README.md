# VION Native
**Watch beyond.** · 1.0.0 · Swift 6 · SwiftUI + AppKit · Apple Silicon

VION Native is a free, open-source IPTV player for macOS. It uses libmpv and FFmpeg for playback and Apple on-device speech recognition and translation for optional bilingual captions. It is independent from the existing [VION Python/Windows project](https://github.com/Michael09011/VION); that project's code and support remain unchanged.

## Features
- Native dark dashboard, previous/recent channels, favorites, search and filters, channel list, XMLTV guide and video-only fullscreen.
- M3U, M3U8 and JSON playlist imports from files/URLs; channel-specific User-Agent, Referer and Origin headers.
- libmpv playback, VideoToolbox hardware acceleration configuration, reconnect policy and codec/decoder diagnostics.
- Optional Apple on-device speech recognition and translation, immediate or sentence-grouped captions, model preparation, TXT/SRT/VTT caption export.
- Korean, English and Japanese UI (some technical settings and error messages remain untranslated).
- Separate local profile. No accounts, ads, subscriptions, telemetry, paid APIs or external AI. Channel endpoints and headers are stored in owner-only local JSON, **not app-encrypted**. Import only media you are authorized to access; no channels or broadcast media are included.

## Requirements and installation
- Apple Silicon ARM64. The release was built and tested on **macOS 27.2, M1 / 8 GB**. Source targets macOS 26+, but 26.x and Intel are not verified.
- AI captions require the selected Apple speech/translation language assets and user-granted audio/speech permissions. Model downloads are managed by macOS; inference uses installed assets. Foundation Models requires availability on the device and is optional.
- Local builds use Swift 6 and macOS Command Line Tools; no full Xcode or GitHub Actions required.
- Public release artifacts and dependency requirements are described in the release notes. The app is ad-hoc signed; it is not Apple Developer ID-signed or notarized. No security-policy bypass is included.

## Verification
Native Mac Swift Testing 29/29 on alpha.8, user-confirmed real video, Japanese recognition and Korean translation, and comparison of immediate versus sentence grouping. Synthetic tests also cover parsing, XMLTV, migration, header isolation and cancellation. Actual long-duration performance, all protocol/codec combinations and all language pairs remain unverified.

[Feature and regression status](docs/swift-native/STATUS.md) · [Build/test guide](docs/swift-native/BUILD.md) · [Caption research](docs/swift-native/CAPTION-RESEARCH.md) · [Grouping experiment](docs/swift-native/CAPTION-GROUPING-EXPERIMENT.md) · [Design](docs/swift-native/DESIGN.md) · [Licensing](LICENSING.md)

GPL-3.0-or-later. See [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
