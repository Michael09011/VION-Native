# VION Native 1.0.1 release checklist

Release is blocked unless every critical gate has recorded evidence. A code feature, mock, synthetic integration and physical Mac test are separate evidence.

- [x] Preserve v1.0.0 tag and main; use feature/playlist-refresh.
- [x] Audit fixed Python and Native baseline: FEATURE-PARITY.md.
- [x] 3-language static/dynamic localization key audit.
- [x] Mac 72/72 regression tests including actual Apple translation, loopback HTTP playlist and EPG failures, 10,000-channel refresh.
- [x] Native libmpv C control and synthetic audio/subtitle tracks probe.
- [x] Linux baseline 2d31112 core tests 62/62; final updater Linux rerun pending.
- [x] Initial ARM64 candidate DMG checksum and deep signature; isolated actual Mac GUI launch. Final updater package pending.
- [ ] Actual playback, controls, tracks, external subtitle, repeat switching, visible fullscreen/aspect behavior; physical HEVC/H.264 and software fallback evidence.
- [x] Actual remote-source refresh GUI and multi-source EPG; error retains previous data.
- [ ] Extended automatic schedules, real large EPG and manual mapping/offset runtime.
- [x] Actual on-device synthetic Japanese speech and Korean translation overlay; channel switch/disable clears text.
- [ ] Long-run CPU/RSS/thermal and complete caption display setting matrix.
- [x] Real GitHub stable update check, download, dual SHA-256, rehash and cancellation; no automatic installation.
- [ ] Final updater GUI check and source material match.
- [ ] Long-duration live playback/network failure/recovery/sleep-wake with no duplicate sessions and no token logs; avoid disconnecting the user's entire Mac network.
- [ ] Actual 1.0.0 profile migration/backup/rollback, settings archive/import, reset confirmation, data-preservation and safe cleanup.
- [ ] 3-language UI and dark/light validation; explicit known gaps.
- [ ] Exact native source/materials audit for final binary, notarization status, release notes and artifact checksums.
- [ ] Only after critical gates pass: merge/tag/publish v1.0.1, install verified official package, preserve or reversibly clean build artifacts.

Unverified/failed critical items block official release; test candidate is not a stable release.
