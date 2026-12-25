import AppKit
import WebKit

@main
final class TabbyMark: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let session: Session
    var editor: EditorWindow?
    private var pending: [URL] = []
    private static let checkLaunch = CommandLine.arguments.dropFirst().first == "--check-launch"

    init(settings: Settings) { session = Session(settings: settings) }

    static func main() {
        if CommandLine.arguments.dropFirst().first == "--version" {
            print(versionInfo)
            return
        }
        let settings: Settings
        if checkLaunch {
            guard CommandLine.arguments.count == 3 else { exit(2) }
            settings = Settings(home: URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true))
        } else { settings = Settings() }
        if CommandLine.arguments.dropFirst().first == "--install" {
            let home = CommandLine.arguments.dropFirst(2).first.map { URL(fileURLWithPath: $0, isDirectory: true) }
            do {
                let installed = try Installer.install(source: Bundle.main.bundleURL,
                    home: home ?? FileManager.default.homeDirectoryForCurrentUser)
                print("已安装到 \(installed.path)")
            } catch { fputs(error.localizedDescription + "\n", stderr); exit(1) }
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        do { try settings.load() }
        catch { NSAlert(error: error).runModal() }
        let delegate = TabbyMark(settings: settings)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenu()
        let resources = Bundle.main.resourceURL!.appendingPathComponent("Web")
        let window = EditorWindow(session: session, resources: resources)
        editor = window
        window.window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if !pending.isEmpty {
            if !pending.contains(where: { $0.hasDirectoryPath }) {
                session.restoreFolder()
            }
            open(pending)
        }
        else { session.restore(); window.load() }
        if Self.checkLaunch { verifyLaunch(remaining: 75) }
    }

    // Exercise the real signed bundle, including Bundle.main and the native menu.
    private func verifyLaunch(remaining: Int, checkingShortcut: Bool = false) {
        let check = """
        Boolean(window.tabbymark && document.querySelector('.cm-content[contenteditable=true]') &&
          document.querySelector('#title')?.textContent && document.querySelector('#themes')?.options.length)
        """
        let query = checkingShortcut ? "Boolean(document.querySelector('#quick[open] input:focus'))" : check
        editor?.web.evaluateJavaScript(query) { [weak self] result, error in
            guard let self else { return }
            if result as? Bool == true {
                if !checkingShortcut {
                    guard let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                        timestamp: 0, windowNumber: self.editor?.window.windowNumber ?? 0, context: nil,
                        characters: "k", charactersIgnoringModifiers: "k", isARepeat: false, keyCode: 40),
                        NSApp.mainMenu?.performKeyEquivalent(with: key) == true else {
                        fputs("Missing Quick Open shortcut\n", stderr)
                        exit(1)
                    }
                    self.verifyLaunch(remaining: 75, checkingShortcut: true)
                    return
                }
                self.editor?.command("start")
                self.editor?.beginExport()
                self.verifyExportClose(remaining: 75)
                return
            }
            if remaining == 0 {
                fputs("No editor at \(self.editor?.web.url?.path ?? "unknown") \(String(describing: error))\n", stderr)
                exit(1)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                self.verifyLaunch(remaining: remaining - 1, checkingShortcut: checkingShortcut)
            }
        }
    }

    private func verifyExportClose(remaining: Int) {
        guard let editor else { exit(1) }
        let export = NSApp.windows.first { $0.delegate is ExportWindow && $0.isVisible }
        if let export, let web = export.contentView as? WKWebView {
            web.evaluateJavaScript("document.querySelector('#export-status')?.textContent?.startsWith('已载入')") { [weak self] ready, _ in
                guard let self else { return }
                if ready as? Bool == true {
                    guard let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                        timestamp: 0, windowNumber: export.windowNumber, context: nil,
                        characters: "w", charactersIgnoringModifiers: "w", isARepeat: false, keyCode: 13),
                        NSApp.mainMenu?.performKeyEquivalent(with: key) == true else {
                        fputs("Missing export window Command-W routing\n", stderr)
                        exit(1)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        guard !export.isVisible, editor.window.isVisible, !editor.closed else {
                            fputs("Command-W closed or hid the editor instead of the export window\n", stderr)
                            exit(1)
                        }
                        print("TabbyMark.app editor, Command-K and export Command-W ready")
                        exit(0)
                    }
                    return
                }
                self.verifyExportClose(remaining: remaining - 1)
            }
            return
        }
        guard remaining > 0 else {
            fputs("Export window did not become ready for Command-W test\n", stderr)
            exit(1)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.verifyExportClose(remaining: remaining - 1) }
    }

    func application(_ sender: NSApplication, open urls: [URL]) {
        if editor == nil { pending += urls } else { open(urls) }
    }

    private func open(_ urls: [URL]) {
        for url in urls where LocalFiles.permitted(url) {
            do { try session.open(url, folder: url.hasDirectoryPath) }
            catch { NSAlert(error: error).runModal() }
        }
        if editor?.web.url == nil { editor?.load() }
        else { editor?.command("start") }
        editor?.window.makeKeyAndOrderFront(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if editor?.hasBusyExport == true {
            let alert = NSAlert()
            alert.messageText = "正在导出"
            alert.informativeText = "请等待当前导出完成后再退出。"
            alert.runModal()
            return .terminateCancel
        }
        if editor?.closed == true { return .terminateNow }
        if session.mayLeave() { return .terminateNow }
        editor?.command("start")
        return .terminateCancel
    }

    @objc private func command(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? String else { return }
        if let export = NSApp.keyWindow?.delegate as? ExportWindow {
            if action == "closeTab" { export.window.performClose(nil) }
            return
        }
        editor?.command(action)
    }

    @objc private func exportArticle(_ sender: NSMenuItem) {
        guard !(NSApp.keyWindow?.delegate is ExportWindow) else { return }
        editor?.beginExport()
    }

    private static let metadata = Bundle.main.infoDictionary ?? [:]
    private static let revision = metadata["TabbyMarkRevision"] as? String ?? "local"
    private static let channel = metadata["TabbyMarkChannel"] as? String == "release" ? "正式版" : "开发版"

    private static var versionInfo: String {
        let version = metadata["CFBundleShortVersionString"] as? String ?? "?"
        let build = metadata["CFBundleVersion"] as? String ?? "?"
        let system = ProcessInfo.processInfo.operatingSystemVersion
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "x86_64"
        #endif
        return """
        TabbyMark \(version) (\(build)) · \(channel)
        macOS \(system.majorVersion).\(system.minorVersion).\(system.patchVersion) · \(arch)
        Git \(revision)
        """
    }

    @objc private func copyVersionInfo(_ sender: NSMenuItem) {
        let clipboard = NSPasteboard.general
        clipboard.clearContents()
        clipboard.setString(Self.versionInfo, forType: .string)
    }

    @objc private func about(_ sender: NSMenuItem) {
        let shortRevision = Self.revision.prefix(12) + (Self.revision.hasSuffix("-dirty") ? " · 有本地修改" : "")
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "TabbyMark · " + Self.channel,
            .credits: NSAttributedString(string: "Git " + shortRevision),
        ])
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let options = session.mono
        let theme = session.settings.values["theme"] as? String ?? "classic"
        let autoSave = session.settings.autoSaveMode
        for item in menu.items {
            guard let action = item.representedObject as? String else { continue }
            if action.hasPrefix("autoSave:") {
                item.state = autoSave == String(action.dropFirst("autoSave:".count)) ? .on : .off
                continue
            }
            let appearance = options["appearance"] as? String ?? "monoSystem"
            if action == "useMonospace" { item.state = theme == "monospace" ? .on : .off }
            else { item.state = (appearance == action || options[action] as? Bool == true) ? .on : .off }
        }
    }

    private func setupMenu() {
        let bar = NSMenu()
        func menu(_ name: String) -> NSMenu {
            let item = bar.addItem(withTitle: name, action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: name)
            item.submenu = submenu
            return submenu
        }
        func add(_ menu: NSMenu, _ title: String, _ key: String, _ action: String, shift: Bool = false) {
            let item = menu.addItem(withTitle: title, action: #selector(command(_:)), keyEquivalent: key)
            item.representedObject = action
            item.target = self
            if shift { item.keyEquivalentModifierMask = [.command, .shift] }
        }
        let app = menu("TabbyMark")
        app.addItem(withTitle: "关于 TabbyMark", action: #selector(about(_:)), keyEquivalent: "").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "隐藏 TabbyMark", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "退出 TabbyMark", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = menu("文件")
        add(file, "新建文稿", "n", "new")
        add(file, "快速打开…", "k", "quickOpen")
        add(file, "打开文稿…", "o", "open")
        add(file, "打开文件夹…", "o", "folder", shift: true)
        add(file, "最近打开的文件夹", "", "recent")
        file.addItem(.separator())
        add(file, "保存", "s", "save")
        add(file, "另存为…", "s", "saveAs", shift: true)
        let autoSaveMenu = NSMenu(title: "自动保存")
        autoSaveMenu.delegate = self
        file.addItem(withTitle: autoSaveMenu.title, action: nil, keyEquivalent: "").submenu = autoSaveMenu
        add(autoSaveMenu, "关闭（手动保存）", "", "autoSave:off")
        add(autoSaveMenu, "切换标签或失焦时", "", "autoSave:onSwitch")
        add(autoSaveMenu, "停顿 2 秒后（默认）", "", "autoSave:onChange")
        let export = file.addItem(withTitle: "导出当前文稿…", action: #selector(exportArticle(_:)), keyEquivalent: "")
        export.target = self
        add(file, "关闭当前文稿", "w", "closeTab")
        let edit = menu("编辑")
        add(edit, "撤销", "z", "undo")
        add(edit, "重做", "z", "redo", shift: true)
        edit.addItem(.separator())
        for (title, key, selector) in [("剪切","x","cut:"), ("复制","c","copy:"), ("粘贴","v","paste:"), ("全选","a","selectAll:")] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(selector), keyEquivalent: key)
        }
        add(edit, "查找与替换", "f", "find")
        edit.addItem(.separator())
        add(edit, "加粗", "b", "bold")
        add(edit, "斜体", "i", "italic")
        edit.addItem(.separator())
        add(edit, "插入图片…", "i", "insertImage", shift: true)
        let view = menu("显示")
        add(view, "写作", "1", "write")
        add(view, "源码", "2", "source")
        add(view, "阅读", "3", "read")
        view.addItem(.separator())
        add(view, "显示或隐藏目录", "\\", "sidebar")
        add(view, "刷新目录", "r", "refresh")
        view.addItem(.separator())
        let mono = NSMenu(title: "等宽排版主题")
        mono.delegate = self
        view.addItem(withTitle: mono.title, action: nil, keyEquivalent: "").submenu = mono
        add(mono, "使用 The Monospace Web", "", "useMonospace")
        mono.addItem(.separator())
        add(mono, "跟随系统", "", "monoSystem")
        add(mono, "浅色", "", "monoLight")
        add(mono, "深色", "", "monoDark")
        mono.addItem(.separator())
        add(mono, "阅读时显示目录", "", "monoContents")
        add(mono, "代码高亮", "", "monoHighlight")
        add(view, "导入主题…", "", "importTheme")
        add(view, "打开主题文件夹", "", "themesFolder")
        add(view, "重新加载主题", "", "reloadThemes")
        add(view, "调整当前主题…", "", "adjustTheme")
        let window = menu("窗口")
        window.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        add(window, "下一个标签", "\t", "nextTab")
        window.items.last?.keyEquivalentModifierMask = .control
        add(window, "上一个标签", "\t", "previousTab")
        window.items.last?.keyEquivalentModifierMask = [.control, .shift]
        NSApp.windowsMenu = window
        let help = menu("帮助")
        help.addItem(withTitle: "复制版本信息", action: #selector(copyVersionInfo(_:)), keyEquivalent: "").target = self
        add(help, "打开试写示例", "", "sample")
        NSApp.mainMenu = bar
    }
}
