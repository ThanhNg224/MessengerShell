import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private var window: NSWindow!
    private let web = WebController()
    private let notifier = Notifier()
    private var startMenu: NSMenu!
    private var appearanceMenu: NSMenu!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let selftest = SelfTest.isRequested
        if selftest { NSApp.setActivationPolicy(.accessory) }
        applyAppearance()
        // `--selftest-visible` keeps the window on screen: an occluded WebKit page renders less, so memory
        // measured offscreen under-reports what a user who is looking at the app actually sees.
        buildWindow(offscreen: selftest && !SelfTest.visible)
        buildMenu()

        if selftest {
            window.orderFrontRegardless()
            SelfTest.run(web: web)
            return
        }

        web.onBadge = { count in NSApp.dockTile.badgeLabel = count > 0 ? String(count) : nil }
        web.onNotify = { [notifier] id, title, body, tag in notifier.post(id: id, title: title, body: body, tag: tag) }
        web.onNotifyClose = { [notifier] id in notifier.remove(id: id) }
        web.onFailedLoad = { [weak self] error in self?.showOfflinePage(error) }
        notifier.web = web
        notifier.shouldSuppress = { [weak self] in NSApp.isActive && (self?.window.isKeyWindow ?? false) }
        notifier.onActivate = { [weak self] in self?.showWindow() }
        notifier.start()

        window.makeKeyAndOrderFront(nil)
        web.load()
    }

    // MARK: Window

    private func buildWindow(offscreen: Bool) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 760),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "Messenger"
        window.minSize = NSSize(width: 480, height: 400)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed // single-purpose window: no "Show Tab Bar" clutter in the View/Window menus
        window.contentView = web.container
        window.delegate = self
        if SelfTest.isRequested, let size = SelfTest.windowSize { window.setContentSize(size) }
        if offscreen {
            // Never register the autosave name here: it would overwrite the user's saved window frame.
            window.setFrameOrigin(NSPoint(x: -4000, y: -4000))
        } else if SelfTest.isRequested {
            window.setFrameOrigin(NSPoint(x: 40, y: 40)) // visible selftest: never touch the user's saved frame
        } else {
            if !window.setFrameUsingName("MainWindow") { window.center() }
            window.setFrameAutosaveName("MainWindow")
        }
    }

    private func showWindow() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Closing the window hides it (chat keeps running for notifications); Cmd+Q quits.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }

    /// A resize or full-screen change can reflow Facebook's responsive layout and change its top bar height.
    func windowDidResize(_ notification: Notification) { web.scheduleTopBarRefresh() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func showOfflinePage(_ error: Error) {
        let msg = error.localizedDescription
            .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        let html = """
        <html><head><meta name="color-scheme" content="light dark"><style>
        body{font:15px -apple-system,system-ui;display:flex;height:100vh;margin:0;align-items:center;justify-content:center;text-align:center}
        h2{font-weight:600;margin:0 0 6px} p{margin:6px 0;opacity:.7}
        a{display:inline-block;margin-top:14px;padding:8px 22px;border-radius:999px;background:#0a84ff;color:#fff;text-decoration:none;opacity:1}
        </style></head><body><div><h2>Can't reach Messenger</h2><p>\(msg)</p>
        <a href="\(Settings.startURL.absoluteString)">Try again</a><p style="font-size:12px">or press ⌘R</p></div></body></html>
        """
        web.webView.loadHTMLString(html, baseURL: nil)
    }

    // MARK: Appearance

    private func applyAppearance() {
        switch Settings.appearance {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }

    // MARK: Menu

    private func item(_ title: String, _ action: Selector?, _ key: String = "",
                      _ mods: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.keyEquivalentModifierMask = mods
        i.target = target
        return i
    }

    private func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        holder.submenu = menu
        return holder
    }

    private func buildMenu() {
        let main = NSMenu()

        startMenu = NSMenu(title: "Start Page")
        for (idx, choice) in Settings.startURLChoices.enumerated() {
            let i = item(choice.title, #selector(pickStartURL(_:)), target: self)
            i.tag = idx
            startMenu.addItem(i)
        }
        let startHolder = NSMenuItem(title: "Start Page", action: nil, keyEquivalent: "")
        startHolder.submenu = startMenu

        let appMenu = submenu("MessengerShell", [
            item("About MessengerShell", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            startHolder,
            item("Launch at Login", #selector(toggleLaunchAtLogin(_:)), target: self),
            .separator(),
            item("Hide MessengerShell", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item("Quit MessengerShell", #selector(NSApplication.terminate(_:)), "q"),
        ])

        let edit = submenu("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ])

        appearanceMenu = NSMenu(title: "Appearance")
        for (tag, title) in [(0, "System"), (1, "Light"), (2, "Dark")] {
            let i = item(title, #selector(pickAppearance(_:)), target: self)
            i.tag = tag
            appearanceMenu.addItem(i)
        }
        let appearanceHolder = NSMenuItem(title: "Appearance", action: nil, keyEquivalent: "")
        appearanceHolder.submenu = appearanceMenu

        let view = submenu("View", [
            item("Reload", #selector(reload), "r", target: self),
            item("Actual Size", #selector(zoomReset), "0", target: self),
            item("Zoom In", #selector(zoomIn), "=", target: self),
            item("Zoom Out", #selector(zoomOut), "-", target: self),
            .separator(),
            item("Hide Facebook Top Bar", #selector(toggleTopBar(_:)), "b", [.command, .shift], target: self),
            appearanceHolder,
            .separator(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])

        var go: [NSMenuItem] = [
            item("Next Chat", #selector(nextChat), "]", target: self),
            item("Previous Chat", #selector(previousChat), "[", target: self),
            .separator(),
        ]
        for n in 1...9 { go.append(item("Chat \(n)", #selector(jumpChat(_:)), String(n), target: self)); go.last!.tag = n - 1 }

        let windowMenu = submenu("Window", [
            item("Close Window", #selector(NSWindow.performClose(_:)), "w"),
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))),
            .separator(),
            item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))),
        ])

        [appMenu, edit, view, submenu("Go", go), windowMenu].forEach(main.addItem)
        NSApp.mainMenu = main
        NSApp.windowsMenu = windowMenu.submenu
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(pickStartURL(_:)) {
            menuItem.state = Settings.startURLChoices[menuItem.tag].url == Settings.startURL.absoluteString ? .on : .off
        } else if menuItem.action == #selector(pickAppearance(_:)) {
            let current = ["system": 0, "light": 1, "dark": 2][Settings.appearance] ?? 0
            menuItem.state = menuItem.tag == current ? .on : .off
        } else if menuItem.action == #selector(toggleTopBar(_:)) {
            menuItem.state = Settings.hideFacebookBar ? .on : .off
        } else if menuItem.action == #selector(toggleLaunchAtLogin(_:)) {
            menuItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        }
        return true
    }

    // MARK: Actions

    @objc private func pickStartURL(_ sender: NSMenuItem) {
        guard let url = URL(string: Settings.startURLChoices[sender.tag].url) else { return }
        Settings.startURL = url
        web.load(url)
    }

    @objc private func pickAppearance(_ sender: NSMenuItem) {
        Settings.appearance = ["system", "light", "dark"][sender.tag]
        applyAppearance()
    }

    @objc private func toggleLaunchAtLogin(_ sender: NSMenuItem) {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change Launch at Login"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    @objc private func reload() {
        if web.webView.url == nil || web.webView.url?.scheme == "about" { web.load() } else { web.webView.reload() }
    }
    @objc private func toggleTopBar(_ sender: NSMenuItem) {
        Settings.hideFacebookBar.toggle()
        web.refreshTopBar()
    }
    @objc private func zoomReset() { web.resetZoom() }
    @objc private func zoomIn() { web.zoom(by: 0.1) }
    @objc private func zoomOut() { web.zoom(by: -0.1) }
    @objc private func nextChat() { web.evaluate(Scripts.selectRelativeConversation(delta: 1)) }
    @objc private func previousChat() { web.evaluate(Scripts.selectRelativeConversation(delta: -1)) }
    @objc private func jumpChat(_ sender: NSMenuItem) { web.evaluate(Scripts.selectConversation(index: sender.tag)) }
}
