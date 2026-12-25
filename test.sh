#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
node --test Tests/version.test.mjs Tests/quick-open.test.mjs Tests/highlight.test.mjs Tests/monospace.test.mjs Tests/theme-options.test.mjs
./build.sh "$@"
node Tests/compare.mjs
flags=(-target "$(uname -m)-apple-macos14.0" -module-cache-path .local/Modules)
swiftc "${flags[@]}" Sources/{Files,Settings}.swift Tests/FilesTest.swift -o .local/files-test
.local/files-test
swiftc "${flags[@]}" Sources/{Files,Settings,Session,Window,Export}.swift Tests/WindowTest.swift -o .local/window-test
./.local/window-test
swiftc "${flags[@]}" Sources/{Files,Settings,Session,Window,Export}.swift Tests/ThemeOptionsTest.swift -o .local/theme-options-test
./.local/theme-options-test
swiftc "${flags[@]}" Sources/{Files,Settings,Session,Window,Export}.swift Tests/ExportTest.swift -o .local/export-test
./.local/export-test
./Tests/install.sh
