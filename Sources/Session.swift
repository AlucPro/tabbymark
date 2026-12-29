import AppKit
import UniformTypeIdentifiers

final class Session {
    let settings: Settings
    private(set) var root: URL?
    private final class Tab {
        let id = UUID().uuidString.lowercased()
        var document: Document
        var draft: String {
            didSet { dirty = document.changed(draft) }
        }
        private(set) var dirty = false
        var isComposing = false
        var compositionSequence = 0
        var placeholder: Bool
        init(_ document: Document = Document(), placeholder: Bool = false) {
            self.placeholder = placeholder
            self.document = document
            draft = document.text
            dirty = false
        }
        func syncDirty() {
            dirty = document.changed(draft)
        }
    }
    private var tabs = [Tab(placeholder: true)]
    private var selected = 0
    private var active: Tab { tabs[selected] }
    var id: String { active.id }
    func containsTab(_ tabID: String) -> Bool { tabs.contains { $0.id == tabID } }
    func documentURL(for tabID: String) -> URL? {
        tabs.first { $0.id == tabID }?.document.url?.standardizedFileURL
    }
    var document: Document { active.document }
    var draft: String { active.draft }
    var count: Int { tabs.count }
    var hasChanges: Bool { tabs.contains { $0.dirty } }
    private var notice: String?
    var onUpdate: (() -> Void)?
    var dirty: Bool { active.dirty }
    private(set) var isPresentingLeaveAlert = false

    private func withLeaveAlert<T>(_ body: () throws -> T) rethrows -> T {
        let previous = isPresentingLeaveAlert
        isPresentingLeaveAlert = true
        defer { isPresentingLeaveAlert = previous }
        return try body()
    }

    init(settings: Settings) {
        self.settings = settings
        notice = settings.notice
    }

    func restoreFolder() {
        guard let path = settings.values["lastFolder"] as? String, path.hasPrefix("/") else { return }
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        do {
            try LocalFiles.check(folder, directory: true)
            root = folder
        } catch {
            // Leave root unset if the previous folder is no longer available.
        }
    }

    func restore() {
        let values = settings.values
        do {
            if let path = values["lastFolder"] as? String, path.hasPrefix("/") {
                let folder = URL(fileURLWithPath: path, isDirectory: true)
                try LocalFiles.check(folder, directory: true)
                root = folder
            }
            if let path = values["lastFile"] as? String, path.hasPrefix("/") {
                let file = URL(fileURLWithPath: path, isDirectory: false)
                tabs = [Tab(try Document(opening: file, in: root))]
            }
        } catch { notice = "没有找到上次的文稿或目录。可以重新选择位置。" }
        onUpdate?()
    }

    static let monoCommands = ["monoSystem", "monoLight", "monoDark", "monoContents", "monoHighlight"]
    var mono: JSON { settings.values["monospace"] as? JSON ?? [:] }

    func state() -> JSON {
        let file = document.url
        var data: JSON = ["id": id, "root": root?.path ?? "", "folder": root?.lastPathComponent ?? "",
                          "text": document.text, "dirty": dirty, "file": file?.lastPathComponent ?? "",
                          "theme": settings.values["theme"] as? String ?? "classic",
                          "mono": mono, "themePrefs": settings.themePrefs,
                          "custom": settings.customThemes(), "recent": settings.recent,
                          "sidebar": settings.values["sidebar"] as? Bool ?? true,
                          "autoSave": settings.autoSaveMode,
                          "readOnly": document.readOnly,
                          "externalSymlink": document.externalSymlink,
                          "readonlyTarget": document.resolvedPath ?? ""]
        data["tabs"] = tabs.enumerated().map { index, tab -> JSON in
            let url = tab.document.url
            return ["id": tab.id, "dirty": tab.dirty, "path": url?.path ?? "",
                    "name": url?.lastPathComponent ?? "未命名", "number": index + 1]
        }
        if dirty { data["draft"] = draft }
        if let root, let file, LocalFiles.contains(file, in: root) {
            data["path"] = file.pathComponents.dropFirst(root.pathComponents.count).joined(separator: "/")
        }
        if let notice { data["notice"] = notice; self.notice = nil }
        return data
    }

