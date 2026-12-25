import AppKit
import WebKit
import PDFKit
import UniformTypeIdentifiers
import CoreGraphics

struct ExportCancelled: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

final class ExportImages: NSObject, WKURLSchemeHandler {
    private let snapshot: ExportImageSnapshot?
    init(snapshot: ExportImageSnapshot?) { self.snapshot = snapshot }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        do {
            guard let snapshot,
                  url.scheme == "tabbymark-image",
                  url.host == snapshot.tabID,
                  let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath.dropFirst().removingPercentEncoding else {
                throw EditorError("无法定位图片。")
            }
            let file = try LocalFiles.relative(path, from: snapshot.base, in: snapshot.root)
            guard let mime = LocalFiles.images[file.pathExtension.lowercased()] else {
                throw EditorError("不支持此图片格式。")
            }
            try LocalFiles.check(file)
            let data = try Data(contentsOf: file)
            task.didReceive(URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: nil))
            task.didReceive(data)
            task.didFinish()
        } catch { task.didFailWithError(error) }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

final class ExportWindow: NSObject, NSWindowDelegate, WKNavigationDelegate, WKScriptMessageHandlerWithReply {
    let session: Session
    let payload: JSON
    let window: NSWindow
    let web: WKWebView
    private let page: URL
    private let jpgWidth = 1240
    private var busy = false
    var isBusy: Bool { busy }
    private var loaded = false
    private var navigationGeneration = 0
    var onClose: (() -> Void)?

