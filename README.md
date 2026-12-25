# TabbyMark

A lightweight, native macOS Markdown editor built with **Swift (AppKit + WKWebView)**, **CodeMirror 6**, and **markdown-it**.

No Electron runtime, no cloud sync, no bloated workspace database—just local Markdown folders, crisp CJK & Latin typography, fast multi-tab editing, and predictable PDF / long-image export.

> **Why the name?** *TabbyMark* pairs the pixel tabby-cat mascot with a multi-tab Markdown editor.
>
> **中文简介**：TabbyMark 是一款基于原生 Swift（AppKit + WKWebView）与 CodeMirror 6 构建的轻量级 macOS Markdown 编辑器。无需 Electron，专注本地文件夹管理、多标签编辑、优雅中英文排版（霞鹜文楷 + JetBrains Mono / Monospace Web）以及 A4 PDF / 1240px 分页长图 JPG 导出。

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)
[![Platform: macOS 14.0+](https://img.shields.io/badge/macOS-14.0%2B-black.svg)](#system-requirements)

<!-- Screenshots (replace with final captures after release) -->
| Writing Mode | Reading Mode (Monospace) | Export Preview (PDF / JPG) |
| :---: | :---: | :---: |
| *Screenshot placeholder: Write mode with sidebar & tabs* | *Screenshot placeholder: Read mode typography preview* | *Screenshot placeholder: A4 PDF & 1240px JPG export* |

---

## Features

- **Native & Lightweight**: Built directly on AppKit and `WKWebView` with zero third-party Swift dependencies. Typical release app bundle is ~11.6 MB (~10.04 MB is the bundled `LXGW WenKai Light` font; native binary + web core is ~1.52 MB).
- **Three Focused Modes**: Switch smoothly between **Write** (`⌘1`), **Source** (`⌘2`), and **Read** (`⌘3`) without mutating your Markdown or losing each tab's independent undo history.
- **Refined CJK & Latin Typography**:
  - Pairs **LXGW WenKai Light** for Chinese reading comfort with **JetBrains Mono** for code and an optional **The Monospace Web** layout (configurable light/dark/system appearance, table of contents, and syntax highlighting).
  - Live-preview theme customization panel (font sizes, leading, weights, paper colors, and subtle paper grain) with one-click cancel/rollback and reset.
- **Local Folder Workflow & Safe File Handling**:
  - Lazy-loaded folder tree with in-app create, rename, and move-to-trash actions (with conflict protection and unsaved-copy safeguards).
  - Symlink-aware security: in-workspace leaf `.md` symlinks are editable; external `.md` symlinks open in read-only preview; directory symlinks, broken links, and cycles are safely ignored.
  - Protects POSIX read-only files (`0444`) from accidental overwrite and atomically preserves existing file permissions (such as `0600`) on save.
  - Detects external disk modifications before saving or auto-saving so drafts are never silently overwritten.
- **Multi-Tab Sessions & Auto-Save**:
  - Multi-tab bar with filename disambiguation and narrow-window overflow menu.
  - Configurable auto-save modes: **Off (manual)**, **On tab switch / window blur**, or **2 seconds after typing stops (default)**—IME-composition-safe so unfinished pinyin is never flushed to disk.
  - Lightweight session persistence restores your last opened folder and last active document on relaunch (full multi-tab restoration is not currently persisted).
- **Fast `⌘K` Quick Open**:
  - Incremental directory scan with filename-first ranking and recent-file priority.
  - Zero-bloat **Unicode NFC** literal/subsequence and path-fragment matching (does **not** include a Chinese pinyin dictionary).
- **Local Images**:
  - Paste, drag-and-drop, or insert local images (`⇧⌘I`); files are automatically saved to a sibling `assets/` directory with sanitized filenames and valid relative Markdown links.
  - Images are served through a sandboxed custom scheme restricted to the active document's workspace boundary—no broad file access granted to `WKWebView`.
- **Export to PDF & Long-Image JPG**:
  - Exports **A4 paginated PDF** (portrait or landscape, with searchable CJK text layer) and **1240px fixed-width paginated JPG** images.
  - Export uses a frozen document & image boundary snapshot so closing or switching tabs in the main window never breaks an in-progress export.
  - *Note: HTML file export is not currently supported.*
- **Security by Default**: `markdown-it` runs with `html: false`, strict CSP (`default-src 'none'`), and strict schema validation for custom JSON themes.

---

## Performance Snapshot

Measured on Apple M1 Pro (16 GB RAM, `-O -whole-module-optimization` build, isolated `HOME`):

| Metric | Measurement |
| --- | --- |
| Cold start to interactive editor | ~516 ms (median) |
| App bundle / release ZIP size | ~11.6 MB / ~10.6 MB (~86.5% is `wenkai.woff2`) |
| 100-doc / 10-level folder traversal | ~8.7 ms (root listing ~2.7 ms) |
| 20 KB tab switch | ~8 ms (`0` `#tree` / `#tabs` DOM rebuilds) |
| 20 KB Write → Read switch | ~26 ms (first), ~1 ms (cached repeat) |
| 5 MB large document | ~476 ms open in Write mode (< 1 ms typing latency); ~56–59 ms chunked lightweight Read mode |

---

## System Requirements

- **Runtime**: macOS **14.0 (Sonoma)** or later (Apple Silicon & Intel architectures supported via native compilation)
- **Building from source**:
  - Xcode Command Line Tools (`xcode-select --install` — provides `swiftc`, `codesign`, `iconutil`, `plutil`)
  - **Node.js `>= 20.19.0`**
  - **pnpm `10.7.1`** (or enable via Corepack: `corepack enable`)

---

## Building from Source

```bash
git clone https://github.com/AlucPro/tabbymark.git
cd tabbymark
pnpm install --frozen-lockfile
./build.sh
```

The built application bundle is written to `dist/TabbyMark.app`.

### Font Fetching & Offline Build

To keep the repository lightweight, the 28 MB `LXGWWenKai-Light.ttf` source font is **not** committed to Git.

During build, `Tools/fetch-fonts.mjs` automatically:
1. Downloads `LXGWWenKai-Light.ttf` from the official `lxgw/LxgwWenKai` `v1.522` GitHub Release.
2. Verifies its SHA-256 checksum (`526ec70cbb0118e871d481f8179e03ff045f0e4d72d080dcca87950c4ab27cca`).
3. Caches the raw TTF in `.local/cache/` and the converted WOFF2 in `.local/` for fast subsequent builds.

For offline environments or CI mirrors, point `WENKAI_TTF_PATH` to a local copy of `LXGWWenKai-Light.ttf`:

```bash
WENKAI_TTF_PATH=/path/to/LXGWWenKai-Light.ttf ./build.sh
```

### Tests & Packaging

```bash
# Run the full test suite (Node unit tests, layout checks, Swift & WebKit integration tests, isolated install test)
HOME="$(mktemp -d)" ./test.sh

# Create a distributable ZIP archive with SHA-256 checksum and manifest
./Tools/package.sh
```

---

## Installation

TabbyMark installs into your **user Applications folder**: **`~/Applications/TabbyMark.app`** (not `/Applications/TabbyMark.app`). Your settings and custom themes under `~/.config/tabbymark` are preserved across upgrades.

### From a Local Build

```bash
./install.command
```

### From a Release Archive (Gatekeeper Notice)

Open-source builds are currently **ad-hoc signed** and **not notarized** with an Apple Developer ID certificate. If you download a release archive via a browser, macOS attaches the `com.apple.quarantine` attribute and Gatekeeper will block launching `install.command` or `TabbyMark.app`.

After verifying the archive's `.sha256` checksum, clear the quarantine attribute before installing/opening:

```bash
# 1. Unzip the downloaded archive, then remove the quarantine attribute on the extracted folder
xattr -dr com.apple.quarantine /path/to/extracted/TabbyMark

# 2. Run the installer (installs to ~/Applications/TabbyMark.app)
/path/to/extracted/TabbyMark/install.command

# 3. If macOS still flags the installed app, clear quarantine on the target bundle as well
xattr -dr com.apple.quarantine ~/Applications/TabbyMark.app
```

Alternatively, right-click/attempt to open the app once and approve it under **System Settings → Privacy & Security → Open Anyway**.

---

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘N` | New document |
| `⌘K` | Quick Open |
| `⌘O` | Open document |
| `⇧⌘O` | Open folder |
| `⌘S` / `⇧⌘S` | Save / Save As |
| `⌘W` | Close current tab (or close Export window when focused) |
| `⌘1` / `⌘2` / `⌘3` | Switch to Write / Source / Read mode |
| `⌘\` | Toggle sidebar |
| `⌘R` | Refresh folder tree |
| `⌘F` | Find and replace |
| `⌘B` / `⌘I` | Bold / Italic |
| `⇧⌘I` | Insert local image |
| `⌘Z` / `⇧⌘Z` | Undo / Redo |
| `Ctrl+Tab` / `Ctrl+Shift+Tab` | Next / Previous tab |
| `⌘M` | Minimize window |

*Tip: You can also export the active document via **File → Export Current Document…**.*

---

## Custom Themes

TabbyMark stores configuration and custom themes in:

```text
~/.config/tabbymark/
└── themes/
```

Drop any valid `.json` theme file (up to 64 KiB) into `~/.config/tabbymark/themes/` and run **View → Reload Themes** (or use **View → Import Theme…**). Example schema:

```json
{
  "version": 1,
  "name": "Forest",
  "tokens": {
    "paper": "#f4f7f1",
    "ink": "#203529",
    "secondary": "#526758",
    "accent": "#006444",
    "code": "#e3ede6",
    "rule": "#adbfaf",
    "latin": "Georgia",
    "han": "\"Kaiti SC\", \"Songti SC\", serif",
    "enSize": "18px",
    "zhSize": "19px",
    "zhTitle": "32px",
    "measure": "700px",
    "leading": "1.8"
  }
}
```

Theme tokens are strictly validated (hex colors, safe font-family allowlist, bounded sizes and line heights) to prevent CSS injection and external resource requests.

---

## Acknowledgements & Third-Party Licenses

TabbyMark builds on the work of these open-source projects:

- **[CodeMirror 6](https://codemirror.net/)** & **[Lezer](https://lezer.codemirror.net/)** — MIT License
- **[markdown-it](https://github.com/markdown-it/markdown-it)** (and bundled dependencies including `entities` [BSD-2-Clause], `linkify-it`, `mdurl`, `punycode.js`, `uc.micro`, `crelt`, `style-mod`, `w3c-keyname`, `@marijn/find-cluster-break`) — MIT / BSD-2-Clause
- **[The Monospace Web](https://owickstrom.github.io/the-monospace-web/)** by Oskar Wickström — MIT License
- **[LXGW WenKai](https://github.com/lxgw/LxgwWenKai)** (`LXGWWenKai-Light.ttf`, fetched at build time and converted to WOFF2) — SIL Open Font License 1.1
- **[JetBrains Mono](https://www.jetbrains.com/lp/mono/)** — SIL Open Font License 1.1

Full license texts for every bundled runtime dependency and font are generated automatically at build time into:

```text
TabbyMark.app/Contents/Resources/Web/Notices.txt
```

---

## License

Source code is licensed under the **[MIT License](./LICENSE)** — Copyright (c) 2026 AlucPro.

Bundled and build-fetched fonts (`LXGW WenKai`, `JetBrains Mono`) remain licensed under their respective **SIL Open Font License 1.1** terms.
