import AppKit
import WebKit

final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandlerWithReply {
    weak var delegate: WKScriptMessageHandlerWithReply?
    init(_ delegate: WKScriptMessageHandlerWithReply) { self.delegate = delegate }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let delegate else {
            replyHandler(nil, "窗口已关闭。")
            return
        }
        delegate.userContentController(userContentController, didReceive: message, replyHandler: replyHandler)
    }
}

final class ClickThroughWKWebView: WKWebView {
    var lastMouseDownEvent: NSEvent?
    private var lastMouseDownUptime: TimeInterval = 0
    private var pendingMouseUp: NSEvent?
    private var pendingMouseUpWork: DispatchWorkItem?
    private var resignKeyObserver: NSObjectProtocol?
    // macOS 26 WKWebView can deliver mouseUp ahead of mouseDown when Tap-to-Click
    // fires DOWN and UP within ~0–1ms, swallowing the click event and leaving WebKit
    // thinking the button is held. Enforce a tiny 20ms minimum DOWN->UP spacing.
    private static let minDownUpSpacing: TimeInterval = 0.020

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        resetMouseTracking()
        if let resignKeyObserver {
            NotificationCenter.default.removeObserver(resignKeyObserver)
            self.resignKeyObserver = nil
        }
        if let newWindow {
            resignKeyObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification, object: newWindow, queue: .main
            ) { [weak self] _ in
                self?.resetMouseTracking()
            }
        }
        super.viewWillMove(toWindow: newWindow)
    }

    private func flushPendingMouseUp() {
        pendingMouseUpWork?.cancel()
        pendingMouseUpWork = nil
        if let up = pendingMouseUp {
            pendingMouseUp = nil
            lastMouseDownEvent = nil
            super.mouseUp(with: up)
        }
    }

    func resetMouseTracking() {
        pendingMouseUpWork?.cancel()
        pendingMouseUpWork = nil
        pendingMouseUp = nil
        lastMouseDownEvent = nil
    }

    override func mouseDown(with event: NSEvent) {
        flushPendingMouseUp()
        lastMouseDownEvent = event
        lastMouseDownUptime = ProcessInfo.processInfo.systemUptime
        super.mouseDown(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        let elapsed = ProcessInfo.processInfo.systemUptime - lastMouseDownUptime
        if lastMouseDownEvent != nil, elapsed < Self.minDownUpSpacing {
            let delay = Self.minDownUpSpacing - elapsed
            pendingMouseUpWork?.cancel()
            pendingMouseUp = event
            let work = DispatchWorkItem { [weak self] in
                self?.flushPendingMouseUp()
            }
            pendingMouseUpWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            return
        }
        lastMouseDownEvent = nil
        super.mouseUp(with: event)
    }

    deinit {
        pendingMouseUpWork?.cancel()
        if let resignKeyObserver {
            NotificationCenter.default.removeObserver(resignKeyObserver)
        }
    }
}

final class EditorWindow: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate, NSWindowDelegate {
    let session: Session
    let window: NSWindow
    let web: WKWebView
    private let page: URL
    private let resources: URL
    private var exportWindows: [ExportWindow] = []
    private var preparingExportID: String?
    private(set) var closed = false
    var hasBusyExport: Bool { exportWindows.contains { $0.isBusy } }

