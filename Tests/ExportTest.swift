import AppKit
import WebKit
import PDFKit

@main @MainActor struct ExportTest {
    static let started = ProcessInfo.processInfo.systemUptime

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                try await run()
                print("Export window test passed.")
                exit(0)
            } catch {
                fputs("Export window test failed: \(error)\n", stderr)
                exit(1)
            }
        }
        app.run()
    }

    static func makePNG(_ url: URL, width: Int, height: Int, red: CGFloat, green: CGFloat, blue: CGFloat) throws {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw EditorError("无法创建测试图片。")
        }
        context.setFillColor(CGColor(red: red, green: green, blue: blue, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context.makeImage(), let data = NSBitmapImageRep(cgImage: image)
            .representation(using: .png, properties: [:]) else { throw EditorError("无法编码测试图片。") }
        try data.write(to: url)
    }

    static func count(of needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }

    static func brightness(of bitmap: NSBitmapImageRep) throws -> CGFloat {
        guard let color = bitmap.colorAt(x: 5, y: 5)?.usingColorSpace(.deviceRGB) else {
            throw EditorError("无法读取页面颜色。")
        }
        return 0.299 * color.redComponent + 0.587 * color.greenComponent + 0.114 * color.blueComponent
    }

    static func pageBrightness(_ page: PDFPage) throws -> CGFloat {
        let image = page.thumbnail(of: NSSize(width: 320, height: 460), for: .mediaBox)
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) else {
            throw EditorError("无法渲染 PDF 页面。")
        }
        return try brightness(of: bitmap)
    }

    static func run() async throws {
        func stage(_ label: String) {
            FileHandle.standardError.write(Data("ExportTest stage: \(label)\n".utf8))
        }
        let manager = FileManager.default
        let home = manager.temporaryDirectory.appendingPathComponent("TabbyMark-export-\(UUID().uuidString)", isDirectory: true)
        let folder = home.appendingPathComponent("随笔", isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: home) }
        try makePNG(folder.appendingPathComponent("tall.png"), width: 240, height: 1200, red: 0.55, green: 0.42, blue: 0.28)
        try makePNG(folder.appendingPathComponent("deferred.png"), width: 240, height: 1200, red: 0.1, green: 0.35, blue: 0.85)

        var long = "# 导出测试：山路\n\n这是一段未保存的中文正文，Mixed English 与标点都在。\n"
        for index in 1...80 {
            long += "\n段落编号 \(String(format: "%03d", index))：雨停以后，山风又翻过一页。Monospace 字体让中文与 English 混排。\n"
        }
        long += "\n![一张很长的图片](./tall.png)\n\n## 宽表\n\n| 地点 | 时间 | 备注 | 细项 | 结果 | 说明 |\n| --- | --- | --- | --- | --- | --- |\n| 山间小路 | 15 分钟 | 停留 | 表格唯一标记 | 通过 | 内容说明 |\n| 松林 | 30 分钟 | 继续 | 更多 | 完成 | 内容说明 |\n"
        long += "\n## 跨页代码\n\n~~~js\n"
        for index in 1...120 {
            long += "const codeLine\(String(format: "%03d", index)) = \"山间 \(index)\"\n"
        }
        long += "const veryLongLine = \"" + String(repeating: "山间长行", count: 60) + " LONG-CODE-LINE-END\"\n"
        long += "~~~\n\n## 结尾\n\n结尾标记 LAST-PARAGRAPH-END。\n"
        let longURL = folder.appendingPathComponent("export-long.md")
        try long.write(to: longURL, atomically: true, encoding: .utf8)
        let rows = (1...120).map { String(format: "ROW%03d sample text in a long paragraph.", $0) }
            .joined(separator: "  \n")
        try ("# 单段落分页\n\n" + rows + "\n").write(to: folder.appendingPathComponent("paragraph.md"),
            atomically: true, encoding: .utf8)
        try "# 短稿标题\n\n短文唯一标记。中文正文。\n".write(to: folder.appendingPathComponent("short.md"), atomically: true, encoding: .utf8)
        try "# 另一篇\n\n另一篇唯一标记 OTHER-ONLY。\n".write(to: folder.appendingPathComponent("other.md"), atomically: true, encoding: .utf8)
        try "# 准备期切换 A\n\n![A 文稿图片](./tall.png)\n\n~~~bash\nprintf 'A-ONLY'\n~~~\n".write(to: folder.appendingPathComponent("race.md"), atomically: true, encoding: .utf8)
        try "# 缺图测试\n\n![缺失的山路](./missing.png)\n\n缺图后的正文 MISSING-AFTER。\n".write(to: folder.appendingPathComponent("missing.md"), atomically: true, encoding: .utf8)
        var deferred = "# 延迟图片\n\n![首图](./tall.png)\n\n"
        for index in 1...250 { deferred += "中间段落编号 \(index)。用于验证长文末尾图片已加载。\n\n" }
        deferred += "![末图](./deferred.png)\n\n末尾文字 DEFERRED-END。\n"
        try deferred.write(to: folder.appendingPathComponent("deferred.md"), atomically: true, encoding: .utf8)

        let settings = Settings(home: home)
        try settings.load()
        // Export tests verify that exporting does not alter or auto-save drafts.
        try settings.update(["autoSave": "off"])
        try settings.remember(folder: folder, file: longURL)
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
        func wait(_ expression: String) async throws {
            for _ in 0..<200 {
                if let value = try? await js("return !!(" + expression + ")") as? Bool, value == true { return }
                try await Task.sleep(nanoseconds: 30_000_000)
            }
            let detail = try await js("return [issues, document.querySelector('#saved')?.textContent, document.querySelector('.current')?.dataset.path, document.querySelector('#title')?.textContent, document.querySelector('.cm-content')?.textContent?.slice(0, 180), document.querySelectorAll('#tabs .tab').length]")
            throw EditorError("Waited for \(expression): \(String(describing: detail))")
        }
        func verify(_ expression: String) async throws {
            if try await js("return Boolean(" + expression + ")") as? Bool != true {
                let detail = try await js("return [issues, document.querySelector('#export-status')?.textContent]")
                throw EditorError("Failed: \(expression) \(String(describing: detail))")
            }
        }
        func exportWait(_ item: ExportWindow) async throws {
            for _ in 0..<240 {
                if let value = try? await item.web.callAsyncJavaScript(
                    "return document.querySelector('#export-status')?.textContent", arguments: [:], in: nil, contentWorld: .page) as? String,
                   value.hasPrefix("已载入") { return }
                try await Task.sleep(nanoseconds: 30_000_000)
            }
            let state = try? await item.web.callAsyncJavaScript("return window.tabbymarkExport?.state()", arguments: [:], in: nil, contentWorld: .page)
            throw EditorError("Export preview did not load: \(String(describing: state))")
        }
        func exportState(_ item: ExportWindow) async throws -> JSON {
            let value = try await item.web.callAsyncJavaScript("return window.tabbymarkExport.state()", arguments: [:], in: nil, contentWorld: .page) as? String
            guard let value, let data = value.data(using: .utf8),
                  let state = try JSONSerialization.jsonObject(with: data) as? JSON else {
                throw EditorError("Missing export state.")
            }
            return state
        }
        func verifyExport(_ item: ExportWindow, _ expression: String) async throws {
            let value = try await item.web.callAsyncJavaScript("return Boolean(" + expression + ")",
                arguments: [:], in: nil, contentWorld: .page) as? Bool
            if value != true {
                let detail = try await item.web.callAsyncJavaScript("return [window.tabbymarkExport?.state(), document.querySelector('#export-status')?.textContent]",
                    arguments: [:], in: nil, contentWorld: .page)
                throw EditorError("Failed in export window: \(expression) \(String(describing: detail))")
            }
        }
        func payload() async throws -> JSON {
            let value = try await js("return await window.tabbymark.exportPayload()") as? JSON
            guard let value, value["html"] is String, value["style"] is String else { throw EditorError("No export payload.") }
            return value
        }

        try await wait("document.querySelector('.current') && document.querySelector('.cm-content[contenteditable=true]')")
        _ = try await js("await tabbymark.command('write'); document.querySelector('.cm-content').focus(); return true")
        try await wait("document.querySelector('.cm-content').textContent.includes('导出测试：山路')")
        _ = try await js("""
        document.querySelector('.cm-content').focus()
        document.execCommand('insertText', false, 'UNSAVED-END-MARKER 未保存结尾\\n\\n')
        return true
        """)
        try await wait("document.querySelector('.cm-content').textContent.includes('导出测试：山路')")
        try await wait("document.querySelector('#saved').textContent === '未保存'")
        let beforeMode = try await js("return JSON.stringify({ reading: document.querySelector('#reading').hidden, writing: document.querySelector('#writing').hidden })") as? String
        let firstPayload = try await payload()
        stage("initial payload captured")
        let afterMode = try await js("return JSON.stringify({ reading: document.querySelector('#reading').hidden, writing: document.querySelector('#writing').hidden })") as? String
        guard beforeMode == afterMode else { throw EditorError("export payload changed the editor view") }
        guard let firstHTML = firstPayload["html"] as? String, firstHTML.contains("UNSAVED-END-MARKER"),
              let firstData = firstPayload["data"] as? JSON, firstData["theme"] as? String == "classic",
              firstPayload["suggestedName"] as? String == "export-long" else {
            throw EditorError("payload did not capture the latest reading layout")
        }
        guard try String(contentsOf: longURL, encoding: .utf8) == long else { throw EditorError("payload changed the source file") }

        let first = ExportWindow(session: session, resources: resources, payload: firstPayload)
        first.show()
        try await exportWait(first)
        try await verifyExport(first, "document.querySelector('meta[http-equiv=Content-Security-Policy]')?.content.includes(\"connect-src 'none'\") && !document.querySelector('#export-go').disabled")
        try await verifyExport(first, "document.querySelector('#body').innerText.includes('UNSAVED-END-MARKER')")
        first.web.load(URLRequest(url: URL(string: "https://example.invalid/untrusted")!))
        try await Task.sleep(nanoseconds: 500_000_000)
        let previewStillLoaded = try? await first.web.callAsyncJavaScript(
            "return Boolean(window.tabbymarkExport && document.querySelector('#body')?.innerText.includes('UNSAVED-END-MARKER'))",
            arguments: [:], in: nil, contentWorld: .page) as? Bool
        guard previewStillLoaded == true else {
            throw EditorError("export preview accepted an external top-level navigation to \(String(describing: first.web.url))")
        }
        let firstState = try await exportState(first)
        guard let firstMissing = firstState["missing"] as? [String], firstMissing.isEmpty else {
            throw EditorError("an image beyond two screens was reported missing")
        }
        _ = try await js("await tabbymark.command('leaf', {path:'other.md'}); return true")
        try await wait("document.querySelector('.cm-content').textContent.includes('另一篇唯一标记')")
        let pdfURL = folder.appendingPathComponent("long.pdf")
        let firstOptions: JSON = ["palette": "plain", "texture": "follow", "orientation": "portrait"]
        let disabledButtonCanPage = try await first.web.callAsyncJavaScript("""
        window.tabbymarkExport.setBusy(true)
        try {
          const info = JSON.parse(await window.tabbymarkExport.beginPaging(options))
          return info.pages > 0
        } finally {
          window.tabbymarkExport.endPaging()
          window.tabbymarkExport.setBusy(false)
        }
        """, arguments: ["options": firstOptions], in: nil, contentWorld: .page) as? Bool
        guard disabledButtonCanPage == true else { throw EditorError("export should paginate after disabling the export button") }
        let pdfFiles = try await first.exportForTesting(format: "pdf", options: firstOptions, to: pdfURL)
        guard pdfFiles.count == 1, let document = PDFDocument(url: pdfFiles[0]) else { throw EditorError("PDF was not created") }
        let pageCount = document.pageCount
        stage("portrait PDF rendered: pages=\(pageCount)")
        guard pageCount > 1 else { throw EditorError("The long test document did not paginate: \(pageCount)") }
        let text = document.string ?? ""
        guard !text.contains("另一篇唯一标记"), text.contains("UNSAVED-END-MARKER") else {
            throw EditorError("export used the switched tab or lost the unsaved text")
        }
        guard !document.findString("中文", withOptions: []).isEmpty else { throw EditorError("PDF Chinese text is not searchable") }
        for index in 1...80 {
            let marker = "段落编号 " + String(format: "%03d", index)
            guard count(of: marker, in: text) == 1 else {
                throw EditorError("PDF page seam lost or repeated \(marker)")
            }
        }
        let codeLines = count(of: "const codeLine", in: text)
        guard codeLines == 120 else { throw EditorError("PDF pagination lost code lines: \(codeLines)") }
        let compactText = text.components(separatedBy: .whitespacesAndNewlines).joined()
        guard compactText.contains("一张很长的图片"), compactText.contains("表格唯一标记"),
              compactText.contains("LONG-CODE-LINE-END"),
              text.contains("LAST-PARAGRAPH-END") else {
            throw EditorError("PDF lost the table or ending")
        }
        for page in 0..<pageCount {
            guard let box = document.page(at: page)?.bounds(for: .mediaBox), abs(box.width - 595.28) < 2, abs(box.height - 841.89) < 2 else {
                throw EditorError("PDF page is not A4 portrait")
            }
            let pageText = document.page(at: page)?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !["宽表", "跨页代码", "结尾"].contains(pageText) else {
                throw EditorError("PDF left a heading alone at the page edge")
            }
        }
        guard let firstPage = document.page(at: 0), try pageBrightness(firstPage) > 0.9 else {
            throw EditorError("Plain PDF page did not have a white background")
        }
        try await verifyExport(first, "!document.documentElement.classList.contains('export-paging')")
        let landscapeFiles = try await first.exportForTesting(format: "pdf",
            options: ["palette": "plain", "texture": "follow", "orientation": "landscape"],
            to: folder.appendingPathComponent("long-landscape.pdf"))
        guard let landscapeDocument = PDFDocument(url: landscapeFiles[0]), let landscapeBox = landscapeDocument.page(at: 0)?.bounds(for: .mediaBox),
              abs(landscapeBox.width - 841.89) < 2, abs(landscapeBox.height - 595.28) < 2,
              landscapeDocument.string?.contains("UNSAVED-END-MARKER") == true else {
            throw EditorError("A4 landscape PDF was not created correctly")
        }
        _ = try await js("await tabbymark.command('leaf', {path:'export-long.md'}); return true")
        try await wait("document.querySelector('.cm-content').textContent.includes('UNSAVED-END-MARKER')")
        guard session.dirty, session.draft.contains("UNSAVED-END-MARKER") else { throw EditorError("export changed the draft") }
        guard try String(contentsOf: longURL, encoding: .utf8) == long else { throw EditorError("export saved the source") }

        _ = try await js("await tabbymark.command('leaf', {path:'deferred.md'}); await tabbymark.command('read'); return true")
        try await wait("document.querySelector('#body').textContent.includes('DEFERRED-END')")
        let deferredWindow = ExportWindow(session: session, resources: resources, payload: try await payload())
        deferredWindow.show()
        try await exportWait(deferredWindow)
        let deferredState = try await exportState(deferredWindow)
        guard (deferredState["missing"] as? [String])?.isEmpty == true else {
            throw EditorError("an offscreen image was missing after eager loading")
        }
        try await verifyExport(deferredWindow, "[...document.querySelectorAll('#body img')].length === 2 && [...document.querySelectorAll('#body img')].every(image => image.complete && image.naturalWidth > 0) && !document.querySelector('#export-go').disabled")
        deferredWindow.window.performClose(nil)

        _ = try await js("await tabbymark.command('leaf', {path:'paragraph.md'}); await tabbymark.command('read'); return true")
        try await wait("document.querySelector('#body').innerText.includes('ROW120')")
        let paragraphWindow = ExportWindow(session: session, resources: resources, payload: try await payload())
        paragraphWindow.show()
        try await exportWait(paragraphWindow)
        let paragraphPDFs = try await paragraphWindow.exportForTesting(format: "pdf", options: firstOptions,
            to: folder.appendingPathComponent("paragraph.pdf"))
        guard let paragraphPDF = PDFDocument(url: paragraphPDFs[0]), paragraphPDF.pageCount > 1,
              let paragraphText = paragraphPDF.string else { throw EditorError("single paragraph did not paginate") }
        var previous = paragraphText.startIndex
        for index in 1...120 {
            let marker = String(format: "ROW%03d", index)
            guard count(of: marker, in: paragraphText) == 1,
                  let range = paragraphText.range(of: marker), range.lowerBound >= previous else {
                throw EditorError("single paragraph repeated, skipped, or reordered \(marker)")
            }
            previous = range.upperBound
        }
        let paragraphJPGs = try await paragraphWindow.exportForTesting(format: "jpg",
            options: ["palette": "reading", "texture": "follow", "orientation": "portrait"],
            to: folder.appendingPathComponent("paragraph.jpg"))
        guard paragraphJPGs.count == paragraphPDF.pageCount,
              Set(try paragraphJPGs.map { try Data(contentsOf: $0) }).count > 1 else {
            throw EditorError("single paragraph JPG pages repeated or differed from PDF pagination")
        }
        paragraphWindow.window.performClose(nil)

        let nested = (1...45).map {
            String(format: "%d. LIST%03d\n   - NEST%03d", $0, $0, $0)
        }.joined(separator: "\n")
        let quotes = (1...50).map { String(format: "> QUOTE%03d：引用块连续分页。", $0) }.joined(separator: "\n")
        let tableRows = (1...80).map { String(format: "| TABLE%03d | 跨页单元格内容 |", $0) }.joined(separator: "\n")
        let structural = "# 结构分页\n\n## 嵌套列表\n\n\(nested)\n\n## 引用\n\n\(quotes)\n\n## 跨页表格\n\n| 编号 | 内容 |\n| --- | --- |\n\(tableRows)\n\n## 结束\n\nBLOCKS-END。\n"
        try structural.write(to: folder.appendingPathComponent("blocks.md"), atomically: true, encoding: .utf8)
        _ = try await js("await tabbymark.command('leaf', {path:'blocks.md'}); await tabbymark.command('read'); return true")
        try await wait("document.querySelector('#body').textContent.includes('BLOCKS-END')")
        let blocksWindow = ExportWindow(session: session, resources: resources, payload: try await payload())
        blocksWindow.show()
        try await exportWait(blocksWindow)
        let blocksFiles = try await blocksWindow.exportForTesting(format: "pdf", options: firstOptions,
            to: folder.appendingPathComponent("blocks.pdf"))
        guard let blocksPDF = PDFDocument(url: blocksFiles[0]), blocksPDF.pageCount > 3,
              let blocksText = blocksPDF.string else { throw EditorError("nested lists and long tables did not paginate") }
        var previousStructural = blocksText.startIndex
        for index in 1...45 {
            for prefix in ["LIST", "NEST"] {
                let marker = prefix + String(format: "%03d", index)
                guard count(of: marker, in: blocksText) == 1,
                      let range = blocksText.range(of: marker), range.lowerBound >= previousStructural else {
                    throw EditorError("structural pagination repeated, skipped, or reordered \(marker)")
                }
                previousStructural = range.upperBound
            }
        }
        for index in 1...50 {
            let marker = "QUOTE" + String(format: "%03d", index)
            guard count(of: marker, in: blocksText) == 1,
                  let range = blocksText.range(of: marker), range.lowerBound >= previousStructural else {
                throw EditorError("blockquote pagination repeated, skipped, or reordered \(marker)")
            }
            previousStructural = range.upperBound
        }
        for index in 1...80 {
            let marker = "TABLE" + String(format: "%03d", index)
            guard count(of: marker, in: blocksText) == 1,
                  let range = blocksText.range(of: marker), range.lowerBound >= previousStructural else {
                throw EditorError("table pagination repeated, skipped, or reordered \(marker)")
            }
            previousStructural = range.upperBound
        }
        guard blocksText.range(of: "BLOCKS-END")?.lowerBound ?? blocksText.startIndex >= previousStructural else {
            throw EditorError("structural pagination skipped the ending")
        }
        blocksWindow.window.performClose(nil)

        let jpgFiles = try await first.exportForTesting(format: "jpg", options: ["palette": "reading", "texture": "follow", "orientation": "portrait"], to: folder.appendingPathComponent("long.jpg"))
        guard jpgFiles.count == pageCount else { throw EditorError("JPG segmentation differs from PDF pages: \(jpgFiles.count) / \(pageCount)") }
        guard jpgFiles.first?.lastPathComponent == "long-01.jpg",
              jpgFiles.last?.lastPathComponent == String(format: "long-%02d.jpg", pageCount) else {
            throw EditorError("Long JPG numbering did not start at 01 and continue in order")
        }
        for file in jpgFiles {
            guard let data = try? Data(contentsOf: file), let bitmap = NSBitmapImageRep(data: data) else { throw EditorError("Invalid JPG") }
            guard bitmap.pixelsWide == 1240 else { throw EditorError("JPG width was \(bitmap.pixelsWide)") }
        }
        guard jpgFiles.allSatisfy({ $0.deletingPathExtension().lastPathComponent.contains("-") }) else { throw EditorError("Long JPGs were not numbered") }

        first.window.performClose(nil)
        _ = try await js("await tabbymark.command('leaf', {path:'short.md'}); return true")
        try await wait("document.querySelector('.cm-content').textContent.includes('短文唯一标记')")
        _ = try await js("await tabbymark.command('read'); return true")
        try await wait("document.querySelector('#body h1')?.textContent === '短稿标题'")
        let shortPayload = try await payload()
        guard shortPayload["suggestedName"] as? String == "short" else { throw EditorError("saved filename was not the suggestion") }
        let short = ExportWindow(session: session, resources: resources, payload: shortPayload)
        short.show()
        try await exportWait(short)
        let shortFiles = try await short.exportForTesting(format: "jpg", options: ["palette": "reading", "texture": "follow", "orientation": "portrait"], to: folder.appendingPathComponent("short.jpg"))
        guard shortFiles.count == 1, shortFiles[0].lastPathComponent == "short.jpg",
              let shortBitmap = NSBitmapImageRep(data: try Data(contentsOf: shortFiles[0])), shortBitmap.pixelsWide == 1240 else {
            throw EditorError("Short JPG was not a single 1240px image")
        }
        let jpegFiles = try await short.exportForTesting(format: "jpg", options: ["palette": "reading", "texture": "follow", "orientation": "portrait"], to: folder.appendingPathComponent("short.jpeg"))
        guard jpegFiles.count == 1, jpegFiles[0].lastPathComponent == "short.jpeg" else {
            throw EditorError("JPG export changed the chosen .jpeg extension")
        }
        short.window.performClose(nil)

        _ = try await js("await tabbymark.command('leaf', {path:'missing.md'}); await tabbymark.command('write'); return true")
        try await wait("document.querySelector('.cm-content').textContent.includes('缺图测试')")
        let missingPayload = try await payload()
        let missing = ExportWindow(session: session, resources: resources, payload: missingPayload)
        missing.show()
        try await exportWait(missing)
        let missingState = try await exportState(missing)
        guard let missingList = missingState["missing"] as? [String], missingList.contains("缺失的山路") else {
            throw EditorError("missing image was not listed")
        }
        try await verifyExport(missing, "document.querySelector('#export-warnings').hidden === false && document.querySelector('#export-warnings').textContent.includes('缺失的山路')")
        let missingFiles = try await missing.exportForTesting(format: "pdf", options: firstOptions, to: folder.appendingPathComponent("missing.pdf"))
        guard let missingDocument = PDFDocument(url: missingFiles[0]), let missingText = missingDocument.string else {
            throw EditorError("missing image PDF was not created")
        }
        guard missingText.contains("缺失的山路") && missingText.contains("MISSING-AFTER") else { throw EditorError("missing image placeholder was not exported") }
        missing.window.performClose(nil)

        _ = try await js("""
        await tabbymark.command('leaf', {path:'short.md'})
        await tabbymark.command('read')
        document.querySelector('#themes').value = 'night'
        await tabbymark.command('theme')
        return true
        """)
        try await wait("document.documentElement.dataset.theme === 'night' && document.querySelector('#body h1')?.textContent === '短稿标题'")
        let nightPayload = try await payload()
        guard let nightData = nightPayload["data"] as? JSON, nightData["theme"] as? String == "night" else {
            throw EditorError("night reading theme was not captured")
        }
        let night = ExportWindow(session: session, resources: resources, payload: nightPayload)
        night.show()
        try await exportWait(night)
        let typeScript = "const s = document.querySelector('#export-format'); s.value = '%@'; s.dispatchEvent(new Event('change', {bubbles:true})); return document.querySelector('#export-palette').value"
        guard try await night.web.callAsyncJavaScript(String(format: typeScript, "jpg"),
            arguments: [:], in: nil, contentWorld: .page) as? String == "reading" else {
            throw EditorError("JPG did not default to the reading palette")
        }
        guard try await night.web.callAsyncJavaScript(String(format: typeScript, "pdf"),
            arguments: [:], in: nil, contentWorld: .page) as? String == "plain" else {
            throw EditorError("PDF did not default to the plain palette")
        }
        let nightFiles = try await night.exportForTesting(format: "pdf",
            options: ["palette": "reading", "texture": "follow", "orientation": "portrait"],
            to: folder.appendingPathComponent("night.pdf"))
        guard let nightDocument = PDFDocument(url: nightFiles[0]), let nightText = nightDocument.string else {
            throw EditorError("night PDF was not created")
        }
        guard nightText.contains("中文"), !nightDocument.findString("中文", withOptions: []).isEmpty else {
            throw EditorError("PDF Chinese font guard did not preserve a searchable text layer")
        }
        guard let nightPage = nightDocument.page(at: 0), try pageBrightness(nightPage) < 0.5 else {
            throw EditorError("Night PDF did not use the reading paper colour")
        }
        let nightJpg = try await night.exportForTesting(format: "jpg",
            options: ["palette": "reading", "texture": "follow", "orientation": "portrait"],
            to: folder.appendingPathComponent("night.jpg"))
        guard nightJpg.count == 1, let nightBitmap = NSBitmapImageRep(data: try Data(contentsOf: nightJpg[0])),
              nightBitmap.pixelsWide == 1240, try brightness(of: nightBitmap) < 0.5 else {
            throw EditorError("Night JPG did not use the reading paper colour")
        }

        _ = try await js("await tabbymark.command('adjustTheme'); return true")
        try await wait("document.querySelector('#theme-panel').open")
        _ = try await js("const sync=document.querySelector('#theme-sync');sync.checked=false;sync.dispatchEvent(new Event('change',{bubbles:true}));const paper=document.querySelector('#theme-paper');paper.value='white';paper.dispatchEvent(new Event('change',{bubbles:true}));await tabbymark.themePanel.whenSaved();document.querySelector('#theme-done').click();return true")
        _ = try await js("await tabbymark.command('write'); return true")
        try await wait("document.querySelector('.cm-content[contenteditable=true]') && document.documentElement.dataset.codeTone === 'dark'")
        let beforeExportTone = try await js("return document.documentElement.dataset.codeTone") as? String
        let scopedPayload = try await payload()
        let afterExportTone = try await js("return document.documentElement.dataset.codeTone") as? String
        guard beforeExportTone == "dark", afterExportTone == "dark",
              (scopedPayload["data"] as? JSON)?["codeTone"] as? String == "light",
              scopedPayload["surfaceStyle"] as? String != nil else {
            throw EditorError("reading export styling changed the writing code tone or lost scoped styles")
        }
        _ = try await js("await tabbymark.command('read'); return true")
        let scoped = ExportWindow(session: session, resources: resources, payload: scopedPayload)
        scoped.show()
        try await exportWait(scoped)
        try await verifyExport(scoped, "document.documentElement.dataset.codeTone === 'light' && getComputedStyle(document.querySelector('#reading')).backgroundColor === 'rgb(255, 255, 255)'")
        let scopedFiles = try await scoped.exportForTesting(format: "jpg",
            options: ["palette": "reading", "texture": "follow", "orientation": "portrait"],
            to: folder.appendingPathComponent("night-reading-white.jpg"))
        guard let scopedBitmap = NSBitmapImageRep(data: try Data(contentsOf: scopedFiles[0])), try brightness(of: scopedBitmap) > 0.9 else {
            throw EditorError("theme reading paper was not scoped into the export")
        }
        scoped.window.performClose(nil)
        night.window.performClose(nil)

        _ = try await js("await tabbymark.command('new'); return true")
        try await wait("document.querySelector('#saved').textContent === '新文稿'")
        _ = try await js("""
        document.querySelector('.cm-content').focus()
        document.execCommand('insertText', false, '# 山路手记\\n\\n新稿正文 UNSAVED-NEW。')
        return true
        """)
        try await wait("document.querySelector('.cm-content').textContent.includes('山路手记')")
        let newPayload = try await payload()
        guard newPayload["suggestedName"] as? String == "山路手记" else {
            throw EditorError("untitled export did not use the first heading: \(String(describing: newPayload["suggestedName"]))")
        }
        guard session.dirty, session.document.url == nil else { throw EditorError("untitled state changed") }
        let focusBefore = try await js("return document.activeElement?.className ?? ''") as? String
        guard focusBefore?.contains("cm-content") == true else { throw EditorError("editor was not focused before export") }
        let knownWindows = Set(NSApp.windows.map { ObjectIdentifier($0) })
        editor.beginExport()
        editor.beginExport()
        var opened: NSWindow?
        for _ in 0..<200 {
            opened = NSApp.windows.first { !knownWindows.contains(ObjectIdentifier($0)) && $0.title.hasPrefix("导出 · ") }
            if opened != nil { break }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        guard let opened, opened.title == "导出 · 山路手记", let openedWeb = opened.contentView as? WKWebView else {
            throw EditorError("editor.beginExport did not open the export window")
        }
        var menuExportLoaded = false
        for _ in 0..<240 {
            if let status = try? await openedWeb.callAsyncJavaScript("return document.querySelector('#export-status')?.textContent",
                arguments: [:], in: nil, contentWorld: .page) as? String, status.hasPrefix("已载入") {
                menuExportLoaded = true
                break
            }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        guard menuExportLoaded else { throw EditorError("editor.beginExport did not load the current document") }
        let duplicatePreviews = NSApp.windows.filter {
            !knownWindows.contains(ObjectIdentifier($0)) && $0.title.hasPrefix("导出 · ")
        }
        guard duplicatePreviews.count == 1 else { throw EditorError("repeated clicks opened \(duplicatePreviews.count) export previews") }
        _ = try? await openedWeb.callAsyncJavaScript("document.querySelector('#export-cancel').click(); return true",
            arguments: [:], in: nil, contentWorld: .page)
        var exportClosed = false
        for _ in 0..<200 {
            if !opened.isVisible { exportClosed = true; break }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        guard exportClosed else { throw EditorError("export cancel did not close the preview window") }
        try await Task.sleep(nanoseconds: 40_000_000)
        let focusAfter = try await js("return document.activeElement?.className ?? ''") as? String
        guard focusAfter == focusBefore else { throw EditorError("export cancel did not restore editor focus") }
        guard session.dirty else { throw EditorError("opening export cleared the unsaved marker") }
        try await verify("issues.length === 0")

        // Freeze document identity, title, theme, body and image scheme before lazy grammar loading.
        _ = try await js("await tabbymark.command('leaf', {path:'race.md'}); return true")
        try await wait("document.querySelector('.cm-content').textContent.includes('A-ONLY')")
        _ = try await js("document.querySelector('#themes').value='classic'; await tabbymark.command('theme'); return true")
        try await wait("document.documentElement.dataset.theme === 'classic'")
        let raceTabID = session.id
        let raceRequestID = "test-export-request-1"
        let raceImages = session.imageSnapshot(for: raceTabID)
        guard raceImages?.tabID == raceTabID else { throw EditorError("export preparation did not capture source image boundary") }
        stage("starting preparation race with lazy grammar")
        let raceValue = try await web.callAsyncJavaScript("""
        const pending = window.tabbymark.exportPayload(raceTabID, raceRequestID)
        await window.tabbymark.command('leaf', {path:'other.md'})
        document.querySelector('#themes').value='night'
        await window.tabbymark.command('theme')
        return await pending
        """, arguments: ["raceTabID": raceTabID, "raceRequestID": raceRequestID], in: nil, contentWorld: .page) as? JSON
        stage("preparation race returned")
        let raceHTML = raceValue?["html"] as? String ?? ""
        let raceData = raceValue?["data"] as? JSON ?? [:]
        let raceChecks = [
            "tab=\(raceValue?["tabID"] as? String == raceTabID)",
            "request=\(raceValue?["requestID"] as? String == raceRequestID)",
            "name=\(raceValue?["suggestedName"] as? String ?? "nil")",
            "A=\(raceHTML.contains("A-ONLY"))",
            "B=\(raceHTML.contains("OTHER-ONLY"))",
            "image=\(raceHTML.contains("tabbymark-image://\(raceTabID)/tall.png"))",
            "theme=\(raceData["theme"] as? String ?? "nil")",
            "alive=\(session.containsTab(raceTabID))"
        ].joined(separator: ", ")
        guard raceValue?["tabID"] as? String == raceTabID,
              raceValue?["requestID"] as? String == raceRequestID,
              raceValue?["suggestedName"] as? String == "race",
              raceHTML.contains("A-ONLY"), !raceHTML.contains("OTHER-ONLY"),
              raceHTML.contains("tabbymark-image://\(raceTabID)/.%2Ftall.png"),
              raceData["theme"] as? String == "classic", session.containsTab(raceTabID) else {
            throw EditorError("export preparation snapshot mismatch: \(raceChecks)")
        }
        _ = try await js("document.querySelector('#themes').value='classic'; await tabbymark.command('theme'); return true")

        // CR-P0-03 & CR-P1-07 regressions:
        // 1. Snapshot isolation: closing the source tab in the main window must not break export images.
        let isoDoc = folder.appendingPathComponent("iso.md")
        try "# 隔离导出\n\n[跳到第二节](#section-two)\n\n[恶意重载](./export.html)\n\n![快照图](./tall.png)\n\n## Section Two\n\nISO-END\n".write(to: isoDoc, atomically: true, encoding: .utf8)
        _ = try await js("await tabbymark.command('leaf', {path:'iso.md'}); return true")
        try await wait("document.querySelector('.cm-content').textContent.includes('ISO-END')")
        let isoSnapshot = session.imageSnapshot()
        let isoPayload = try await payload()
        // Switch away and close the source tab before the export window even loads!
        let isoTabID = session.id
        _ = try await js("await tabbymark.command('leaf', {path:'short.md'}); await tabbymark.command('closeTab', {target:'\(isoTabID)'}); return true")
        try await wait("document.querySelector('.cm-content').textContent.includes('短文唯一标记')")
        let isoWindow = ExportWindow(session: session, resources: resources, payload: isoPayload, imageSnapshot: isoSnapshot)
        isoWindow.show()
        try await exportWait(isoWindow)
        try await verifyExport(isoWindow, "[...document.querySelectorAll('#body img')].length === 1 && document.querySelector('#body img').naturalWidth > 0")
        let isoBeforeURL = isoWindow.web.url?.standardizedFileURL
        // Clicking an internal anchor or export.html link must NOT reload the export preview.
        _ = try await isoWindow.web.callAsyncJavaScript("""
        const links = [...document.querySelectorAll('#body a')]
        links.find(a => a.getAttribute('href') === '#section-two')?.click()
        links.find(a => a.getAttribute('href') === './export.html')?.click()
        return true
        """, arguments: [:], in: nil, contentWorld: .page)
        try await Task.sleep(nanoseconds: 120_000_000)
        guard isoWindow.web.url?.standardizedFileURL == isoBeforeURL else {
            throw EditorError("export preview reloaded after clicking link")
        }
        try await verifyExport(isoWindow, "!document.querySelector('#export-go').disabled && document.querySelector('#body').textContent.includes('ISO-END')")
        // Verify no .tabbymark-export-* staging directory is created inside output dir and 0555 dir returns Chinese error.
        let roDir = home.appendingPathComponent("readonly-export", isDirectory: true)
        try manager.createDirectory(at: roDir, withIntermediateDirectories: true)
        try manager.setAttributes([.posixPermissions: 0o555], ofItemAtPath: roDir.path)
        defer { try? manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: roDir.path) }
        var roExportError = ""
        do {
            _ = try await isoWindow.exportForTesting(format: "pdf", options: firstOptions, to: roDir.appendingPathComponent("out.pdf"))
        } catch {
            roExportError = error.localizedDescription
        }
        guard roExportError.contains("只读"), !roExportError.contains(".tabbymark-export-") else {
            throw EditorError("unexpected read-only export error: \(roExportError)")
        }
        let targetDirItems = try manager.contentsOfDirectory(atPath: folder.path)
        guard !targetDirItems.contains(where: { $0.hasPrefix(".tabbymark-export-") }) else {
            throw EditorError("export leaked .tabbymark-export-* staging directory in target folder")
        }
        isoWindow.setBusyForTesting(true)
        guard isoWindow.isBusy else { throw EditorError("export window did not report busy") }
        isoWindow.setBusyForTesting(false)
        isoWindow.window.close()
        editor.window.orderOut(nil)
    }
}
