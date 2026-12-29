#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

usage() {
  echo "用法：./test.sh [all|node|build|compare|files|window|theme|export|install|bundle] [build 参数...] | ./test.sh --release | ./test.sh --check-unpacked" >&2
}

release=0
if [[ ${1:-} == --release ]]; then
  release=1
  shift
  if [[ $# -gt 0 ]]; then usage; exit 2; fi
  suite=all
else
  suite=${1:-all}
  if [[ $# -gt 0 ]]; then shift; fi
fi
if [[ "$suite" != all && "$suite" != --check-unpacked && "$suite" != node && "$suite" != build && "$suite" != compare && "$suite" != files && "$suite" != window && "$suite" != theme && "$suite" != export && "$suite" != install && "$suite" != bundle ]]; then
  usage
  exit 2
fi
if [[ "$suite" != build && $# -gt 0 ]]; then usage; exit 2; fi

run() {
  local label=$1 started finished status
  shift
  started=$(date +%s)
  printf '\n==> %s\n' "$label"
  if "$@"; then
    finished=$(date +%s)
    printf '<== %s passed in %ss\n' "$label" "$((finished - started))"
  else
    status=$?
    finished=$(date +%s)
    printf '<== %s failed (exit %s) after %ss\n' "$label" "$status" "$((finished - started))" >&2
    return "$status"
  fi
}

run_node() {
  run "Node tests" node --test Tests/version.test.mjs Tests/release-facts.test.mjs Tests/quick-open.test.mjs Tests/highlight.test.mjs Tests/monospace.test.mjs Tests/theme-options.test.mjs
}

run_build() { run "Build" ./build.sh "$@"; }
run_compare() { run "Compare packaged editor resources" node Tests/compare.mjs; }

swift_flags=(-target "$(uname -m)-apple-macos14.0" -module-cache-path .local/Modules)
compile_and_run() {
  local label=$1 source=$2 output=$3
  shift 3
  run "Compile $label" swiftc "${swift_flags[@]}" "$@" "$source" -o ".local/$output"
  run "Run $label" ".local/$output"
}

run_files() { compile_and_run Files Tests/FilesTest.swift files-test Sources/Files.swift Sources/Settings.swift; }
run_window() { compile_and_run Window Tests/WindowTest.swift window-test Sources/Files.swift Sources/Settings.swift Sources/Session.swift Sources/Window.swift Sources/Export.swift; }
run_theme() { compile_and_run ThemeOptions Tests/ThemeOptionsTest.swift theme-options-test Sources/Files.swift Sources/Settings.swift Sources/Session.swift Sources/Window.swift Sources/Export.swift; }
run_export() { compile_and_run Export Tests/ExportTest.swift export-test Sources/Files.swift Sources/Settings.swift Sources/Session.swift Sources/Window.swift Sources/Export.swift; }
run_install() { run "Install and upgrade" ./Tests/install.sh; }
run_bundle() {
  local app="dist/TabbyMark.app"
  run "Check app bundle exists" test -d "$app"
  run "Check app executable" test -x "$app/Contents/MacOS/TabbyMark"
  run "Verify code signature" codesign --verify --strict "$app"
  run "Read app version" "$app/Contents/MacOS/TabbyMark" --version
  run "Check bundled notices" test -f "$app/Contents/Resources/Web/Notices.txt"
}

if [[ "$suite" == --check-unpacked ]]; then
  # The local release script supplies the verified app in dist. Do not rebuild it here.
  run_bundle
  run_install
  run_window
elif [[ "$suite" == all ]]; then
  run_node
  if [[ "$release" == 1 ]]; then run_build --release; else run_build "$@"; fi
  run_compare
  run_files
  run_window
  run_theme
  run_export
  run_install
  run_bundle
else
  case "$suite" in
    compare|window|theme|export|install|bundle) run_build ;;
  esac
  "run_$suite" "$@"
fi
