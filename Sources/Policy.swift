import Foundation

/// Pure logic (no AppKit/WebKit) so it can be unit-tested from the command line.
enum Policy {
    /// Hosts that stay inside the app. Everything else clicked by the user goes to the default browser.
    static let internalSuffixes = ["messenger.com", "facebook.com"]

    static func isInternal(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return internalSuffixes.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// Meta's outbound-link wrappers. Only these hosts are unwrapped, never arbitrary "l." hosts.
    static let redirectHosts: Set<String> = ["l.messenger.com", "l.facebook.com", "lm.facebook.com"]

    /// Reduce a server-suggested download name to a plain, non-hidden-traversal file name.
    static func safeFilename(_ suggested: String) -> String {
        let last = (suggested as NSString).lastPathComponent
            .replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespaces)
        return (last.isEmpty || last == "." || last == "..") ? "download" : last
    }

    /// `l.messenger.com/l.php?u=…` and `l.facebook.com/l.php?u=…` wrap outbound links; return the real target.
    static func unwrapRedirect(_ url: URL) -> URL {
        guard let host = url.host?.lowercased(), redirectHosts.contains(host), url.path == "/l.php",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let raw = items.first(where: { $0.name == "u" })?.value,
              let target = URL(string: raw),
              target.scheme == "https" || target.scheme == "http"
        else { return url }
        return target
    }

    /// "(3) Messenger" -> 3, "(12+) Messenger" -> 12, anything else -> 0.
    static func badgeCount(fromTitle title: String) -> Int {
        guard let r = title.range(of: #"^\((\d+)\+?\)"#, options: .regularExpression) else { return 0 }
        return Int(title[r].filter(\.isNumber)) ?? 0
    }

    enum LinkAction: Equatable {
        case allow
        case openExternally(URL)
        /// Land on the chat UI instead of the Facebook home feed.
        case redirectToMessages
    }

    static let messagesURL = URL(string: "https://www.facebook.com/messages/")!

    private static func isFacebookHost(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "facebook.com" || host.hasSuffix(".facebook.com")
    }

    /// Facebook paths that belong to chat or to signing in. Everything else on facebook.com is "the Facebook site".
    static func isChatOrAuthPath(_ path: String) -> Bool {
        ["/messages", "/login", "/login.php", "/checkpoint", "/recover", "/two_step_verification", "/device-based",
         "/dialog", "/ajax", "/api", "/privacy", "/help", "/policies", "/cookie"].contains {
            path == $0 || path.hasPrefix($0 + "/")
        }
    }

    /// Decide what to do with a main-frame navigation. Only user-clicked links to foreign hosts leave the app;
    /// redirects and form posts (login flows) are never blocked.
    static func linkAction(for url: URL, isLinkClick: Bool) -> LinkAction {
        guard let scheme = url.scheme?.lowercased() else { return .allow }
        if scheme == "mailto" || scheme == "tel" { return .openExternally(url) }
        guard scheme == "http" || scheme == "https" else { return .allow }
        let target = unwrapRedirect(url)
        if target != url { return .openExternally(target) }
        if isLinkClick && !isInternal(url) { return .openExternally(url) }
        if isFacebookHost(url) {
            let path = url.path.isEmpty ? "/" : url.path
            // After login Facebook lands on the home feed; this app is only for chat.
            // Plain home only: a query string usually means an auth/callback navigation that must reach Facebook intact.
            if !isLinkClick && url.query == nil && (path == "/" || path == "/home.php") { return .redirectToMessages }
            // Clicking a profile, feed item, group, etc. opens the real Facebook site in the browser.
            if isLinkClick && !isChatOrAuthPath(path) { return .openExternally(url) }
        }
        return .allow
    }

    /// Pick a file name that does not overwrite an existing one: "a.pdf" -> "a 2.pdf".
    static func uniqueName(_ name: String, existing: (String) -> Bool) -> String {
        guard existing(name) else { return name }
        let ns = name as NSString
        let base = ns.deletingPathExtension, ext = ns.pathExtension
        var i = 2
        while true {
            let candidate = ext.isEmpty ? "\(base) \(i)" : "\(base) \(i).\(ext)"
            if !existing(candidate) { return candidate }
            i += 1
        }
    }
}
