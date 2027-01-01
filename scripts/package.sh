#!/usr/bin/env bash
# Default is local evaluation. Public package requires matching source materials.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build.sh
source scripts/macos-pkgconfig.sh
bin="$(swift build --arch arm64 -c release --show-bin-path)/VIONNative"
[[ -x "$bin" ]]
out="$PWD/.native-dist"
mkdir -p "$out"
stage="$(mktemp -d "$out/stage.XXXXXXXX")"
app="$stage/VION Native.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp "$bin" "$app/Contents/MacOS/VIONNative"
cp Apps/macOS/Info.plist "$app/Contents/Info.plist"
cp Apps/macOS/Resources/VION.icns "$app/Contents/Resources/VION.icns"
lib="$(otool -L "$bin" | awk '$1 ~ /libmpv[^\/]*\.dylib$/ {print $1;exit}')"
[[ "$lib" == /opt/homebrew/* && -f "$lib" ]] || { echo "Unexpected libmpv install name; inspect before packaging: $lib"; exit 1; }
python3 scripts/bundle_mpv.py "$lib" "$app/Contents/Frameworks"
install_name_tool -change "$lib" "@executable_path/../Frameworks/$(basename "$lib")" "$app/Contents/MacOS/VIONNative"
mv "$app/Contents/Frameworks.licenses" "$app/Contents/Resources/mpv.licenses"
cp LICENSE "$app/Contents/Resources/LICENSE"
cp -R docs/third-party "$app/Contents/Resources/"
if [[ -n "${VION_NATIVE_SOURCE_MATERIALS:-}" ]]; then
  python3 scripts/verify-release-materials.py "$VION_NATIVE_SOURCE_MATERIALS" "$app/Contents/Resources/mpv.licenses" "$app/Contents/Resources/native-source-notices"
fi
while IFS= read -r -d '' m; do
  [[ "$(lipo -archs "$m")" == *arm64* ]] || exit 1
  otool -L "$m" | tail -n +2 | awk '{print $1}' | while read -r dep; do
    case "$dep" in /System/Library/*|/usr/lib/*|@loader_path/*|@executable_path/*) ;; *) echo "Unbundled dependency: $dep"; exit 1;; esac
  done
done < <(find "$app/Contents/Frameworks" "$app/Contents/MacOS" -type f -print0)
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
ln -s /Applications "$stage/Applications"
dmg="$out/VION-Native-1.0.0-arm64.dmg"
[[ ! -e "$dmg" ]] || { echo "Existing DMG preserved. Move it before packaging again."; exit 1; }
hdiutil create -volname "VION Native" -srcfolder "$stage" -format UDZO "$dmg"
hdiutil verify "$dmg"
(cd "$out"; shasum -a 256 "$(basename "$dmg")" > "$(basename "$dmg").sha256")
if [[ -n "${VION_NATIVE_SOURCE_MATERIALS:-}" ]]; then
  echo "Release candidate DMG: $dmg (matched source materials; publish alongside source archive)"
else
  echo "Local test DMG: $dmg (not approved for redistribution)"
fi
