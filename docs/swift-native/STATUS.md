# Native alpha.1 development status
Original public VION stable base: Michael09011/VION commit c70015833dc76428a7c0163db49b6ab66786c94b. No remote writes to that repository. Python and Windows stay there. Native code is intended for a separate private repository (feature/swift-native); no GitHub Actions.
 
| Area | Actual state |
|---|---|
| Swift 6.4.2 Linux | 20 XCTest cases passed across Core (10), EPG (4), Caption (4), Player (2), synthetic fixtures only. |
| M3U/JSON/XMLTV | Parser, limits, HLS distinction, categories, multilingual programmes, local/HTTP import, synthetic test pass. No real user's playlist used. |
| Legacy migration | Read-only SQLite transaction, synthetic database passed. No user profile touched. Not all source headers/preferences migrated; no sync back. |
| UI | SwiftUI/AppKit native dashboard, sidebar, guide/list, controls, actual-data cards, three language labels. macOS 27.2 ARM64 SwiftUI app compiled and real home window observed. Partial localization, no real stream thumbnails in dashboard. |
| Playback | C bridge direct libmpv GL render and commands, VideoToolbox configuration, diagnostics. C syntax checked against official public headers. Native linking and launch verified; actual playback/HW fallback not verified. Retry policy unit-tested; numeric HTTP retry partial, 429 pauses to avoid disregarding server Retry-After. Frame-stall detection core only, not connected to playback. |
| Caption | Bounded pipeline/export tests pass; app-process CoreAudio tap, Speech, Translation and Foundation Models implemented as macOS-only sources compile with the actual macOS 27.2 SDK; capture, speech, translation and language model runtime remain unverified. No microphone, global capture or external AI. |
| Missing / partial | Playlist refresh/edit beyond rename/remove, complete legacy settings/headers, programme search, auto-hide controls, full per-language error localization, caption color/position, model pair download UI, source refresh, stream-to-audio/latency/CPU/RAM measurement, complete 60fps and protocol regression, ScreenCaptureKit fallback. |
| Packaging | ARM64 app and local DMG generated; ad-hoc codesign deep/strict and hdiutil verify passed. 50 native dylibs relocated. Exact binary corresponding-source review required before redistribution. |

## Architecture
- VIONCore: playlist, profile (alpha.3 owner-only local file; previous Keychain-backed profile preserved), bounded network/file input, legacy SQLite.
- VIONEPGKit: XMLTV programme parsing, timeline and mapping.
- VIONPlayerKit: cross-platform retry and frame-watch policy.
- VIONMPVBridge / VIONMacPlayback: C and NSOpenGLView. No AVPlayer substitution.
- VIONCaptionKit: independent caption timeline, exports and macOS-only Apple implementation.
- VIONDesignSystem / Apps/macOS: SwiftUI, AppKit, tokenized styles. User reference colors, real channel/EPG content only.
- Original library separate from native Application Support/VIONNative. No fixture secrets, streams or user media in source. 

## Owner M1 validation — 2027-01-01
- Apple Swift 6.4.2 and CLT/macOS 27.2 SDK without full Xcode. macOS 27.2 ARM64 build and real Korean UI home launch successful; no imported real playlist or audio permission used.
- 20/20 Swift Testing cases passed (10 Core, 4 EPG, 4 Caption, 2 Player). Original Linux XCTest 20 passed earlier; migrated suite remains to be rerun on Linux.
- Release executable 2,318,728 bytes; 50 bundled dylibs; app approximately 66 MB on disk; DMG 31,050,272 bytes. Public SHA-256: `60e36e8b94fa780bb7284abd568b90395ae933c18a1881982d82638edf965faf`.
- macOS 27.2 Homebrew build warns about linking newer libmpv than source minimum 26.0; this local artifact is for owner's macOS 27.2, not confirmed 26.x compatible.
- Launch RSS 119,616 KiB and CPU 1.3% at one sample; not playback benchmarks. User data untouched, separate app. Real IPTV playback/decoder/AI caption and compatibility remain unverified. No public distribution, no Actions.

## alpha.2 hotfix — 2027-01-01
- Owner confirmed video playback on alpha.1; crash report identified Swift executor assertion in Speech/TCC authorization callback. Fixed the callback isolation and added a simulated background authorization regression test. Actual speech authorization/audio tap/transcription on real broadcast still unverified.
- URL/file choice in home playlist menu; channel context menu offers validated User-Agent, Referer, Origin; saved credentials remain in Keychain; cookie/authorization not accepted.
- 22 Mac Swift Testing cases passed: Core 11, EPG 4, Player 2, Caption 5. `scripts/test-mpv-headers.sh` passed initial and repeat trials using synthetic loopback HLS, manifest and segment headers matched, subsequent channel did not inherit prior headers.
- macOS 27.2 ARM64 DMG verified, SHA-256 `7e9e3725eb607bdf39816ee918165d6d14156bb563c155312d0eb7e59f53f8af`; user-local install and process launch verified. New UI menu and real caption/translation need user retest. No user private streams or logs in source.

