# Contributing to TabbyMark

Thank you for your interest in contributing to **TabbyMark**. This guide covers the local development setup, test workflow, project layout, and pull request expectations.

## Prerequisites

- **macOS 14.0 (Sonoma)** or later
- **Xcode Command Line Tools** (`xcode-select --install`) providing `swiftc`, `codesign`, `iconutil`, and `plutil`
- **Node.js `>= 20.19.0`**
- **pnpm `10.7.1`** (`corepack enable` will activate the pinned version from `package.json`)

## Local Development Setup

```bash
git clone https://github.com/AlucPro/tabbymark.git
cd tabbymark
pnpm install --frozen-lockfile
```

### Font Setup & Offline Builds

`Tools/fetch-fonts.mjs` automatically downloads `LXGWWenKai-Light.ttf` from `lxgw/LxgwWenKai` `v1.522` during the first build, checks its SHA-256 checksum, caches the TTF in `.local/cache/`, and converts it to a cached `.woff2` file under `.local/`.

To skip downloading (for offline work or faster local iteration), supply a local font file:

```bash
export WENKAI_TTF_PATH=/path/to/LXGWWenKai-Light.ttf
```

## Build & Test Commands

Always isolate `HOME` when running automated tests or experimental builds so your real `~/.config/tabbymark` directory and `~/Applications/TabbyMark.app` remain untouched.

```bash
# Build dist/TabbyMark.app (ad-hoc signed)
./build.sh

# Run the full test suite (recommended before every PR)
HOME="$(mktemp -d)" ./test.sh

# Run only Node unit tests (fast feedback loop)
node --test Tests/*.test.mjs

# Show version and Git revision status
pnpm run version:show

# Build a distributable ZIP archive + SHA-256 checksum
./Tools/package.sh
```

`./test.sh` runs:
1. Node unit tests (`Tests/*.test.mjs`)
2. `./build.sh` (web bundling, font cache, icon generation, `swiftc` release build, `codesign --verify`)
3. Incremental vs. full Markdown layout comparison (`Tests/compare.mjs`)
4. Swift & `WKWebView` test suites (`FilesTest`, `WindowTest`, `ThemeOptionsTest`, `ExportTest`)
5. Isolated installation & launch verification (`Tests/install.sh`)

> **Tip**: Do not run `./install.command` in automated scripts unless testing against an isolated `HOME` (as `Tests/install.sh` does).

## Repository Layout

```text
.
├── Sources/              # Native macOS layer (Swift, AppKit, WKWebView)
│   ├── App.swift         # App delegate, menus, shortcuts, CLI flags
│   ├── Window.swift      # EditorWindow, ClickThroughWKWebView, JS bridge
│   ├── Session.swift     # Tab state machine, auto-save, image serving
│   ├── Files.swift       # Workspace tree, symlinks, atomic save & permissions
│   ├── Settings.swift    # Config persistence (~/.config/tabbymark) & themes
│   ├── Export.swift      # PDF & 1240px JPG export window and staging
│   └── Installer.swift   # User-level ~/Applications installer
├── Editor/               # Web frontend (CodeMirror 6, markdown-it, CSS)
│   ├── editor.js         # Mode switching, read cache, IME & bridge logic
│   ├── markdown-renderer.js / inline.js / local-markdown.js
│   ├── export.js / export.css / export.html
│   ├── sidebar.js / tabs.js / quick-open.js
│   ├── themes.js / theme-options.js / theme-panel.js / monospace.js
│   ├── highlight.js / code-view.js
│   └── styles/           # Bundled base typography & post styles
├── Assets/               # App icon source and bundled font assets / OFL texts
├── Themes/               # Example custom JSON theme(s)
├── Tools/                # Build, font fetching, versioning & archive scripts
├── Tests/                # Node unit tests, Swift/WebKit tests & fixtures
├── Info.plist            # Bundle metadata template
├── build.sh              # Application build script
├── test.sh               # Full verification runner
└── install.command       # Installs built app into ~/Applications
```

## Coding & Architecture Guidelines

- **Keep it small and native**: Prefer standard AppKit/Foundation APIs and existing JS dependencies over adding new packages.
- **Security boundaries**:
  - Keep `markdown-it` configured with `html: false` and maintain the strict CSP in `Editor/index.html` and `Editor/export.html`.
  - Do not grant `WKWebView` broad local file read access; serve document images strictly through workspace-validated paths.
  - Preserve symlink boundaries, POSIX read-only checks, and atomic permission-preserving writes in `Sources/Files.swift`.
- **IME safety**: Guard global `keydown` handlers and timed auto-saves against active composition (`event.isComposing || event.keyCode === 229`, `view.composing`).
- **Fonts & licenses**: Never commit `.ttf` source binaries. Any new runtime dependency or font must have its license compatible with MIT and included cleanly in generated `Notices.txt`.
- **Privacy**: Keep commits, test fixtures, and example files free of personal paths, private domains, or machine-specific metadata.

## Versioning & Changelog

Versions live in `package.json` (`version` and `buildNumber`) and are verified by `Tools/version.mjs` with Git tag prefix `v`:

```bash
pnpm run version:bump patch   # or minor / major
```

Record notable changes in `CHANGELOG.md` under the exact heading format:

```markdown
## X.Y.Z (build N)
```

## Commit Style & Pull Request Checklist

Use concise [Conventional Commits](https://www.conventionalcommits.org/) messages (e.g., `fix(editor): ...`, `feat(export): ...`, `docs: ...`, `chore(ci): ...`).

Before opening a pull request, please verify:
- [ ] `HOME="$(mktemp -d)" ./test.sh` passes completely with exit code `0`.
- [ ] New bugs or behaviors include focused regression tests in `Tests/`.
- [ ] No generated build artifacts (`.local/`, `dist/`, `node_modules/`, `*.ttf`) or local paths are staged.
- [ ] Any user-facing shortcut, setting, or build requirement change is reflected in `README.md`.
- [ ] If runtime dependencies changed, `pnpm-lock.yaml` is updated and `Notices.txt` remains accurate.
