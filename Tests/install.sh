#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage=$(mktemp -d "$PWD/.local/install.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Applications/TabbyMark.app"
config="$stage/.config/tabbymark/config.json"
binary="dist/TabbyMark.app/Contents/MacOS/TabbyMark"
"$binary" --install "$stage"
codesign --verify --strict "$app"
test -d "$stage/.config/tabbymark/themes"
cp Themes/forest.json "$stage/.config/tabbymark/themes/"
printf '%s\n' '{"version":1,"recentFolders":["/notes"],"theme":"paper","unrelated":42}' > "$config"
"$binary" --install "$stage"
codesign --verify --strict "$app"
cmp Themes/forest.json "$stage/.config/tabbymark/themes/forest.json"
node --input-type=module - "$app" <<'NODE'
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
const contents = process.argv[2] + '/Contents'
const { version, buildNumber } = JSON.parse(readFileSync('package.json'))
const info = JSON.parse(execFileSync('plutil', ['-convert', 'json', '-o', '-', contents + '/Info.plist']))
const channel = { dev: '开发版', release: '正式版' }[info.TabbyMarkChannel]
const lines = execFileSync(contents + '/MacOS/TabbyMark', ['--version'], { encoding: 'utf8', timeout: 5000 }).trim().split('\n')
assert.equal(lines.length, 3)
assert.equal(lines[0], 'TabbyMark ' + version + ' (' + buildNumber + ') · ' + channel)
assert.match(lines[1], /^macOS \d+\.\d+\.\d+ · (arm64|x86_64)$/)
assert.equal(lines[2], 'Git ' + info.TabbyMarkRevision)
NODE
"$app/Contents/MacOS/TabbyMark" --check-launch "$stage"
node -e '
  const {theme,recentFolders,unrelated}=require(process.argv[1])
  if(theme!=="paper" || recentFolders[0]!=="/notes" || unrelated!==42) process.exit(1)
' "$config"
echo "Isolated installation and update passed."
