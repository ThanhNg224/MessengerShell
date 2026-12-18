import AppKit
import WebKit

/// Owns the WKWebView and every WebKit delegate. Popups (calls, auth) get their own window but share the
/// same configuration, so they share cookies and the injected scripts.
final class WebController: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKDownloadDelegate, NSWindowDelegate {
    let webView: WKWebView
    private let configuration: WKWebViewConfiguration
    private var popups: [ObjectIdentifier: (window: NSWindow, view: WKWebView)] = [:]
    private var downloadTargets: [ObjectIdentifier: URL] = [:]
    private var lastRedirect = Date.distantPast

    /// The web view sits inside a clipping container and is shifted up by `topClip` points, which hides
    /// Facebook's top bar while the page still lays itself out against the full (taller) viewport.
    let container = NSView()
    private var topConstraint: NSLayoutConstraint!
    private(set) var topClip: CGFloat = 0
    private var refreshGeneration = 0

    var onBadge: ((Int) -> Void)?
    var onNotify: ((_ id: Int, _ title: String, _ body: String, _ tag: String) -> Void)?
    var onNotifyClose: ((_ id: Int) -> Void)?
    var onFinishedLoad: (() -> Void)?
    var onFailedLoad: ((Error) -> Void)?

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        // A bare WKWebView UA has no "Version/x Safari/x" token and some sites treat it as an unsupported browser.
        config.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15"
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.isElementFullscreenEnabled = true
        configuration = config
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        let ucc = config.userContentController
        ucc.addUserScript(WKUserScript(source: Scripts.notificationShim, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        ucc.addUserScript(WKUserScript(source: Scripts.titleWatcher, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        for name in ["notify", "notifyClose", "title"] { ucc.add(self, name: name) }

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.pageZoom = Settings.zoom
        container.wantsLayer = true
        container.layer?.masksToBounds = true
        webView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(webView)
        topConstraint = webView.topAnchor.constraint(equalTo: container.topAnchor)
        NSLayoutConstraint.activate([
            topConstraint,
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        #if DEBUG
        webView.isInspectable = true
        #endif
    }

    func load(_ url: URL = Settings.startURL) {
        webView.load(URLRequest(url: url))
    }

    func evaluate(_ js: String, completion: ((Any?) -> Void)? = nil) {
        webView.evaluateJavaScript(js) { result, _ in completion?(result) }
    }

    // MARK: Facebook top bar

    func refreshTopBar() {
        guard Settings.hideFacebookBar else { clearTopClip(); return }
        let generation = refreshGeneration
        evaluate(Scripts.topBarHeight) { [weak self] value in
            // Drop stale answers: the clip may have been cleared (navigation, toggle) while the script was running.
            guard let self, generation == self.refreshGeneration, Settings.hideFacebookBar else { return }
            self.setTopClip(CGFloat((value as? NSNumber)?.doubleValue ?? 0))
        }
    }

    /// Clears the clip and invalidates any measurement still in flight.
    private func clearTopClip() {
        refreshGeneration += 1
        setTopClip(0)
    }

    /// The SPA renders after didFinish and navigates without reloads, so re-check a few times, debounced.
    func scheduleTopBarRefresh() {
        refreshGeneration += 1
        let generation = refreshGeneration
        for delay in [0.4, 1.5, 4.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                if let self, generation == self.refreshGeneration { self.refreshTopBar() }
            }
        }
    }

    /// `height` is in CSS pixels as measured by the page; AppKit works in points, so scale by the page zoom.
    private func setTopClip(_ height: CGFloat) {
        topClip = height
        applyTopClip()
    }

    private func applyTopClip() {
        topConstraint.constant = -(topClip * CGFloat(webView.pageZoom))
    }

    /// Navigating away from the chat page must drop the clip immediately (login, checkpoint, ...).
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        let path = webView.url?.path ?? ""
        let host = webView.url?.host?.lowercased() ?? ""
        let isFacebookChat = (host == "facebook.com" || host.hasSuffix(".facebook.com"))
            && (path == "/messages" || path.hasPrefix("/messages/"))
        if !isFacebookChat { clearTopClip() }
    }

    // MARK: Zoom

    func zoom(by delta: Double) { setZoom(webView.pageZoom + delta) }
    func resetZoom() { setZoom(1.0) }
    private func setZoom(_ z: Double) {
        Settings.zoom = z
        webView.pageZoom = Settings.zoom
        applyTopClip()
        scheduleTopBarRefresh()
    }

    // MARK: WKScriptMessageHandler

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        // Handlers are exposed to every frame; only trust the main frame of the primary view on our own hosts.
        guard message.webView === webView, message.frameInfo.isMainFrame,
              let origin = message.frameInfo.request.url, origin.scheme == "https", Policy.isInternal(origin)
        else { return }
        switch message.name {
        case "title":
            if let title = message.body as? String { onBadge?(Policy.badgeCount(fromTitle: title)) }
            scheduleTopBarRefresh()
        case "notify":
            guard let d = message.body as? [String: Any], let id = d["id"] as? Int else { return }
            onNotify?(id, d["title"] as? String ?? "", d["body"] as? String ?? "", d["tag"] as? String ?? "")
        case "notifyClose":
            if let d = message.body as? [String: Any], let id = d["id"] as? Int { onNotifyClose?(id) }
        default: break
        }
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.shouldPerformDownload { decisionHandler(.download); return }
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        guard isMainFrame, let url = navigationAction.request.url else { decisionHandler(.allow); return }
        switch Policy.linkAction(for: url, isLinkClick: navigationAction.navigationType == .linkActivated) {
        case .allow: decisionHandler(.allow)
        case .openExternally(let target):
            NSWorkspace.shared.open(target)
            decisionHandler(.cancel)
        case .redirectToMessages:
            let isGet = (navigationAction.request.httpMethod ?? "GET") == "GET"
            // Only the primary view, only plain GETs, and never twice in a row: if Facebook bounces /messages back
            // home, let that navigation through so the user sees the real page instead of an empty window.
            // A nil targetFrame is a new-window request (window.open): let it reach createWebViewWith as a popup.
            guard webView === self.webView, isGet, navigationAction.targetFrame?.isMainFrame == true,
                  Date().timeIntervalSince(lastRedirect) > 5 else {
                decisionHandler(.allow)
                return
            }
            lastRedirect = Date()
            decisionHandler(.cancel)
            webView.load(URLRequest(url: Policy.messagesURL))
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        var attachment = false
        if let http = navigationResponse.response as? HTTPURLResponse,
           let disposition = http.value(forHTTPHeaderField: "Content-Disposition")?.lowercased() {
            attachment = disposition.hasPrefix("attachment")
        }
        decisionHandler(navigationResponse.canShowMIMEType && !attachment ? .allow : .download)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    // Load callbacks are for the primary view only; a failing call/auth popup must not replace the chat.
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView === self.webView {
            scheduleTopBarRefresh()
            onFinishedLoad?()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error, in: webView)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error, in: webView)
    }

    private func handleLoadError(_ error: Error, in view: WKWebView) {
        guard view === webView else { return }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        // 102 = "Frame load interrupted": expected when a navigation is converted into a download.
        if ns.domain == "WebKitErrorDomain" && ns.code == 102 { return }
        onFailedLoad?(error)
    }

    /// The web content process can be killed under memory pressure; reload instead of leaving a blank view.
    func webViewWebContentProcessDidTerminate(_ terminated: WKWebView) {
        NSLog("MessengerShell: web content process terminated")
        if terminated === webView {
            if webView.url != nil { webView.reload() } else { load() }
        } else {
            closePopup(for: terminated)
        }
    }

    // MARK: WKUIDelegate

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        // A clicked target=_blank link has no opener relationship to preserve: route it like any other link.
        // A scripted window.open (calls, SSO/auth popups) needs a real child view so window.opener keeps working.
        if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
            switch Policy.linkAction(for: url, isLinkClick: true) {
            case .openExternally(let target): NSWorkspace.shared.open(target)
            case .allow: self.webView.load(navigationAction.request)
            case .redirectToMessages: self.webView.load(URLRequest(url: Policy.messagesURL))
            }
            return nil
        }
        return makePopup(configuration: configuration, features: windowFeatures)
    }

