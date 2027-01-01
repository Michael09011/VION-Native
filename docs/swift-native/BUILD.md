# Build and validation (user ARM64 Mac only)
1. Check Swift 6, CLT, macOS 26+ SDK and Apple Silicon: scripts/check-env.sh. Full Xcode is not needed for tested Swift 6.4.2 CLT/macOS 27.2. Swift Testing uses the installed CLT macro plugin instead of unavailable XCTest; a bundled Homebrew dependency may require newer macOS than the source target.
2. With permission for ordinary free dependency installation: scripts/setup.sh. No sudo, no GitHub Actions.
3. scripts/test.sh (synthetic migration, parsing, captions, retries). scripts/build.sh (native app).
4. scripts/package.sh (local evaluation DMG and SHA-256; no redistribution before source/license audit). Application bundle is separately named and uses a separate data location; don't replace stable VION.
5. Real Mac smoke test: launch, resize sidebar, switch locales; import a user-selected permitted playlist and XMLTV; verify channel identity and actual current programs, favorites/recent, pause, volume, full screen, actual mpv H.264/HEVC decoding, hardware fallback (do not force incompatible stream), failure/retry; compare legacy DB read-only migration. 
6. User explicitly enables captions and grants OS audio/speech permissions. Use a permitted test audio/video and run ko/ja/en, check speech models, installed translation assets, simultaneous display, exports, channel-switch cancellation, pause/seek, network disabled after asset install, Foundation Models unavailable fallback. Verify unrelated app audio is not captured. Record activity monitor RAM/CPU, time-to-first caption, latency, playback stalls and thermal impact; if unavailable label unverified.
7. hdiutil verify and codesign --verify --deep --strict; test on M1 with no system Homebrew lib path required by the packaged app. Keep local only until GPL/LGPL corresponding sources and notices confirmed.

Linux: Swift 6+; zlib development headers, SQLite runtime, Python3 for synthetic fixture only. scripts/test.sh. No GUI/Apple API runtime on Linux.
