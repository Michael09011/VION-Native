## 1.0.1 — 2027-01-02
- Feature parity audit and release quality gates. Separate development branch; 1.0.0 release unchanged.
- Playlist refresh, automatic schedule, URL edit, duplicate detection, preserved inactive channel identities/custom settings.
- Multi-source EPG, transactional cache, manual mapping and efficient timeline.
- libmpv playback controls, tracks, external subtitles, timing, reconnect, watchdog, sleep/network handling.
- On-device caption display preferences, bounded timing and lifecycle cleanup; local settings backup/import/reset, adaptive theme, three-language UI.
- GitHub release updater with optional daily stable check, manual download, progress/cancellation, dual SHA-256 verification and manual DMG opening.
- Mac 73/73 tests; Linux final 68 passed, 1 Mac-only skipped; actual M1 synthetic H.264/HEVC, Japanese speech/Korean translation and isolated transport recovery verified. Release scope: macOS 27.2+ ARM64 only, with explicit owner approval after the evaluation. macOS 26.x, all protocol/codec combinations, long-duration soak, physical sleep/wake and notarization remain unverified. Fixed Linux-specific CRLF manifest parsing and revalidated on both platforms.

# Changelog

## 1.0.0 — 2027-01-02
First official VION Native release, following user validation of alpha.8 on an M1 Mac.
- SwiftUI/AppKit native ARM64 player, libmpv/FFmpeg, VideoToolbox, video-only fullscreen, real user-provided playlists and XMLTV EPG.
- On-device Japanese speech and Korean translation confirmed by user; selectable sentence and immediate translation, explicit language asset preparation, bilingual overlay and caption export.
- 29/29 macOS tests passed on alpha.8; 1.0.0 revalidates the release build.
- No account, ads, paid API, external AI, bundled television channels, or GitHub Actions.
- macOS 27.2 Apple Silicon is the verified environment; source targets 26+, packaged dependencies may need 27.2. Other OS versions, languages, protocols, long-session performance and all listed edge cases are not fully verified. See STATUS.md.
- Existing VION Python/Windows remains a separate project.

## 1.0.0-alpha.8 — 2027-01-01
- Sentence grouping and immediate mode selection; 29/29 native regression tests and synthetic Apple translation A/B. Owner confirmed improved broadcast caption experience.
- Local-only profile preserved.

## 1.0.0-alpha.7 — 2027-01-01
- Generate current violet V brand icon with reproducible vector AppKit renderer, embedded 1024px ICNS.
- Translation preparation first tries local synthetic translation; show checking, Apple system preparation, elapsed seconds, long wait, ready, failed and cancellation status. No made-up download percentage; system-managed download progress unavailable.
- Bottom channel name/logo opens the live video. Play while on another tab opens video (resumes if paused). Korean caption state label.
- Mac 25/25 tests including actual Apple translator integration; local DMG and installed app launch verified. Actual preparation UI click/stream navigation remains for owner test.

## 1.0.0-alpha.6 — 2027-01-01
- Installed-source translation attempts are authoritative; remove preemptive availability rejection, retry base-locale identifiers on actual not-installed error and report not-installed only on such an error. Explicit Apple translation preparation button and language-selection restart.
- Keep live libmpv rendering surface mounted on settings/home/guide routes; force redraw when shown again.
- VION app delegate explicitly applies existing icon; targeted LaunchServices registration on local install.
- Mac tests 25/25 including actual Apple Translation integration. DMG/checksum, code signature, process launch verified. Physical UI/navigation and live simultaneous translation remain for user retest.

## 1.0.0-alpha.5 — 2027-01-01
- Preserve the latest matching translated final utterance while the next partial speech result arrives; show current draft separately and expire stale pairs. Translation progress/error status exposed.
- Owner confirmed live Japanese recognition. Actual Apple Translation requests for synthetic ja-JP→ko-KR succeeded; real translator through CaptionPipeline and next-draft presentation passed in 3.302 seconds. Live translation display still requires owner retest.
- Reuse the existing VION brand icon (1024px ICNS) and declare it in native app Info.plist.
- Mac tests 25/25 including opt-in `VION_TEST_APPLE_TRANSLATION=1 scripts/test.sh`; local ARM64 DMG and app signature verified; updated installed app launched.

## 1.0.0-alpha.4 — 2027-01-01
- Player fullscreen hides dashboard/sidebar chrome, keeps video view mounted, supports double-click and Esc, with pointer-triggered controls that hide after three seconds.
- Captions report model missing, preparation, listening, recognition and errors independently from the requested on/off state; green icon only after real speech results. Model installation requires explicit action.
- Actual M1 Apple API probe: SpeechTranscriber available, only ko-KR speech model installed; ja→ko/en→ko/ko→ja translation installed; Foundation Models available and synthetic text inference successful. Japanese speech asset and video/fullscreen runtime require user verification.
- Mac Swift Testing 23/23; local ARM64 app and DMG verified, installed and process launched.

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
