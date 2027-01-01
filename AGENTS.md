# VION Native development
- Preserve the separate stable Python/Windows repository. Work on feature branches; merge verified releases to main only with owner approval.
- Linux core development/tests; macOS SDK compile, packaging, real GUI/device testing only on owner's Mac. Never run GitHub Actions or paid cloud builds.
- Keep libmpv/FFmpeg; no AVPlayer substitution. Apple-only AI, no external API, Whisper or Ollama.
- Do not add channel URLs, secrets, private profiles or device data to Git. No DRM bypass. No release or merge prior to verification and owner approval.
- Use docs/swift-native/STATUS.md to distinguish implemented, partial and unverified. Update tests and source/license provenance with each change.