    init(session: Session, resources: URL, payload: JSON, imageSnapshot: ExportImageSnapshot? = nil) {
        self.session = session
        self.payload = payload
        self.page = resources.appendingPathComponent("export.html").absoluteURL
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let snapshot = imageSnapshot ?? session.imageSnapshot()
        configuration.setURLSchemeHandler(ExportImages(snapshot: snapshot), forURLScheme: "tabbymark-image")
        web = ClickThroughWKWebView(frame: .zero, configuration: configuration)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 790),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable],
                          backing: .buffered, defer: false)
        super.init()
        window.title = "导出 · " + (payload["title"] as? String ?? "未命名")
        window.minSize = NSSize(width: 760, height: 540)
        window.contentView = web
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center()
        configuration.userContentController.addScriptMessageHandler(WeakScriptMessageHandler(self), contentWorld: .page, name: "exporter")
        web.navigationDelegate = self
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if busy {
            let alert = NSAlert()
            alert.messageText = "正在导出"
            alert.informativeText = "请等待当前导出完成后再关闭窗口。"
            alert.runModal()
            return false
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "exporter")
        web.navigationDelegate = nil
        onClose?()
    }

    private func isPreviewURL(_ url: URL) -> Bool {
        guard var requested = URLComponents(url: url, resolvingAgainstBaseURL: false),
              var expected = URLComponents(url: page, resolvingAgainstBaseURL: false) else { return false }
        requested.fragment = nil
        expected.fragment = nil
        return requested.url?.standardizedFileURL == expected.url?.standardizedFileURL
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        guard webView === web else { return }
        navigationGeneration += 1
        loaded = false
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === web, let url = webView.url, isPreviewURL(url) else { return }
        let generation = navigationGeneration
        Task { @MainActor in
            do {
                _ = try await web.callAsyncJavaScript("return await window.tabbymarkExport.setArticle(payload)",
                    arguments: ["payload": payload], in: nil, contentWorld: .page)
                guard generation == navigationGeneration, let current = web.url, isPreviewURL(current) else { return }
                loaded = true
            } catch {
                _ = try? await web.callAsyncJavaScript("window.tabbymarkExport?.setStatus('载入导出文稿失败。')",
                    arguments: [:], in: nil, contentWorld: .page)
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        _ = error
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.name == "exporter", message.webView === web, message.frameInfo.isMainFrame,
              let source = message.frameInfo.request.url, isPreviewURL(source), loaded,
              let body = message.body as? JSON,
              let type = body["type"] as? String else {
            replyHandler(nil, "无效的导出请求。")
            return
        }
        if type == "cancel" {
            replyHandler(NSNull(), nil)
            window.performClose(nil)
            return
        }
        if type == "external" {
            if let address = body["href"] as? String, let url = URL(string: address),
               ["https", "http"].contains(url.scheme?.lowercased()), url.host != nil {
                NSWorkspace.shared.open(url)
            }
            replyHandler(NSNull(), nil)
            return
        }
        guard type == "export", let options = body["options"] as? JSON else {
            replyHandler(nil, "未知的导出请求。")
            return
        }
        guard !busy else {
            replyHandler(nil, "正在导出，请稍候。")
            return
        }
        busy = true
        Task { @MainActor in
            do {
                let reply = try await performExport(options)
                busy = false
                replyHandler(reply, nil)
            } catch let error as ExportCancelled {
                busy = false
                replyHandler(["cancelled": true, "message": error.message], nil)
            } catch {
                busy = false
                replyHandler(nil, exportErrorMessage(error))
            }
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard webView === web, let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        if isPreviewURL(url), navigationAction.targetFrame?.isMainFrame == true,
           navigationAction.navigationType == .other {
            decisionHandler(.allow)
            return
        }
        if navigationAction.navigationType == .linkActivated,
           ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            NSWorkspace.shared.open(url)
        }
        decisionHandler(.cancel)
    }

    private func readJSON(_ value: Any?) throws -> JSON {
        guard let text = value as? String, let data = text.data(using: .utf8),
              let object = try JSONSerialization.jsonObject(with: data) as? JSON else {
            throw EditorError("无法读取版式信息。")
        }
        return object
    }

    private func runExportScript(_ expression: String, arguments: JSON = [:]) async throws -> Any? {
        let source = """
        return await (async () => {
          try { return JSON.stringify({ok: true, value: await (\(expression))}) }
          catch (error) {
            return JSON.stringify({ok: false, error: {
              name: String(error?.name || 'Error'), message: String(error?.message || error),
              stack: String(error?.stack || '')
            }})
          }
        })()
        """
        let raw = try await web.callAsyncJavaScript(source, arguments: arguments, in: nil, contentWorld: .page)
        guard let text = raw as? String, let data = text.data(using: .utf8),
              let result = try JSONSerialization.jsonObject(with: data) as? JSON else {
            throw EditorError("无法读取导出脚本的执行结果。")
        }
        if result["ok"] as? Bool != true {
            let detail = result["error"] as? JSON ?? [:]
            let name = detail["name"] as? String ?? "Error"
            let message = detail["message"] as? String ?? "未知的脚本异常"
            throw EditorError("导出脚本异常（\(name)）：\(message)")
        }
        return result["value"]
    }

    private func exportErrorMessage(_ error: Error) -> String {
        let native = error as NSError
        if let message = native.userInfo["WKJavaScriptExceptionMessage"] as? String,
           !message.isEmpty {
            let line = native.userInfo["WKJavaScriptExceptionLineNumber"] as? Int
            let column = native.userInfo["WKJavaScriptExceptionColumnNumber"] as? Int
            let location: String
            if let line, let column {
                location = "（第 \(line) 行，第 \(column) 列）"
            } else if let line {
                location = "（第 \(line) 行）"
            } else {
                location = ""
            }
            return "导出脚本失败：\(message)\(location)"
        }
        if native.domain == "WKErrorDomain" {
            return "网页导出失败（WebKit 错误 \(native.code)）：\(native.localizedDescription)"
        }
        return error.localizedDescription
    }

    private func beginPaging(_ options: JSON) async throws -> JSON {
        let value = try await runExportScript("window.tabbymarkExport.beginPaging(options)", arguments: ["options": options])
        return try readJSON(value)
    }

    private func endPaging() async {
        _ = try? await web.callAsyncJavaScript("return window.tabbymarkExport.endPaging()",
            arguments: [:], in: nil, contentWorld: .page)
    }

    private func showPage(_ index: Int) async throws -> CGRect {
        let value = try await runExportScript("window.tabbymarkExport.showPage(index)", arguments: ["index": index])
        let rect = try readJSON(value)
        guard let x = rect["x"] as? NSNumber, let y = rect["y"] as? NSNumber,
              let width = rect["width"] as? NSNumber, let height = rect["height"] as? NSNumber else {
            throw EditorError("无法定位导出页面。")
        }
        return CGRect(x: x.doubleValue, y: y.doubleValue, width: width.doubleValue, height: height.doubleValue)
    }

    private func mergePDF(_ pageURLs: [URL], to destination: URL) throws {
        let output = PDFDocument()
        for pageURL in pageURLs {
            guard let document = PDFDocument(url: pageURL), let page = document.page(at: 0) else {
                throw EditorError("导出的某一页无法读取。")
            }
            output.insert(page, at: output.pageCount)
        }
        guard output.write(to: destination) else { throw EditorError("合并 PDF 页面失败。") }
    }

    private func jpeg(from pdf: Data) throws -> Data {
        guard let document = PDFDocument(data: pdf), let page = document.page(at: 0) else {
            throw EditorError("无法渲染 JPG 页面。")
        }
        let box = page.bounds(for: .mediaBox)
        let height = Int((CGFloat(jpgWidth) * box.height / max(box.width, 1)).rounded())
        let image = page.thumbnail(of: NSSize(width: jpgWidth, height: max(height, 1)), for: .mediaBox)
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let data = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.92]) else {
            throw EditorError("无法生成 JPG 图片。")
        }
        return data
    }

    private func sanitizedBaseName(_ value: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:?%*|\"<>\u{0}\n\r\t")
        let name = value.components(separatedBy: invalid).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "未命名" : String(name.prefix(80))
    }

    private func jpgURLs(from url: URL, count: Int) -> [URL] {
        if count <= 1 { return [url] }
        let digits = max(2, String(count).count)
        let ext = url.pathExtension.isEmpty ? "jpg" : url.pathExtension
        let base = url.deletingPathExtension()
        return (1...count).map { index in
            let suffix = String(format: "%0\(digits)d", index)
            return URL(fileURLWithPath: base.path + "-" + suffix + "." + ext)
        }
    }

    private func confirmOverwrite(_ urls: [URL]) throws -> Set<URL> {
        let manager = FileManager.default
        for url in urls {
            var isDirectory: ObjCBool = false
            if manager.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
                throw EditorError("目标路径是一个文件夹：\(url.lastPathComponent)")
            }
        }
        let existing = urls.filter { manager.fileExists(atPath: $0.path) }
        guard !existing.isEmpty else { return [] }
        let alert = NSAlert()
        alert.messageText = "覆盖已有的 \(existing.count) 个文件？"
        alert.informativeText = existing.map(\.lastPathComponent).joined(separator: "\n")
        alert.addButton(withTitle: "覆盖并导出")
        alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn else {
            throw ExportCancelled(message: "已取消导出。")
        }
        return Set(existing.map(\.standardizedFileURL))
    }

    private func writeOutputs(format: String, pages: Int, urls: [URL], overwriteConfirmed: Set<URL>) async throws -> [URL] {
        let manager = FileManager.default
        let expected = format == "pdf" ? 1 : pages
        guard pages > 0, urls.count == expected,
              Set(urls.map(\.standardizedFileURL)).count == urls.count,
              let parent = urls.first?.deletingLastPathComponent(),
              urls.allSatisfy({ $0.deletingLastPathComponent().standardizedFileURL == parent.standardizedFileURL }) else {
            throw EditorError("保存目标无效，导出已停止。")
        }
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: parent.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw EditorError("保存文件夹不存在或不可用。")
        }
        guard manager.isWritableFile(atPath: parent.path) else {
            throw EditorError("目标文件夹为只读，请选择有写入权限的保存位置。")
        }
        let staging = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                      appropriateFor: parent, create: true)
        var preserveStaging = false
        defer { if !preserveStaging { try? manager.removeItem(at: staging) } }

        var pagePDFs: [URL] = []
        var stagedOutputs: [URL] = []
        for index in 0..<pages {
            let rect = try await showPage(index)
            let configuration = WKPDFConfiguration()
            configuration.rect = rect
            let pageData = try await web.pdf(configuration: configuration)
            if format == "pdf" {
                let pageURL = staging.appendingPathComponent(String(format: "page-%04d.pdf", index + 1))
                try pageData.write(to: pageURL, options: .atomic)
                pagePDFs.append(pageURL)
            } else {
                let imageData = try jpeg(from: pageData)
                let stagedURL = staging.appendingPathComponent(String(format: "output-%04d.jpg", index + 1))
                try imageData.write(to: stagedURL, options: .atomic)
                stagedOutputs.append(stagedURL)
            }
        }
        if format == "pdf" {
            let merged = staging.appendingPathComponent("output.pdf")
            try mergePDF(pagePDFs, to: merged)
            stagedOutputs = [merged]
        }

        var backups: [(original: URL, backup: URL)] = []
        var placed: [URL] = []
        do {
            for (staged, destination) in zip(stagedOutputs, urls) {
                let standardized = destination.standardizedFileURL
                if manager.fileExists(atPath: destination.path) {
                    guard overwriteConfirmed.contains(standardized) else {
                        throw EditorError("保存期间出现了未确认的同名文件，请重新选择位置。")
                    }
                    let backup = staging.appendingPathComponent("backup-\(backups.count)")
                    try manager.moveItem(at: destination, to: backup)
                    backups.append((destination, backup))
                }
                try manager.moveItem(at: staged, to: destination)
                placed.append(destination)
            }
        } catch {
            var rollbackErrors: [String] = []
            for destination in placed.reversed() {
                do { try manager.removeItem(at: destination) }
                catch { rollbackErrors.append(destination.lastPathComponent) }
            }
            for item in backups.reversed() {
                guard manager.fileExists(atPath: item.backup.path) else {
                    rollbackErrors.append(item.original.lastPathComponent)
                    continue
                }
                do { try manager.moveItem(at: item.backup, to: item.original) }
                catch { rollbackErrors.append(item.original.lastPathComponent) }
            }
            if !rollbackErrors.isEmpty {
                preserveStaging = true
                throw EditorError("导出失败，部分文件未能自动撤回或恢复（\(rollbackErrors.joined(separator: "、"))）。备份保留在临时目录：\(staging.path)")
            }
            throw error
        }
        return urls
    }

    private func chooseOutput(format: String, pages: Int) throws -> [URL] {
        let name = sanitizedBaseName(payload["suggestedName"] as? String ?? "未命名")
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format == "pdf" ? UTType.pdf : UTType.jpeg]
        panel.nameFieldStringValue = name + (format == "pdf" ? ".pdf" : ".jpg")
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        if format == "pdf" {
            panel.message = "A4 分页 · \(pages) 页；PDF 文字可选中、复制和检索。"
        } else {
            panel.message = pages > 1
                ? "将输出 \(pages) 张 JPG，固定宽度 \(jpgWidth)px，文件会按顺序编号。"
                : "JPG 固定宽度 \(jpgWidth)px。"
        }
        guard panel.runModal() == .OK, let chosen = panel.url else {
            throw ExportCancelled(message: "已取消导出。")
        }
        if format == "pdf" {
            return [chosen]
        }
        let ext = chosen.pathExtension.lowercased()
        let target = ["jpg", "jpeg"].contains(ext)
            ? chosen : chosen.deletingPathExtension().appendingPathExtension("jpg")
        return jpgURLs(from: target, count: pages)
    }

    private func performExport(_ options: JSON) async throws -> JSON {
        let format = options["format"] as? String ?? "pdf"
        var phase = "计算分页"
        do {
            let (pages, warnings) = try await beginPagingInfo(options)
            if format == "jpg" && pages > 1 {
                let alert = NSAlert()
                alert.messageText = "长文将导出 \(pages) 张 JPG"
                alert.informativeText = "JPG 固定宽度 \(jpgWidth) px，按段落或完整行分成 \(pages) 张编号图片。"
                alert.addButton(withTitle: "继续导出 JPG")
                alert.addButton(withTitle: "改为 PDF")
                alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
                switch alert.runModal() {
                case .alertFirstButtonReturn:
                    break
                case .alertSecondButtonReturn:
                    _ = try? await web.callAsyncJavaScript("return window.tabbymarkExport.setFormat('pdf')",
                        arguments: [:], in: nil, contentWorld: .page)
                    throw ExportCancelled(message: "已改为 PDF，请检查选项后再导出。")
                default:
                    throw ExportCancelled(message: "已取消导出。")
                }
            }
            if !warnings.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let alert = NSAlert()
                alert.messageText = "导出提示"
                alert.informativeText = warnings
                alert.addButton(withTitle: "继续导出")
                alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
                guard alert.runModal() == .alertFirstButtonReturn else {
                    throw ExportCancelled(message: "已取消导出。")
                }
            }
            phase = "选择保存位置"
            let urls = try chooseOutput(format: format, pages: pages)
            let confirmed = try confirmOverwrite(urls)
            phase = "生成并写入文件"
            _ = try await writeOutputs(format: format, pages: pages, urls: urls, overwriteConfirmed: confirmed)
            await endPaging()
            return ["ok": true, "files": urls.map(\.lastPathComponent), "pages": pages, "warnings": warnings]
        } catch {
            await endPaging()
            if error is ExportCancelled { throw error }
            throw EditorError("\(phase)：\(exportErrorMessage(error))")
        }
    }

    private func beginPagingInfo(_ options: JSON) async throws -> (Int, String) {
        let info = try await beginPaging(options)
        guard let pages = info["pages"] as? Int else { throw EditorError("无法计算导出页数。") }
        return (pages, info["warnings"] as? String ?? "")
    }

    // Called by the export tests after the preview is loaded.
    func setBusyForTesting(_ value: Bool) { busy = value }

    func exportForTesting(format: String, options: JSON, to url: URL) async throws -> [URL] {
        var actual = options
        actual["format"] = format
        let info = try await beginPaging(actual)
        guard let pages = info["pages"] as? Int else { throw EditorError("无法计算导出页数。") }
        do {
            let urls = format == "jpg" ? jpgURLs(from: url, count: pages) : [url]
            let confirmed = try confirmOverwrite(urls)
            let files = try await writeOutputs(format: format, pages: pages, urls: urls, overwriteConfirmed: confirmed)
            await endPaging()
            return files
        } catch {
            await endPaging()
            throw error
        }
    }
}
