#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="TabbyMark.app"
if [[ ! -d "$app" ]]; then app="dist/TabbyMark.app"; fi
if [[ ! -d "$app" ]]; then
  echo "请先运行 ./build.sh"
  exit 1
fi
codesign --verify --strict "$app"
"$app/Contents/MacOS/TabbyMark" --install
