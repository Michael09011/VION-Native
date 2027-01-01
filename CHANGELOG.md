## 1.0.0-alpha.2 — 2027-01-01
- Speech authorization callback is explicitly nonisolated and Sendable; CoreAudio callbacks are Sendable. Background denial simulation passed without actor trap.
- Home Add playlist now offers URL or local file. Channel context menu includes User-Agent, Referer and Origin editor; Keychain protection retained.
- EXTHTTP, EXTVLCOPT, Kodi manifest/stream headers, URL suffix and JSON header aliases; per-channel isolation.
- Mac Swift Testing 22/22; actual loopback HLS manifest/segment headers and no leakage on channel switch passed.
- Local arm64 DMG and ad-hoc signature verified, installed as a separate VION Native app. Actual caption capture and translation on device still unverified.

# Changelog
## 1.0.0-alpha.1 (development)
- Native SwiftUI design, cross-platform modules, libmpv bridge source, Apple on-device caption source.
- 20 Linux synthetic tests passed; Apple SDK/device validation unresolved.
- No release, no change to stable VION.
