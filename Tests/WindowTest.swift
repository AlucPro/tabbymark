import AppKit
import WebKit

@main @MainActor struct WindowTest {
    static let started = ProcessInfo.processInfo.systemUptime
    static func elapsed() -> Int { Int((ProcessInfo.processInfo.systemUptime - started) * 1000) }

    static func main() {
        _ = started
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                try await run()
                print("WebKit editor passed.")
                exit(0)
            } catch {
                fputs("Window test failed: \(error)\n", stderr)
                exit(1)
            }
        }
        app.run()
    }

    static func run() async throws {
        let manager = FileManager.default
        let home = manager.temporaryDirectory.appendingPathComponent("TabbyMark-\(UUID().uuidString)", isDirectory: true)
        let folder = home.appendingPathComponent("随笔", isDirectory: true)
        let sub = folder.appendingPathComponent("旅行笔记", isDirectory: true)
        try manager.createDirectory(at: sub, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: home) }
        let file = sub.appendingPathComponent("山风经过书页.md")
        let sample = try String(contentsOfFile: "Editor/sample.md", encoding: .utf8)
        try sample.write(to: file, atomically: true, encoding: .utf8)
        try "Second".write(to: folder.appendingPathComponent("阅读清单.md"), atomically: true, encoding: .utf8)
        try "Third".write(to: sub.appendingPathComponent("下次出发.md"), atomically: true, encoding: .utf8)
        let archive = folder.appendingPathComponent("存档/旧稿", isDirectory: true)
        try manager.createDirectory(at: archive, withIntermediateDirectories: true)
        let archived = archive.appendingPathComponent("山风经过书页.md")
        try "Archived".write(to: archived, atomically: true, encoding: .utf8)
        try "Ignore".write(to: archive.appendingPathComponent(".山风.md"), atomically: true, encoding: .utf8)
        try "Ignore".write(to: archive.appendingPathComponent("山风.txt"), atomically: true, encoding: .utf8)
        try manager.createSymbolicLink(at: archive.appendingPathComponent("山风链接.md"), withDestinationURL: file)
        let settings = Settings(home: home)
        try settings.load()
        // Legacy manual-save & multi-tab dirty-state assertions run with auto-save off.
        try settings.update(["autoSave": "off"])
        let theme = ##"{"version":1,"name":"墨绿","tokens":{"ink":"#234527","paper":"#f9fff9","codeHighlight":"off","latin":"url(https://example.invalid)","enSize":"999px"}}"##
        try theme.write(to: settings.themes.appendingPathComponent("forest.json"), atomically: true, encoding: .utf8)
        try "invalid".write(to: settings.themes.appendingPathComponent("broken.json"), atomically: true, encoding: .utf8)
        try settings.remember(folder: folder, file: file)
        let session = Session(settings: settings)
        session.restore()
        let bundle = URL(fileURLWithPath: manager.currentDirectoryPath, isDirectory: true)
            .appendingPathComponent("dist/TabbyMark.app", isDirectory: true)
        let resources = URL(string: "Contents/Resources/Web/", relativeTo: bundle)!
        let editor = EditorWindow(session: session, resources: resources)
        let web = editor.web
        let script = """
        window.issues = [];
        window.addEventListener('error', e => issues.push(String(e.message) + ' @' + e.lineno + ':' + e.colno));
        window.addEventListener('unhandledrejection', e => issues.push(String(e.reason)));
        window.addEventListener('securitypolicyviolation', e => issues.push('CSP: ' + e.violatedDirective));
        """
        web.configuration.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        editor.window.setContentSize(NSSize(width: 1140, height: 780))
        editor.window.orderBack(nil)
        print("Window created in \(elapsed()) ms")
        editor.load()

        func js(_ source: String) async throws -> Any? {
            try await web.callAsyncJavaScript(source, arguments: [:], in: nil, contentWorld: .page)
        }
        func verify(_ expression: String) async throws {
            let status = try await js("return Boolean(" + expression + ")") as? Bool
            if status != true {
                let detail = try await js("const i=document.querySelector('.inline-image img'),w=document.querySelector('#writing .cm-content'),r=document.querySelector('#reading');return [window.oldScroll, document.querySelector('.cm-scroller')?.scrollTop, document.hasFocus(), document.activeElement?.className, window.issues, document.body?.innerText.slice(0,500), window.innerWidth, document.querySelector('#reading main')?.clientWidth, document.querySelector('#reading main')?.scrollWidth, getComputedStyle(document.querySelector('#body')).fontSize, i?.getBoundingClientRect().width, i?.getBoundingClientRect().height, i?.naturalWidth, i?.naturalHeight, i&&getComputedStyle(i).maxHeight, i&&getComputedStyle(i).paddingBottom, i?.style.getPropertyValue('--mono-pad'), getComputedStyle(w).lineHeight,document.documentElement.dataset.theme,r.offsetWidth,w.offsetWidth,w.querySelectorAll('img').length,w.contains(i),document.querySelector('#workspace')?.className,getComputedStyle(document.querySelector('[data-mode=write]')).textDecorationLine]")
                throw EditorError("Failed: \(expression) \(String(describing: detail))")
            }
        }
        func wait(_ expression: String) async throws {
            for _ in 0..<160 {
                if let value = try? await js("return !!(" + expression + ")") as? Bool, value == true { return }
                try await Task.sleep(nanoseconds: 30_000_000)
            }
            try await verify(expression)
        }
        func settleLayout() async throws {
            _ = try await js("await document.fonts.ready; return true")
            var previous: String?
            var stable = 0
            for _ in 0..<120 {
                let current = try await js("return JSON.stringify([document.fonts.status, window.innerWidth, window.innerHeight, document.querySelector('#reading main')?.clientWidth, document.querySelector('#reading main')?.scrollWidth, document.querySelector('#body')?.getBoundingClientRect().width, getComputedStyle(document.querySelector('#body')).fontSize])") as? String
                if current == previous { stable += 1 } else { stable = 0 }
                if stable >= 3 { return }
                previous = current
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            throw EditorError("Layout did not stabilize: \(String(describing: previous))")
        }
        func snapshot(_ filename: String) async throws {
            _ = try await js("await document.fonts.ready; await new Promise(r => setTimeout(r, 150)); return true")
            let image = try await web.takeSnapshot(configuration: nil)
            guard let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data) else {
                throw EditorError("Snapshot failed")
            }
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: ".local/\(filename).png"))
        }
        try await wait("document.querySelector('.cm-content[contenteditable=true] .md-h1')")
        print("Editable document detected in \(elapsed()) ms")
        try await wait("document.querySelector('.current')")
        try await verify("document.querySelector('.md-bold') && document.querySelector('.rendered table') && document.querySelector('.rendered pre')")
        try await verify("document.querySelector('.current').textContent.includes('山风')")
        try await verify("document.querySelector('.cm-content').innerText.indexOf('**') === -1")
        try await verify("!document.querySelector('#title').hidden && document.querySelector('#tabs').hidden")
        _ = try await js("document.querySelector('#adjustTheme').focus(); await tabbymark.command('adjustTheme'); return true")
        try await wait("document.querySelector('#theme-panel').matches(':modal')")
        _ = try await js("document.querySelector('#theme-done').click(); return true")
        try await wait("!document.querySelector('#theme-panel').open")
        try await verify("document.activeElement === document.querySelector('#adjustTheme')")
        try await snapshot("write")
        // compare rendered, active, source and reading views on the same bytes.
        editor.window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        editor.window.makeFirstResponder(web)
        let codeFile = folder.appendingPathComponent("旅程记录.md")
        let scriptCode = """
        // 每天留一点时间，记下路上的风景
        const minutes = 15
        function note(place) {
          return `<em>${place}</em> · ${minutes} 分钟`
        }
        note("山间小路")
        """
        let codeSample = """
        # 旅程记录

        在 `note` 里写下地点和停留时间。

        ~~~js
        \(scriptCode)
        ~~~

        ```python
        # 把沿途的地点依次列出来
        for index, place in enumerate(["松林", "山谷"], 1):
            print(index, place)
        ```
        """
        try codeSample.write(to: codeFile, atomically: true, encoding: .utf8)
        _ = try await js("await tabbymark.command('leaf', {path:'旅程记录.md'}); return true")
        try await wait("document.querySelector('.rendered pre[data-language=js] .tok-keyword') && document.querySelector('.rendered pre[data-language=python] .tok-comment')")
        _ = try await js("""
        window.palette = root => ['keyword','comment','string','number'].map(style =>
          getComputedStyle(document.querySelector(root + ' .tok-' + style)).color).join('|')
        window.lightCode = palette('.rendered pre')
        return true
        """)
        try await verify("new Set(lightCode.split('|')).size === 4 && !document.querySelector('.rendered pre em, .md-code .tok-keyword')")
        try await snapshot("code-light")
        _ = try await js("await tabbymark.command('source'); return true")
        try await wait("document.querySelectorAll('#writing.source .tok-comment').length === 2")
        _ = try await js("await tabbymark.command('write'); return true")
        try await wait("document.querySelectorAll('.rendered .tok-comment').length === 2")
        _ = try await js("document.querySelector('.rendered pre').dispatchEvent(new MouseEvent('mousedown', {bubbles:true})); return true")
        try await wait("document.querySelector('.md-fence .tok-keyword')")
        try await verify("palette('.md-fence') === lightCode")
        editor.window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        editor.window.makeFirstResponder(web)
        _ = try await js("""
        const label = document.querySelector('.md-fence').firstChild
        getSelection().removeAllRanges()
        getSelection().setBaseAndExtent(label, 3, label, 5)
        return true
        """)
        try await Task.sleep(nanoseconds: 100_000_000)
        try await verify("getSelection().toString() === 'js'")
        _ = try await js("return document.execCommand('insertText', false, 'text')")
        try await wait("document.querySelector('.md-fence')?.textContent === '~~~text' && !document.querySelector('.md-fence .tok-keyword')")
        _ = try await js("await tabbymark.command('undo'); return true")
        try await wait("document.querySelector('.md-fence .tok-keyword')")
        guard !session.dirty, session.draft == codeSample else {
            let current = session.draft
            throw EditorError("language undo changed source (dirty=\(session.dirty), expectedBytes=\(codeSample.utf8.count), actualBytes=\(current.utf8.count), actualTail=\(String(current.suffix(100))))")
        }
        _ = try await js("await tabbymark.command('source'); return true")
        try await wait("document.querySelector('#writing.source .tok-keyword')")
        try await verify("palette('#writing.source') === lightCode")
        _ = try await js("document.querySelector('#themes').value='night'; await tabbymark.command('theme'); window.darkCode = palette('#writing.source'); await tabbymark.command('read'); return true")
        try await verify("palette('#body pre') === darkCode && darkCode !== lightCode && !document.querySelector('#body pre em')")
        try await snapshot("code-dark")
        let copyText = try await js("""
        const range = document.createRange()
        range.selectNodeContents(document.querySelector('#body pre code'))
        getSelection().removeAllRanges()
        getSelection().addRange(range)
        const result = getSelection().toString()
        getSelection().removeAllRanges()
        return result
        """) as? String
        guard copyText == scriptCode + "\n" else { throw EditorError("code selection changed text: \(String(describing: copyText))") }
        _ = try await js("document.querySelector('#themes').value='user:forest.json'; await tabbymark.command('theme'); return true")
        try await verify("new Set(palette('#body pre').split('|')).size === 1")
        _ = try await js("""
        document.querySelector('#themes').value='classic'
        await tabbymark.command('theme')
        await tabbymark.command('write')
        const number = document.querySelector('.md-fence .tok-number').firstChild
        getSelection().setBaseAndExtent(number, 0, number, 2)
        return true
        """)
        try await Task.sleep(nanoseconds: 100_000_000)
        try await verify("getSelection().toString() === '15'")
        _ = try await js("return document.execCommand('insertText', false, '30')")
        try await wait("document.querySelector('.md-fence .tok-number')?.textContent === '30'")
        _ = try await js("await tabbymark.command('save'); return true")
        guard try Data(contentsOf: codeFile) == Data(codeSample.replacingOccurrences(of: "15", with: "30").utf8) else {
            throw EditorError("saving highlighted code changed unrelated bytes")
        }
        _ = try await js("await tabbymark.command('closeTab'); return true")
        try await wait("document.querySelector('.current')")
        let firstID = session.id
        _ = try await js("""
        window.quickQuery = text => {
            const input = document.querySelector('#quick input')
            input.value = text
            input.dispatchEvent(new Event('input'))
        }
        window.quickKey = (key, isComposing = false) => document.querySelector('#quick input')
            .dispatchEvent(new KeyboardEvent('keydown', { key, isComposing, bubbles:true, cancelable:true }))
        await tabbymark.command('quickOpen')
        quickQuery('山风')
        return true
        """)
        try await wait("document.querySelector('#quick [role=status]').textContent === '3 篇'")
        try await verify("document.querySelector('#matches [aria-selected=true]').title === '旅行笔记/山风经过书页.md'")
        _ = try await js("quickKey('ArrowDown'); quickKey('Enter', true); return true")
        try await verify("document.querySelector('#quick').open && document.querySelector('#matches [aria-selected=true]').title === '存档/旧稿/山风经过书页.md'")
        try await snapshot("quick-open")
        _ = try await js("quickKey('Escape'); return true")
        try await verify("!document.querySelector('#quick').open && document.activeElement.matches('.cm-content')")
        _ = try await js("await tabbymark.command('quickOpen'); quickQuery('存档/旧稿'); quickKey('Enter'); return true")
        try await wait("document.querySelector('.cm-content').textContent === 'Archived'")
        _ = try await js("await tabbymark.command('quickOpen'); quickQuery('旅行山书'); quickKey('Enter'); return true")
        try await wait("document.querySelector('.md-h1')")
        try await wait("document.querySelector('.current')")
        // duplicate names, independent selection/history, and cancellation across tabs.
        guard session.id == firstID, session.count == 2 else { throw EditorError("duplicate tab") }
        try await verify("document.querySelectorAll('#tabs .tab').length === 2 && document.querySelector('#tabs').textContent.includes('旧稿') && document.querySelector('#tabs').textContent.includes('旅行笔记')")
        try Data([1]).write(to: sub.appendingPathComponent("图.jpg"))
        try Data([2]).write(to: archive.appendingPathComponent("图.jpg"))
        _ = try await js("""
        document.querySelector('.cm-content').focus()
        document.execCommand('insertText', false, '# 序言\\n\\n')
        return true
        """)
        try await wait("document.querySelector('#tabs .active.dirty')")
        _ = try await js("""
        window.positionA = document.querySelector('#position').textContent
        await tabbymark.command('nextTab')
        await tabbymark.command('source')
        document.execCommand('insertText', false, '乙')
        return true
        """)
        let secondID = session.id
        do {
            try session.validateDestination(file, for: secondID)
            throw EditorError("allowed Save As over another tab")
        } catch let error as EditorError where error.message.contains("其他标签") {}
        try await wait("document.querySelectorAll('#tabs .dirty').length === 2")
        guard try session.image(for: URL(string: "tabbymark-image://\(firstID)/图.jpg")!).0 == Data([1]),
              try session.image(for: URL(string: "tabbymark-image://\(secondID)/图.jpg")!).0 == Data([2]) else {
            throw EditorError("image crossed tab boundary")
        }
        RunLoop.main.add(Timer(timeInterval: 0.25, repeats: false) { _ in
            NSApp.stopModal(withCode: .alertSecondButtonReturn)
        }, forMode: .modalPanel)
        guard !editor.windowShouldClose(editor.window), session.count == 2, session.dirty else { throw EditorError("cancel window") }
        try await Task.sleep(nanoseconds: 120_000_000)
        _ = try await js("await tabbymark.command('previousTab'); return true")
        try await verify("document.querySelector('#position').textContent === positionA && !document.querySelector('#writing').classList.contains('source')")
        try await snapshot("tabs")
        editor.window.setContentSize(NSSize(width: 690, height: 540))
        try await wait("document.querySelector('#more-tabs')")
        _ = try await js("document.querySelector('#more-tabs').click(); return true")
        try await snapshot("tabs-narrow")
        _ = try await js("document.querySelector('#overflow .tab-name').click(); return true")
        try await wait("document.querySelector('#writing.source')")
        _ = try await js("await tabbymark.command('previousTab'); return true")
        editor.window.setContentSize(NSSize(width: 1140, height: 780))
        _ = try await js("await tabbymark.command('undo'); await tabbymark.command('nextTab'); return true")
        try await verify("document.querySelector('#writing.source') && document.querySelector('.cm-content').textContent.includes('乙')")
        _ = try await js("await tabbymark.command('undo'); await tabbymark.command('previousTab'); return true")
        guard !session.hasChanges, session.draft == sample else { throw EditorError("cross-tab undo") }
        _ = try await js("await tabbymark.command('read'); await tabbymark.command('nextTab'); await tabbymark.command('previousTab'); return true")
        try await verify("!document.querySelector('#reading').hidden && document.querySelector('#body h1')")
        _ = try await js("await tabbymark.command('write'); return true")
        try await wait("document.querySelector('.current')")
        // Exercise the sidebar in WebKit, with the Trash boundary confined to the fixture.
        _ = try await js("""
        window.rowFor = path => [...document.querySelectorAll('.entry')].find(row => row.dataset.path === path)
        window.contextFor = path => {
            const row = path ? rowFor(path) : document.querySelector('#tree')
            if (!row) throw new Error("missing row " + path + document.querySelector("#tree").innerText)
            row.dispatchEvent(new MouseEvent('contextmenu', { bubbles:true, cancelable:true,
                clientX:204, clientY:row.getBoundingClientRect().top + 15 }))
        }
        window.editName = (path, name, key='Enter') => {
            contextFor(path)
            document.querySelector('#file-menu button').click()
            const input = document.querySelector('.filename')
            input.value = name
            input.dispatchEvent(new KeyboardEvent('keydown', { key, bubbles:true }))
        }
        const keyboardTarget = rowFor('旅行笔记/下次出发.md')
        keyboardTarget.focus()
        keyboardTarget.dispatchEvent(new KeyboardEvent('keydown', { key:'F10', shiftKey:true, bubbles:true, cancelable:true }))
        return true
        """)
        try await verify("document.querySelector('#file-menu:popover-open') && document.activeElement === document.querySelector('#file-menu button')")
        _ = try await js("document.dispatchEvent(new KeyboardEvent('keydown', {key:'Escape', bubbles:true, cancelable:true})); return true")
        try await verify("!document.querySelector('#file-menu:popover-open') && document.activeElement === window.rowFor('旅行笔记/下次出发.md')")
        _ = try await js("document.querySelector('#file-actions').click(); return true")
        try await verify("document.querySelector('#file-menu:popover-open')")
        _ = try await js("document.dispatchEvent(new KeyboardEvent('keydown', {key:'Escape', bubbles:true, cancelable:true})); return true")
        _ = try await js("""
        editName('', '取消新建', 'Escape')
        contextFor('旅行笔记/下次出发.md')
        return true
        """)
        try await verify("document.querySelector('#file-menu:popover-open') && document.querySelectorAll('#file-menu button').length === 2")
        try await snapshot("sidebar")
        _ = try await js("document.querySelector('#file-menu button').click(); return true")
        try await wait("document.activeElement.matches('.filename') && document.activeElement.selectionEnd === 4")
        _ = try await js("document.activeElement.blur(); editName('旅行笔记', '旅途随想'); return true")
        try await wait("rowFor('旅行笔记/旅途随想.md')?.matches('.current')")
        guard !manager.fileExists(atPath: folder.appendingPathComponent("取消新建.md").path) else { throw EditorError("Esc created file") }
        let beforeRename = session.id
        _ = try await js("document.querySelector('.cm-content').focus(); document.execCommand('insertText', false, '草稿'); return true")
        try await wait("document.querySelector('#saved').textContent === '未保存'")
        _ = try await js("window.cursorBefore = document.querySelector('#position').textContent; editName('旅行笔记/下次出发.md','下次再出发'); return true")
        try await wait("rowFor('旅行笔记/下次再出发.md')")
        guard session.id == beforeRename, session.dirty, session.draft == "草稿" else { throw EditorError("editing B disturbed A") }
        _ = try await js("editName('旅行笔记/旅途随想.md','旅途新稿'); return true")
        try await wait("rowFor('旅行笔记/旅途新稿.md')?.matches('.current')")
        try await verify("document.querySelector('#position').textContent === cursorBefore && document.querySelector('#title').textContent === '旅途新稿.md'")
        guard session.id == beforeRename, session.dirty, editor.window.title.contains("旅途新稿") else { throw EditorError("rename lost draft") }
        _ = try await js("await tabbymark.command('undo'); return true")
        try await wait("document.querySelector('#saved').textContent === '已保存'")
        _ = try await js("await tabbymark.command('redo'); await tabbymark.command('save'); await tabbymark.command('quickOpen'); quickQuery('旅途'); return true")
        try await wait("document.querySelector('#quick [role=status]').textContent === '1 篇'")
        try await verify("document.querySelector('#matches [aria-selected=true]').title === '旅行笔记/旅途新稿.md'")
        let renamedSession = Session(settings: settings)
        renamedSession.restore()
        guard renamedSession.draft == "草稿", renamedSession.document.url?.lastPathComponent == "旅途新稿.md" else {
            throw EditorError("restore after rename: draft=\(renamedSession.draft.debugDescription) url=\(String(describing: renamedSession.document.url?.path)) lastFile=\(String(describing: settings.values["lastFile"]))")
        }
        _ = try await js("quickKey('Escape'); document.querySelector('.cm-content').focus(); document.execCommand('insertText', false, '修改'); return true")
        try await wait("document.querySelector('#saved').textContent === '未保存'")
        let pending = session.draft
        func respond(_ response: NSApplication.ModalResponse, after delay: Double = 0.25) {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { NSApp.stopModal(withCode: response) }
        }
        _ = try await js("await tabbymark.command('create', {path:'', name:'新标签'}); await tabbymark.command('closeTab'); return true")
        guard session.id == beforeRename, session.dirty, session.draft == pending else { throw EditorError("create lost original tab") }
        try await wait("rowFor('旅行笔记/下次再出发.md')")
        let changed = sub.appendingPathComponent("下次再出发.md")
        try "外部更新".write(to: changed, atomically: true, encoding: .utf8)
        _ = try await js("editName('旅行笔记/下次再出发.md','冲突'); return true")
        try await wait("document.querySelector('#notice').textContent.includes('磁盘上的文稿已更改')")
        guard try String(contentsOf: changed, encoding: .utf8) == "外部更新" else { throw EditorError("external edit lost") }
        let trash = home.appendingPathComponent("test-trash")
        session.moveToTrash = { _ in throw EditorError("模拟废纸篓不可用") }
        try await wait("rowFor('旅行笔记/下次再出发.md')")
        respond(.alertSecondButtonReturn)
        _ = try await js("contextFor('旅行笔记/下次再出发.md'); document.querySelector('#file-menu button:last-child').click(); return true")
        try await wait("document.querySelector('#notice').textContent.includes('模拟废纸篓不可用')")
        guard session.draft == pending, manager.fileExists(atPath: sub.appendingPathComponent("下次再出发.md").path) else { throw EditorError("trash failure") }
        session.moveToTrash = { try manager.moveItem(at: $0, to: trash) }
        let trashCurrent = """
        const row = document.querySelector('.current')
        await tabbymark.command('trash', {path:row.dataset.path, revision:row.dataset.revision})
        return true
        """
        try await wait("document.querySelector('.current')")
        respond(.alertSecondButtonReturn)
        _ = try await js(trashCurrent)
        guard session.dirty, session.draft == pending, !manager.fileExists(atPath: trash.path) else { throw EditorError("cancelled copy") }
        try await wait("document.querySelector('.current')")
        respond(.alertFirstButtonReturn)
        respond(.alertFirstButtonReturn, after: 0.6)
        _ = try await js(trashCurrent)
        try await wait("rowFor('旅行笔记/旅途新稿 副本.md') && rowFor('旅行笔记/旅途新稿.md')?.matches('.current')")
        guard session.dirty, session.draft == pending, !manager.fileExists(atPath: trash.path),
              try String(contentsOf: sub.appendingPathComponent("旅途新稿 副本.md"), encoding: .utf8) == pending else {
            throw EditorError("cancel after copy lost data")
        }
        respond(.alertFirstButtonReturn)
        respond(.alertSecondButtonReturn, after: 0.6)
        _ = try await js(trashCurrent)
        try await wait("rowFor('旅行笔记/旅途新稿 副本 2.md') && !rowFor('旅行笔记/旅途新稿.md')")
        guard try String(contentsOf: trash, encoding: .utf8) == "草稿",
              try String(contentsOf: sub.appendingPathComponent("旅途新稿 副本 2.md"), encoding: .utf8) == pending,
              session.id == secondID, !session.dirty, session.draft == "Archived" else { throw EditorError("trash or backup contents") }
        _ = try await js("await tabbymark.command('leaf', {path:'旅行笔记/山风经过书页.md'}); return true")
        try await wait("document.querySelector('.rendered table')")
        _ = try await js("document.querySelector('.rendered table').dispatchEvent(new MouseEvent('mousedown', { bubbles:true })); return true")
        try await verify("document.querySelector('.md-table') && !document.querySelector('.rendered table') && !document.querySelector('.md-h1').textContent.includes('#')")
        _ = try await js("""
        document.querySelector('.cm-content').dispatchEvent(new KeyboardEvent('keydown',
          { key: 'ArrowUp', code: 'ArrowUp', metaKey: true, bubbles: true, cancelable: true }))
        return true
        """)
        try await wait("document.querySelector('.rendered table')")
        try await verify("document.fonts.check('300 18px \"App WenKai\"', '风') && document.fonts.check('300 16px \"App Mono\"', 'ABC')")
        try await verify("Array.from(document.fonts).some(face => face.family.includes('WenKai') && face.status === 'loaded')")
        try await verify("document.querySelector('.rendered tbody').getBoundingClientRect().top - document.querySelector('.rendered thead').getBoundingClientRect().bottom < 1")
        try await verify("document.querySelectorAll('#themes option').length === 5")
        _ = try await js("document.querySelector('#themes').value='user:forest.json'; await tabbymark.command('theme'); return true")
        try await verify("getComputedStyle(document.body).color === 'rgb(35, 69, 39)' && !document.documentElement.style.getPropertyValue('--latin') && !document.documentElement.style.getPropertyValue('--en-size')")
        _ = try await js("document.querySelector('#themes').value='night'; await tabbymark.command('theme'); return true")
        guard editor.window.appearance?.name == .darkAqua else { throw EditorError("native title bar remained light") }
        try await snapshot("night")
        _ = try await js("await tabbymark.command('source'); return true")
        try await verify("document.querySelector('.cm-content').textContent.includes('**') && !document.querySelector('.rendered')")
        try await snapshot("source")
        _ = try await js("await tabbymark.command('read'); return true")
        try await verify("document.querySelector('#body h1').textContent === '山风经过书页' && !!document.querySelector('#body table')")
        _ = try await js("document.querySelector('#themes').value='paper'; await tabbymark.command('theme'); return true")
        try await verify("document.documentElement.dataset.theme === 'paper'")
        try await snapshot("paper")
        guard !session.dirty && session.draft == sample else { throw EditorError("switching mode changed source") }
        _ = try await js("await tabbymark.command('write'); document.querySelector('.cm-content').focus(); return document.execCommand('insertText', false, '测试 ')")
        try await Task.sleep(nanoseconds: 150_000_000)
        guard session.dirty && session.draft.contains("测试 ") else { throw EditorError("WebKit input not received by native shell") }
        _ = try await js("await tabbymark.command('source'); await tabbymark.command('write'); await tabbymark.command('undo'); return true")
        try await Task.sleep(nanoseconds: 150_000_000)
        guard !session.dirty && session.draft == sample else { throw EditorError("undo failed after mode switch") }
        _ = try await js("await tabbymark.command('redo'); await tabbymark.command('save'); return true")
        guard try !session.dirty && (String(contentsOf: file, encoding: .utf8)).contains("测试 ") else { throw EditorError("save failed") }
        _ = try await js("await tabbymark.command('leaf', { path: '阅读清单.md' }); return true")
        try await verify("document.querySelector('.cm-content').textContent === 'Second'")
        let afterRestart = Settings(home: home)
        try afterRestart.load()
        let restored = Session(settings: afterRestart)
        restored.restore()
        guard restored.draft == "Second", afterRestart.values["theme"] as? String == "paper" else {
            throw EditorError("restore failed")
        }
        try manager.copyItem(at: URL(fileURLWithPath: "Tests/fixtures/icon_32x32.png"),
                             to: folder.appendingPathComponent("图 片.png"))
        let pictures = """
        # 照片

        ![图注](../图%20片.png)

        ![远程图片](https://example.invalid/a.jpg)

        <script>issues.push('unsafe')</script>

        ## 重复

        ## 重复
        """
        try pictures.write(to: sub.appendingPathComponent("图片.md"), atomically: true, encoding: .utf8)
        _ = try await js("await tabbymark.command('leaf', {path:'旅行笔记/图片.md'}); await tabbymark.command('read'); return true")
        try await wait("document.querySelector('#body img')?.naturalWidth === 32")
        try await verify("document.querySelectorAll('#body img').length === 1 && document.querySelector('#body figcaption').textContent === '图注' && !document.querySelector('#body script')")
        try await verify("document.querySelectorAll('#body h2')[1].id === 'article-重复-1'")
        editor.window.setContentSize(NSSize(width: 690, height: 540))
        _ = try await js("await tabbymark.command('write'); return true")
        try await snapshot("narrow")
        try await verify("document.querySelector('#more-tabs') && document.querySelector('#tabs .active') && document.querySelector('#tabs').offsetHeight <= 28")
        _ = try await js("document.querySelector('#more-tabs').click(); return true")
        try await verify("document.querySelector('#overflow:popover-open .tab')")
        _ = try await js("document.querySelector('#overflow').hidePopover(); return true")
        try await verify("document.querySelector('#workspace .bar').scrollWidth <= document.querySelector('#workspace .bar').clientWidth && document.querySelector('.cm-scroller').scrollWidth <= document.querySelector('.cm-scroller').clientWidth + 1")
        try await verify("!!document.querySelector('.inline-image img')")
        let long = String(repeating: sample, count: 350)
        try long.write(to: folder.appendingPathComponent("长文.md"), atomically: true, encoding: .utf8)
        _ = try await js("await tabbymark.command('leaf', {path:'长文.md'}); return true")
        try await wait("document.querySelector('.md-h1')")
        try await Task.sleep(nanoseconds: 350_000_000)
        _ = try await js("""
        const scroller = document.querySelector('.cm-scroller')
        scroller.scrollTop = 900
        return true
        """)
        try await wait("document.querySelector('.cm-scroller').scrollTop > 500")
        _ = try await js("""
        window.visibleLine = () => {
            const y = document.querySelector('.cm-scroller').getBoundingClientRect().top
            const line = [...document.querySelectorAll('.cm-line')].find(el => el.getBoundingClientRect().top >= y && el.innerText.trim())
            return [line.innerText, Math.round(line.getBoundingClientRect().top)]
        }
        window.oldLine = visibleLine()
        window.oldScroll = document.querySelector('.cm-scroller').scrollTop
        window.oldPosition = document.querySelector('#position').textContent
        await tabbymark.command('quickOpen')
        quickQuery('阅读')
        quickKey('Escape')
        return true
        """)
        try await Task.sleep(nanoseconds: 120_000_000)
        try await verify("document.querySelector('.cm-scroller').scrollTop === oldScroll && document.querySelector('#position').textContent === oldPosition")
        _ = try await js("await tabbymark.command('previousTab'); await tabbymark.command('nextTab'); return true")
        try await Task.sleep(nanoseconds: 150_000_000)
        try await verify("oldLine[0] === visibleLine()[0] && Math.abs(oldLine[1] - visibleLine()[1]) < 4")
        _ = try await js("document.querySelector('.cm-scroller').scrollTop = 0; return true")
        let durations = try await js("""
        const timings = [], waits = []
        for (let i=0; i<12; i++) {
            const start = performance.now()
            document.execCommand('insertText', false, '字')
            await Promise.resolve()
            const end = performance.now()
            timings.push(Math.round(end - start))
            await new Promise(r => setTimeout(r, 0))
            waits.push(Math.round(performance.now() - end))
        }
        return JSON.stringify({ visibility: document.visibilityState, timings, waits })
        """)
        print("100k characters – per edit and timer waits (ms):", durations ?? "")
        guard session.draft.count == long.count + 12 else { throw EditorError("large document input dropped") }
        _ = try await js("await tabbymark.command('save'); return true")
        guard try String(contentsOf: folder.appendingPathComponent("长文.md"), encoding: .utf8) == session.draft else {
            throw EditorError("large document save mismatch")
        }
        _ = try await js("await tabbymark.command('write'); await tabbymark.command('new'); return true")
        try await verify("document.querySelector('.cm-placeholder') && !document.querySelector('#sample').hidden && document.querySelector('#sample').textContent.includes('体验排版与导出')")
        try await snapshot("empty")
        _ = try await js("await tabbymark.command('sample'); return true")
        try await verify("document.querySelector('.md-h1').textContent === '山风经过书页'")
        guard session.dirty, session.document.url == nil, session.draft == sample else {
            throw EditorError("example did not open as an unsaved copy")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            NSApp.stopModal(withCode: .alertSecondButtonReturn)
        }
        _ = try await js("await tabbymark.command('closeTab'); return true")
        guard session.draft == sample, session.dirty else { throw EditorError("cancel lost the draft") }

        // a background WebKit window can have an activeElement without :focus-visible.
        editor.window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        editor.window.makeFirstResponder(web)
        try await Task.sleep(nanoseconds: 100_000_000)
        let writeHint = "getComputedStyle(document.querySelector('[data-mode=write]')).textDecorationLine"
        func verifyWritingFocus() async throws {
            try await wait("document.querySelector('#writing:not(.source) .cm-content:focus-visible') && \(writeHint) === 'underline'")
            try await verify("getComputedStyle(document.activeElement).outlineStyle === 'none'")
        }
        for theme in ["paper", "classic", "night"] {
            _ = try await js("""
            document.querySelector('#themes').value = '\(theme)'
            await tabbymark.command('theme')
            document.querySelector('.cm-scroller').scrollTop = 120
            return true
            """)
            try await verifyWritingFocus()
            try await verify("document.querySelector('.cm-scroller').scrollTop > 0")
            try await verify("getComputedStyle(document.querySelector('.md-quote')).borderLeftStyle === 'solid'")
            try await verify("getComputedStyle(document.querySelector('.rendered td')).borderLeftStyle === 'solid'")
        }
        _ = try await js("await tabbymark.command('source'); return true")
        try await verify("document.querySelector('#writing.source .cm-lineNumbers') && \(writeHint) === 'none'")
        _ = try await js("await tabbymark.command('read'); await tabbymark.command('write'); return true")
        try await verifyWritingFocus()
        _ = try await js("await tabbymark.command('quickOpen'); quickQuery('阅读清单'); return true")
        let sampleID = session.id
        _ = try await js("quickKey('Enter'); return true")
        try await wait("document.querySelector('.cm-content').textContent === 'Second'")
        _ = try await js("await tabbymark.command('selectTab', {target:'\(sampleID)'}); return true")
        for _ in 0..<40 where session.draft != sample {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        guard session.draft == sample, session.dirty, session.document.url == nil else {
            let actual = Array(session.draft.unicodeScalars)
            let expected = Array(sample.unicodeScalars)
            var mismatch = 0
            while mismatch < min(actual.count, expected.count) && actual[mismatch] == expected[mismatch] { mismatch += 1 }
            let actualContext = String(String.UnicodeScalarView(actual.dropFirst(max(0, mismatch - 8)).prefix(24)))
            let expectedContext = String(String.UnicodeScalarView(expected.dropFirst(max(0, mismatch - 8)).prefix(24)))
            throw EditorError("Quick Open draft mismatch at scalar \(mismatch) (\(session.draft.utf16.count)/\(sample.utf16.count), dirty=\(session.dirty), url=\(String(describing: session.document.url)), actual=\(actualContext.debugDescription), expected=\(expectedContext.debugDescription))")
        }
        try await verifyWritingFocus()
        try manager.removeItem(at: archived)
        _ = try await js("await tabbymark.command('quickOpen'); quickQuery('存档/旧稿/山风经过书页'); quickKey('Enter'); return true")
        try await wait("!document.querySelector('#notice').hidden")
        _ = try await js("await tabbymark.command('quickOpen'); await tabbymark.command('refresh'); quickQuery('存档/旧稿/山风经过书页'); return true")
        try await wait("document.querySelector('#quick [role=status]').textContent === '没有匹配的文稿'")
        _ = try await js("quickKey('Escape'); return true")
        _ = try await js("await tabbymark.command('find'); return true")
        try await wait("document.querySelector('.cm-search input:focus-visible')")
        try await verify("getComputedStyle(document.activeElement).outlineStyle === 'solid' && \(writeHint) === 'none'")
        guard session.draft == sample else { throw EditorError("focus changes edited the draft") }

        // The Monospace Web, aligned with upstream v0.1.5.
        for name in ["monospace-en", "monospace-zh", "monospace-meta"] {
            let fixture = try String(contentsOfFile: "Tests/fixtures/\(name).md", encoding: .utf8)
            try fixture.write(to: folder.appendingPathComponent(name + ".md"), atomically: true, encoding: .utf8)
        }
        editor.window.setContentSize(NSSize(width: 1140, height: 780))
        _ = try await js("document.querySelector('#notice')?.click(); await tabbymark.command('leaf', {path:'monospace-en.md'}); await tabbymark.command('read'); return true")
        try await wait("document.querySelector('#body h1')?.textContent === 'The Monospace Web'")
        _ = try await js("document.querySelector('#themes').value='monospace'; await tabbymark.command('theme'); await tabbymark.command('monoLight'); return true")
        try await wait("document.documentElement.dataset.theme === 'monospace' && document.documentElement.dataset.monoAppearance === 'monoLight'")
        try await wait("document.querySelector('#body .tok-keyword') && document.querySelector('#body figure img')?.naturalWidth === 32 && document.querySelector('#body figure')?.style.getPropertyValue('--mono-pad')")
        guard editor.window.appearance?.name == .aqua else { throw EditorError("monospace light title bar") }
        try await verify("document.fonts.check('500 16px \"App Mono\"', 'ABC') && document.querySelectorAll('#themes option').length === 5")
        try await verify("""
        (() => {
          const main = document.querySelector('#reading main'), body = document.querySelector('#body')
          const ms = getComputedStyle(main), hs = getComputedStyle(body.querySelector('h1')), h2 = getComputedStyle(body.querySelector('h2'))
          return ms.fontFamily.includes('App Mono') && ms.fontFamily.includes('PingFang SC')
            && Math.abs(parseFloat(ms.fontSize) - 16) < .01 && Math.abs(parseFloat(ms.lineHeight) - 19.2) < .05
            && ms.fontWeight === '500' && Math.abs(parseFloat(ms.paddingLeft) - 19.2) < .1
            && Math.abs(parseFloat(ms.paddingRight) - 19.2) < .1 && Math.abs(main.getBoundingClientRect().width - 768) < 4
            && Math.abs(parseFloat(hs.fontSize) - 32) < .01 && Math.abs(parseFloat(hs.lineHeight) - 38.4) < .05
            && hs.fontWeight === '800' && hs.textTransform === 'uppercase'
            && Math.abs(parseFloat(h2.fontSize) - 16) < .01 && Math.abs(parseFloat(h2.lineHeight) - 19.2) < .05
            && h2.fontWeight === '800' && h2.textTransform === 'uppercase'
            && getComputedStyle(document.body).backgroundColor === 'rgb(255, 255, 255)'
            && getComputedStyle(document.body).color === 'rgb(0, 0, 0)'
            && getComputedStyle(body).color === 'rgb(0, 0, 0)' && getComputedStyle(body).backgroundColor === 'rgba(0, 0, 0, 0)'
            && getComputedStyle(body).overflowWrap === 'anywhere'
        })()
        """)
        try await verify("""
        (() => {
          const q = s => document.querySelector(s), cs = (s, p) => getComputedStyle(q(s), p)
          const td = cs('#body table td'), th = cs('#body table th'), ul = cs('#body ul'), ol = cs('#body ol')
          const hr = cs('#body hr', '::after'), a = cs('#body a'), strong = cs('#body strong')
          const figure = cs('#body figure'), caption = cs('#body figcaption')
          return cs('#body table').borderCollapse === 'collapse' && td.borderTopWidth === '2px'
            && td.borderTopStyle === 'solid' && td.borderLeftWidth === '2px'
            && Math.abs(parseFloat(td.paddingLeft) - 8.6) < .1 && th.fontWeight === '700'
            && Math.abs(parseFloat(ul.paddingLeft) - 19.2) < .1 && ul.listStyleType === 'square'
            && ol.listStyleType === 'none' && cs('#body ol li', '::before').content.includes('counters(item')
            && hr.borderTopStyle === 'double' && hr.borderTopWidth === '6px'
            && a.textDecorationLine.includes('underline') && a.textDecorationThickness === '2px'
            && a.color === cs('#body').color && strong.fontWeight === '800'
            && Math.abs(parseFloat(figure.marginLeft) - 28.8) < .1
            && caption.fontStyle === 'italic' && caption.textAlign === 'left'
            && Math.abs(parseFloat(caption.marginTop) - 19.2) < .1
        })()
        """)
        try await verify("""
        (() => {
          const q = s => document.querySelector(s), ink = getComputedStyle(q('#body')).color
          const pre = [...document.querySelectorAll('#body pre')].find(p => p.textContent.includes('Socks'))
          const long = [...document.querySelectorAll('#body pre')].find(p => p.textContent.includes('0123456789 0123456789'))
          const code = getComputedStyle(q('#body pre[data-language=js] code'))
          return !!pre && !!long && pre.textContent.includes(' 1  │   █         ░')
            && getComputedStyle(pre).whiteSpace === 'pre' && getComputedStyle(pre).overflowX === 'auto'
            && getComputedStyle(pre).backgroundColor === 'rgba(0, 0, 0, 0)'
            && long.scrollWidth > long.clientWidth
            && getComputedStyle(q('#body pre[data-language=js]'), '::before').display === 'none'
            && Math.abs(parseFloat(code.fontSize) - 16) < .01 && Math.abs(parseFloat(code.lineHeight) - 19.2) < .05
            && code.fontWeight === '600'
            && ['keyword','string','comment','number'].every(t => getComputedStyle(q('#body .tok-' + t)).color === ink)
        })()
        """)
        try await verify("""
        (() => {
          const img = document.querySelector('#body figure img'), fig = document.querySelector('#body figure')
          const main = document.querySelector('#reading main'), next = fig.nextElementSibling
          const lh = parseFloat(getComputedStyle(main).lineHeight)
          const natural = img.getBoundingClientRect().width * img.naturalHeight / img.naturalWidth
          const maximum = parseFloat(getComputedStyle(img).maxHeight), height = Number.isFinite(maximum) ? Math.min(natural, maximum) : natural
          const remainder = height % lh, expected = remainder < .5 || lh - remainder < .5 ? 0 : lh - remainder
          const pad = parseFloat(fig.style.getPropertyValue('--mono-pad'))
          return next?.tagName === 'P' && Math.abs(pad - expected) < .5
            && Math.abs((next.getBoundingClientRect().top - fig.getBoundingClientRect().bottom) - 2 * lh) < .2
            && Math.abs(parseFloat(getComputedStyle(fig).paddingBottom) - pad) < .1
        })()
        """)
        try await snapshot("mono-en-light")
        _ = try await js("await tabbymark.command('monoDark'); return true")
        try await wait("document.documentElement.dataset.monoAppearance === 'monoDark'")
        guard editor.window.appearance?.name == .darkAqua else { throw EditorError("monospace dark title bar") }
        try await verify("getComputedStyle(document.body).backgroundColor === 'rgb(0, 0, 0)' && getComputedStyle(document.body).color === 'rgb(255, 255, 255)' && getComputedStyle(document.querySelector('#body')).color === 'rgb(255, 255, 255)'")
        try await verify("['keyword','string','comment','number'].every(t => getComputedStyle(document.querySelector('#body .tok-' + t)).color === 'rgb(255, 255, 255)')")
        try await snapshot("mono-en-dark")
        _ = try await js("await tabbymark.command('monoHighlight'); return true")
        try await wait("document.documentElement.dataset.codeTone === 'dark'")
        try await verify("""
        (() => {
          const colors = ['keyword','string','comment','number'].map(t => getComputedStyle(document.querySelector('#body .tok-' + t)).color)
          return new Set(colors).size >= 4 && colors.every(c => c !== 'rgb(255, 255, 255)' && c !== 'rgb(0, 0, 0)')
        })()
        """)
        _ = try await js("await tabbymark.command('monoHighlight'); return true")
        try await wait("document.documentElement.dataset.codeTone === 'mono'")
        _ = try await js("await tabbymark.command('monoLight'); return true")
        try await wait("document.documentElement.dataset.monoAppearance === 'monoLight'")
        guard editor.window.appearance?.name == .aqua else { throw EditorError("monospace light did not return") }
        _ = try await js("await tabbymark.command('monoSystem'); return true")
        try await wait("document.documentElement.dataset.monoAppearance === 'monoSystem'")
        guard editor.window.appearance == nil else { throw EditorError("monospace system appearance was forced") }
        _ = try await js("await tabbymark.command('monoLight'); return true")
        try await wait("document.documentElement.dataset.monoAppearance === 'monoLight'")
        _ = try await js("""
        await tabbymark.command('adjustTheme')
        const texture = document.querySelector('#theme-texture')
        texture.value = 'grid'
        texture.dispatchEvent(new Event('change', { bubbles: true }))
        await tabbymark.themePanel.whenSaved()
        return true
        """)
        try await wait("document.documentElement.dataset.texture === 'grid'")
        try await verify("getComputedStyle(document.querySelector('#body')).backgroundImage.includes('linear-gradient')")
        let gridSettings = Settings(home: home)
        try gridSettings.load()
        guard let gridPrefs = (gridSettings.values["themePrefs"] as? JSON)?["monospace"] as? JSON,
              let gridShared = gridPrefs["shared"] as? JSON, gridShared["texture"] as? String == "grid" else {
            throw EditorError("monospace grid theme preference was not saved")
        }
        try await snapshot("mono-grid")
        _ = try await js("document.querySelector('#themes').value='paper'; await tabbymark.command('theme'); return true")
        try await wait("document.documentElement.dataset.theme === 'paper'")
        try await verify("document.documentElement.dataset.texture === 'none' && document.documentElement.dataset.monoAppearance === undefined && getComputedStyle(document.querySelector('#reading main')).fontFamily.includes('Georgia') && getComputedStyle(document.querySelector('#reading main')).backgroundImage === 'none' && getComputedStyle(document.querySelector('#body')).backgroundImage === 'none'")
        _ = try await js("document.querySelector('#themes').value='monospace'; await tabbymark.command('theme'); return true")
        try await wait("document.documentElement.dataset.theme === 'monospace' && document.documentElement.dataset.texture === 'grid'")
        try await verify("document.documentElement.dataset.monoAppearance === 'monoLight'")
        _ = try await js("""
        await tabbymark.command('adjustTheme')
        const texture = document.querySelector('#theme-texture')
        texture.value = 'none'
        texture.dispatchEvent(new Event('change', { bubbles: true }))
        await tabbymark.themePanel.whenSaved()
        document.querySelector('#theme-done').click()
        return true
        """)
        try await wait("document.documentElement.dataset.texture === 'none'")

        // Opt-in information table and Contents from real headings.
        _ = try await js("await tabbymark.command('leaf', {path:'monospace-meta.md'}); await tabbymark.command('read'); return true")
        try await wait("document.querySelector('.mono-header') && document.querySelector('#body h2')")
        try await verify("!document.querySelector('.mono-contents') && !document.querySelector('#body').innerText.includes('monospace-header') && document.querySelector('#body').lang === 'en'")
        try await verify("""
        (() => {
          const header = document.querySelector('.mono-header'), rows = header.rows
          return header === document.querySelector('#body').firstElementChild && rows.length === 3
            && rows[0].cells[0].rowSpan === 2 && rows[0].cells[0].colSpan === 2
            && header.querySelector('h1').textContent === 'The Monospace Web'
            && getComputedStyle(header.querySelector('h1')).textTransform === 'uppercase'
            && header.textContent.includes('A minimalist design exploration') && rows[0].cells[2].textContent === 'v0.1.5'
            && rows[1].cells[1].textContent === '2025-08-20' && rows[2].cells[1].textContent === 'Author'
            && rows[2].cells[3].textContent === 'MIT'
        })()
        """)
        _ = try await js("await tabbymark.command('write'); return true")
        try await wait("document.querySelector('.cm-content').textContent.includes('monospace-header: true')")
        _ = try await js("await tabbymark.command('read'); await tabbymark.command('monoContents'); return true")
        try await wait("document.querySelector('.mono-contents')")
        try await verify("""
        (() => {
          const nav = document.querySelector('.mono-contents'), links = [...nav.querySelectorAll('a')]
          return nav === document.querySelector('.mono-header').nextElementSibling
            && nav.querySelector('h2').textContent === 'Contents' && links.length === 4
            && nav.querySelector('ul ul a')?.textContent === 'The Basics'
            && links.every(a => a.textContent === document.getElementById('article-' + decodeURIComponent(a.getAttribute('href').slice(1)))?.textContent)
        })()
        """)
        try await snapshot("mono-meta")
        let monospaceSettings = Settings(home: home)
        try monospaceSettings.load()
        guard monospaceSettings.values["theme"] as? String == "monospace",
              let storedMono = monospaceSettings.values["monospace"] as? JSON,
              storedMono["appearance"] as? String == "monoLight",
              storedMono["monoContents"] as? Bool == true,
              monospaceSettings.values["themePrefs"] is JSON else {
            throw EditorError("monospace preferences were not saved")
        }
        _ = try await js("await tabbymark.command('monoContents'); return true")
        try await wait("!document.querySelector('.mono-contents')")

        // Chinese mixed text and narrow layout.
        _ = try await js("await tabbymark.command('leaf', {path:'monospace-zh.md'}); await tabbymark.command('read'); return true")
        try await wait("document.querySelector('#body h1')?.textContent === '在山间写作' && document.querySelector('#body h3')")
        guard session.draft == (try String(contentsOfFile: "Tests/fixtures/monospace-zh.md", encoding: .utf8)) else {
            throw EditorError("monospace reading altered the Chinese source")
        }
        try await verify("""
        (() => {
          const main = document.querySelector('#reading main'), body = document.querySelector('#body')
          const h3 = getComputedStyle(body.querySelector('h3'))
          return body.lang === 'zh-CN' && getComputedStyle(main).fontFamily.includes('App Mono')
            && getComputedStyle(main).fontFamily.includes('PingFang SC')
            && Math.abs(parseFloat(getComputedStyle(main).fontSize) - 16) < .01
            && Math.abs(parseFloat(getComputedStyle(main).lineHeight) - 19.2) < .05
            && Math.abs(parseFloat(h3.fontSize) - 16) < .01 && h3.fontWeight === '800' && h3.textTransform === 'none'
            && body.textContent.includes('标点符号、引用与列表都不改动原文。')
            && getComputedStyle(body.querySelector('blockquote')).borderLeftWidth === '2px'
            && main.scrollWidth <= main.clientWidth + 1 && document.querySelector('#reading').scrollWidth <= document.querySelector('#reading').clientWidth + 1
        })()
        """)
        try await snapshot("mono-zh")
        editor.window.setContentSize(NSSize(width: 690, height: 600))
        try await settleLayout()
        try await snapshot("mono-zh-narrow")
        try await verify("(() => { const reading=document.querySelector('#reading'), main=document.querySelector('#reading main'), compact=main.clientWidth <= 480; return reading.clientWidth < 600 && main.getBoundingClientRect().width < reading.clientWidth + 1 && getComputedStyle(main).fontSize === (compact ? '14px' : '16px') && reading.scrollWidth <= reading.clientWidth + 1 })()")
        _ = try await js("document.querySelector('#reading').style.width='480px'; return true")
        try await wait("getComputedStyle(document.querySelector('#reading main')).fontSize === '14px'")
        try await verify("Math.abs(parseFloat(getComputedStyle(document.querySelector('#reading main')).lineHeight) - 16.8) < .05 && Math.abs(parseFloat(getComputedStyle(document.querySelector('#reading main')).paddingLeft) - 8.4) < .1")
        try await snapshot("mono-480")
        _ = try await js("document.querySelector('#reading').style.cssText=''; return true")
        try await wait("getComputedStyle(document.querySelector('#reading main')).fontSize === '14px'")
        editor.window.setContentSize(NSSize(width: 1140, height: 780))
        try await settleLayout()

        // Writing and source views keep their own editing affordances.
        _ = try await js("await tabbymark.command('write'); return true")
        try await wait("document.querySelector('#writing:not(.source) .md-h1')")
        try await verify("""
        (() => {
          const content = document.querySelector('#writing .cm-content'), cs = getComputedStyle(content)
          const h1 = getComputedStyle(content.querySelector('.md-h1')), h3 = getComputedStyle(content.querySelector('.md-h3'))
          return cs.fontFamily.includes('App Mono') && Math.abs(parseFloat(cs.fontSize) - 16) < .01
            && Math.abs(parseFloat(cs.lineHeight) - 19.2) < .05 && cs.fontWeight === '500'
            && Math.abs(parseFloat(cs.paddingLeft) - 19.2) < .1
            && Math.abs(parseFloat(h1.fontSize) - 32) < .01 && Math.abs(parseFloat(h1.lineHeight) - 38.4) < .05
            && h1.fontWeight === '800' && h1.textTransform === 'uppercase'
            && Math.abs(parseFloat(h3.fontSize) - 16) < .01 && h3.fontWeight === '800' && h3.textTransform === 'none'
            && getComputedStyle(content.querySelector('.bullet'), '::after').content.includes('▪')
        })()
        """)
        try await snapshot("mono-write")
        _ = try await js("document.querySelector('.cm-scroller').scrollTop = 999999; return true")
        let alignedImage = #"(() => { const img=document.querySelector('.inline-image img'), wrapper=img.closest('.inline-image'), lh=parseFloat(getComputedStyle(document.querySelector('#writing .cm-content')).lineHeight), natural=img.getBoundingClientRect().width*img.naturalHeight/img.naturalWidth, maximum=parseFloat(getComputedStyle(img).maxHeight), height=Number.isFinite(maximum)?Math.min(natural,maximum):natural, r=height%lh, expected=r<.5||lh-r<.5?0:lh-r; return Math.abs(parseFloat(wrapper.style.getPropertyValue('--mono-pad'))-expected)<.5 })()"#
        try await wait(alignedImage)
        try await verify("""
        (() => {
          const img = document.querySelector('.inline-image img')
          const lh = parseFloat(getComputedStyle(document.querySelector('#writing .cm-content')).lineHeight)
          const natural = img.getBoundingClientRect().width * img.naturalHeight / img.naturalWidth
          const maximum = parseFloat(getComputedStyle(img).maxHeight), height = Number.isFinite(maximum) ? Math.min(natural, maximum) : natural
          const remainder = height % lh, expected = remainder < .5 || lh - remainder < .5 ? 0 : lh - remainder
          const wrapper = img.closest('.inline-image')
          return Math.abs(parseFloat(wrapper.style.getPropertyValue('--mono-pad')) - expected) < .5
        })()
        """)
        _ = try await js("const img=document.querySelector('.inline-image img');img.style.setProperty('max-height','12px','important');tabbymark.alignMedia();await new Promise(r=>setTimeout(r,120));return true")
        try await verify("document.documentElement.dataset.theme === 'monospace'")
        try await wait(alignedImage)
        try await verify("""
        (() => {
          const img = document.querySelector('.inline-image img')
          const lh = parseFloat(getComputedStyle(document.querySelector('#writing .cm-content')).lineHeight)
          const natural = img.getBoundingClientRect().width * img.naturalHeight / img.naturalWidth
          const maximum = parseFloat(getComputedStyle(img).maxHeight), height = Number.isFinite(maximum) ? Math.min(natural, maximum) : natural
          const remainder = height % lh, expected = remainder < .5 || lh - remainder < .5 ? 0 : lh - remainder
          const wrapper = img.closest('.inline-image')
          return Math.abs(parseFloat(wrapper.style.getPropertyValue('--mono-pad')) - expected) < .5
        })()
        """)
        _ = try await js("document.querySelector('.inline-image img').style.removeProperty('max-height');tabbymark.alignMedia();await new Promise(r=>setTimeout(r,120));return true")
        try await snapshot("mono-write-image")
        _ = try await js("await tabbymark.command('source'); return true")
        try await wait("document.querySelector('#writing.source .cm-content')")
        try await verify("getComputedStyle(document.querySelector('#writing.source .cm-content')).fontSize === '15px' && getComputedStyle(document.querySelector('#writing.source .cm-content')).fontWeight === '400' && document.querySelector('#writing.source .cm-lineNumbers') && document.querySelector('#writing.source .cm-content').textContent.includes('## 山风经过书页')")
        try await snapshot("mono-source")
        _ = try await js("""
        await tabbymark.command('write')
        await tabbymark.command('adjustTheme')
        const texture = document.querySelector('#theme-texture')
        texture.value = 'grid'
        texture.dispatchEvent(new Event('change', { bubbles: true }))
        await tabbymark.themePanel.whenSaved()
        return true
        """)
        try await wait("document.querySelector('#writing:not(.source) .cm-content') && document.documentElement.dataset.texture === 'grid'")
        try await verify("getComputedStyle(document.querySelector('#writing:not(.source) .cm-content')).backgroundImage.includes('linear-gradient')")
        _ = try await js("""
        const texture = document.querySelector('#theme-texture')
        texture.value = 'none'
        texture.dispatchEvent(new Event('change', { bubbles: true }))
        await tabbymark.themePanel.whenSaved()
        document.querySelector('#theme-done').click()
        return true
        """)
        try await wait("document.documentElement.dataset.texture === 'none'")
        _ = try await js("await tabbymark.command('write'); return true")
        try await verify("issues.length === 0")
        editor.window.orderOut(nil)
        // Check selective saving on folder change without touching the editor fixtures.
        let checkRoot = home.appendingPathComponent("批量保存", isDirectory: true)
        try manager.createDirectory(at: checkRoot, withIntermediateDirectories: true)
        let batch = Session(settings: settings)
        try batch.open(checkRoot, folder: true)
        let a = checkRoot.appendingPathComponent("甲.md"), b = checkRoot.appendingPathComponent("乙.md")
        for url in [a, b] {
            try Data().write(to: url)
            try batch.open(url)
            _ = try batch.handle(["id": batch.id, "type": "change", "text": url.lastPathComponent])
        }
        RunLoop.main.add(Timer(timeInterval: 0.25, repeats: false) { _ in
            func boxes(_ view: NSView) -> [NSButton] {
                if let box = view as? NSButton, box.title.hasSuffix("乙.md") { return [box] }
                return view.subviews.flatMap(boxes)
            }
            if let content = NSApp.modalWindow?.contentView, let box = boxes(content).first {
                box.state = .off
                NSApp.stopModal(withCode: .alertFirstButtonReturn)
            } else { NSApp.stopModal(withCode: .alertSecondButtonReturn) }
        }, forMode: .modalPanel)
        guard try batch.open(folder, folder: true), batch.count == 1, !batch.hasChanges,
              try String(contentsOf: a, encoding: .utf8) == "甲.md", try Data(contentsOf: b).isEmpty else {
            throw EditorError("selective save across folder switch failed")
        }

        // === Wave 2A Regression Tests ===
        // 1. CR-P0-01: NSAlert stealing focus during mayLeave must NOT trigger autoSaveOnBlur.
        let p01Root = home.appendingPathComponent("p01", isDirectory: true)
        try manager.createDirectory(at: p01Root, withIntermediateDirectories: true)
        let p01File = p01Root.appendingPathComponent("guard.md")
        try "original-content".write(to: p01File, atomically: true, encoding: .utf8)
        let p01Settings = Settings(home: home.appendingPathComponent("p01-home", isDirectory: true))
        try p01Settings.load()
        try p01Settings.update(["autoSave": "onSwitch"])
        try p01Settings.remember(folder: p01Root, file: p01File)
        let p01Session = Session(settings: p01Settings)
        p01Session.restore()
        let p01Editor = EditorWindow(session: p01Session, resources: resources)
        _ = try p01Session.handle(["id": p01Session.id, "type": "change", "text": "unsaved-edit"])
        nonisolated(unsafe) let alertSession = p01Session
        let alertEditor = p01Editor
        RunLoop.main.add(Timer(timeInterval: 0.15, repeats: false) { _ in
            // Simulate focus loss + direct autoSave message while the leave alert is up.
            MainActor.assumeIsolated {
                alertEditor.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification, object: alertEditor.window))
                let blocked = try? alertSession.handle(["id": alertSession.id, "type": "autoSave", "reason": "blur"])
                if blocked != nil { fatalError("CR-P0-01: autoSave ran during leave alert") }
                NSApp.stopModal(withCode: .alertThirdButtonReturn) // "不保存"
            }
        }, forMode: .modalPanel)
        guard p01Session.mayLeave() else { throw EditorError("CR-P0-01: mayLeave did not return true for Don't Save") }
        guard try String(contentsOf: p01File, encoding: .utf8) == "original-content" else {
            throw EditorError("CR-P0-01: disk file was silently overwritten after choosing Don't Save")
        }

        // 2. TEST-P1-02: autoSave onSwitch / onChange must save previous tab on leaf / new / open.
        let p12FileB = p01Root.appendingPathComponent("second.md")
        try "b-orig".write(to: p12FileB, atomically: true, encoding: .utf8)
        _ = try p01Session.handle(["id": p01Session.id, "type": "change", "text": "a-via-leaf"])
        _ = try p01Session.handle(["id": p01Session.id, "type": "leaf", "path": "second.md"])
        guard try String(contentsOf: p01File, encoding: .utf8) == "a-via-leaf" else {
            throw EditorError("TEST-P1-02: leaf did not auto-save previous tab in onSwitch mode")
        }
        try p01Settings.update(["autoSave": "onChange"])
        _ = try p01Session.handle(["id": p01Session.id, "type": "change", "text": "b-via-new"])
        _ = try p01Session.handle(["id": p01Session.id, "type": "new"])
        guard try String(contentsOf: p12FileB, encoding: .utf8) == "b-via-new" else {
            throw EditorError("TEST-P1-02: new did not auto-save previous tab in onChange mode")
        }
        _ = try p01Session.handle(["id": p01Session.id, "type": "selectTab", "target": p01Session.id])

        // 3. CR-P1-06: Opening an external file outside root preserves persisted lastFolder.
        let extFile = home.appendingPathComponent("external-note.md")
        try "external".write(to: extFile, atomically: true, encoding: .utf8)
        try p01Session.open(extFile, folder: false)
        let savedP01 = Settings(home: home.appendingPathComponent("p01-home", isDirectory: true))
        try savedP01.load()
        guard savedP01.values["lastFolder"] as? String == p01Root.path,
              savedP01.values["lastFile"] as? String == extFile.path else {
            throw EditorError("CR-P1-06: opening external file wiped lastFolder: \(savedP01.values)")
        }
        let restoredP01 = Session(settings: savedP01)
        restoredP01.restore()
        guard restoredP01.root?.path == p01Root.path, restoredP01.document.url?.path == extFile.path else {
            throw EditorError("CR-P1-06: restore failed to keep lastFolder with external lastFile")
        }

        // 4. CR-P1-04: WeakScriptMessageHandler breaks EditorWindow retain cycle.
        p01Editor.window.close()
        weak var weakRef: EditorWindow?
        autoreleasepool {
            let tempSettings = Settings(home: home.appendingPathComponent("leak-home", isDirectory: true))
            try? tempSettings.load()
            let tempSession = Session(settings: tempSettings)
            let tempEditor = EditorWindow(session: tempSession, resources: resources)
            weakRef = tempEditor
            tempEditor.window.close()
        }
        try await Task.sleep(nanoseconds: 50_000_000)
        guard weakRef == nil else {
            throw EditorError("CR-P1-04: EditorWindow leaked after closing")
        }

        // 5. CR-P1-01, CR-P1-02, CR-P1-03, CR-P1-05, CR-P1-08/TEST-P1-03, TEST-P1-01 (WebKit checks)
        let w2Root = home.appendingPathComponent("w2a", isDirectory: true)
        try manager.createDirectory(at: w2Root, withIntermediateDirectories: true)
        let pyDoc = w2Root.appendingPathComponent("py.md")
        try "# 代码高亮缓存\n\n```python\ndef greet(name):\n    return f'hello {name}'\n```\n".write(to: pyDoc, atomically: true, encoding: .utf8)
        let long20kDoc = w2Root.appendingPathComponent("long20k.md")
        var long20k = "# 二万字性能测试\n\n"
        for i in 1...140 {
            long20k += "第 \(i) 段：雨停之后山风翻过书页，Mixed English tokens 与中文排版保持自然均衡。\n\n"
        }
        try long20k.write(to: long20kDoc, atomically: true, encoding: .utf8)
        let hugeDoc = w2Root.appendingPathComponent("huge5m.md")
        let hugeChunk = "## 大章节\n\n山风经过书页，Mixed English 12345 排版测试段落。\n\n```js\nconst value = 42;\n```\n\n"
        let hugeText = String(repeating: hugeChunk, count: 5 * 1024 * 1024 / hugeChunk.utf8.count)
        try hugeText.write(to: hugeDoc, atomically: true, encoding: .utf8)
        let thresholdExact = w2Root.appendingPathComponent("threshold-exact.md")
        try String(repeating: "中", count: 262_144).write(to: thresholdExact, atomically: true, encoding: .utf8)
        let thresholdOver = w2Root.appendingPathComponent("threshold-over.md")
        try (String(repeating: "中", count: 262_144) + "中").write(to: thresholdOver, atomically: true, encoding: .utf8)
        let emojiExact = w2Root.appendingPathComponent("emoji-exact.md")
        try String(repeating: "🌲", count: 131_072).write(to: emojiExact, atomically: true, encoding: .utf8)
        for i in 1...4 {
            try "tab \(i)".write(to: w2Root.appendingPathComponent("t\(i).md"), atomically: true, encoding: .utf8)
        }
        let w2Settings = Settings(home: home.appendingPathComponent("w2a-home", isDirectory: true))
        try w2Settings.load()
        try w2Settings.update(["autoSave": "onChange"])
        try w2Settings.remember(folder: w2Root, file: pyDoc)
        let w2Session = Session(settings: w2Settings)
        w2Session.restore()
        let w2Editor = EditorWindow(session: w2Session, resources: resources)
        let w2Web = w2Editor.web
        w2Web.configuration.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        w2Editor.window.setContentSize(NSSize(width: 1140, height: 780))
        w2Editor.window.orderBack(nil)
        w2Editor.load()
        func w2js(_ source: String) async throws -> Any? {
            try await w2Web.callAsyncJavaScript(source, arguments: [:], in: nil, contentWorld: .page)
        }
        func w2wait(_ expr: String) async throws {
            for _ in 0..<200 {
                if let ok = try? await w2js("return Boolean(" + expr + ")") as? Bool, ok { return }
                try await Task.sleep(nanoseconds: 30_000_000)
            }
            let dbg = try? await w2js("return [window.issues, document.querySelector('#saved')?.textContent, document.querySelector('#title')?.textContent, document.querySelector('#body')?.textContent?.length, document.querySelector('#body [role=note]')?.textContent, document.querySelector('#body')?.innerHTML?.slice(0,200)]")
            throw EditorError("W2A waited for \(expr): \(String(describing: dbg))")
        }
        try await w2wait("window.tabbymark && document.querySelector('.cm-content[contenteditable=true]') && document.querySelector('#title')?.textContent === 'py.md'")

        // CR-P1-01: Cold async Python syntax highlight preserved across read -> write -> read.
        _ = try await w2js("await tabbymark.command('read'); return true")
        try await w2wait("document.querySelector('#body .tok-keyword')?.textContent === 'def'")
        _ = try await w2js("await tabbymark.command('write'); await tabbymark.command('read'); return true")
        try await w2wait("document.querySelector('#body .tok-keyword')?.textContent === 'def'")

        // CR-P1-03: IME Escape guard on theme panel & search panel, and autoSave pause while composing.
        _ = try await w2js("await tabbymark.command('write'); await tabbymark.command('adjustTheme'); return true")
        try await w2wait("document.querySelector('#theme-panel').matches(':modal')")
        _ = try await w2js("""
        const ev = new KeyboardEvent('keydown', { key: 'Escape', keyCode: 229, bubbles: true, cancelable: true })
        Object.defineProperty(ev, 'isComposing', { value: true })
        document.activeElement.dispatchEvent(ev)
        return true
        """)
        let imeThemeKept = try await w2js("return Boolean(document.querySelector('#theme-panel').open)") as? Bool
        guard imeThemeKept == true else {
            throw EditorError("CR-P1-03: IME Escape closed the theme panel")
        }
        _ = try await w2js("document.querySelector('#theme-done').click(); return true")
        _ = try await w2js("await tabbymark.command('find'); return true")
        try await w2wait("document.querySelector('.cm-search')")
        _ = try await w2js("""
        const ev = new KeyboardEvent('keydown', { key: 'Escape', keyCode: 229, bubbles: true, cancelable: true })
        Object.defineProperty(ev, 'isComposing', { value: true })
        document.activeElement.dispatchEvent(ev)
        return true
        """)
        let imeSearchKept = try await w2js("return Boolean(document.querySelector('.cm-search'))") as? Bool
        guard imeSearchKept == true else { throw EditorError("CR-P1-03: IME Escape closed the search panel") }
        _ = try await w2js("document.activeElement.dispatchEvent(new KeyboardEvent('keydown', {key:'Escape', bubbles:true, cancelable:true})); return true")
        try await w2wait("!document.querySelector('.cm-search')")
        // Composition blocks timer/blur saves and tab switches until the final text is committed.
        let pyBefore = try String(contentsOf: pyDoc, encoding: .utf8)
        let composingTabID = w2Session.id
        _ = try await w2js("""
        const c = document.querySelector('.cm-content')
        c.focus()
        c.dispatchEvent(new CompositionEvent('compositionstart', { bubbles: true }))
        document.execCommand('insertText', false, 'pinyin')
        await tabbymark.command('autoSaveOnBlur')
        await tabbymark.command('nextTab')
        return true
        """)
        try await w2wait("document.querySelector('#title')?.textContent === 'py.md'")
        guard w2Session.id == composingTabID else { throw EditorError("IME composition switched to another tab") }
        try await Task.sleep(nanoseconds: 2_300_000_000)
        guard try String(contentsOf: pyDoc, encoding: .utf8) == pyBefore else {
            throw EditorError("CR-P1-03: timer or blur autoSave wrote IME composition text to disk")
        }
        _ = try await w2js("document.querySelector('.cm-content').dispatchEvent(new CompositionEvent('compositionend', { bubbles: true })); return true")
        try await Task.sleep(nanoseconds: 2_300_000_000)
        guard try String(contentsOf: pyDoc, encoding: .utf8).contains("pinyin") else {
            throw EditorError("CR-P1-03: autoSave did not resume after compositionend")
        }
        let sequenceTabID = w2Session.id
        let sequenceDraft = w2Session.draft
        _ = try w2Session.handle(["type": "composition", "id": sequenceTabID, "sequence": 20, "composing": true])
        _ = try w2Session.handle(["type": "composition", "id": sequenceTabID, "sequence": 21, "composing": true])
        _ = try w2Session.handle(["type": "composition", "id": sequenceTabID, "sequence": 20, "composing": false, "text": "stale" ])
        _ = try w2Session.handle(["type": "nextTab", "id": sequenceTabID])
        guard w2Session.id == sequenceTabID && w2Session.draft == sequenceDraft else {
            throw EditorError("CR-P1-03: a stale composition completion unlocked navigation or replaced the draft")
        }
        _ = try w2Session.handle(["type": "composition", "id": sequenceTabID, "sequence": 21, "composing": false, "text": sequenceDraft])

        // CR-P1-08 / TEST-P1-03: Pasting chart_a).png renders with naturalWidth > 0.
        let tinyPngB64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
        _ = try await w2js("""
        const bytes = Uint8Array.from(atob('\(tinyPngB64)'), c => c.charCodeAt(0))
        const file = new File([bytes], 'chart_a).png', { type: 'image/png' })
        const dt = new DataTransfer()
        dt.items.add(file)
        document.querySelector('#writing').dispatchEvent(new ClipboardEvent('paste', { clipboardData: dt, bubbles: true, cancelable: true }))
        return true
        """)
        try await w2wait("document.querySelector('.cm-content').textContent.includes('.png') || document.querySelector('.inline-image img')?.naturalWidth > 0")
        _ = try await w2js("await tabbymark.command('read'); return true")
        try await w2wait("document.querySelector('#body img')?.naturalWidth > 0")
        _ = try await w2js("await tabbymark.command('write'); return true")

        // TEST-P1-01: 20 KB secondary read mode switch < 5 ms; 5 MB degraded read < 500 ms.
        _ = try await w2js("await tabbymark.command('leaf', {path:'long20k.md'}); await tabbymark.command('read'); return true")
        try await w2wait("document.querySelector('#body h1')?.textContent === '二万字性能测试'")
        let read20kSamples = try await w2js("""
        const times = []
        for (let i = 0; i < 5; i++) {
          await tabbymark.command('write')
          const t0 = performance.now()
          await tabbymark.command('read')
          times.push(performance.now() - t0)
        }
        times.sort((a, b) => a - b)
        return times
        """) as? [Double] ?? [999]
        let read20kMs = read20kSamples[read20kSamples.count / 2]
        print("Perf TEST-P1-01 20KB secondary read switch samples: \(read20kSamples) ms (median \(String(format: "%.2f", read20kMs)) ms)")
        guard read20kMs < 5.0 else { throw EditorError("TEST-P1-01: 20KB secondary read switch median took \(read20kMs) ms (>= 5 ms)") }

        _ = try await w2js("await tabbymark.command('leaf', {path:'huge5m.md'}); return true")
        try await w2wait("document.querySelector('#title')?.textContent === 'huge5m.md'")
        let hugeReadMs = try await w2js("""
        const t0 = performance.now()
        await tabbymark.command('read')
        return performance.now() - t0
        """) as? Double ?? 9999
        print("Perf TEST-P1-01 5MB read mode switch: \(String(format: "%.2f", hugeReadMs)) ms")
        try await w2wait("document.querySelector('#body [role=note]')?.textContent?.includes('行内样式未完整渲染')")
        guard hugeReadMs < 500.0 else { throw EditorError("TEST-P1-01: 5MB read mode switch took \(hugeReadMs) ms (>= 500 ms)") }
        _ = try await w2js("await tabbymark.command('leaf', {path:'threshold-exact.md'}); await tabbymark.command('read'); return true")
        try await w2wait("document.querySelector('#title')?.textContent === 'threshold-exact.md' && document.querySelector('#body')?.textContent?.includes('中')")
        guard w2Session.draft.utf16.count == 262_144 else { throw EditorError("#11: exact Chinese threshold fixture has the wrong UTF-16 length") }
        let exactWasLight = try await w2js("return Boolean(document.querySelector('#body [role=note]'))") as? Bool
        guard exactWasLight == false else { throw EditorError("#11: 262,144 UTF-16 code units incorrectly entered lightweight reading") }
        _ = try await w2js("await tabbymark.command('leaf', {path:'threshold-over.md'}); await tabbymark.command('read'); return true")
        try await w2wait("document.querySelector('#title')?.textContent === 'threshold-over.md' && document.querySelector('#body [role=note]')?.textContent?.includes('行内样式未完整渲染')")
        guard w2Session.draft.utf16.count == 262_145 else { throw EditorError("#11: over-threshold Chinese fixture has the wrong UTF-16 length") }
        _ = try await w2js("await tabbymark.command('leaf', {path:'emoji-exact.md'}); await tabbymark.command('read'); return true")
        try await w2wait("document.querySelector('#title')?.textContent === 'emoji-exact.md' && document.querySelector('#body')?.textContent?.includes('🌲')")
        guard w2Session.draft.utf16.count == 262_144 else { throw EditorError("#11: exact emoji threshold fixture has the wrong UTF-16 length") }
        let emojiWasLight = try await w2js("return Boolean(document.querySelector('#body [role=note]'))") as? Bool
        guard emojiWasLight == false else { throw EditorError("#11: emoji code units were counted as UTF-8 bytes rather than JavaScript UTF-16 units") }
        _ = try await w2js("await tabbymark.command('write'); return true")

        // CR-P1-02: Closing overflow tabs in narrow window updates #more-tabs count and removes it when empty.
        w2Editor.window.setContentSize(NSSize(width: 700, height: 600))
        _ = try await w2js("await tabbymark.command('leaf', {path:'t1.md'}); await tabbymark.command('leaf', {path:'t2.md'}); await tabbymark.command('leaf', {path:'t3.md'}); await tabbymark.command('leaf', {path:'t4.md'}); return true")
        try await w2wait("document.querySelector('#more-tabs')")
        let initialMore = try await w2js("return document.querySelector('#more-tabs').textContent") as? String ?? ""
        while (try await w2js("return Boolean(document.querySelector('#more-tabs'))") as? Bool) == true {
            _ = try await w2js("""
            document.querySelector('#more-tabs').click()
            document.querySelector('#overflow .tab-close')?.click()
            return true
            """)
            try await Task.sleep(nanoseconds: 80_000_000)
        }
        let afterMore = try await w2js("return [Boolean(document.querySelector('#more-tabs')), document.querySelector('#overflow').children.length]") as? [Any]
        guard afterMore?.first as? Bool == false, (afterMore?.last as? Int) == 0 else {
            throw EditorError("CR-P1-02: overflow button/menu did not clear after closing overflow tabs (initial=\(initialMore), after=\(String(describing: afterMore)))")
        }

        // CR-P1-05: Stale `id` on single-tab closeTab still closes window cleanly.
        let p05Settings = Settings(home: home.appendingPathComponent("p05-home", isDirectory: true))
        try p05Settings.load()
        try p05Settings.update(["autoSave": "off"])
        let p05Session = Session(settings: p05Settings)
        let p05Editor = EditorWindow(session: p05Session, resources: resources)
        p05Editor.window.orderBack(nil)
        p05Editor.load()
        for _ in 0..<150 {
            if (try? await p05Editor.web.callAsyncJavaScript("return Boolean(window.tabbymark)", arguments: [:], in: nil, contentWorld: .page)) as? Bool == true { break }
            try await Task.sleep(nanoseconds: 30_000_000)
        }
        _ = try? await p05Editor.web.callAsyncJavaScript("return window.webkit.messageHandlers.host.postMessage({ type: 'closeTab', id: 'stale-old-id' })", arguments: [:], in: nil, contentWorld: .page)
        for _ in 0..<50 {
            if p05Editor.closed { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        guard p05Editor.closed else {
            throw EditorError("CR-P1-05: single-tab closeTab with stale id failed to close window")
        }
        // Verify non-stale nav-invalidating theme command wins against in-flight leaf navigation.
        _ = try await w2js("""
        document.querySelector('#themes').value = 'night'
        const navPromise = tabbymark.command('leaf', { path: 't1.md' })
        await tabbymark.command('theme')
        await navPromise
        return document.documentElement.dataset.theme
        """)
        let finalTheme = try await w2js("return document.documentElement.dataset.theme") as? String
        guard finalTheme == "night" else {
            throw EditorError("CR-P1-05: in-flight leaf rolled back theme to \(String(describing: finalTheme))")
        }
        w2Editor.window.close()
    }
}