    init(session: Session, resources: URL) {
        self.session = session
        self.resources = resources
        // Bundle.main returns a URL relative to the bundle. WebKit sends absolute URLs.
        page = resources.appendingPathComponent("index.html").absoluteURL
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1140, height: 775),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isOpaque = true
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let handler = Images(session: session)
        config.setURLSchemeHandler(handler, forURLScheme: "tabbymark-image")
        web = ClickThroughWKWebView(frame: .zero, configuration: config)
        super.init()
        config.userContentController.addScriptMessageHandler(WeakScriptMessageHandler(self), contentWorld: .page, name: "host")
        web.navigationDelegate = self
        window.contentView = web
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 690, height: 420)
        window.center()
        session.onUpdate = { [weak self] in self?.updateTitle() }
        updateTitle()
    }

    private var lastTitle = ""
    private var lastEdited = false
    private var lastAppearanceKey = ""

    private func updateTitle() {
        let nextTitle = (session.document.url?.lastPathComponent ?? "未命名") + " — TabbyMark"
        if nextTitle != lastTitle {
            lastTitle = nextTitle
            window.title = nextTitle
        }
        let nextEdited = session.hasChanges
        if nextEdited != lastEdited {
            lastEdited = nextEdited
            window.isDocumentEdited = nextEdited
        }
        let theme = session.settings.values["theme"] as? String ?? "classic"
        let appearance = session.mono["appearance"] as? String ?? "monoSystem"
        let key = theme == "monospace" ? "mono:\(appearance)" : (theme == "night" ? "dark" : "light")
        if key != lastAppearanceKey {
            lastAppearanceKey = key
            if theme == "monospace" && appearance == "monoSystem" {
                window.appearance = nil
            } else {
                let dark = theme == "night" || (theme == "monospace" && appearance == "monoDark")
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            }
        }
    }

    func load() {
        web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    func beginExport() {
        guard preparingExportID == nil else { return }
        let requestID = UUID().uuidString
        preparingExportID = requestID
        let tabID = session.id
        let sourceURL = session.documentURL(for: tabID)
        let snapshot = session.imageSnapshot(for: tabID)
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.preparingExportID == requestID { self.preparingExportID = nil }
            }
            do {
                let result = try await self.web.callAsyncJavaScript("return await window.tabbymark.exportPayload(expectedTabID, requestID)",
                    arguments: ["expectedTabID": tabID, "requestID": requestID], in: nil, contentWorld: .page)
                guard self.session.containsTab(tabID),
                      let payload = result as? JSON,
                      payload["tabID"] as? String == tabID,
                      payload["requestID"] as? String == requestID else {
                    throw EditorError("准备导出期间文稿已关闭或切换，请重新导出。")
                }
                guard self.session.documentURL(for: tabID) == sourceURL,
                      self.session.imageSnapshot(for: tabID) == snapshot else {
                    throw EditorError("准备导出期间文稿位置已变化，请重新导出。")
                }
                let export = ExportWindow(session: self.session, resources: self.resources, payload: payload, imageSnapshot: snapshot)
                export.onClose = { [weak self, weak export] in
                    self?.exportWindows.removeAll { $0 === export }
                    if let self, self.window.isVisible { self.window.makeKeyAndOrderFront(nil) }
                }
                self.exportWindows.append(export)
                export.show()
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    func command(_ action: String) {
        web.callAsyncJavaScript("return window.tabbymark.command(action)", arguments: ["action": action],
                                in: nil, in: .page, completionHandler: nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if hasBusyExport {
            let alert = NSAlert()
            alert.messageText = "正在导出"
            alert.informativeText = "请等待当前导出完成后再关闭窗口。"
            alert.runModal()
            return false
        }
        if session.mayLeave() { return true }
        command("start")
        return false
    }
    func windowWillClose(_ notification: Notification) {
        closed = true
        web.configuration.userContentController.removeScriptMessageHandler(forName: "host")
        web.navigationDelegate = nil
    }
    func windowDidResignKey(_ notification: Notification) {
        (web as? ClickThroughWKWebView)?.resetMouseTracking()
        if !session.isPresentingLeaveAlert && NSApp.modalWindow == nil && session.settings.autoSaveMode != "off" {
            command("autoSaveOnBlur")
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, message.frameInfo.request.url == page, let data = message.body as? JSON else {
            replyHandler(nil, "无效的编辑器请求。")
            return
        }
        if data["type"] as? String == "dragWindow" {
            // Only drag using a fresh leftMouseDown captured on this WebView, never a stale NSApp.currentEvent.
            if let clickThrough = web as? ClickThroughWKWebView,
               let event = clickThrough.lastMouseDownEvent,
               event.type == .leftMouseDown,
               ProcessInfo.processInfo.systemUptime - event.timestamp < 1.5 {
                clickThrough.lastMouseDownEvent = nil
                window.performDrag(with: event)
            }
            replyHandler(NSNull(), nil)
            return
        }
        if data["type"] as? String == "zoomWindow" {
            window.performZoom(nil)
            replyHandler(NSNull(), nil)
            return
        }
        // Both the tree and Quick Open enumerate one folder at a time off the UI thread.
        if data["type"] as? String == "list" {
            guard let root = session.root, let path = data["path"] as? String else {
                replyHandler(nil, "目录已切换。")
                return
            }
            let revisions = data["revisions"] as? Bool == true
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Result {
                    try LocalFiles.children(of: LocalFiles.relative(path, from: root, in: root), in: root, revisions: revisions)
                }
                DispatchQueue.main.async { [weak self] in
                    guard let self, root == self.session.root else {
                        replyHandler(nil, "目录已切换。")
                        return
                    }
                    do { replyHandler(try result.get(), nil) }
                    catch { replyHandler(nil, error.localizedDescription) }
                }
            }
            return
        }
        if data["type"] as? String == "closeTab", session.count == 1,
           (data["target"] as? String ?? session.id) == session.id {
            replyHandler(NSNull(), nil)
            window.performClose(nil)
            return
        }
        do { replyHandler(try session.handle(data) ?? NSNull(), nil) }
        catch { replyHandler(nil, error.localizedDescription) }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(navigationAction.request.url == page && navigationAction.navigationType == .other ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        let alert = NSAlert(error: error)
        alert.messageText = "无法载入本地编辑器，请检查应用包是否完整。"
        alert.beginSheetModal(for: window)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // The session holds the current draft independently of the WebKit process.
        load()
    }
}

final class Images: NSObject, WKURLSchemeHandler {
    let session: Session
    init(session: Session) { self.session = session }
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        do {
            let (data, mime) = try session.image(for: url)
            task.didReceive(URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: nil))
            task.didReceive(data)
            task.didFinish()
        } catch { task.didFailWithError(error) }
    }
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}
