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
