#!/usr/bin/env bash
# Source from the repository root. Homebrew mpv.pc references keg-only libraries.
for pc in "$(brew --prefix)"/opt/*/lib/pkgconfig "$(brew --prefix)"/opt/*/share/pkgconfig; do
  [[ -d "$pc" ]] || continue
  export PKG_CONFIG_PATH="$pc${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
done
unset pc
