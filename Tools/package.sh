#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if (( $# > 1 )); then echo "用法：./Tools/package.sh [--release]" >&2; exit 2; fi
case "${1:-}" in
  "") ./build.sh ;;
  --release) ./test.sh --release ;;
  *) echo "用法：./Tools/package.sh [--release]" >&2; exit 2 ;;
esac
stage=$(mktemp -d "$PWD/.local/package.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
folder="$stage/TabbyMark"
mkdir -p "$folder"
ditto dist/TabbyMark.app "$folder/TabbyMark.app"
cp install.command "$folder/"
cp Themes/forest.json "$folder/"
archive="$stage/app.zip"
ditto -c -k --keepParent --norsrc "$folder" "$archive"
unzip -tq "$archive"
ditto -x -k "$archive" "$stage/check"
codesign --verify --strict "$stage/check/TabbyMark/TabbyMark.app"
test -x "$stage/check/TabbyMark/install.command"
node Tools/archive.mjs "$stage" "$@"
