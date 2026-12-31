# Native alpha.1 development status
Original public VION stable base: Michael09011/VION commit c70015833dc76428a7c0163db49b6ab66786c94b. No remote writes to that repository. Python and Windows stay there. Native code is intended for a separate private repository (feature/swift-native); no GitHub Actions.
 
| Area | Actual state |
|---|---|
| Swift 6.4.2 Linux | 20 XCTest cases passed across Core (10), EPG (4), Caption (4), Player (2), synthetic fixtures only. |
| M3U/JSON/XMLTV | Parser, limits, HLS distinction, categories, multilingual programmes, local/HTTP import, synthetic test pass. No real user's playlist used. |
| Legacy migration | Read-only SQLite transaction, synthetic database passed. No user profile touched. Not all source headers/preferences migrated; no sync back. |
| UI | SwiftUI/AppKit native dashboard, sidebar, guide/list, controls, actual-data cards, three language labels. Source syntax parsed only. No macOS visual verification. Partial localization, no real stream thumbnails in dashboard. |
| Playback | C bridge direct libmpv GL render and commands, VideoToolbox configuration, diagnostics. C syntax checked against official public headers. Native link/playback/HW fallback not verified. Retry policy unit-tested; numeric HTTP retry partial, 429 pauses to avoid disregarding server Retry-After. Frame-stall detection core only, not connected to playback. |
| Caption | Bounded pipeline/export tests pass; app-process CoreAudio tap, Speech, Translation and Foundation Models implemented as macOS-only sources pending SDK compile/real device. No microphone, global capture or external AI. |
| Missing / partial | Playlist refresh/edit beyond rename/remove, complete legacy settings/headers, programme search, auto-hide controls, full per-language error localization, caption color/position, model pair download UI, source refresh, stream-to-audio/latency/CPU/RAM measurement, complete 60fps and protocol regression, ScreenCaptureKit fallback. |
| Packaging | Scripts supplied and bash syntax checked; native app/DMG not generated. Exact binary corresponding-source review required before redistribution. |

## Architecture
- VIONCore: playlist, profile (Keychain for flagged sensitive endpoints), bounded network/file input, legacy SQLite.
- VIONEPGKit: XMLTV programme parsing, timeline and mapping.
- VIONPlayerKit: cross-platform retry and frame-watch policy.
- VIONMPVBridge / VIONMacPlayback: C and NSOpenGLView. No AVPlayer substitution.
- VIONCaptionKit: independent caption timeline, exports and macOS-only Apple implementation.
- VIONDesignSystem / Apps/macOS: SwiftUI, AppKit, tokenized styles. User reference colors, real channel/EPG content only.
- Original library separate from native Application Support/VIONNative. No fixture secrets, streams or user media in source. 
