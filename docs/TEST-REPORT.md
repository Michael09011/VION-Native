# VION Native 1.0.1 development verification

2027-01-02 KST, MacBook Air M1, 8 GB, macOS 27.2, Swift 6.4.2 Command Line Tools.

## Automated Mac evidence
`VION_TEST_APPLE_TRANSLATION=1 scripts/test-remote-refresh.sh` passed 65/65:
- VIONCore 29: parsers, profile legacy decode, duplicate and archived identity, custom name/header preservation, cross-host manual header approval, transaction/backup/reset, auto-refresh timing, local and actual loopback remote refresh malformed-response retention; 10,000-channel parse and merge in 0.479s.
- VIONEPGKit 12: XMLTV validity, explicit timezone, mapping, source config/backoff, cache generations/rollback, indexed time query, multiple sources/offset/pruning and actual loopback HTTP malformed-response retention.
- VIONPlayerKit 6: retry policy, live end, progress/frame watchdog, aspect/deinterlace controls.
- VIONCaptionKit 18: current/next cue pairing, grouping, cancellation, display modes, timing/preferences, lifecycle and actual Apple Japanese→Korean translation through installed assets. Synthetic A/B returned coherent grouped sentences on three fixtures.
- Native C runtime probe: 15 libmpv property calls accepted, two successive local audio entries correctly identified, synthetic MKV with two audio tracks and embedded/external SRT selection. This is not real television codec or GUI verification.

The loopback fixtures use only synthetic channel names and localhost, never real user playlists or credentials. Early integration compile failures (CLT SwiftUI State macro not included, test macro and Swift compiler type-check issue) were fixed using StateObject, local assertion values and explicit error-property access. Final run passed.

## Remaining evidence (not passed yet)
Linux exact-commit core test; ARM64 Release packaging/QA GUI; physical codec/fallback; real broadcast/caption session, long duration CPU/RSS and sleep/wake; controlled actual network interruption; actual user-profile migration/backup/restore; light/dark and all languages; dependency source revalidation and notarization. No official v1.0.1 release until critical validation completes.

## Additional M1 validation (isolated QA bundle and synthetic playback)
- 1.0.1 ARM64 candidate launched from mounted DMG; no stable app or real profile replaced. Synthetic GUI started with 2 channels and refreshed to 3, then 4; preserved selected channel/favorite and displayed diff counts.
- Two loaded EPG sources, four programmes, current/next and timeline visible. A deliberately malformed HTTP source failed while its prior cache and other source remained visible.
- Real libmpv playback of local synthetic H.264/AAC and HEVC with VideoToolbox-copy; player diagnostics reported 640×360, 25fps / approximately 24.8fps. Aspect ratio 4:3 visually changed; player-only fullscreen hid side panels and Escape restored the ordinary layout.
- Controlled 23-second loopback transport interruption: HEVC entered buffering; after transport resumed, playback and rendered frames returned without manual retry. This is not system-wide physical network interruption or sleep/resume.
- Actual installed Apple speech processor and translation: after the owner permitted QA speech/audio access, a synthetic Japanese TTS video returned recognition success, translation success and Japanese/Korean simultaneous overlay. Returning from Settings restored video; disabling captions and changing to silent HEVC cleared previous text. No real user stream recorded.
- Korean, English, Japanese and adaptive light/dark major screens inspected. Stale translated refresh status on language switch and localized date environment corrected in final source; accessibility strings supplied by SF Symbols may still use the OS language.
- Latest updater: strict stable versions, opt-in daily check, public fixed GitHub endpoint, SHA256SUMS and release API digests, bounded streaming, verification before manual DMG opening. Standalone actual network probe: current 1.0.1 vs latest 1.0.0 did not offer downgrade; downloaded real v1.0.0 34,238,300-byte DMG via GitHub CDN and SHA-256 verified; rehash of on-disk file succeeded. Cancellation at 16,375 bytes returned cancellation and left zero partial files. No install/open was performed by the probe.
- Integrated Mac run with updater: 72/72 passed (Core36, EPG12, Player6, Caption18). Original runtime's 65 tests also passed. Linux baseline 2d31112: 62/62 on Debian 13.7 x86_64, verified official Swift 6.4.2; 10,000 channels 2.57s; final updater Linux rerun pending.

