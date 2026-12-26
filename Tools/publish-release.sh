#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

usage() {
  cat >&2 <<'EOF'
Usage: ./Tools/publish-release.sh <version> [--dry-run]

Example:
  ./Tools/publish-release.sh 0.1.0 --dry-run
  ./Tools/publish-release.sh 0.1.1
EOF
}

VERSION=""
DRY_RUN=0

for arg in "$@"; do
  case "$arg" in
    --dry-run)
      DRY_RUN=1
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --*)
      echo "Error: Unknown option: $arg" >&2
      usage
      exit 2
      ;;
    *)
      if [[ -n "$VERSION" ]]; then
        echo "Error: Unexpected argument: $arg" >&2
        usage
        exit 2
      fi
      VERSION="$arg"
      ;;
  esac
done

if [[ -z "$VERSION" ]]; then
  usage
  exit 2
fi

if [[ ! "$VERSION" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
  echo "Error: Version must be valid semver (e.g. 0.1.0), got: $VERSION" >&2
  exit 2
fi

TAG="v$VERSION"
RELEASE_DIR="dist/releases/$VERSION"
MANIFEST_PATH="$RELEASE_DIR/manifest.json"

echo "[1/5] Verifying release archive with pnpm version:verify $VERSION"
pnpm version:verify "$VERSION"

if [[ ! -f "$MANIFEST_PATH" ]]; then
  echo "Error: Missing manifest file: $MANIFEST_PATH" >&2
  exit 1
fi

MANIFEST_FIELDS="$(node -e '
  const fs = require("node:fs");
  const m = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
  for (const key of ["version", "buildNumber", "arch", "filename", "sha256", "tag", "commit"]) {
    if (m[key] === undefined || m[key] === null || String(m[key]).trim() === "") {
      throw new Error("manifest.json missing field: " + key);
    }
  }
  console.log([m.version, m.buildNumber, m.arch, m.filename, m.sha256, m.tag, m.commit].join("\t"));
' "$MANIFEST_PATH")"

IFS=$'\t' read -r M_VERSION M_BUILD M_ARCH M_FILENAME M_SHA256 M_TAG M_COMMIT <<< "$MANIFEST_FIELDS"

if [[ "$M_VERSION" != "$VERSION" || "$M_TAG" != "$TAG" ]]; then
  echo "Error: manifest.json version/tag ($M_VERSION / $M_TAG) does not match requested $VERSION / $TAG" >&2
  exit 1
fi

ZIP_PATH="$RELEASE_DIR/$M_FILENAME"
SHA_PATH="$RELEASE_DIR/$M_FILENAME.sha256"

for f in "$MANIFEST_PATH" "$ZIP_PATH" "$SHA_PATH"; do
  if [[ ! -f "$f" ]]; then
    echo "Error: Expected release asset not found: $f" >&2
    exit 1
  fi
done

if [[ "$M_ARCH" == "arm64" ]]; then
  ARCH_LABEL="Apple Silicon"
  ARCH_DETAIL="Apple Silicon arm64"
elif [[ "$M_ARCH" == "x86_64" ]]; then
  ARCH_LABEL="Intel"
  ARCH_DETAIL="Intel x86_64"
else
  echo "Error: Unsupported archive architecture in manifest.json: $M_ARCH" >&2
  exit 1
fi

echo "[2/5] Checking Git tag $TAG"
if ! LOCAL_TAG_COMMIT="$(git rev-parse --verify "refs/tags/${TAG}^{commit}" 2>/dev/null)"; then
  echo "Error: Local Git tag $TAG does not exist." >&2
  exit 1
fi

if [[ "$LOCAL_TAG_COMMIT" != "$M_COMMIT" ]]; then
  echo "Error: Local tag $TAG points to $LOCAL_TAG_COMMIT, but manifest.json expects $M_COMMIT." >&2
  exit 1
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "  [dry-run] Local tag $TAG -> $LOCAL_TAG_COMMIT (verified)."
  echo "  [dry-run] Skipping remote origin tag match check (real mode verifies refs/tags/${TAG}^{commit} on origin)."
else
  if ! REMOTE_TAG_LINE="$(git ls-remote --tags origin "refs/tags/${TAG}" "refs/tags/${TAG}^{}")"; then
    echo "Error: Failed to query remote origin for tag $TAG." >&2
    exit 1
  fi
  REMOTE_TAG_COMMIT="$(printf '%s\n' "$REMOTE_TAG_LINE" | awk '/\^\{\}$/ { print $1 }')"
  if [[ -z "$REMOTE_TAG_COMMIT" ]]; then
    REMOTE_TAG_COMMIT="$(printf '%s\n' "$REMOTE_TAG_LINE" | awk 'NR==1 { print $1 }')"
  fi
  if [[ -z "$REMOTE_TAG_COMMIT" ]]; then
    echo "Error: Tag $TAG has not been pushed to origin yet. Run: git push origin $TAG" >&2
    exit 1
  fi
  if [[ "$REMOTE_TAG_COMMIT" != "$LOCAL_TAG_COMMIT" ]]; then
    echo "Error: Remote tag $TAG ($REMOTE_TAG_COMMIT) does not match local tag ($LOCAL_TAG_COMMIT)." >&2
    exit 1
  fi
  echo "  Local and origin tag $TAG both point to $LOCAL_TAG_COMMIT."
fi

echo "[3/5] Extracting changelog section for ## $VERSION (build $M_BUILD)"
CHANGELOG_BODY="$(node -e '
  const fs = require("node:fs");
  const version = process.argv[1];
  const build = process.argv[2];
  const heading = `## ${version} (build ${build})`;
  const lines = fs.readFileSync("CHANGELOG.md", "utf8").split(/\r?\n/);
  const start = lines.findIndex(line => line.trim() === heading);
  if (start < 0) {
    throw new Error(`CHANGELOG.md missing heading: ${heading}`);
  }
  let end = lines.length;
  for (let i = start + 1; i < lines.length; i++) {
    if (lines[i].startsWith("## ")) {
      end = i;
      break;
    }
  }
  const body = lines.slice(start + 1, end).join("\n").trim();
  if (!body) {
    throw new Error(`CHANGELOG.md section is empty: ${heading}`);
  }
  console.log(body);
' "$VERSION" "$M_BUILD")"

ZIP_SIZE_BYTES="$(wc -c < "$ZIP_PATH" | tr -d ' ')"
ZIP_SIZE_MB="$(node -e 'console.log((Number(process.argv[1]) / (1024 * 1024)).toFixed(2))' "$ZIP_SIZE_BYTES")"

NOTES_FILE="$(mktemp "${TMPDIR:-/tmp}/tabbymark-release-notes.XXXXXXXX")"
trap 'rm -f "$NOTES_FILE"' EXIT

cat > "$NOTES_FILE" <<EOF
**TabbyMark v${VERSION} (build ${M_BUILD})** — A lightweight, native macOS Markdown editor built with Swift (AppKit + WKWebView), CodeMirror 6, and markdown-it.

**中文简介**：TabbyMark 是一款基于原生 Swift（AppKit + WKWebView）与 CodeMirror 6 构建的轻量级 macOS Markdown 编辑器，专注本地文件夹、多标签编辑、温润中英文排版与稳定 PDF / 长图导出。

---

## Download & Checksum · 下载与校验

- **Platform / 运行平台**: \`macOS 14.0+ · ${ARCH_DETAIL}\`
- **Install target / 安装位置**: \`~/Applications/TabbyMark.app\` (settings under \`~/.config/tabbymark\` are preserved across upgrades)

| File | Size | SHA-256 |
| --- | --- | --- |
| \`${M_FILENAME}\` | ${ZIP_SIZE_MB} MB | \`${M_SHA256}\` |

Verify locally / 本地校验：

\`\`\`bash
shasum -a 256 -c ${M_FILENAME}.sha256
\`\`\`

---

## Installation (Gatekeeper Notice) · 安装说明

Open-source builds are currently **ad-hoc signed** and **not notarized** with an Apple Developer ID. After unzipping, clear the browser quarantine attribute before installing:

开源版本当前为 **ad-hoc 本地签名（未经 Apple 公证）**。浏览器下载解压后，请先移除隔离属性再安装：

\`\`\`bash
# 1. Remove quarantine from the extracted folder / 移除解压目录隔离属性
xattr -dr com.apple.quarantine /path/to/extracted/TabbyMark

# 2. Install to ~/Applications/TabbyMark.app / 运行安装脚本
/path/to/extracted/TabbyMark/install.command

# 3. Clear quarantine on the installed bundle if needed / 如仍提示，移除目标应用隔离属性
xattr -dr com.apple.quarantine ~/Applications/TabbyMark.app
\`\`\`

> Alternative / 备选：Attempt to open the app once, then approve it under **System Settings → Privacy & Security → Open Anyway**（**系统设置 → 隐私与安全性 → 仍要打开**）。

### Intel Macs · Intel 机型说明

Pre-built release archives target Apple Silicon (\`arm64\`). Intel (\`x86_64\`) Macs are fully supported—clone the repo and run \`pnpm install --frozen-lockfile && ./build.sh && ./install.command\` to build natively.

预编译发布包面向 Apple Silicon（\`arm64\`）。Intel（\`x86_64\`）机型完全支持原生编译：克隆仓库后执行 \`pnpm install --frozen-lockfile && ./build.sh && ./install.command\` 即可。

---

## Changelog · 更新日志

### ${VERSION} (build ${M_BUILD})

${CHANGELOG_BODY}
EOF

RELEASE_TITLE="TabbyMark v${VERSION} — Native macOS Markdown Editor (${ARCH_LABEL})"

echo "[4/5] Preparing GitHub Release command"
CMD=(
  gh release create "$TAG"
  "$ZIP_PATH"
  "$SHA_PATH"
  "$MANIFEST_PATH"
  --title "$RELEASE_TITLE"
  --notes-file "$NOTES_FILE"
  --latest
)

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "[5/5] Dry run complete — no release created."
  echo ""
  echo "Would check:"
  echo "  - Remote tag refs/tags/${TAG} matches ${LOCAL_TAG_COMMIT}"
  echo "  - gh release view ${TAG} does not already exist"
  echo "  - GitHub Actions CI status for commit ${LOCAL_TAG_COMMIT}"
  echo ""
  echo "Would run:"
  printf '  '
  printf '%q ' "${CMD[@]}"
  printf '\n\n'
  echo "----- Generated Release Notes -----"
  cat "$NOTES_FILE"
  echo "-----------------------------------"
  exit 0
fi

echo "[5/5] Running pre-publish GitHub checks and creating release"
if ! command -v gh >/dev/null 2>&1; then
  echo "Error: GitHub CLI (gh) is required to publish releases." >&2
  exit 1
fi

if gh release view "$TAG" >/dev/null 2>&1; then
  echo "Error: GitHub Release $TAG already exists." >&2
  exit 1
fi

if CI_STATUS="$(gh run list --commit "$LOCAL_TAG_COMMIT" --limit 5 --json conclusion,status,name,workflowName 2>/dev/null)"; then
  node -e '
    const runs = JSON.parse(process.argv[1]);
    if (!runs.length) {
      console.warn("Warning: No GitHub Actions runs found for commit " + process.argv[2] + ".");
    } else if (runs.some(r => r.status !== "completed" || r.conclusion !== "success")) {
      console.warn("Warning: Not all CI runs succeeded for commit " + process.argv[2] + ":");
      for (const r of runs) console.warn(`  - ${r.workflowName || r.name}: ${r.status} / ${r.conclusion || "pending"}`);
    } else {
      console.log("  CI status: all recent runs succeeded for " + process.argv[2].slice(0, 12) + ".");
    }
  ' "$CI_STATUS" "$LOCAL_TAG_COMMIT"
else
  echo "Warning: Could not query CI runs via gh run list for $LOCAL_TAG_COMMIT. Ensure CI is green before sharing." >&2
fi

"${CMD[@]}"
echo "Published GitHub Release $TAG."
