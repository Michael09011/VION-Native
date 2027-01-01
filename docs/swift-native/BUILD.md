# Build and validation (user ARM64 Mac only)
1. Check Swift 6, CLT, macOS 26+ SDK and Apple Silicon: scripts/check-env.sh. Full Xcode is not needed for tested Swift 6.4.2 CLT/macOS 27.2. Swift Testing uses the installed CLT macro plugin instead of unavailable XCTest; a bundled Homebrew dependency may require newer macOS than the source target.
2. With permission for ordinary free dependency installation: scripts/setup.sh. No sudo, no GitHub Actions.
3. scripts/test.sh (synthetic migration, parsing, captions, retries). scripts/build.sh (native app).
4. scripts/package.sh (local evaluation DMG and SHA-256; no redistribution before source/license audit). Application bundle is separately named and uses a separate data location; don't replace stable VION.
5. Real Mac smoke test: launch, resize sidebar, switch locales; import a user-selected permitted playlist and XMLTV; verify channel identity and actual current programs, favorites/recent, pause, volume, full screen, actual mpv H.264/HEVC decoding, hardware fallback (do not force incompatible stream), failure/retry; compare legacy DB read-only migration. 
6. User explicitly enables captions and grants OS audio/speech permissions. Use a permitted test audio/video and run ko/ja/en, check speech models, installed translation assets, simultaneous display, exports, channel-switch cancellation, pause/seek, network disabled after asset install, Foundation Models unavailable fallback. Verify unrelated app audio is not captured. Record activity monitor RAM/CPU, time-to-first caption, latency, playback stalls and thermal impact; if unavailable label unverified.
7. hdiutil verify and codesign --verify --deep --strict; test on M1 with no system Homebrew lib path required by the packaged app. Keep local only until GPL/LGPL corresponding sources and notices confirmed.

Linux: Swift 6+; zlib development headers, SQLite runtime, Python3 for synthetic fixture only. scripts/test.sh. No GUI/Apple API runtime on Linux.

## Translation assets when the GUI reports not installed
If the installed-source CLI probe succeeds but the actual VION app reports missing models, check the macOS System Settings → General → Language & Region → Translation Languages panel. On the owner's macOS 27.2, Japanese and Korean both initially displayed Download despite the earlier standalone API probe reporting installed. Triggering the Japanese download from System Settings started both language assets; both subsequently displayed Remove, and the existing VION alpha.7 window showed Translation model ready. System-wide On-Device Mode was not changed. Actual broadcast translation remains a separate validation. [Apple support](https://support.apple.com/en-sg/guide/mac-help/mchldd8b3c15/mac).

## Public release source materials
The public 1.0.0 release is accompanied by an exact-version source, patch, recipe, notice and bottle SBOM archive. Extract it and specify the resulting materials directory with VION_NATIVE_SOURCE_MATERIALS when running scripts/package.sh. A closure/hash mismatch stops packaging. Source-only local builds use installed Homebrew libraries; do not redistribute a different binary closure without the matching source materials.
