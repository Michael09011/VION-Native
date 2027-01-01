## 1.0.0-alpha.3 — 2027-01-01
- Remove app Keychain calls after ad-hoc app updates triggered repeated access prompts. Store configuration in a separate owner-only 0600 local JSON file under 0700 directory, not encrypted by the app. Preserve legacy file and Keychain items without accessing or deleting them.
- Recover only redacted channel endpoints from existing registered source using unique provider IDs or names. Preserve channel IDs, favorites, metadata, and unresolved entries; retry option in settings.
- M1 Swift Testing 23/23; owner-local ARM64 app and DMG verified and installed. Existing 14/14 channel addresses restored and original profile digest unchanged. Actual stream playback and captions require re-test.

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
