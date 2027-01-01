# Licensing and source availability

VION Native is GPL-3.0-or-later. See [LICENSE](LICENSE). Adapted vo code retains its MIT notice. The separate Python/Windows VION project is not bundled with this app.

## Public macOS package 1.0.1

The arm64 DMG dynamically links libmpv/FFmpeg and their native dependency closure. The exact installed Homebrew formula recipes, upstream corresponding source archives, resource archives, patches, notices, bottle SBOMs and source checksums are provided separately at no charge on the **same [v1.0.1 release page](https://github.com/Michael09011/VION-Native/releases/tag/v1.0.1)**. See the archive `VION-Native-1.0.1-native-sources.tar.gz` and the bundled `Resources/native-source-notices`. These components retain their own licenses; the GPL-3.0-or-later license of VION does not supersede them. Homebrew formula recipes are provided under Homebrew core's BSD-2-Clause license. FFmpeg 9.1 has --enable-gpl and --enable-version3; no --enable-nonfree.

The source archive preserves the actual build recipes from the installed bottles and their SHA-256-verified upstream source packages, pinned Git revision archives, exact glib formula patch, and native binary input hashes. The app source and build/relocation scripts are in the repository tag. General-purpose tools and OS libraries are obtained separately. Source archive availability must be maintained alongside corresponding binary distribution.

## Rebuild or relink
- Build VION on Apple Silicon using Swift 6 CLT, Homebrew and the scripts in [BUILD.md](docs/swift-native/BUILD.md). For matching native libraries, use the exact sources and recipe build instructions in the native-source archive; apply the included patches and resources, recipe modifications and configuration arguments. Use compatible target SDK/compiler and dependency versions from the bottle SBOMs.
- VION uses shared dylibs and does not prohibit modification or reverse engineering for debugging modified libraries. A modified ABI-compatible dylib can be rebuilt and substituted in a **copy** of the app bundle under `Contents/Frameworks`; preserve the install name/dependency paths using `scripts/bundle_mpv.py`, then sign the modified copy locally with the standard system-supported code-signing process. No nonreplaceable private signing key or app-level verification blocks this.
- The distributed binary is ad-hoc signed, not Developer ID-notarized; if the system blocks installation, prefer building your own local copy. No bypass of operating system security is required or included.
- `scripts/package.sh` always defaults to local-only packaging. To create a candidate for public distribution, provide the matching extracted source materials directory via `VION_NATIVE_SOURCE_MATERIALS`; the script verifies the exact closure and source hashes and adds notices. Always provide the matching source archive with the binary.

This is a technical source/provenance review, not a legal opinion or assurance of patent licensing for all uses, platforms and jurisdictions.
