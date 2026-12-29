<p align="center">
  <img src="./Assets/icon/icon-256.png" alt="TabbyMark icon" width="96" height="96" />
</p>

<h1 align="center">TabbyMark</h1>

<p align="center">
  <em>Write Markdown like ink on warm paper. A lightweight native macOS editor—no Electron, no cloud lock-in, no distractions.</em>
</p>

<p align="center">
  <a href="https://github.com/AlucPro/tabbymark/releases/latest"><img src="https://img.shields.io/github/v/release/AlucPro/tabbymark?label=release&color=3b5849" alt="Latest release" /></a>
  <a href="#system-requirements"><img src="https://img.shields.io/badge/macOS-14.0%2B-1f2421" alt="macOS 14.0+" /></a>
  <a href="./LICENSE"><img src="https://img.shields.io/badge/License-MIT-3b5849" alt="MIT License" /></a>
</p>

> **Before downloading**: the app interface is currently in Simplified Chinese. The prebuilt archive targets Apple Silicon on macOS 14 or later, is ad-hoc signed and not notarized, and its installation guide includes Gatekeeper steps. English UI is tracked in [issue #1](https://github.com/AlucPro/tabbymark/issues/1). See [installation and checksum instructions](#installation).

<p align="center">
  <strong>English</strong> · <a href="./README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <a href="#installation">Download</a> ·
  <a href="#why-tabbymark">Highlights</a> ·
  <a href="#user-guide">User Guide</a> ·
  <a href="./ROADMAP.md">Roadmap &amp; Feedback</a>
</p>

---

<p align="center">
  <a href="https://github.com/AlucPro/tabbymark/releases/latest"><strong>⬇ Download TabbyMark for macOS (Apple Silicon)</strong></a>
  &nbsp;·&nbsp;
  <a href="#building-from-source">Build from Source (Apple Silicon &amp; Intel)</a>
</p>

<p align="center">
  <img src="./Assets/showcase/hero-workflow.webp" alt="TabbyMark hero workflow: switching smoothly between Write, Source, and Read modes in a native macOS window" width="880" />
</p>

<p align="center">
  <em>If TabbyMark makes your daily writing calmer and faster, consider leaving a ⭐ Star on GitHub—it helps more writers discover a lightweight native alternative.</em>
</p>

---

## Why TabbyMark

Most modern Markdown editors either bundle an entire browser runtime or lock your notes behind a proprietary database. TabbyMark takes a quieter path: plain `.md` files in ordinary folders, a native Swift (`AppKit` + `WKWebView`) shell with zero third-party Swift dependencies, and typography tuned for both Chinese and Latin prose.

> **Why the name?** *TabbyMark* pairs the pixel tabby-cat mascot with a focused multi-tab Markdown editor.

### Paper, Ink, and Typography

Switch seamlessly between **Write** (`⌘1`), **Source** (`⌘2`), and **Read** (`⌘3`) without rewriting your Markdown or losing per-tab undo history. **LXGW WenKai Light** brings warmth to Chinese paragraphs, **JetBrains Mono** keeps code sharp, and **The Monospace Web** offers an editorial grid layout with system/light/dark appearance, a table of contents, and syntax highlighting. Tune scale, weight, leading, paper tint, and subtle paper grain live—with separate or synced Write/Read profiles and one-click rollback.

<p align="center">
  <img src="./Assets/showcase/theme-studio.webp" alt="TabbyMark live theme customization panel and Forest theme" width="860" />
</p>

### Local Folders, Multi-Tab Workflow, and Inline Art

Keep your writing as plain files inside regular macOS directories. The lazy-loaded sidebar handles deep folders quickly, tabs disambiguate duplicate filenames and tuck cleanly into an overflow menu on narrower windows, and `⌘K` Quick Open jumps straight to the right note. Paste, drag, or insert local images (`⇧⌘I`) into a sibling `assets/` folder—served safely inside a workspace-scoped custom scheme.

<p align="center">
  <img src="./Assets/showcase/workspace-illustrated.webp" alt="TabbyMark local folder tree, multi-tab bar, and workspace-bounded image loading" width="860" />
</p>

### Predictable Print and Long-Image Export

When a draft is ready to share, export directly to **A4 paginated PDF** (portrait or landscape, with a searchable CJK text layer) or **1240px fixed-width paginated JPG** long images. Every export runs against a frozen snapshot of the document and its image boundary, so switching or closing tabs in the main window never interrupts an active render.

<p align="center">
  <img src="./Assets/showcase/export-gallery.webp" alt="TabbyMark export preview showing A4 PDF and 1240px paginated JPG outputs" width="860" />
</p>

### Why Native Matters

| Metric | Measurement |
| --- | --- |
| Release asset size | Check the byte count and checksum for the exact version on the [release page](https://github.com/AlucPro/tabbymark/releases/latest). |
| Performance measurements | No timing is presented as a release guarantee. Results depend on hardware, document shape, build and test method. |

---

## User Guide

### System Requirements

- **Runtime**: **macOS 14.0 (Sonoma)** or later.
  - Pre-built GitHub Release ZIPs target **Apple Silicon (`arm64`)**.
  - No pre-built Intel archive is provided. A native source build may work on Intel, but Intel is not covered by the current release verification.
- **Building from source**:
  - Xcode Command Line Tools (`xcode-select --install` — provides `swiftc`, `codesign`, `iconutil`, and `plutil`)
  - **Node.js `>= 20.19.0`**
  - **pnpm `10.7.1`** (activate via Corepack: `corepack enable`)

---

### Installation

TabbyMark installs into your **user Applications folder**: **`~/Applications/TabbyMark.app`** (not `/Applications/TabbyMark.app`). Your settings and custom themes under `~/.config/tabbymark` are preserved across upgrades.

#### Option 1: From a GitHub Release Archive (Gatekeeper Notice)

Open-source releases are currently **ad-hoc signed** and **not notarized** with an Apple Developer ID certificate. When you download a ZIP through a browser, macOS attaches the `com.apple.quarantine` attribute, so Gatekeeper will block `install.command` or `TabbyMark.app` until you clear it.

Download the versioned ZIP and its matching `.sha256` file from **[GitHub Releases](https://github.com/AlucPro/tabbymark/releases/latest)** into the same folder. Verify the checksum before unzipping:

```bash
shasum -a 256 -c "TabbyMark-<version>-build<build>-arm64.zip.sha256"
```

Continue only when the command reports `OK`. A matching checksum checks file integrity; it does not by itself verify who published the file. If either file is missing, the browser unzipped the archive automatically, or the checksum differs, download both files again from the official release page and stop if they still do not match.

After verification, unzip the archive and run:

```bash
# 1. Remove the quarantine attribute from the extracted TabbyMark folder
xattr -dr com.apple.quarantine /path/to/extracted/TabbyMark

# 2. Run the installer (installs to ~/Applications/TabbyMark.app)
/path/to/extracted/TabbyMark/install.command

# 3. If macOS still flags the installed app, clear quarantine on the target bundle
xattr -dr com.apple.quarantine ~/Applications/TabbyMark.app
```

> **Alternative**: Double-click `TabbyMark.app` once, dismiss the prompt, then approve it under **System Settings → Privacy & Security → Open Anyway**.

#### Option 2: From a Local Build

After running `./build.sh` (see [Building from Source](#building-from-source)):

```bash
./install.command
```

#### Upgrading

Repeat the installation steps with the newer release archive or build. Existing files inside `~/.config/tabbymark` (preferences and custom JSON themes) remain intact.

---

### Core Writing Workflow

- **Three focused modes**: Switch freely between **Write** (`⌘1`, live inline syntax styling), **Source** (`⌘2`, plain Markdown with CodeMirror 6), and **Read** (`⌘3`, cached reading layout). Switching modes never rewrites your Markdown file, and every tab maintains its own independent undo/redo history. In Read mode, documents longer than 262,144 JavaScript UTF-16 code units use a lightweight renderer so the original text remains available without full rich rendering.
- **Multi-tab bar**: Open multiple documents at once. Duplicate filenames automatically show the shortest disambiguating parent path suffix (for example, `README.md · docs` vs. `README.md · notes`), and narrow windows collect extra tabs into an overflow popover.
- **Fast `⌘K` Quick Open**: Uses an incremental workspace scan with filename-first ranking and recent-file priority. Matching uses zero-bloat **Unicode NFC** literal, subsequence, and path-fragment matching (*note: TabbyMark does **not** bundle a Chinese pinyin dictionary*).
- **Auto-save modes** (under **文件 → 自动保存** / File → Auto Save):
  - **Off (manual save)**
  - **On tab switch / window blur**
  - **2 seconds after typing stops (default)**
  - Timed auto-saves are **IME-composition-safe**, so unfinished pinyin or candidate text is never flushed to disk mid-composition.
- **Session persistence**: On relaunch, TabbyMark restores your **last opened folder** and **last active document**. Full multi-tab session restoration is not currently persisted.
- **Safe local folder & file handling**:
  - Lazy-loaded folder tree with in-app **create**, **rename**, and **move to Trash** actions, including conflict checks and unsaved-copy safeguards.
  - **Symlink boundaries**: in-workspace leaf `.md` symlinks are editable; external `.md` symlinks open in read-only preview with a notice banner; directory symlinks, broken links, and cycles are safely ignored.
  - **POSIX permissions & conflicts**: protects read-only files (`0444`) from accidental overwrite, atomically preserves existing file modes (such as `0600`) when saving, and detects external disk changes before saving or auto-saving so drafts are never silently overwritten.
- **Built-in sample document**: Open **帮助 → 打开试写示例** (Help → Open Sample Document), or click the sample button in the status bar, to explore typography and themes without modifying your own files.

---

### Local Images and Export

#### Local Images

- Paste an image from the clipboard, drag and drop an image file into the editor, or press **`⇧⌘I`** (**编辑 → 插入图片…** / Edit → Insert Image…). Supported image formats are JPG/JPEG, PNG, GIF, WebP and AVIF. Image insertion accepts files up to 20 MiB.
- TabbyMark saves the image into a sibling **`assets/`** directory with a sanitized filename and inserts a valid relative Markdown link.
- Inside the editor and export windows, images load through the `tabbymark-image:` WebKit scheme, which limits image reads to the active document's workspace boundary. This is WebKit-level image isolation. The macOS app is not distributed with App Sandbox enabled.

#### Exporting to PDF and Long-Image JPG

Open **文件 → 导出当前文稿…** (File → Export Current Document…) to launch the dedicated export preview window:

- **Formats**:
  - **A4 paginated PDF** (portrait or landscape, with a searchable CJK text layer)
  - **1240px fixed-width paginated JPG** long images
- **Options**: Choose plain black-on-white or the active reading theme, plus paper texture preferences.
- **Snapshot isolation**: Exports render from a captured document and image-boundary snapshot, so switching or closing tabs in the main window will not change a prepared export. TabbyMark also prevents accidental quit while an export is running.
- **Shortcut**: Pressing `⌘W` while the Export window is focused closes the Export window instead of the active editor tab.
- *Note: HTML file export is not currently supported.*

----

### Supported Files and Markdown

| Area | Current behavior |
| --- | --- |
| Markdown files | Opens `.md`, `.markdown`, `.mdown` and `.mkd` files encoded as UTF-8, with or without a UTF-8 BOM. Save older encodings as UTF-8 copies before opening them. |
| Large documents | Read mode switches to a lightweight renderer after 262,144 JavaScript UTF-16 code units. Tables, images, links, lists and inline styling are not fully rendered in that mode. The source text remains available in Write and Source modes. |
| Markdown syntax | Headings, paragraphs, emphasis, lists, quotes, tables and fenced code are supported. Task-list checkboxes and footnotes are not implemented. Raw HTML is escaped. Bare URLs are not automatically linked. Syntax highlighting is provided for JavaScript, TypeScript, JSON, Python and Shell. |
| Links | HTTP(S) links and in-document anchors are supported. Relative Markdown links and `mailto:` links do not open in the app. |
| Images | Local relative JPG/JPEG, PNG, GIF, WebP and AVIF images can be displayed. Image insertion accepts files up to 20 MiB. |
| File metadata | Saves atomically and preserves POSIX mode where supported. Owner, ACL, extended attributes, hard-link relationships and power-loss durability are not preserved or guaranteed. |
| Privacy boundary | `tabbymark-image:` limits WebKit image access to the document workspace. The macOS app does not have App Sandbox enabled. External Markdown symlinks open read-only. A read-only `0444` file cannot be renamed or moved to Trash from the app. |

---

### Custom Themes

TabbyMark includes four built-in themes—**Classic Kai (经典楷体)**, **The Monospace Web**, **Paper (纸页)**, and **Night (夜读)**—plus live adjustments under **显示 → 调整当前主题…** (View → Adjust Current Theme…). Adjust font scale (`80%–150%`), weight, leading (`1.2–2.5`), paper palette, texture, CJK font and separate or synced Write/Read profiles. Changes can be cancelled or reset.

Custom JSON themes live in:

```text
~/.config/tabbymark/themes/
```

Drop any valid `.json` file (up to **64 KiB**) into that directory and choose **显示 → 重新加载主题**, or import one directly via **显示 → 导入主题…** (**显示 → 打开主题文件夹** opens the folder in Finder).

A complete `forest.json` example (included at `TabbyMark/forest.json` in release archives and `Themes/forest.json` in the repository):

```json
{
  "version": 1,
  "name": "林间",
  "tokens": {
    "paper": "#f4f7f1",
    "ink": "#203529",
    "secondary": "#526758",
    "accent": "#006444",
    "code": "#e3ede6",
    "rule": "#adbfaf",
    "latin": "Georgia",
    "han": "\"App WenKai\", \"Kaiti SC\", serif",
    "enSize": "18px",
    "zhSize": "19px",
    "zhTitle": "32px",
    "measure": "700px",
    "leading": "1.8"
  }
}
```

#### Strict Schema Validation

Custom themes may only supply safe data—never arbitrary CSS:

- Required top-level fields: `version` (`1`), non-empty `name`, and string-valued `tokens`.
- Color tokens (`paper`, `ink`, `secondary`, `accent`, `code`, `rule`, `tokKeyword`, `tokString`, `tokComment`, `tokNumber`, `tokName`) must be 3- or 6-digit hex colors.
- Numeric bounds are strictly enforced: `leading` (`1.2–2.5`), `measure` (`480px–1100px`), `enSize` / `zhSize` (`12px–26px`), `enTitle` / `zhTitle` (`16px–48px`), `enSection` / `zhSection` (`14px–40px`), `enSubsection` / `zhSubsection` (`12px–36px`).
- Font families (`latin`, `han`) are verified against a strict character allowlist and `CSS.supports('font-family', value)`.

---

### Keyboard Shortcuts

#### File and Tabs

| Shortcut | Action |
| --- | --- |
| `⌘N` | New document |
| `⌘K` | Quick Open |
| `⌘O` | Open document |
| `⇧⌘O` | Open folder |
| `⌘S` | Save |
| `⇧⌘S` | Save As… |
| `⌘W` | Close current tab (or close Export window when focused) |
| `Ctrl+Tab` | Next tab |
| `Ctrl+Shift+Tab` | Previous tab |

#### Editing and Formatting

| Shortcut | Action |
| --- | --- |
| `⌘Z` / `⇧⌘Z` | Undo / Redo (per-tab independent history) |
| `⌘X` / `⌘C` / `⌘V` | Cut / Copy / Paste |
| `⌘A` | Select All |
| `⌘F` | Find and Replace |
| `⌘B` / `⌘I` | Bold / Italic |
| `⇧⌘I` | Insert local image… |

#### View and Window

| Shortcut | Action |
| --- | --- |
| `⌘1` | Write mode |
| `⌘2` | Source mode |
| `⌘3` | Read mode |
| `⌘\` | Show or hide sidebar |
| `⌘R` | Refresh folder tree |
| `⌘M` | Minimize window |
| `⌘H` | Hide TabbyMark |
| `⌘Q` | Quit TabbyMark |

*Tip: Export the active document from **文件 → 导出当前文稿…** (File → Export Current Document…).*

---

### Building from Source

```bash
git clone https://github.com/AlucPro/tabbymark.git
cd tabbymark
pnpm install --frozen-lockfile
./build.sh
```

The app bundle is written to `dist/TabbyMark.app` for the build machine's architecture. Intel source builds may work, but are not covered by the current release verification.

#### Font Fetching and Offline Builds

To keep the Git repository small, the 28 MB `LXGWWenKai-Light.ttf` source font is **not** committed. During build, `Tools/fetch-fonts.mjs` automatically:

1. Downloads `LXGWWenKai-Light.ttf` from the official `lxgw/LxgwWenKai` **`v1.522`** GitHub Release.
2. Verifies its SHA-256 checksum (`526ec70cbb0118e871d481f8179e03ff045f0e4d72d080dcca87950c4ab27cca`).
3. Caches the TTF in `.local/cache/` and the converted WOFF2 in `.local/` for fast subsequent builds.

For offline environments or local mirrors, point `WENKAI_TTF_PATH` to a verified local copy:

```bash
WENKAI_TTF_PATH=/path/to/LXGWWenKai-Light.ttf ./build.sh
```

#### Tests, Packaging, and Release Verification

```bash
# Run the full test suite (Node unit tests, layout checks, Swift & WebKit integration tests, isolated install test)
HOME="$(mktemp -d)" ./test.sh

# Create a preview ZIP archive with SHA-256 checksum and manifest
./Tools/package.sh

# Verify a tagged release archive against its manifest, checksum, and Git tag
pnpm version:verify <version>

# Print internal facts from the verified release archive and extracted app
pnpm release:facts <version>
```

> Always pass an isolated `HOME` when running `./test.sh` so your personal `~/.config/tabbymark` directory and `~/Applications/TabbyMark.app` stay untouched.

---

### Security and Privacy

- **Zero telemetry, zero cloud sync**: TabbyMark makes no runtime network requests and stores no notes outside the folders you open.
- **Safe Markdown rendering**: `markdown-it` runs with `html: false`, stripping raw HTML injection by default.
- **Strict Content Security Policy**:
  - Editor window: `default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src tabbymark-image:; font-src 'self'; base-uri 'none'; form-action 'none'`
  - Export window: adds `frame-src 'none'; object-src 'none'; connect-src 'none'`.
- **Workspace-limited local images**: The custom `tabbymark-image:` scheme enforces image-read boundaries at the WebKit layer. The macOS app does not have App Sandbox enabled.
- **File safety**: Symlink isolation, POSIX read-only (`0444`) overwrite protection, atomic writes preserving existing permissions (such as `0600`), and external disk-conflict detection.
- **Safe config persistence**: `~/.config/tabbymark/config.json` is written atomically with mode `0600`. Unparseable configs are backed up rather than silently wiped, and configs from newer schema versions are never overwritten.
- **Validated custom themes**: JSON themes are capped at 64 KiB and validated against strict color, font, and numeric bounds.

### Feedback

Report a reproducible problem with the [bug report form](https://github.com/AlucPro/tabbymark/issues/new?template=bug.yml), or share an idea with the [feature form](https://github.com/AlucPro/tabbymark/issues/new?template=feature.yml). Please use synthetic documents and remove private text, personal paths, and sensitive screenshots before posting.

---

### Acknowledgements and Third-Party Licenses

TabbyMark builds on these open-source projects:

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

### License

Source code is licensed under the **[MIT License](./LICENSE)** — Copyright (c) 2026 AlucPro.

Bundled and build-fetched fonts (`LXGW WenKai`, `JetBrains Mono`) remain licensed under their respective **SIL Open Font License 1.1** terms.
