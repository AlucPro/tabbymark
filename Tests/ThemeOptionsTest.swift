import AppKit
import WebKit

@main @MainActor struct ThemeOptionsTest {
    static let started = ProcessInfo.processInfo.systemUptime
    static func elapsed() -> Int { Int((ProcessInfo.processInfo.systemUptime - started) * 1000) }

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                try await run()
                print("Theme options window test passed.")
                exit(0)
            } catch {
                fputs("Theme options window test failed: \(error)\n", stderr)
                exit(1)
            }
        }
        app.run()
    }

    static func run() async throws {
        let manager = FileManager.default
        let home = manager.temporaryDirectory.appendingPathComponent("TabbyMark-theme-\(UUID().uuidString)", isDirectory: true)
        let folder = home.appendingPathComponent("随笔", isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: home) }
        for name in ["monospace-en", "monospace-zh", "monospace-meta"] {
            let text = try String(contentsOfFile: "Tests/fixtures/\(name).md", encoding: .utf8)
            try text.write(to: folder.appendingPathComponent(name + ".md"), atomically: true, encoding: .utf8)
        }
        try manager.copyItem(at: URL(fileURLWithPath: "Tests/fixtures/icon_32x32.png"),
                             to: folder.appendingPathComponent("图 片.png"))
        let settings = Settings(home: home)
        try settings.load()
        try settings.remember(folder: folder, file: folder.appendingPathComponent("monospace-en.md"))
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
        editor.load()

        func js(_ source: String) async throws -> Any? {
            try await web.callAsyncJavaScript(source, arguments: [:], in: nil, contentWorld: .page)
        }
        func verify(_ expression: String) async throws {
            let status = try await js("return Boolean(" + expression + ")") as? Bool
            if status != true {
                let detail = try await js("return [issues, document.activeElement?.id, document.querySelector('#theme-panel')?.open, document.querySelector('#theme-panel')?.innerText, document.querySelector('#body')?.innerText?.slice(0,200)]")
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
        func number(_ value: Any?) -> Double {
            (value as? NSNumber)?.doubleValue ?? .nan
        }

        try await wait("document.querySelector('.current') && document.querySelector('.cm-content[contenteditable=true]')")
        _ = try await js("""
        window.tweak = (selector, value) => {
          const element = document.querySelector(selector)
          element.value = value
          element.dispatchEvent(new Event('change', { bubbles: true }))
        }
        window.tweakInput = (selector, value) => {
          const element = document.querySelector(selector)
          element.value = value
          element.dispatchEvent(new Event('input', { bubbles: true }))
        }
        return true
        """)
        _ = try await js("document.querySelector('#themes').value='paper'; await tabbymark.command('theme'); await tabbymark.command('read'); return true")
        try await wait("document.querySelector('#body h1')?.textContent === 'The Monospace Web'")
        _ = try await js("""
        window.tweakBase = (() => {
          const body = getComputedStyle(document.querySelector('#body'))
          return { size: parseFloat(body.fontSize), h1: parseFloat(getComputedStyle(document.querySelector('#body h1')).fontSize),
            paper: getComputedStyle(document.body).backgroundColor, side: getComputedStyle(document.querySelector('#sidebar')).backgroundColor,
            color: body.color }
        })()
        return true
        """)
        let fixture = try String(contentsOfFile: "Tests/fixtures/monospace-en.md", encoding: .utf8)
        guard !session.dirty, session.draft == fixture else { throw EditorError("theme baseline changed the document") }

        _ = try await js("await tabbymark.command('adjustTheme'); return true")
        try await wait("document.querySelector('#theme-panel').open")
        try await verify("document.querySelector('#theme-sync').checked && document.querySelector('#theme-leading').value === '1.9' && document.querySelector('#theme-scale').value === '100' && document.querySelector('#theme-panel-view').textContent === '写作与阅读同步' && document.querySelector('#theme-paper').value === 'original' && document.querySelector('#theme-texture').value === 'none'")

        _ = try await js("tweakInput('#theme-scale', '130'); return true")
        try await verify("Math.abs(parseFloat(getComputedStyle(document.querySelector('#body')).fontSize) - tweakBase.size * 1.3) < .05 && Math.abs(parseFloat(getComputedStyle(document.querySelector('#body h1')).fontSize) - tweakBase.h1 * 1.3) < .1")
        let previewSettings = Settings(home: home)
        try previewSettings.load()
        guard (previewSettings.themePrefs["paper"] as? JSON) == nil else {
            throw EditorError("preview was written before the change event")
        }
        _ = try await js("""
        tweak('#theme-scale', '130')
        tweak('#theme-leading', '2')
        tweak('#theme-weight', '500')
        tweak('#theme-paper', 'warm')
        tweak('#theme-han', 'pingfang')
        tweak('#theme-texture', 'lines')
        await tabbymark.themePanel.whenSaved()
        return true
        """)
        try await verify("""
        (() => {
          const body = getComputedStyle(document.querySelector('#body')), root = document.documentElement
          return Math.abs(parseFloat(body.fontSize) - tweakBase.size * 1.3) < .05
            && Math.abs(parseFloat(body.lineHeight) - parseFloat(body.fontSize) * 2) < .1
            && body.fontWeight === '500' && body.color === 'rgb(47, 39, 29)'
            && getComputedStyle(document.querySelector('#reading')).backgroundColor === 'rgb(248, 241, 226)'
            && getComputedStyle(document.body).backgroundColor === tweakBase.paper
            && getComputedStyle(document.querySelector('#sidebar')).backgroundColor === tweakBase.side
            && getComputedStyle(document.querySelector('#reading')).getPropertyValue('--selection').trim() === '#e7d7bd'
            && getComputedStyle(document.querySelector('#reading')).getPropertyValue('--tok-keyword').trim() === '#83375d'
            && root.style.getPropertyValue('--han').includes('PingFang SC')
            && root.dataset.texture === 'lines'
            && getComputedStyle(document.querySelector('#body > p')).backgroundImage.includes('linear-gradient')
            && getComputedStyle(document.querySelector('#body pre')).backgroundImage === 'none'
            && getComputedStyle(document.querySelector('#body table')).backgroundImage === 'none'
            && document.querySelector('#theme-panel').open
        })()
        """)
        guard !session.dirty, session.draft == fixture else { throw EditorError("theme adjustments modified the document") }
        let saved = Settings(home: home)
        try saved.load()
        guard let savedPaper = saved.themePrefs["paper"] as? JSON,
              let savedShared = savedPaper["shared"] as? JSON,
              savedPaper["sync"] as? Bool == true,
              abs(number(savedShared["scale"]) - 1.3) < 0.001,
              abs(number(savedShared["leading"]) - 2.0) < 0.001,
              number(savedShared["weight"]) == 500,
              savedShared["paper"] as? String == "warm",
              savedShared["hanFont"] as? String == "pingfang",
              savedShared["texture"] as? String == "lines" else {
            throw EditorError("theme options were not saved: \(saved.themePrefs)")
        }

        _ = try await js("await tabbymark.command('write'); return true")
        try await wait("document.querySelector('#writing:not(.source) .cm-content')")
        try await verify("""
        (() => {
          const content = document.querySelector('#writing .cm-content'), cs = getComputedStyle(content)
          return Math.abs(parseFloat(cs.fontSize) - tweakBase.size * 1.3) < .05
            && Math.abs(parseFloat(cs.lineHeight) - parseFloat(cs.fontSize) * 2) < .1
            && cs.fontWeight === '500' && cs.fontFamily.includes('PingFang SC')
            && Math.abs(parseFloat(getComputedStyle(content.querySelector('.md-h1')).fontSize) - tweakBase.h1 * 1.3) < .1
            && document.documentElement.dataset.texture === 'lines' && document.querySelector('#theme-panel').open
        })()
        """)
        _ = try await js("await tabbymark.command('read'); return true")
        try await wait("document.querySelector('#body h1')?.textContent === 'The Monospace Web'")

        _ = try await js("""
        const sync = document.querySelector('#theme-sync')
        sync.checked = false
        sync.dispatchEvent(new Event('change', { bubbles: true }))
        tweak('#theme-paper', 'original')
        tweak('#theme-texture', 'none')
        tweak('#theme-scale', '100')
        tweak('#theme-weight', 'theme')
        tweak('#theme-han', 'theme')
        await tabbymark.themePanel.whenSaved()
        return true
        """)
        try await verify("""
        (() => {
          const body = document.querySelector('#body'), reading = document.querySelector('#reading')
          return Math.abs(parseFloat(getComputedStyle(body).fontSize) - tweakBase.size) < .05
            && getComputedStyle(reading).backgroundColor === 'rgba(0, 0, 0, 0)'
            && getComputedStyle(document.body).backgroundColor === tweakBase.paper
            && document.documentElement.dataset.texture === 'none'
            && getComputedStyle(body).fontWeight === '300'
            && document.querySelector('#theme-paper').value === 'original'
            && document.querySelector('#theme-texture').value === 'none'
        })()
        """)
        _ = try await js("await tabbymark.command('write'); return true")
        try await verify("Math.abs(parseFloat(getComputedStyle(document.querySelector('#writing .cm-content')).fontSize) - tweakBase.size * 1.3) < .05 && document.documentElement.dataset.texture === 'lines'")
        _ = try await js("await tabbymark.command('read'); return true")
        try await wait("document.querySelector('#body h1')?.textContent === 'The Monospace Web'")

        _ = try await js("""
        const sync = document.querySelector('#theme-sync')
        sync.checked = false
        sync.dispatchEvent(new Event('change', { bubbles: true }))
        await tabbymark.themePanel.whenSaved()
        return true
        """)
        try await verify("document.querySelector('#theme-panel-view').textContent === '正在调整：阅读'")
        _ = try await js("tweak('#theme-scale', '150'); await tabbymark.themePanel.whenSaved(); return true")
        try await verify("Math.abs(parseFloat(getComputedStyle(document.querySelector('#body')).fontSize) - tweakBase.size * 1.5) < .05")
        _ = try await js("await tabbymark.command('write'); return true")
        try await wait("document.querySelector('#writing:not(.source) .cm-content')")
        try await verify("document.querySelector('#theme-panel-view').textContent === '正在调整：写作' && Math.abs(parseFloat(getComputedStyle(document.querySelector('#writing .cm-content')).fontSize) - tweakBase.size * 1.3) < .05")
        _ = try await js("tweak('#theme-scale', '120'); await tabbymark.themePanel.whenSaved(); await tabbymark.command('read'); return true")
        try await wait("document.querySelector('#body h1')?.textContent === 'The Monospace Web'")
        try await verify("Math.abs(parseFloat(getComputedStyle(document.querySelector('#body')).fontSize) - tweakBase.size * 1.5) < .05 && document.querySelector('#theme-panel-view').textContent === '正在调整：阅读'")
        _ = try await js("await tabbymark.command('write'); return true")
        try await wait("document.querySelector('#writing:not(.source) .cm-content')")
        try await verify("Math.abs(parseFloat(getComputedStyle(document.querySelector('#writing .cm-content')).fontSize) - tweakBase.size * 1.2) < .05")
        _ = try await js("""
        const sync = document.querySelector('#theme-sync')
        sync.checked = true
        sync.dispatchEvent(new Event('change', { bubbles: true }))
        return true
        """)
        try await verify("!document.querySelector('#theme-sync-choice').hidden && !document.querySelector('#theme-sync').checked")
        _ = try await js("document.querySelector('#theme-sync-choice [data-sync=reading]').click(); await tabbymark.themePanel.whenSaved(); return true")
        try await verify("document.querySelector('#theme-sync').checked && document.querySelector('#theme-panel-view').textContent === '写作与阅读同步' && document.querySelector('#theme-sync-choice').hidden && Math.abs(parseFloat(getComputedStyle(document.querySelector('#writing .cm-content')).fontSize) - tweakBase.size * 1.5) < .05")
        let resynced = Settings(home: home)
        try resynced.load()
        guard let resyncedPaper = resynced.themePrefs["paper"] as? JSON,
              let resyncedShared = resyncedPaper["shared"] as? JSON,
              resyncedPaper["sync"] as? Bool == true,
              abs(number(resyncedShared["scale"]) - 1.5) < 0.001,
              (resyncedPaper["writing"] as? JSON)?.isEmpty == true,
              (resyncedPaper["reading"] as? JSON)?.isEmpty == true else {
            throw EditorError("re-sync did not use the chosen view")
        }
        _ = try await js("document.querySelector('#theme-done').click(); return true")
        try await verify("!document.querySelector('#theme-panel').open")

        // Cancel restores the settings as they were when the panel opened.
        _ = try await js("await tabbymark.command('adjustTheme'); return true")
        try await wait("document.querySelector('#theme-panel').open")
        _ = try await js("tweak('#theme-scale', '130'); await tabbymark.themePanel.whenSaved(); return true")
        try await verify("Math.abs(parseFloat(getComputedStyle(document.querySelector('#writing .cm-content')).fontSize) - tweakBase.size * 1.3) < .05")
        _ = try await js("document.querySelector('#theme-cancel').click(); await tabbymark.themePanel.whenSaved(); return true")
        try await verify("!document.querySelector('#theme-panel').open && Math.abs(parseFloat(getComputedStyle(document.querySelector('#writing .cm-content')).fontSize) - tweakBase.size * 1.5) < .05")
        let cancelled = Settings(home: home)
        try cancelled.load()
        guard abs(number(((cancelled.themePrefs["paper"] as? JSON)?["shared"] as? JSON)?["scale"]) - 1.5) < 0.001 else {
            throw EditorError("cancel did not restore the saved settings")
        }

        // Reset the whole theme, then check resetting only the current view.
        _ = try await js("await tabbymark.command('adjustTheme'); return true")
        try await wait("document.querySelector('#theme-panel').open")
        _ = try await js("document.querySelector('#theme-reset-theme').click(); await tabbymark.themePanel.whenSaved(); return true")
        try await verify("""
        (() => {
          const content = getComputedStyle(document.querySelector('#writing .cm-content'))
          return Math.abs(parseFloat(content.fontSize) - tweakBase.size) < .05
            && content.fontWeight === '300' && document.documentElement.dataset.texture === 'none'
            && getComputedStyle(document.body).backgroundColor === tweakBase.paper
        })()
        """)
        _ = try await js("""
        const sync = document.querySelector('#theme-sync')
        sync.checked = false
        sync.dispatchEvent(new Event('change', { bubbles: true }))
        tweak('#theme-scale', '120')
        await tabbymark.command('read')
        return true
        """)
        try await wait("document.querySelector('#body h1')?.textContent === 'The Monospace Web'")
        _ = try await js("tweak('#theme-scale', '110'); await tabbymark.themePanel.whenSaved(); return true")
        _ = try await js("await tabbymark.command('write'); return true")
        try await wait("document.querySelector('#writing:not(.source) .cm-content')")
        try await verify("Math.abs(parseFloat(getComputedStyle(document.querySelector('#writing .cm-content')).fontSize) - tweakBase.size * 1.2) < .05")
        _ = try await js("document.querySelector('#theme-reset-view').click(); await tabbymark.themePanel.whenSaved(); return true")
        try await verify("Math.abs(parseFloat(getComputedStyle(document.querySelector('#writing .cm-content')).fontSize) - tweakBase.size) < .05")
        _ = try await js("await tabbymark.command('read'); return true")
        try await wait("document.querySelector('#body h1')?.textContent === 'The Monospace Web'")
        try await verify("Math.abs(parseFloat(getComputedStyle(document.querySelector('#body')).fontSize) - tweakBase.size * 1.1) < .05")
        _ = try await js("document.querySelector('#theme-reset-theme').click(); await tabbymark.themePanel.whenSaved(); return true")
        _ = try await js("await tabbymark.command('write'); return true")
        try await wait("document.querySelector('#writing:not(.source) .cm-content')")

        // The acceptance example: paper has larger writing with lines while its
        // reading view keeps the original type and colors.
        _ = try await js("""
        const sync = document.querySelector('#theme-sync')
        sync.checked = false
        sync.dispatchEvent(new Event('change', { bubbles: true }))
        tweak('#theme-scale', '130')
        tweak('#theme-leading', '1.8')
        tweak('#theme-texture', 'lines')
        await tabbymark.themePanel.whenSaved()
        return true
        """)
        try await verify("document.querySelector('#theme-panel-view').textContent === '正在调整：写作' && Math.abs(parseFloat(getComputedStyle(document.querySelector('#writing .cm-content')).fontSize) - tweakBase.size * 1.3) < .05 && document.documentElement.dataset.texture === 'lines' && [...document.querySelectorAll('#writing .cm-line')].some(line => getComputedStyle(line).backgroundImage.includes('linear-gradient'))")
        _ = try await js("await tabbymark.command('read'); return true")
        try await wait("document.querySelector('#body h1')?.textContent === 'The Monospace Web'")
        try await verify("Math.abs(parseFloat(getComputedStyle(document.querySelector('#body')).fontSize) - tweakBase.size) < .05 && getComputedStyle(document.body).backgroundColor === tweakBase.paper && document.documentElement.dataset.texture === 'none' && getComputedStyle(document.querySelector('#body > p')).backgroundImage === 'none' && document.querySelector('#theme-panel-view').textContent === '正在调整：阅读'")
        _ = try await js("await tabbymark.command('write'); return true")
        try await wait("document.querySelector('#writing:not(.source) .cm-content')")
        try await verify("Math.abs(parseFloat(getComputedStyle(document.querySelector('#writing .cm-content')).fontSize) - tweakBase.size * 1.3) < .05 && document.documentElement.dataset.texture === 'lines'")
        _ = try await js("await tabbymark.command('read'); return true")
        try await wait("document.querySelector('#body h1')?.textContent === 'The Monospace Web'")
        _ = try await js("document.querySelector('#themes').value='night'; await tabbymark.command('theme'); return true")
        try await wait("document.documentElement.dataset.theme === 'night' && document.querySelector('#body h1')?.textContent === 'The Monospace Web'")
        try await verify("Math.abs(parseFloat(getComputedStyle(document.querySelector('#body')).fontSize) - 17) < .05 && document.documentElement.dataset.texture === 'none'")
        _ = try await js("await tabbymark.command('adjustTheme'); return true")
        try await wait("document.querySelector('#theme-panel').open")
        try await verify("document.querySelector('#theme-scale').value === '100' && document.querySelector('#theme-texture').value === 'none'")
        _ = try await js("tweak('#theme-texture', 'grid'); await tabbymark.themePanel.whenSaved(); return true")
        try await verify("""
        (() => {
          const body = document.querySelector('#body'), cs = getComputedStyle(body)
          const size = cs.backgroundSize.split(',')[0].trim().split(/\\s+/)
          return document.documentElement.dataset.texture === 'grid'
            && cs.backgroundImage.includes('linear-gradient') && size.length === 2
            && Math.abs(parseFloat(size[1]) - parseFloat(cs.lineHeight)) < .1
            && getComputedStyle(body.querySelector('pre')).backgroundColor !== 'rgba(0, 0, 0, 0)'
            && getComputedStyle(body.querySelector('table')).backgroundColor !== 'rgba(0, 0, 0, 0)'
            && getComputedStyle(body.querySelector('th')).backgroundColor !== 'rgba(0, 0, 0, 0)'
        })()
        """)
        _ = try await js("document.querySelector('#theme-done').click(); return true")
        _ = try await js("document.querySelector('#themes').value='paper'; await tabbymark.command('theme'); return true")
        try await wait("document.documentElement.dataset.theme === 'paper' && document.querySelector('#body h1')?.textContent === 'The Monospace Web'")
        try await verify("Math.abs(parseFloat(getComputedStyle(document.querySelector('#body')).fontSize) - tweakBase.size) < .05 && document.documentElement.dataset.texture === 'none'")
        _ = try await js("await tabbymark.command('write'); return true")
        try await wait("document.querySelector('#writing:not(.source) .cm-content')")
        try await verify("Math.abs(parseFloat(getComputedStyle(document.querySelector('#writing .cm-content')).fontSize) - tweakBase.size * 1.3) < .05 && document.documentElement.dataset.texture === 'lines'")

        // Source view keeps its own size and cannot open the article panel.
        _ = try await js("await tabbymark.command('source'); return true")
        try await wait("document.querySelector('#writing.source .cm-content')")
        try await verify("getComputedStyle(document.querySelector('#writing.source .cm-content')).fontSize === '15px' && getComputedStyle(document.querySelector('#writing.source .cm-content')).backgroundImage === 'none'")
        _ = try await js("await tabbymark.command('adjustTheme'); return true")
        try await verify("!document.querySelector('#theme-panel').open && document.querySelector('#notice').textContent.includes('源码视图')")
        _ = try await js("await tabbymark.command('write'); return true")
        try await wait("document.querySelector('#writing:not(.source) .cm-content')")

        // A missing Chinese weight explains the fallback and offers another font.
        _ = try await js("await tabbymark.command('read'); return true")
        try await wait("document.querySelector('#body h1')?.textContent === 'The Monospace Web'")
        _ = try await js("document.querySelector('#themes').value='classic'; await tabbymark.command('theme'); return true")
        try await wait("document.documentElement.dataset.theme === 'classic'")
        _ = try await js("await tabbymark.command('adjustTheme'); return true")
        try await wait("document.querySelector('#theme-panel').open")
        _ = try await js("tweak('#theme-weight', '500'); await tabbymark.themePanel.whenSaved(); return true")
        try await verify("!document.querySelector('#theme-weight-note').hidden && document.querySelector('#theme-weight-note').textContent.includes('霞鹜文楷') && getComputedStyle(document.querySelector('#body')).fontWeight === '500'")
        _ = try await js("tweak('#theme-han', 'pingfang'); await tabbymark.themePanel.whenSaved(); return true")
        try await verify("document.querySelector('#theme-weight-note').hidden && document.documentElement.style.getPropertyValue('--han').includes('PingFang SC')")
        _ = try await js("document.querySelector('#theme-cancel').click(); await tabbymark.themePanel.whenSaved(); return true")
        try await verify("!document.querySelector('#theme-panel').open && getComputedStyle(document.querySelector('#body')).fontWeight === '300' && getComputedStyle(document.documentElement).getPropertyValue('--han').includes('WenKai')")

        // The scaled theme rules also apply to The Monospace Web's cell grid.
        _ = try await js("document.querySelector('#themes').value='monospace'; await tabbymark.command('theme'); await tabbymark.command('adjustTheme'); return true")
        try await wait("document.documentElement.dataset.theme === 'monospace' && document.querySelector('#theme-panel').open")
        _ = try await js("tweak('#theme-scale', '110'); await tabbymark.themePanel.whenSaved(); return true")
        try await verify("""
        (() => {
          const body = getComputedStyle(document.querySelector('#body'))
          const h1 = getComputedStyle(document.querySelector('#body h1'))
          return Math.abs(parseFloat(body.fontSize) - 17.6) < .05
            && Math.abs(parseFloat(body.lineHeight) - 17.6 * 1.2) < .05
            && Math.abs(parseFloat(h1.fontSize) - 35.2) < .05
        })()
        """)
        _ = try await js("document.querySelector('#theme-cancel').click(); await tabbymark.themePanel.whenSaved(); return true")
        try await verify("!document.querySelector('#theme-panel').open && Math.abs(parseFloat(getComputedStyle(document.querySelector('#body')).fontSize) - 16) < .05")

        // Final state for the restart check: paper writing is large and ruled;
        // reading is original; night has the character grid.
        _ = try await js("document.querySelector('#themes').value='paper'; await tabbymark.command('theme'); return true")
        try await wait("document.documentElement.dataset.theme === 'paper' && document.querySelector('#body h1')?.textContent === 'The Monospace Web'")
        _ = try await js("await tabbymark.command('write'); return true")
        try await wait("document.querySelector('#writing:not(.source) .cm-content')")
        try await verify("Math.abs(parseFloat(getComputedStyle(document.querySelector('#writing .cm-content')).fontSize) - tweakBase.size * 1.3) < .05 && document.documentElement.dataset.texture === 'lines'")
        _ = try await js("await tabbymark.command('leaf', {path:'monospace-zh.md'}); return true")
        try await wait("document.querySelector('#writing .cm-content').textContent.includes('# 在山间写作')")
        try await verify("Math.abs(parseFloat(getComputedStyle(document.querySelector('#writing .cm-content')).fontSize) - tweakBase.size * 1.3) < .05 && document.documentElement.dataset.texture === 'lines'")
        _ = try await js("await tabbymark.command('leaf', {path:'monospace-en.md'}); await tabbymark.command('write'); return true")
        try await wait("document.querySelector('#writing .cm-content').textContent.includes('# The Monospace Web')")
        try await verify("issues.length === 0")

        let finalSettings = Settings(home: home)
        try finalSettings.load()
        let finalPaper = finalSettings.themePrefs["paper"] as? JSON
        let finalWriting = finalPaper?["writing"] as? JSON
        let finalReading = finalPaper?["reading"] as? JSON
        let finalNight = finalSettings.themePrefs["night"] as? JSON
        let finalClassicShared = (finalSettings.themePrefs["classic"] as? JSON)?["shared"] as? JSON
        guard finalSettings.values["theme"] as? String == "paper",
              let finalPaper,
              let finalWriting,
              let finalReading,
              finalPaper["sync"] as? Bool == false,
              finalReading.isEmpty,
              abs(number(finalWriting["scale"]) - 1.3) < 0.001,
              abs(number(finalWriting["leading"]) - 1.8) < 0.001,
              finalWriting["texture"] as? String == "lines",
              let finalNight,
              (finalNight["shared"] as? JSON)?["texture"] as? String == "grid",
              finalClassicShared?.isEmpty == true else {
            throw EditorError("final theme settings were not retained: \(finalSettings.themePrefs)")
        }
        _ = try await js("await tabbymark.command('save'); return true")

        // Load the same settings in a fresh session/window to verify a restart.
        let restored = Session(settings: finalSettings)
        restored.restore()
        let second = EditorWindow(session: restored, resources: resources)
        let secondWeb = second.web
        second.window.setContentSize(NSSize(width: 1140, height: 780))
        second.window.orderBack(nil)
        second.load()
        func js2(_ source: String) async throws -> Any? {
            try await secondWeb.callAsyncJavaScript(source, arguments: [:], in: nil, contentWorld: .page)
        }
        func wait2(_ expression: String) async throws {
            for _ in 0..<160 {
                if let value = try? await js2("return !!(" + expression + ")") as? Bool, value == true { return }
                try await Task.sleep(nanoseconds: 30_000_000)
            }
            let detail = try await js2("return [document.querySelector('#themes')?.value, document.querySelector('#body')?.innerText?.slice(0,100), document.querySelector('.cm-content')?.innerText?.slice(0,100)]")
            throw EditorError("Waited for \(expression) \(String(describing: detail))")
        }
        try await wait2("document.querySelector('.current') && document.querySelector('.cm-content[contenteditable=true]')")
        try await wait2("document.documentElement.dataset.theme === 'paper' && document.documentElement.dataset.texture === 'lines'")
        let writeSize = try await js2("return parseFloat(getComputedStyle(document.querySelector('#writing .cm-content')).fontSize)") as? Double
        guard let writeSize else { throw EditorError("missing restored writing size") }
        _ = try await js2("await tabbymark.command('read'); return true")
        try await wait2("document.querySelector('#body h1')?.textContent === 'The Monospace Web'")
        let readSize = try await js2("return parseFloat(getComputedStyle(document.querySelector('#body')).fontSize)") as? Double
        let readingTextureOff = try await js2("return document.documentElement.dataset.texture === 'none'") as? Bool
        guard let readSize, abs(writeSize / 1.3 - readSize) < 0.1, readingTextureOff == true else {
            throw EditorError("restart did not apply split theme options: \(writeSize) / \(String(describing: readSize))")
        }
        _ = try await js2("await tabbymark.command('write'); return true")
        try await wait2("document.querySelector('#writing:not(.source) .cm-content')")
        try await wait2("Math.abs(parseFloat(getComputedStyle(document.querySelector('#writing .cm-content')).fontSize) - \(writeSize)) < .05 && document.documentElement.dataset.texture === 'lines'")
        second.window.orderOut(nil)

        // Sanitize bad theme data and migrate the older monospace grid flag.
        let fresh = Settings(home: home.appendingPathComponent("fresh", isDirectory: true))
        try fresh.load()
        let themeFile = fresh.themes.appendingPathComponent("sample.json")
        let themeBytes = Data(#"{"version":1,"name":"样例","tokens":{}}"#.utf8)
        try themeBytes.write(to: themeFile)
        try fresh.setThemePrefs(theme: "user:sample.json", prefs: ["shared": ["scale": 1.1]] as JSON)
        guard try Data(contentsOf: themeFile) == themeBytes else {
            throw EditorError("theme adjustments changed an imported theme file")
        }
        try fresh.setThemePrefs(theme: "paper", prefs: [
            "sync": true,
            "shared": ["scale": 99, "weight": 300, "paper": "nope", "texture": "grid", "extra": "ignored"],
            "reading": ["leading": 1.5, "weight": 600, "hanFont": "pingfang"],
        ])
        let reread = Settings(home: home.appendingPathComponent("fresh", isDirectory: true))
        try reread.load()
        guard let clean = reread.themePrefs["paper"] as? JSON,
              let cleanShared = clean["shared"] as? JSON,
              cleanShared["scale"] == nil, number(cleanShared["weight"]) == 300,
              cleanShared["paper"] == nil, cleanShared["texture"] as? String == "grid",
              cleanShared["extra"] == nil,
              let cleanReading = clean["reading"] as? JSON,
              abs(number(cleanReading["leading"]) - 1.5) < 0.001,
              number(cleanReading["weight"]) == 600 else {
            throw EditorError("invalid theme data was not sanitized: \(reread.themePrefs)")
        }
        let migratedHome = home.appendingPathComponent("migrated", isDirectory: true)
        let configDir = migratedHome.appendingPathComponent(".config/tabbymark", isDirectory: true)
        try manager.createDirectory(at: configDir, withIntermediateDirectories: true)
        try "{\"version\":1,\"theme\":\"monospace\",\"monospace\":{\"monoGrid\":true}}".write(
            to: configDir.appendingPathComponent("config.json"), atomically: true, encoding: .utf8)
        let migrated = Settings(home: migratedHome)
        try migrated.load()
        guard ((migrated.themePrefs["monospace"] as? JSON)?["shared"] as? JSON)?["texture"] as? String == "grid",
              (migrated.values["monospace"] as? JSON)?["monoGrid"] == nil else {
            throw EditorError("the old monospace grid flag was not migrated")
        }

        print("Theme options checks: \(elapsed()) ms")
        editor.window.orderOut(nil)
    }
}
