# VION Native 1.0.1 release checklist

The normal release gate requires evidence for critical items. A code feature, mock, synthetic integration and physical Mac test are separate evidence. The owner reviewed and explicitly approved a 1.0.1 official release after the candidate results and known limitations were reported (2027-01-02 01:01 KST). The distributed target is narrowed to macOS 27.2+ ARM64; no unverified item is marked passed.

- [x] Preserve v1.0.0 tag and main; use feature/playlist-refresh.
- [x] Audit fixed Python and Native baseline: FEATURE-PARITY.md.
- [x] 3-language static/dynamic localization key audit.
- [x] Mac 73/73 regression tests including actual Apple translation, loopback HTTP playlist and EPG failures, 10,000-channel refresh.
- [x] Native libmpv C control and synthetic audio/subtitle tracks probe.
- [x] Linux baseline 62/62; corrected final source 68 passed, 0 failed, 1 intentionally skipped (actual Mac-only profile).
- [x] Final ARM64 candidate DMG checksum and deep ad-hoc signature, read-only mount and isolated actual Mac GUI launch.
- [ ] Actual playback, controls, tracks, external subtitle, repeat switching, visible fullscreen/aspect behavior; physical HEVC/H.264 and software fallback evidence.
- [x] Actual remote-source refresh GUI and multi-source EPG; error retains previous data.
- [ ] Extended automatic schedules, real large EPG and manual mapping/offset runtime.
- [x] Actual on-device synthetic Japanese speech and Korean translation overlay; channel switch/disable clears text.
- [ ] Long-run CPU/RSS/thermal and complete caption display setting matrix.
- [x] Real GitHub stable update check, download, dual SHA-256, rehash and cancellation; no automatic installation.
- [x] Final updater GUI check: no downgrade from 1.0.1; actual release 1.0.0.
- [x] Final corresponding source material match: 50 dylibs, 42 formulae, 54 source/patch files; 27.2+ minimum enforced.
- [ ] Long-duration live playback/network failure/recovery/sleep-wake with no duplicate sessions and no token logs; avoid disconnecting the user's entire Mac network.
- [x] Actual 1.0.0 profile private round-trip (3 playlists, 87 channels, original byte-identical), synthetic transaction/rollback/reset tests; actual isolated QA settings archive export/import.
- [ ] Full migration/rollback in a real installed upgrade and long-running user library.
- [ ] 3-language UI and dark/light validation; explicit known gaps.
- [x] Exact native source/materials audit, release notes, artifact checksums and documented non-notarized status.
- [ ] Publish/verify v1.0.1 and install after owner-approved narrow package scope, preserve or reversibly clean build artifacts.

Remaining unchecked items are disclosed limitations of the owner-approved 27.2+ release, not evidence of a pass. No claim of macOS 26.x support or all-function parity is made.