    private func makePopup(configuration: WKWebViewConfiguration, features: WKWindowFeatures) -> WKWebView {
        let size = NSSize(width: features.width?.doubleValue ?? 900, height: features.height?.doubleValue ?? 700)
        let view = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: configuration)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.autoresizingMask = [.width, .height]
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "Messenger"
        window.contentView = view
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.makeKeyAndOrderFront(nil)
        popups[ObjectIdentifier(view)] = (window, view)
        return view
    }

    func webViewDidClose(_ webView: WKWebView) { closePopup(for: webView) }

    /// Idempotent: reached from window.close() in the page, the red close button / Cmd+W, and content-process crashes.
    private func closePopup(for view: WKWebView) {
        guard let entry = popups.removeValue(forKey: ObjectIdentifier(view)) else { return }
        entry.view.load(URLRequest(url: URL(string: "about:blank")!)) // stops any call / camera capture
        entry.window.delegate = nil
        entry.window.close()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let entry = popups.values.first(where: { $0.window === window }) else { return }
        closePopup(for: entry.view)
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        func trusted(_ o: WKSecurityOrigin) -> Bool {
            o.protocol == "https" && (URL(string: "https://\(o.host)").map(Policy.isInternal) ?? false)
        }
        // Both the page origin and the frame asking must be ours (a trusted page can delegate capture to an iframe).
        decisionHandler(trusted(origin) && trusted(frame.securityOrigin) ? .grant : .deny)
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        panel.begin { response in completionHandler(response == .OK ? panel.urls : nil) }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.runModal()
        completionHandler()
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        completionHandler(alert.runModal() == .alertFirstButtonReturn)
    }

    // MARK: WKDownloadDelegate

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let name = Policy.uniqueName(Policy.safeFilename(suggestedFilename)) {
            FileManager.default.fileExists(atPath: dir.appendingPathComponent($0).path)
        }
        let target = dir.appendingPathComponent(name)
        downloadTargets[ObjectIdentifier(download)] = target
        completionHandler(target)
    }

    func downloadDidFinish(_ download: WKDownload) {
        if let url = downloadTargets.removeValue(forKey: ObjectIdentifier(download)) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloadTargets.removeValue(forKey: ObjectIdentifier(download))
        NSLog("MessengerShell: download failed: \(error.localizedDescription)")
    }
}
