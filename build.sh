#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .local/Modules .local/TabbyMark.iconset
app="$PWD/dist/TabbyMark.app"
stage=$(mktemp -d "$PWD/.local/build.XXXXXXXX")
cleanup_build_stage() {
  if [[ -d "$stage/previous.app" && ! -e "$app" ]]; then mv "$stage/previous.app" "$app"; fi
  rm -rf "$stage"
}
trap cleanup_build_stage EXIT
contents="$stage/TabbyMark.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" dist
node Tools/version.mjs stamp "$contents/Info.plist" "$@"
node Tools/web.mjs "$contents/Resources/Web"
if [[ ! -f .local/TabbyMark.icns || Assets/icon/icon-1024.png -nt .local/TabbyMark.icns ]]; then
  rm -rf .local/TabbyMark.iconset
  mkdir -p .local/TabbyMark.iconset
  for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Assets/icon/icon-1024.png --out ".local/TabbyMark.iconset/icon_${size}x${size}.png" >/dev/null
    retina=$((size * 2))
    sips -z "$retina" "$retina" Assets/icon/icon-1024.png --out ".local/TabbyMark.iconset/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns .local/TabbyMark.iconset -o .local/TabbyMark.icns
fi
cp .local/TabbyMark.icns "$contents/Resources/"
swiftc -O -whole-module-optimization -target "$(uname -m)-apple-macos14.0" -module-cache-path .local/Modules \
  Sources/*.swift -o "$contents/MacOS/TabbyMark"
codesign --force --sign - "$stage/TabbyMark.app"
codesign --verify --strict "$stage/TabbyMark.app"
node Tools/version.mjs verify "$contents/Info.plist" "$@"
if [[ -e "$app" ]]; then
  [[ ! -L "$app" && "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" == io.github.alucpro.tabbymark ]] ||
    { echo "请先检查 dist/TabbyMark.app，已有文件未改动。" >&2; exit 1; }
  mv "$app" "$stage/previous.app"
fi
mv "$stage/TabbyMark.app" "$app"
echo "$app"
