# VION Native 1.0.1 release checklist

Release is blocked unless every critical gate has recorded evidence. A code feature, mock, synthetic integration and physical Mac test are separate evidence.

- [x] Preserve v1.0.0 tag and main; use feature/playlist-refresh.
- [x] Audit fixed Python and Native baseline: FEATURE-PARITY.md.
- [x] 3-language static/dynamic localization key audit.
- [x] Mac 65/65 regression tests including actual Apple translation, loopback HTTP playlist and EPG failures, 10,000-channel refresh.
- [x] Native libmpv C control and synthetic audio/subtitle tracks probe.
- [ ] Linux core tests on exact development commit.
- [ ] ARM64 Release DMG checksum and deep code signature; isolated actual Mac GUI launch.
- [ ] Actual playback, controls, tracks, external subtitle, repeat switching, visible fullscreen/aspect behavior; physical HEVC/H.264 and software fallback evidence.
- [ ] Actual remote-source refresh through GUI, EPG sources and scheduling, manual mapping and offset; error paths retain previous data.
- [ ] Actual on-device speech/translation with display preferences, channel switch/disable cleanup, long-run CPU/RSS/thermal observation.
- [ ] Long-duration live playback/network failure/recovery/sleep-wake with no duplicate sessions and no token logs; avoid disconnecting the user's entire Mac network.
- [ ] Actual 1.0.0 profile migration/backup/rollback, settings archive/import, reset confirmation, data-preservation and safe cleanup.
- [ ] 3-language UI and dark/light validation; explicit known gaps.
- [ ] Exact native source/materials audit for final binary, notarization status, release notes and artifact checksums.
- [ ] Only after critical gates pass: merge/tag/publish v1.0.1, install verified official package, preserve or reversibly clean build artifacts.

Unverified/failed critical items block official release; test candidate is not a stable release.