    private func remember() {
        do { try settings.remember(folder: root, file: document.url) }
        catch { notice = "无法记录最近打开的位置。\(error.localizedDescription)" }
        onUpdate?()
    }

    private func autoSaveBeforeLeavingActive() {
        if settings.autoSaveMode != "off" { _ = autoSaveTab(active) }
    }

    private func tabIndex(for url: URL) -> Int? {
        let identity = try? LocalFiles.identity(url, in: root)
        return tabs.firstIndex { tab in
            guard let file = tab.document.url else { return false }
            if file.path == url.path { return true }
            return identity != nil && (try? LocalFiles.identity(file, in: root)) == identity
        }
    }

    private func append(_ next: Document, reuseBlank: Bool = true) {
        if reuseBlank && active.placeholder {
            tabs[selected] = Tab(next)
        } else {
            autoSaveBeforeLeavingActive()
            tabs.append(Tab(next))
            selected = tabs.count - 1
        }
        remember()
    }

    private func remove(_ index: Int) {
        tabs.remove(at: index)
        if tabs.isEmpty { tabs.append(Tab(placeholder: true)) }
        if selected > index || selected == tabs.count { selected -= 1 }
        remember()
    }

    @discardableResult
    func open(_ target: URL?, folder: Bool = false) throws -> Bool {
        if active.isComposing {
            let selectingCurrent = !folder && target.flatMap { tabIndex(for: $0) } == selected
            if !selectingCurrent {
                notice = "请先完成当前输入，再切换文稿或目录。"
                return false
            }
        }
        if let target, folder {
            try LocalFiles.check(target, directory: true)
            if root?.path == target.path { return false }
            guard mayLeave() else { return false }
            root = target
            tabs = [Tab(placeholder: true)]
            selected = 0
            try? settings.update(["sidebar": true])
            remember()
        } else if let target {
            try LocalFiles.check(target, allowLeafSymlinkIn: root, allowExternal: true)
            if let index = tabIndex(for: target) {
                if index != selected { autoSaveBeforeLeavingActive() }
                selected = index
                if document.diskChanged() { notice = "磁盘版本已更改。已保留打开的内容，请另存修改或关闭后重新打开。" }
                remember()
            } else { append(try Document(opening: target, in: root)) }
        } else { append(Document(), reuseBlank: false) }
        return true
    }

    func validateDestination(_ url: URL, for id: String) throws {
        try LocalFiles.check(url, mayCreate: true)
        if let index = tabIndex(for: url), tabs[index].id != id {
            throw EditorError("目标文稿已在其他标签中打开，请选择其他文件名。")
        }
    }