## alpha.3 — owner-requested local profile
- Prior ad-hoc signature change prompted macOS login Keychain approval per protected channel. The owner asked to remove that flow. The application now uses `LocalProfileStore` and never invokes Keychain; it does not access or delete previous Keychain items. URL/header values are local plain JSON, not app-level encrypted, with POSIX owner-only file 0600 and directory 0700.
- Synthetic migration regression preserves original bytes, channel identities, preferences, and restores redacted endpoints only on unique matches. Mac Swift Testing 23/23. Actual migration on owner Mac restored all 14/14 channel URLs, zero unresolved and original profile SHA-256 unchanged. No private URLs or metadata copied to Git.
- ARM64 local DMG ad-hoc signature/checksum verified: `69b19802affb0377d5d9f7a464ce581eb8a078e8eeefddbff479f77a8e94e9ad`. Installed and process launch verified. Actual post-update stream playback and Apple captions remain user retest items.

## alpha.4 — video-only fullscreen and caption diagnostics
- Owner confirmed alpha.3 live video works. Fullscreen switches layout, keeping existing video view, hiding navigation/topbar and sidebar; pointer-revealed overlay controls hide after three seconds; Escape/native window exit restores the layout. Actual fullscreen UI retest still needed.
- Caption request no longer implies successful recognition. Missing speech assets checked before requesting authorization; installed-model button and progress; listening/recognized/error state and icon reflect observed cues.
- Actual owner M1 probe reports SpeechTranscriber available; Korean speech model installed, Japanese and English missing; Japanese→Korean, English→Korean, Korean→Japanese translation installed; Foundation Models available with synthetic text response success. Japanese model download only when user presses install, real app audio recognition/translation remains unverified.
- 23/23 Mac Swift Testing tests passed; ARM64 app process launched and local DMG verified SHA256 `5d238b1d140e08215dc67d00c4e53cdea33a956a1b48d862d484ea6f4b38c152`. Existing local profile unchanged by installer.

## alpha.5 — bilingual caption presentation and icon
- Owner screenshot confirmed live Japanese SpeechTranscriber output with asset installed. Actual Apple Translation direct ja-JP→ko-KR synthetic sentence translated correctly. Previous overlay picked the newest draft and hid the completed earlier translation; presentation now pairs a recent finalized translation with its original and shows next partial separately.
- Synthetic integration test through actual installed Apple translator, live draft presentation and pipeline passed in 3.302 seconds; 25/25 Mac tests with opt-in Apple translation enabled. This is not yet proof of real broadcast translation after update.
- Existing VION icon reused from owner's existing app, 1024px ICNS, Info.plist resource and installed app verified. macOS 27.2 ARM64 DMG SHA256 `7075279e3d02e0d3e06686fcad29b9aa7d604e53ec8a537c46fcdb378fd76437`; signed local app launched.

## alpha.6 — translation availability, renderer lifetime, app icon
- Owner reported live speech recognized while app showed model missing although synthetic Apple Translation passed. Use installed-only translation request as source of truth, with one base-locale fallback and explicit `TranslationError.notInstalled` classification. Added user-initiated Apple `translationTask`/`prepareTranslation` on-screen and settings. No automatic downloads/external AI.
- `MPVVideoView` stays mounted across routes instead of destroying/recreating the render context; redraw when shown. User-reported navigation defect requires physical video retest.
- Existing icon inspected as actual VION V graphic; app delegate sets icon at launch; targeted registration, no system cache clearing.
- Mac 25/25 including actual Apple translator pipeline passed. Local verified DMG SHA256 `9aac713ca2a7aff949593f10fb37284180a9e9be900c99b7c84fe599f8110675`; installed and process launched. User data untouched.

## alpha.7 — brand, model preparation and quick video return
- Native ICNS matches the sidebar violet V tile, generated with `scripts/generate-icon.sh` and AppKit Swift vector source; PNG preview visually verified.
- Model setup checks existing local translation first; user-initiated Apple system preparation displays stage, elapsed time, long-wait note, cancel and retry. Apple does not expose progress bytes here; no fake percent.
- Clicking now-playing channel identity or play control from non-live route goes to live video. Mac 25/25 tests including actual Apple translation passed. Physical click and model preparation state require owner retest.
- Local arm64 DMG verified SHA256 `a0f936e21d370d6de8a9c86fd631801233d0deb627071d4ab5cf43ee641507e7`; installed app process and icon file verified.

## 1.0.0 release validation
- User confirmed native playback, Japanese speech and Korean translation on actual M1 after system language asset installation; user approved sentence-grouping alpha.8 experience. 29/29 Mac test cases passed, including synthetic actual Apple translator A/B, grouped timeout, cancellation, gap handling.
- Tested configuration: macOS 27.2 ARM64 with CLT Swift 6.4.2. Intel and 26.x packages are not validated. Current full benchmark, offline network-disconnected playback, exhaustive protocols/codecs, all recognition/translation pairs, complete localization, and advanced EPG/playlist functions remain unverified or partial as described above.
- Public release is specifically the Swift native project. Original VION Python/Windows project remains untouched. No GitHub Actions or paid cloud build.
- Release validation: 29/29 Mac tests re-run for 1.0.0; ARM64 app and DMG checksum and deep ad-hoc signature verified. 50 final dylib hashes match provenance. All 42 installed Homebrew formulae have matching recipes, notice texts, original bottle SBOMs and primary sources; 54 source/resource/patch artifacts (49 formula SHA-256 matches, four pinned Git source archives, one exact formula-matched glib patch). Source archive and checksums are published with the binary. Ad-hoc signed and not notarized; no full cross-version verification.