## Explicit limitations / blockers
- macOS 27.2 M1 physical verification only. Homebrew libmpv linkage warns it was built for macOS 27.2; 26.x compatibility cannot be claimed from the app deployment target. Native dependency minimum-OS rebuild and test remain required.
- Full live broadcast protocol/codec matrix, forced hardware decode failure, physical network disconnect, real sleep/wake, long-duration leak test and physical 26.x device remain open; no notarization. Need exact corresponding native archive for final distribution.
- Legacy Python formats, source priority/reordering and mini-player are residual parity gaps. No stable release or installation over 1.0.0 until critical gates pass.

## Final candidate evidence (00:53 KST)
- Mac exact code 4eb3191 with opt-in existing-profile regression: **73/73 passed** (Core37, EPG12, Player6, Caption18). Real 1.0.0 profile was read and tested only on a private ephemeral copy: 3 playlists, 87 channels, 0 favorites, 9 watched entries; complete decoded equality and original file byte equality verified. No endpoints or headers printed. Synthetic favorites and reset/rollback separately passed.
- Final 1.0.1 ARM64 DMG, 32,721,348 bytes, SHA-256 `47f93320449b79c9aea24b5dd6e99f17e2a59002bb7a3ec4c88734c017312c43`. hdiutil verify, deep ad-hoc signature, read-only mount, isolated QA app launch and actual Settings GitHub check succeeded. UI showed current 1.0.1, no newer stable version, latest v1.0.0. Japanese localized labels and normal date formatting observed for playlist/EPG; updater timestamp still follows system date locale.
- Actual QA settings export at 0600, selection and confirmed import succeeded using four synthetic channels/two EPG sources. No real settings overwritten.
- QA baseline process had 127,248 KiB RSS (~124 MiB) and 17.7% CPU snapshot after 12m44s elapsed, encompassing interactive QA, not a controlled long-duration steady state or leak bound. QA process exited, synthetic HTTP and FFmpeg processes terminated. Original installed 1.0.0 remains unchanged.
- Build used 50 bundled ARM64 dylibs. First DMG creation returned busy; retried creation from same built/signed app and validated resulting disk image. Local evaluation only (matching final native source archive not revalidated); not an authorized public release.
- Objective deployment check: Homebrew libmpv has Mach-O LC_BUILD_VERSION minos 27.2. Release-mode packaging now fails closed if any bundled Mach-O minimum OS exceeds 26.0 or is unknown; local evaluation remains permitted. This script change does not alter the already tested app binary.

## Final cross-platform correction (00:58 KST)
- Linux exact 4eb3191 initially returned 67 passed, 1 failed, 1 intentionally skipped. Failure was SHA-256 manifest CRLF handling: Linux Swift Foundation did not split the CRLF grapheme using String.components(separatedBy:"\n"). Corrected by splitting UTF-8 on ASCII LF and stripping one terminal CR; retained strict SHA/filename/duplicates validation.
- Linux corrected source: **68 passed, 0 failed, 1 skipped** (real local profile is Mac-only, never copied to Linux), 6/6 updater tests; 10,000-channel merge 2.088s; loopback failures retained prior data. macOS corrected source: **73/73** including actual Apple translations, actual existing-profile roundtrip, and strict LF/CRLF manifests. No other functionality changed.

Final corrected local DMG: 32708851 bytes; SHA-256 `22b25670fce58718186a5fd97572830b1895e06857746e900aa759a98be92408`. Verified hdiutil and read-only mount, deep ad-hoc signature and ARM64. Previous candidate checksum superseded; not publicly distributed or installed.

## Official package scope (owner approved 01:01 KST)
The official package declares **macOS 27.2+ ARM64**. Every Mach-O minimum OS was checked against the declared minimum. 50 native libraries, 42 exact formulae and 54 upstream source/patch artifacts matched the prior published closure. Source hashes, bundled corresponding-source notices, deep ad-hoc signature, read-only DMG mount and SHA256 verified. Unnotarized; macOS 26/Intel, physical sleep/wake, prolonged live playback and exhaustive codec coverage are not claimed.

9b81a942d1392b76e0ba69eec897008e67f3a0be9d0a681892fb8ea637349607  VION-Native-1.0.1-arm64.dmg
19bb0062e8fdce82aad693c641a6ec211b8b036a68fe48ab9774fb0c80ed171a  VION-Native-1.0.1-native-sources.tar.gz