    private func save(_ tab: Tab, as copy: Bool = false) throws -> Bool {
        guard !tab.isComposing else { throw EditorError("请先完成当前输入，再保存文稿。") }
        let document = tab.document
        var destination = document.url
        var panelConfirmed = false
        if !copy && destination != nil && document.diskChanged() {
            let alert = NSAlert()
            alert.messageText = "磁盘版本已更改或移走"
            alert.informativeText = "为保留两份内容，可以把当前修改另存为新文件。"
            alert.addButton(withTitle: "另存为…")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return false }
            destination = nil
        }
        if copy || destination == nil {
            let panel = NSSavePanel()
            panel.directoryURL = document.url?.deletingLastPathComponent() ?? root
            panel.canCreateDirectories = true
            panel.nameFieldStringValue = document.url?.lastPathComponent ?? "未命名.md"
            panel.allowedContentTypes = LocalFiles.markdown.compactMap { UTType(filenameExtension: $0) }
            guard panel.runModal() == .OK, let url = panel.url else { return false }
            destination = url
            panelConfirmed = true
        }
        guard let destination else { return false }
        try validateDestination(destination, for: tab.id)
        try tab.document.save(tab.draft, to: destination, replace: panelConfirmed)
        tab.syncDirty()
        tab.placeholder = false
        remember()
        return true
    }

    private func mayLeave(_ candidates: [Tab]) -> Bool {
        guard !candidates.contains(where: \.isComposing) else {
            notice = "请先完成当前输入，再关闭或退出。"
            return false
        }
        var pending = candidates.filter { $0.dirty }
        guard !pending.isEmpty else { return true }
        return withLeaveAlert {
            let alert = NSAlert()
            var boxes: [NSButton] = []
            if pending.count == 1 {
                let file = pending[0].document.url
                alert.messageText = "要保存对“\(file?.lastPathComponent ?? "未命名")”的修改吗？"
                alert.informativeText = (file.map { $0.path + "\n" } ?? "") + "如果不保存，这次的修改将丢失。"
            } else {
                alert.messageText = "有 \(pending.count) 篇文稿尚未保存"
                alert.informativeText = "勾选要保存的文稿。继续后，未勾选的修改会丢失。"
                let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 360, height: min(224, pending.count * 28)))
                scroll.hasVerticalScroller = true
                let list = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: pending.count * 28))
                for (i, tab) in pending.enumerated() {
                    let number = (tabs.firstIndex { $0 === tab } ?? 0) + 1
                    let name = tab.document.url?.path ?? "未命名 · \(number)"
                    let box = NSButton(checkboxWithTitle: name, target: nil, action: nil)
                    box.frame = NSRect(x: 0, y: (pending.count - i - 1) * 28, width: 338, height: 26)
                    box.cell?.lineBreakMode = .byTruncatingHead
                    box.toolTip = name
                    box.state = .on
                    list.addSubview(box)
                    boxes.append(box)
                }
                scroll.documentView = list
                list.scroll(NSPoint(x: 0, y: list.frame.height))
                alert.accessoryView = scroll
            }
            alert.addButton(withTitle: boxes.isEmpty ? "保存" : "保存所选")
            alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
            alert.addButton(withTitle: "不保存").hasDestructiveAction = true
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                if !boxes.isEmpty { pending = zip(pending, boxes).compactMap { $1.state == .on ? $0 : nil } }
                do {
                    for tab in pending {
                        guard try save(tab) else { return false }
                    }
                    return true
                } catch { NSAlert(error: error).runModal(); return false }
            case .alertThirdButtonReturn: return true
            default: return false
            }
        }
    }

    func mayLeave() -> Bool { mayLeave(tabs) }

    var moveToTrash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    private func create(_ name: String, under path: String, root: URL) throws {
        let parent = try LocalFiles.sidebarItem(path, in: root, directory: true)
        let target = try LocalFiles.destination(name, in: parent)
        guard !LocalFiles.manager.fileExists(atPath: target.path), tabIndex(for: target) == nil else {
            throw EditorError("已存在同名文稿，请换一个名字。")
        }
        var next = Document()
        try next.save("", to: target)
        append(next)
    }

    private func editFile(_ action: String, message: JSON, path: String, root: URL) throws {
        let sourceURL = try LocalFiles.sidebarItem(path, in: root, directory: false)
        let index = tabIndex(for: sourceURL)
        let tab = index.map { tabs[$0] }
        func verifySource() throws -> URL {
            let item = try LocalFiles.sidebarItem(path, in: root, directory: false)
            guard try LocalFiles.revision(item) == message["revision"] as? String,
                  tab?.document.diskChanged() != true else {
                throw EditorError("磁盘上的文稿已更改，请检查后再操作。当前草稿已保留。")
            }
            return item
        }
        let source = try verifySource()
        let parent = source.deletingLastPathComponent()
        if action == "rename" {
            let target = try LocalFiles.destination(message["name"] as? String ?? "", in: parent, suffix: source.pathExtension)
            if source.path == target.path { return }
            if let other = tabIndex(for: target), other != index {
                throw EditorError("目标文稿已在其他标签中打开，请换一个名字。")
            }
            try LocalFiles.rename(source, to: target)
            if let tab { tab.document.didRename(to: target, in: root); remember() }
            notice = "已重命名。其他文稿中指向旧文件名的链接需要手动更新。"
            return
        }

        guard action == "trash" else { return }
        try withLeaveAlert {
            var copyName: String?
            if let tab, tab.dirty {
                let stem = source.deletingPathExtension().lastPathComponent
                var index = 1
                var target: URL
                repeat {
                    let suffix = index == 1 ? "" : " \(index)"
                    target = try LocalFiles.destination("\(stem) 副本\(suffix).\(source.pathExtension)", in: parent)
                    index += 1
                } while LocalFiles.manager.fileExists(atPath: target.path) || tabIndex(for: target) != nil
                let save = NSAlert()
                save.messageText = "“\(source.lastPathComponent)”有未保存的修改"
                save.informativeText = "先在同一目录保存为“\(target.lastPathComponent)”，再确认是否移走原文稿。"
                save.addButton(withTitle: "另存副本…")
                save.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
                guard save.runModal() == .alertFirstButtonReturn else { return }
                _ = try verifySource()
                var copy = tab.document
                try copy.save(tab.draft, to: target)
                copyName = target.lastPathComponent
            }
            let alert = NSAlert()
            alert.messageText = "将“\(source.lastPathComponent)”移至废纸篓？"
            alert.informativeText = path + (copyName.map { "\n修改已保存至“\($0)”。取消后仍会保留副本。" } ?? "")
            alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
            alert.addButton(withTitle: "移至废纸篓").hasDestructiveAction = true
            guard alert.runModal() == .alertSecondButtonReturn else { return }
            _ = try verifySource()
            do { try moveToTrash(source) }
            catch { throw EditorError("无法移至废纸篓。\(error.localizedDescription)") }
            if let index { remove(index) }
            if let copyName { notice = "修改已保存在“\(copyName)”。" }
        }
    }

    private func autoSaveTab(_ tab: Tab) -> JSON? {
        guard !tab.isComposing, !tab.document.readOnly, let url = tab.document.url, tab.dirty else { return nil }
        if tab.document.diskChanged() {
            notice = "磁盘版本已更改，已暂停自动保存“\(url.lastPathComponent)”。请另存为或重新打开。"
            return ["status": "conflict", "id": tab.id, "notice": notice ?? ""]
        }
        do {
            try tab.document.save(tab.draft, to: url)
            tab.syncDirty()
            onUpdate?()
            return ["status": "saved", "id": tab.id, "text": tab.document.text, "dirty": false]
        } catch {
            notice = "自动保存失败：\(error.localizedDescription)"
            return ["status": "error", "id": tab.id, "notice": notice ?? ""]
        }
    }

    private func imageExtension(name: String, mime: String) -> String? {
        let fromName = URL(fileURLWithPath: name).pathExtension.lowercased()
        if LocalFiles.images[fromName] != nil { return fromName }
        switch mime.lowercased() {
        case "image/png": return "png"
        case "image/jpeg", "image/jpg": return "jpg"
        case "image/gif": return "gif"
        case "image/webp": return "webp"
        case "image/avif": return "avif"
        default: return nil
        }
    }

    private func imageTimestampName() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "image-" + formatter.string(from: Date())
    }

    func handle(_ message: JSON) throws -> Any? {
        guard let action = message["type"] as? String else { return nil }
        if action == "start" { return state() }
        if action == "composition",
           let tab = tabs.first(where: { $0.id == message["id"] as? String }) {
            let composing = message["composing"] as? Bool ?? false
            let sequence = message["sequence"] as? Int ?? 0
            if !tab.document.readOnly {
                if composing {
                    guard sequence > tab.compositionSequence else {
                        return ["id": tab.id, "sequence": tab.compositionSequence, "stale": true]
                    }
                    tab.compositionSequence = sequence
                    tab.isComposing = true
                } else {
                    guard sequence == tab.compositionSequence else {
                        return ["id": tab.id, "sequence": tab.compositionSequence, "stale": true]
                    }
                    let wasDirty = tab.dirty
                    if let text = message["text"] as? String {
                        tab.placeholder = false
                        tab.draft = text
                    }
                    tab.isComposing = false
                    if wasDirty != tab.dirty { onUpdate?() }
                }
            }
            return ["id": tab.id, "sequence": tab.compositionSequence, "dirty": tab.dirty]
        }
        let navigationActions: Set<String> = ["selectTab", "closeTab", "nextTab", "previousTab", "leaf", "open", "folder", "restore", "new", "sample", "create", "rename", "trash", "save", "saveAs"]
        if active.isComposing && navigationActions.contains(action) {
            notice = "请先完成当前输入，再切换文稿或目录。"
            return state()
        }
        if action == "change", let tab = tabs.first(where: { $0.id == message["id"] as? String }),
           let text = message["text"] as? String {
            guard !tab.document.readOnly else { return nil }
            let before = tab.dirty
            tab.placeholder = false
            tab.draft = text
            if before != tab.dirty { onUpdate?() }
            return nil
        }
        if action == "autoSave" {
            guard !isPresentingLeaveAlert else { return nil }
            let mode = settings.autoSaveMode
            let reason = message["reason"] as? String ?? "timer"
            guard mode == "onChange" || (mode == "onSwitch" && reason != "timer") else { return nil }
            let targetID = message["target"] as? String ?? message["id"] as? String ?? id
            guard let tab = tabs.first(where: { $0.id == targetID }) else { return nil }
            return autoSaveTab(tab)
        }
        let tabScopedActions: Set<String> = ["save", "saveAs", "saveImage", "insertImage"]
        if tabScopedActions.contains(action), message["id"] as? String != id { return nil }
        let path = message["path"] as? String ?? ""
        switch action {
        case "selectTab", "closeTab":
            let target = message["target"] as? String ?? id
            guard let index = tabs.firstIndex(where: { $0.id == target }) else { return nil }
            if action == "selectTab" {
                if index != selected && settings.autoSaveMode != "off" { _ = autoSaveTab(active) }
                selected = index; remember()
            } else if count > 1 && mayLeave([tabs[index]]) { remove(index) }
        case "nextTab", "previousTab":
            if count > 1 && settings.autoSaveMode != "off" { _ = autoSaveTab(active) }
            selected = (selected + (action == "nextTab" ? 1 : count - 1)) % count
            remember()
        case "autoSaveMode":
            if let mode = message["mode"] as? String, Settings.autoSaveModes.contains(mode) {
                try settings.update(["autoSave": mode])
                notice = mode == "off" ? "已关闭自动保存。" :
                         mode == "onSwitch" ? "已开启自动保存：切换标签或失焦时保存。" :
                         "已开启自动保存：编辑停顿 2 秒及切换标签/失焦时保存。"
            }
        case "saveImage":
            guard !document.readOnly else {
                throw EditorError("外部软链接文稿为只读预览模式，无法插入图片。")
            }
            guard let docURL = document.url else {
                throw EditorError("请先保存当前文稿，再插入本地图片（将保存至文稿同级的 assets/ 目录）。")
            }
            guard let encoded = message["data"] as? String,
                  let data = Data(base64Encoded: encoded) else {
                throw EditorError("无法读取图片数据。")
            }
            let rawName = (message["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let mime = message["mime"] as? String ?? ""
            guard let ext = imageExtension(name: rawName, mime: mime) else {
                throw EditorError("仅支持 PNG、JPG、GIF、WebP 或 AVIF 图片。")
            }
            let rawStem = rawName.isEmpty ? imageTimestampName() : URL(fileURLWithPath: rawName).deletingPathExtension().lastPathComponent
            let saved = try LocalFiles.saveImage(data: data, suggestedName: rawStem.isEmpty ? imageTimestampName() : rawStem,
                                                 ext: ext, nextTo: docURL)
            return ["path": saved.path, "alt": saved.alt]
        case "insertImage":
            guard !document.readOnly else {
                throw EditorError("外部软链接文稿为只读预览模式，无法插入图片。")
            }
            guard let docURL = document.url else {
                throw EditorError("请先保存当前文稿，再插入本地图片（将保存至文稿同级的 assets/ 目录）。")
            }
            let panel = NSOpenPanel()
            panel.canChooseDirectories = false
            panel.canChooseFiles = true
            panel.allowsMultipleSelection = true
            panel.allowedContentTypes = LocalFiles.images.keys.sorted().compactMap { UTType(filenameExtension: $0) }
            panel.message = "选择要插入的图片，将自动复制到文稿同级的 assets/ 目录。"
            guard panel.runModal() == .OK, !panel.urls.isEmpty else { return nil }
            var inserted: [JSON] = []
            for url in panel.urls {
                try LocalFiles.check(url)
                let data = try Data(contentsOf: url)
                let ext = url.pathExtension.lowercased()
                let stem = url.deletingPathExtension().lastPathComponent
                let saved = try LocalFiles.saveImage(data: data, suggestedName: stem, ext: ext, nextTo: docURL)
                inserted.append(["path": saved.path, "alt": saved.alt])
            }
            return ["images": inserted]
        case "create", "rename", "trash":
            guard let root, message["path"] is String else { return nil }
            // A cancelled or failed operation may already have saved a draft or a copy.
            do {
                if action == "create" { try create(message["name"] as? String ?? "", under: path, root: root) }
                else { try editFile(action, message: message, path: path, root: root) }
            } catch { notice = error.localizedDescription }
        case "leaf":
            guard let root else { return nil }
            let url = try LocalFiles.relative(path, from: root, in: root)
            try open(url)
        case "open", "folder":
            let panel = NSOpenPanel()
            panel.canChooseDirectories = action == "folder"
            panel.canChooseFiles = action == "open"
            panel.directoryURL = root ?? document.url?.deletingLastPathComponent()
            if panel.canChooseFiles { panel.allowedContentTypes = LocalFiles.markdown.compactMap { UTType(filenameExtension: $0) } }
            guard panel.runModal() == .OK, let url = panel.url else { return nil }
            try open(url, folder: action == "folder")
        case "restore":
            let recent = settings.recent
            guard let index = message["index"] as? Int, recent.indices.contains(index) else { return nil }
            try open(URL(fileURLWithPath: recent[index], isDirectory: true), folder: true)
        case "new": try open(nil)
        case "sample": append(Document())
        case "save", "saveAs":
            guard !document.readOnly else {
                throw EditorError("外部软链接文稿为只读预览模式，无法保存或修改。")
            }
            guard try save(active, as: action == "saveAs") else { return nil }
        case "sidebar":
            if let visible = message["sidebar"] as? Bool { try settings.update(["sidebar": visible]) }
            return nil
        case let option where Self.monoCommands.contains(option):
            var values = mono
            if ["monoSystem", "monoLight", "monoDark"].contains(option) {
                values["appearance"] = option
            } else {
                values[option] = !(values[option] as? Bool ?? false)
            }
            try settings.update(["monospace": values, "theme": "monospace"])
            onUpdate?()
        case "themePrefs":
            guard let theme = message["theme"] as? String, let prefs = message["prefs"] as? JSON else { return nil }
            try settings.setThemePrefs(theme: theme, prefs: prefs)
            return state()
        case "theme":
            if let theme = message["theme"] as? String { try settings.update(["theme": theme]) }
            onUpdate?()
            return nil
        case "importTheme":
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.json]
            panel.message = "选择一个 TabbyMark 主题，导入后会立即应用到当前文稿。"
            guard panel.runModal() == .OK, let url = panel.url else { return nil }
            try settings.importTheme(from: url)
            onUpdate?()
        case "themesFolder":
            NSWorkspace.shared.open(settings.themes)
            return nil
        case "reloadThemes": settings.reloadCustomThemes()
        case "external":
            if let address = message["href"] as? String, let url = URL(string: address),
               ["https", "http"].contains(url.scheme?.lowercased()), url.host != nil {
                NSWorkspace.shared.open(url)
            }
            return nil
        default: return nil
        }
        return state()
    }

    func imageSnapshot(for tabID: String? = nil) -> ExportImageSnapshot? {
        let target: Tab
        if let tabID {
            guard let found = tabs.first(where: { $0.id == tabID }) else { return nil }
            target = found
        } else {
            target = active
        }
        guard let base = target.document.url?.deletingLastPathComponent() ?? root else { return nil }
        let boundary = root.flatMap { LocalFiles.contains(base, in: $0) ? $0 : nil } ?? base
        return ExportImageSnapshot(tabID: target.id, base: base, root: boundary)
    }

    func image(for url: URL) throws -> (Data, String) {
        guard url.scheme == "tabbymark-image", let tab = tabs.first(where: { $0.id == url.host }),
              let base = tab.document.url?.deletingLastPathComponent() ?? root,
              let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath.dropFirst().removingPercentEncoding else {
            throw EditorError("无法定位图片。")
        }
        let file = try LocalFiles.relative(path, from: base, in: root.flatMap { LocalFiles.contains(base, in: $0) ? $0 : nil } ?? base)
        guard let mime = LocalFiles.images[file.pathExtension.lowercased()] else { throw EditorError("不支持此图片格式。") }
        try LocalFiles.check(file)
        return (try Data(contentsOf: file), mime)
    }
}

struct ExportImageSnapshot: Equatable {
    let tabID: String
    let base: URL
    let root: URL
}
