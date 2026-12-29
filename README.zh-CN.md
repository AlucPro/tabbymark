<p align="center">
  <img src="./Assets/icon/icon-256.png" alt="TabbyMark icon" width="96" height="96" />
</p>

<h1 align="center">TabbyMark</h1>

<p align="center">
  <em>像在温润纸页上落墨一样写 Markdown。原生 Swift 构建的轻量级 macOS 编辑器——告别 Electron 臃肿、云端绑架与排版妥协。</em>
</p>

<p align="center">
  <a href="https://github.com/AlucPro/tabbymark/releases/latest"><img src="https://img.shields.io/github/v/release/AlucPro/tabbymark?label=release&color=3b5849" alt="最新版本" /></a>
  <a href="#系统要求"><img src="https://img.shields.io/badge/macOS-14.0%2B-1f2421" alt="macOS 14.0+" /></a>
  <a href="./LICENSE"><img src="https://img.shields.io/badge/License-MIT-3b5849" alt="MIT 协议" /></a>
</p>

> **下载前请先了解**：预编译包面向 macOS 14 或更新版本的 Apple Silicon Mac。当前应用界面为简体中文，安装包采用 ad-hoc 签名且未经 Apple 公证，安装指南包含 Gatekeeper 操作步骤。请查看[安装与校验说明](#安装与升级)。

<p align="center">
  <a href="./README.md">English</a> · <strong>简体中文</strong>
</p>

<p align="center">
  <a href="#安装与升级">立即下载</a> ·
  <a href="#为什么选择-tabbymark">核心亮点</a> ·
  <a href="#使用指南">使用指南</a> ·
  <a href="./ROADMAP.md">路线图与反馈</a>
</p>

---

<p align="center">
  <a href="https://github.com/AlucPro/tabbymark/releases/latest"><strong>⬇ 下载 TabbyMark（macOS · Apple Silicon）</strong></a>
  &nbsp;·&nbsp;
  <a href="#从源码构建">从源码构建（Apple Silicon 与 Intel）</a>
</p>

<p align="center">
  <img src="./Assets/showcase/hero-workflow.webp" alt="TabbyMark 工作流演示：在原生 macOS 窗口中于写作、源码与阅读模式间流畅切换" width="880" />
</p>

<p align="center">
  <em>如果 TabbyMark 让你的日常写作更安静、更顺手，欢迎在 GitHub 上点一颗 ⭐ Star，让更多写作者看见这个轻量级原生选择。</em>
</p>

---

## 为什么选择 TabbyMark

许多现代 Markdown 编辑器要么随包塞入一整套浏览器运行时，要么把笔记锁进私有数据库。TabbyMark 选择了更克制的道路：普通本地文件夹里的 `.md` 纯文本、零第三方 Swift 依赖的原生 **Swift（AppKit + WKWebView）** 外壳，以及为中英文长文细致调校过的排版。

> **名字由来**：*TabbyMark* 将像素虎斑猫吉祥物与多标签（Tab）Markdown 编辑器结合在一起。

### 纸墨与中英文排版

在 **写作**（`⌘1`）、**源码**（`⌘2`）与 **阅读**（`⌘3`）三种模式间自由切换，不改写原始 Markdown，也不丢失各自标签页的独立撤销栈。正文采用温润耐读的 **霞鹜文楷 Light（LXGW WenKai Light）**，代码使用清晰的 **JetBrains Mono**，并内置可选的 **The Monospace Web** 网格排版主题（支持跟随系统 / 浅色 / 深色外观、自动目录与代码高亮）。在实时主题调节面板中，你可以随时微调字号、字重、行距、纸色与纸纹，并支持写作 / 阅读配置同步或独立保存，以及一键取消回滚与恢复默认。

<p align="center">
  <img src="./Assets/showcase/theme-studio.webp" alt="TabbyMark 实时主题调节面板与「林间」自定义主题演示" width="860" />
</p>

### 本地文件夹、多标签与文内插图

把文字留在你自己的目录里。懒加载侧边栏可快速展开深层目录，多标签栏会在遇到重名文件时自动补齐最短区分路径并在窄窗口下收纳进溢出菜单，`⌘K` 快速打开则能瞬间直达目标文稿。支持粘贴、拖放或通过 `⇧⌘I` 插入本地图片，自动保存至同级 `assets/` 目录，并通过 WebKit 自定义协议限制图片读取范围。该机制是 WebKit 层图片隔离，macOS 应用本身未启用 App Sandbox。

<p align="center">
  <img src="./Assets/showcase/workspace-illustrated.webp" alt="TabbyMark 本地文件夹目录树、多标签栏与工作区限制的本地图片加载演示" width="860" />
</p>

### 稳定可控的 PDF 与长图导出

需要对外分享或归档时，可直接导出 **A4 分页 PDF**（支持纵向与横向，保留可搜索的中文文本层）以及 **1240px 固定宽度分页 JPG** 长图。导出窗口基于冻结的文稿与图片边界快照独立渲染，即使你在主窗口切换或关闭标签页，也不会中断正在进行的导出任务。

<p align="center">
  <img src="./Assets/showcase/export-gallery.webp" alt="TabbyMark 导出预览：A4 PDF 与 1240px 分页 JPG 长图" width="860" />
</p>

### 为什么原生很重要

应用使用 Swift（AppKit + WKWebView）构建，编辑普通本地 Markdown 文件。发布包体积请以[发布页](https://github.com/AlucPro/tabbymark/releases/latest)中具体版本 ZIP 的实际字节数为准。性能结果会随设备、文稿、构建版本和测量方法变化，因此不把单次测试数字写成发布承诺。

---

## 使用指南

### 系统要求

- **运行环境**：**macOS 14.0（Sonoma）** 及以上版本。
  - GitHub Release 预编译归档面向 **Apple Silicon（`arm64`）**。
  - 当前不提供 Intel 预编译包。从源码构建在 Intel 上或许可行，但尚未纳入本轮发行验收。
- **从源码构建环境**：
  - Xcode Command Line Tools（`xcode-select --install`，提供 `swiftc`、`codesign`、`iconutil`、`plutil`）
  - **Node.js `>= 20.19.0`**
  - **pnpm `10.7.1`**（可通过 `corepack enable` 启用）

---

### 安装与升级

TabbyMark 默认安装在你的**用户应用程序目录**：**`~/Applications/TabbyMark.app`**（而非 `/Applications/TabbyMark.app`）。升级时，`~/.config/tabbymark` 下的所有设置与自定义主题都会完整保留。

#### 方式一：从 GitHub Release 压缩包安装（Gatekeeper 提示说明）

当前开源发布包采用 **ad-hoc 本地签名**，**尚未经过 Apple Developer ID 公证（notarized）**。通过浏览器下载压缩包后，macOS 会为其附加 `com.apple.quarantine` 隔离属性，Gatekeeper 会阻止直接运行 `install.command` 或启动 `TabbyMark.app`。

请从 **[GitHub Releases](https://github.com/AlucPro/tabbymark/releases/latest)** 下载同一版本的 ZIP 与配套 `.sha256` 文件，并放在同一目录。解压前先核对摘要：

```bash
shasum -a 256 -c "TabbyMark-<版本>-build<构建号>-arm64.zip.sha256"
```

只有命令显示 `OK` 后才继续。摘要一致可检查文件是否匹配，但不能单独证明发布者身份。若配套文件缺失、浏览器已自动解压，或摘要不一致，请从官方发布页重新下载两个文件；再次不匹配时停止安装。

核对通过后解压，并在终端依次执行：

```bash
# 1. 移除解压后 TabbyMark 目录的隔离属性
xattr -dr com.apple.quarantine /path/to/extracted/TabbyMark

# 2. 运行安装脚本（安装到 ~/Applications/TabbyMark.app）
/path/to/extracted/TabbyMark/install.command

# 3. 若 macOS 仍拦截已安装的应用，一并移除目标包的隔离属性
xattr -dr com.apple.quarantine ~/Applications/TabbyMark.app
```

> **备选方式**：先尝试双击打开一次 `TabbyMark.app`，随后前往 **系统设置 → 隐私与安全性 → 仍要打开** 放行。

#### 方式二：从本地构建安装

执行 `./build.sh` 后（见[从源码构建](#从源码构建)），运行：

```bash
./install.command
```

#### 升级说明

使用新版压缩包或本地新构建包重复上述安装步骤即可。`~/.config/tabbymark` 中的偏好设置与自定义 JSON 主题不会被覆盖。

---

### 核心写作流程

- **三种专注模式**：在 **写作**（`⌘1`，原位语法渲染）、**源码**（`⌘2`，CodeMirror 6 纯 Markdown）与 **阅读**（`⌘3`，缓存阅读排版）间即时切换。切换模式不会修改原始 Markdown 内容，且每个标签页拥有独立的撤销 / 重做栈。阅读模式下，超过 262,144 个 JavaScript UTF-16 代码单元的文稿使用轻量渲染，原文仍可查看，但不会执行完整的富文本排版。
- **多标签工作区**：支持同时打开多个文稿；当存在重名文件时，标签会自动附加最短的父级目录后缀进行区分（例如 `README.md · docs` 与 `README.md · notes`），窗口变窄时多余标签会收纳到溢出菜单中。
- **`⌘K` 快速打开**：基于增量目录扫描，优先匹配文件名并兼顾最近打开记录。检索采用零臃肿的 **Unicode NFC** 字面量、子序列与路径片段匹配（*注：不包含中文拼音词库*）。
- **自动保存模式**（位于 **文件 → 自动保存** / File → Auto Save）：
  - **关闭（手动保存）**
  - **切换标签或失焦时**
  - **停顿 2 秒后（默认）**
  - 定时自动保存内置 **IME 输入法组合态保护**，不会在拼音未上屏时将半成品写入磁盘。
- **会话记忆说明**：重启应用时，TabbyMark 会恢复**上次打开的文件夹**和**上次激活的文稿**（目前暂不持久化恢复完整的多标签列表）。
- **本地目录与安全文件处理**：
  - 懒加载文件夹树，支持应用内**新建**、**重命名**与**移到废纸篓**，并自带冲突检查与未保存副本保护。
  - **软链接隔离**：工作区内部指向叶节点 `.md` 的软链接可正常编辑；指向工作区外部的 `.md` 软链接仅以只读预览模式打开并显示提示横幅；目录软链接、失效链接与循环链接会被安全忽略。
  - **POSIX 权限与外部冲突保护**：防止意外覆盖只读文件（`0444`），原子保存时保留原文件权限（例如 `0600`），并在手动保存或自动保存前检测磁盘外部修改，避免草稿被静默覆盖。
- **试写示例**：可随时通过 **帮助 → 打开试写示例**（Help → Open Sample Document），或点击状态栏中的「试写示例」按钮，体验排版与主题，无需改动你自己的文稿。

---

### 本地图片与导出

#### 本地图片

- 支持直接粘贴剪贴板图片、将图片文件拖入编辑器，或按下 **`⇧⌘I`**（**编辑 → 插入图片…** / Edit → Insert Image…）。可显示本地相对路径 JPG/JPEG、PNG、GIF、WebP 与 AVIF。通过插入操作加入的图片最大为 20 MiB。
- 图片会自动保存到文稿同级的 **`assets/`** 目录中，生成安全的文件名与有效的相对路径 Markdown 链接。
- 编辑器与导出窗口通过 `tabbymark-image:` WebKit 协议在当前文档的工作区边界内读取图片。这是 WebKit 层图片隔离，macOS 应用本身未启用 App Sandbox。

#### 导出为 PDF 与长图 JPG

点击 **文件 → 导出当前文稿…**（File → Export Current Document…）打开独立的导出预览窗口：

- **支持格式**：
  - **A4 分页 PDF**（支持纵向 / 横向，保留可搜索的中文文本层）
  - **1240px 固定宽度分页 JPG** 长图
- **外观选项**：可选择纯白底黑字或跟随当前阅读主题，并可设置纸纹表现。
- **快照隔离**：导出基于已捕获的文稿与图片边界快照进行渲染，主窗口切换或关闭标签页不会改变已准备好的导出；导出期间应用也会拦截误退出操作。
- **快捷键**：导出窗口处于焦点状态时，按 `⌘W` 会关闭导出窗口而非主编辑标签。
- *说明：目前暂不支持导出为 HTML 文件。*

### 支持的文件与 Markdown

| 范围 | 当前行为 |
| --- | --- |
| Markdown 文件 | 支持 `.md`、`.markdown`、`.mdown` 与 `.mkd`，编码需为 UTF-8，可带 UTF-8 BOM。旧编码文件请先另存为 UTF-8 副本。 |
| 大文稿 | 阅读模式在超过 262,144 个 JavaScript UTF-16 代码单元后切换到轻量渲染。此模式不会完整渲染表格、图片、链接、列表和行内样式。原文仍可在写作与源码模式查看。 |
| Markdown 语法 | 支持标题、段落、强调、列表、引用、表格与围栏代码块。不支持任务列表复选框和脚注。原始 HTML 会转义显示，裸 URL 不自动生成链接。代码高亮支持 JavaScript、TypeScript、JSON、Python 与 Shell。 |
| 链接 | 支持 HTTP(S) 与文内锚点。不支持在应用中打开相对 Markdown 文稿链接和 `mailto:` 链接。 |
| 图片 | 可显示本地相对路径 JPG/JPEG、PNG、GIF、WebP 与 AVIF 图片。通过插入功能加入的图片最大为 20 MiB。 |
| 文件元数据 | 原子保存并在支持时保留 POSIX mode。文件 owner、ACL、扩展属性、硬链接关系和断电后的写入耐久性不作保留保证。 |
| 隐私边界 | `tabbymark-image:` 将 WebKit 图片读取限制在文稿工作区。macOS 应用未启用 App Sandbox。工作区外 Markdown 软链接为只读。应用不能重命名或移除 `0444` 只读文件。 |

---

### 自定义主题

TabbyMark 内置四款主题：**经典楷体**、**The Monospace Web**、**纸页** 与 **夜读**。你可以通过 **显示 → 调整当前主题…** 实时调节字号缩放（`80%–150%`）、字重、行距（`1.2–2.5`）、纸色、纸纹（无 / 网格 / 横线）及中文字体，并支持写作与阅读共用或独立设置，以及取消回滚与一键恢复默认。

自定义 JSON 主题存放在：

```text
~/.config/tabbymark/themes/
```

将合法的 `.json` 文件（上限 **64 KiB**）放入该目录后点击 **显示 → 重新加载主题**，或直接通过 **显示 → 导入主题…** 添加（**显示 → 打开主题文件夹** 可在访达中打开该目录）。

以下为完整 `forest.json` 示例（位于发布包根目录 `TabbyMark/forest.json`，以及源码仓库 `Themes/forest.json`）：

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

#### 严格校验规则

自定义主题仅允许提供安全数据，禁止注入任意 CSS：

- 顶层必填字段：`version`（固定为 `1`）、非空字符串 `name`，以及键值均为字符串的 `tokens`。
- 颜色字段（`paper`、`ink`、`secondary`、`accent`、`code`、`rule`、`tokKeyword`、`tokString`、`tokComment`、`tokNumber`、`tokName`）仅接受 3 位或 6 位十六进制颜色值。
- 数值范围严格受限：`leading`（`1.2–2.5`）、`measure`（`480px–1100px`）、`enSize` / `zhSize`（`12px–26px`）、`enTitle` / `zhTitle`（`16px–48px`）、`enSection` / `zhSection`（`14px–40px`）、`enSubsection` / `zhSubsection`（`12px–36px`）。
- 字体族字段（`latin`、`han`）会经过严格字符白名单与 `CSS.supports('font-family', value)` 校验。

---

### 键盘快捷键

#### 文件与标签

| 快捷键 | 功能 |
| --- | --- |
| `⌘N` | 新建文稿 |
| `⌘K` | 快速打开 |
| `⌘O` | 打开文稿 |
| `⇧⌘O` | 打开文件夹 |
| `⌘S` | 保存 |
| `⇧⌘S` | 另存为… |
| `⌘W` | 关闭当前标签（聚焦导出窗口时关闭导出窗口） |
| `Ctrl+Tab` | 下一个标签 |
| `Ctrl+Shift+Tab` | 上一个标签 |

#### 编辑与排版

| 快捷键 | 功能 |
| --- | --- |
| `⌘Z` / `⇧⌘Z` | 撤销 / 重做（各标签独立历史） |
| `⌘X` / `⌘C` / `⌘V` | 剪切 / 复制 / 粘贴 |
| `⌘A` | 全选 |
| `⌘F` | 查找与替换 |
| `⌘B` / `⌘I` | 加粗 / 斜体 |
| `⇧⌘I` | 插入本地图片… |

#### 视图与窗口

| 快捷键 | 功能 |
| --- | --- |
| `⌘1` | 写作模式 |
| `⌘2` | 源码模式 |
| `⌘3` | 阅读模式 |
| `⌘\` | 显示或隐藏侧边栏目录 |
| `⌘R` | 刷新目录树 |
| `⌘M` | 最小化窗口 |
| `⌘H` | 隐藏 TabbyMark |
| `⌘Q` | 退出 TabbyMark |

*提示：可通过菜单栏 **文件 → 导出当前文稿…** 打开导出预览窗口。*

---

### 从源码构建

```bash
git clone https://github.com/AlucPro/tabbymark.git
cd tabbymark
pnpm install --frozen-lockfile
./build.sh
```

构建完成后，应用包会输出至 `dist/TabbyMark.app`，架构与构建机器一致。Intel 源码构建或许可行，但未纳入本轮发行验收。

#### 字体获取与离线构建

为了保持 Git 仓库精简，约 28 MB 的 `LXGWWenKai-Light.ttf` 源字体**不会**提交进仓库。构建时 `Tools/fetch-fonts.mjs` 会自动完成：

1. 从官方 `lxgw/LxgwWenKai` **`v1.522`** GitHub Release 下载 `LXGWWenKai-Light.ttf`。
2. 校验其 SHA-256 摘要（`526ec70cbb0118e871d481f8179e03ff045f0e4d72d080dcca87950c4ab27cca`）。
3. 将原始 TTF 缓存至 `.local/cache/`，并将转换后的 WOFF2 缓存至 `.local/`，加速后续构建。

在离线环境或使用本地镜像时，可通过 `WENKAI_TTF_PATH` 指定本地字体路径：

```bash
WENKAI_TTF_PATH=/path/to/LXGWWenKai-Light.ttf ./build.sh
```

#### 测试、打包与归档校验

```bash
# 运行完整测试套件（Node 单元测试、排版比对、Swift 与 WebKit 集成测试、隔离安装测试）
HOME="$(mktemp -d)" ./test.sh

# 生成预览 ZIP 压缩包、SHA-256 校验文件与归档清单
./Tools/package.sh

# 核对已打标签的正式归档、校验值、manifest.json 与 Git 标签
pnpm version:verify <version>

# 从已核验的发布归档计算内部版本与体积事实
pnpm release:facts <version>
```

> 运行 `./test.sh` 时请始终传入隔离的 `HOME` 目录，避免触碰你真实的 `~/.config/tabbymark` 与 `~/Applications/TabbyMark.app`。

---

### 安全与隐私

- **零遥测、零云端同步**：TabbyMark 运行期不发起任何网络请求，所有文稿仅保存在你亲自打开的本地文件夹中。
- **安全的 Markdown 渲染**：`markdown-it` 固定启用 `html: false`，默认禁止原始 HTML 注入。
- **严格的内容安全策略（CSP）**：
  - 编辑器窗口：`default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src tabbymark-image:; font-src 'self'; base-uri 'none'; form-action 'none'`
  - 导出窗口额外加入：`frame-src 'none'; object-src 'none'; connect-src 'none'`。
- **工作区限制的本地图片**：自定义协议 `tabbymark-image:` 会严格校验图片读取范围；该机制属于 WebKit 层隔离，macOS 应用未启用 App Sandbox。
- **文件安全防护**：软链接隔离、POSIX 只读（`0444`）防误覆盖、原子写入保留原权限（如 `0600`）以及外部磁盘修改冲突检测。
- **安全的配置持久化**：`~/.config/tabbymark/config.json` 采用原子写入并设为 `0600` 权限；遇到损坏配置时会自动备份而非直接清空，且不会覆盖来自更高版本的配置结构。
- **严格的自定义主题校验**：主题文件上限 64 KiB，并对颜色、字体族及所有尺寸范围执行白名单校验。

### 反馈与建议

请用[缺陷报告表单](https://github.com/AlucPro/tabbymark/issues/new?template=bug.yml)提交可复现的问题，或用[功能建议表单](https://github.com/AlucPro/tabbymark/issues/new?template=feature.yml)说明遇到的任务和阻碍。请尽量使用虚构文稿，并在公开前移除私人文字、个人路径与敏感截图。

---

### 致谢与第三方许可证

TabbyMark 得益于以下开源项目：

- **[CodeMirror 6](https://codemirror.net/)** 与 **[Lezer](https://lezer.codemirror.net/)** — MIT License
- **[markdown-it](https://github.com/markdown-it/markdown-it)**（以及打包依赖 `entities` [BSD-2-Clause]、`linkify-it`、`mdurl`、`punycode.js`、`uc.micro`、`crelt`、`style-mod`、`w3c-keyname`、`@marijn/find-cluster-break`）— MIT / BSD-2-Clause
- **[The Monospace Web](https://owickstrom.github.io/the-monospace-web/)** by Oskar Wickström — MIT License
- **[LXGW WenKai（霞鹜文楷）](https://github.com/lxgw/LxgwWenKai)**（构建时拉取 `LXGWWenKai-Light.ttf` 并转换为 WOFF2）— SIL Open Font License 1.1
- **[JetBrains Mono](https://www.jetbrains.com/lp/mono/)** — SIL Open Font License 1.1

所有内置运行期依赖与字体的完整许可文本会在构建时自动生成至：

```text
TabbyMark.app/Contents/Resources/Web/Notices.txt
```

---

### 开源协议

源代码遵循 **[MIT License](./LICENSE)** — Copyright (c) 2026 AlucPro。

内置及构建期获取的字体（`LXGW WenKai`、`JetBrains Mono`）仍各自遵循 **SIL Open Font License 1.1** 协议条款。
