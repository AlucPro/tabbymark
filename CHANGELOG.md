# Changelog

All notable changes to **TabbyMark** are documented in this file.

The format follows Semantic Versioning, and release headings use `## X.Y.Z (build N)` to match automated checks in `Tools/version.mjs`.

## 0.1.2 (build 3)

### Highlights
- **Safer Chinese writing and export**: Defer saves until IME composition is committed and capture export content and styling from the originating tab before asynchronous preparation.
- **Clearer first use and large-document behavior**: Improve the sample entry, keyboard file actions, Quick Open state, save announcements, and the explanation shown when lightweight reading omits some Markdown rendering.
- **More reliable settings and themes**: Restrict settings and custom-theme permissions, reject unsafe linked configuration files, and keep small theme labels readable across built-in light and dark themes.
- **Release and feedback preparation**: Verify release archives locally, check the unpacked app, and add bilingual issue forms, a pull request template, and a public roadmap.
- **Accurate documentation**: Clarify supported workflows, installation requirements, file and Markdown boundaries, and the limits of Intel source-build verification.

## 0.1.1 (build 2)

First public GitHub Release of **TabbyMark** with prebuilt macOS (`arm64`) archive, bilingual documentation, and showcase media.

### Highlights
- **Prebuilt GitHub Release**: First packaged release archive (`TabbyMark-0.1.1-build2-arm64.zip`) with `.sha256` checksum, `manifest.json`, and signed annotated tag verification (`Tools/publish-release.sh`).
- **Bilingual README & Showcase Media**: Redesigned English homepage (`README.md`) and full Simplified Chinese mirror (`README.zh-CN.md`) structured as a two-part showcase and user guide, accompanied by Retina `@2x` screenshots and animated workflow GIFs under `Assets/showcase/` (excluded from the `.app` bundle).
- **Release Tooling & Docs**: Added `Tools/publish-release.sh` with `--dry-run`, `manifest.json` integrity checks, and automatic bilingual release-note generation. Also clarified `forest.json` release archive placement and `version:verify` usage.

## 0.1.0 (build 1)

Initial open-source release of **TabbyMark** (`io.github.alucpro.tabbymark`).

### Highlights
- **Native macOS architecture**: Swift (AppKit + `WKWebView`) paired with CodeMirror 6, Lezer, and `markdown-it` (`html: false`, strict CSP).
- **Three editing modes**: Write (`⌘1`), Source (`⌘2`), and Read (`⌘3`) with independent per-tab undo stacks, live inline syntax highlighting, and cached reading mode (including chunked lightweight rendering for large documents > 256 KB).
- **Typography & themes**:
  - Automatic on-demand download and SHA-256 verification of `LXGWWenKai-Light.ttf` (`lxgw/LxgwWenKai` `v1.522`) via `Tools/fetch-fonts.mjs`, with `WENKAI_TTF_PATH` offline support.
  - Bundled JetBrains Mono subset and optional **The Monospace Web** reading theme with system/light/dark mode, table of contents, and syntax highlighting.
  - Custom JSON themes in `~/.config/tabbymark/themes` with strict token validation and live customization panel.
- **Workspace, multi-tab & Quick Open**:
  - Lazy-loaded folder tree with safe create, rename, move-to-trash, and symlink isolation (in-workspace leaf symlinks editable; external symlinks read-only).
  - Multi-tab bar with filename disambiguation and overflow menu.
  - `⌘K` Quick Open using fast Unicode NFC literal/subsequence and path-fragment matching.
  - IME-safe auto-save (`off`, `onSwitch`, `onChange` 2 s debounce), modal alert save guard, POSIX read-only (`0444`) overwrite protection, atomic permission preservation (e.g., `0600`), and external disk-conflict detection.
- **Local images & export**:
  - Paste, drag-and-drop, or insert local images into sibling `assets/` with sanitized filenames and workspace-scoped image serving.
  - Export preview and output for **A4 paginated PDF** (portrait/landscape, searchable CJK text layer) and **1240px fixed-width paginated JPG** long images, isolated from main-window tab changes and protected against mid-export quit.
- **Packaging & licensing**:
  - Standalone build, test, archive (`Tools/package.sh`), and `~/Applications/TabbyMark.app` installer (`install.command`).
  - Automatic generation of `Notices.txt` with package names, versions, and full license texts (including SIL OFL 1.1 notices).
  - Released under the MIT License (`Copyright (c) 2026 AlucPro`).
