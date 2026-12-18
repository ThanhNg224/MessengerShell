import Foundation

var failures = 0
var total = 0
func check(_ cond: Bool, _ msg: String) {
    total += 1
    if !cond { failures += 1; print("FAIL: \(msg)") }
}
func u(_ s: String) -> URL { URL(string: s)! }

// isInternal
for s in ["https://messenger.com/t/1", "https://www.messenger.com/", "https://facebook.com/login", "https://m.facebook.com/x"] {
    check(Policy.isInternal(u(s)), "internal: \(s)")
}
for s in ["https://evilfacebook.com/", "https://facebook.com.evil.io/", "https://example.com/"] {
    check(!Policy.isInternal(u(s)), "external: \(s)")
}

// unwrapRedirect
check(Policy.unwrapRedirect(u("https://l.facebook.com/l.php?u=https%3A%2F%2Fexample.com%2Fx")) == u("https://example.com/x"), "unwrap l.facebook.com")
check(Policy.unwrapRedirect(u("https://l.messenger.com/l.php?u=https%3A%2F%2Fexample.com%2Fx")) == u("https://example.com/x"), "unwrap l.messenger.com")
let notL = u("https://www.facebook.com/l.php?u=https%3A%2F%2Fexample.com%2Fx")
check(Policy.unwrapRedirect(notL) == notL, "non-l. host not unwrapped")
let js = u("https://l.facebook.com/l.php?u=javascript%3Aalert(1)")
check(Policy.unwrapRedirect(js) == js, "javascript: target not unwrapped")
let plain = u("https://example.com/a")
check(Policy.unwrapRedirect(plain) == plain, "plain url unchanged")
let lOther = u("https://l.example.com/l.php?u=https%3A%2F%2Fexample.org%2F")
check(Policy.unwrapRedirect(lOther) == lOther, "unrelated l. host not unwrapped")
check(Policy.linkAction(for: lOther, isLinkClick: false) == .allow, "unrelated l. host navigation allowed")

// facebook.com is chat-only
check(Policy.linkAction(for: u("https://www.facebook.com/"), isLinkClick: false) == .redirectToMessages, "fb home redirect")
check(Policy.linkAction(for: u("https://www.facebook.com/home.php"), isLinkClick: false) == .redirectToMessages, "fb home.php redirect")
check(Policy.linkAction(for: u("https://www.facebook.com/?code=abc&state=x"), isLinkClick: false) == .allow, "home with query (auth callback) not redirected")
check(Policy.linkAction(for: u("https://www.facebook.com/messages.example"), isLinkClick: true) == .openExternally(u("https://www.facebook.com/messages.example")), "dotted lookalike external")
check(Policy.linkAction(for: u("https://www.facebook.com/login.php"), isLinkClick: true) == .allow, "login.php link allowed")
check(Policy.linkAction(for: u("https://www.facebook.com/messages/t/123"), isLinkClick: true) == .allow, "chat link allowed")
check(Policy.linkAction(for: u("https://www.facebook.com/login.php?next=x"), isLinkClick: false) == .allow, "login allowed")
check(Policy.linkAction(for: u("https://www.facebook.com/checkpoint/1/"), isLinkClick: true) == .allow, "checkpoint link allowed")
check(Policy.linkAction(for: u("https://www.facebook.com/some.profile"), isLinkClick: true) == .openExternally(u("https://www.facebook.com/some.profile")), "profile click external")
check(Policy.linkAction(for: u("https://www.facebook.com/watch"), isLinkClick: true) == .openExternally(u("https://www.facebook.com/watch")), "watch click external")
check(Policy.linkAction(for: u("https://www.facebook.com/profile.php?id=1"), isLinkClick: false) == .allow, "non-click profile nav not blocked")
check(Policy.linkAction(for: u("https://www.facebook.com/messagesfoo"), isLinkClick: true) == .openExternally(u("https://www.facebook.com/messagesfoo")), "prefix lookalike external")

// safeFilename
check(Policy.safeFilename("report.pdf") == "report.pdf", "safe name unchanged")
check(Policy.safeFilename("../../x.sh") == "x.sh", "traversal stripped")
check(Policy.safeFilename("/etc/passwd") == "passwd", "absolute stripped")
check(Policy.safeFilename("") == "download", "empty name")
check(Policy.safeFilename("..") == "download", "dotdot name")
check(Policy.safeFilename("a/") == "a", "trailing slash")

// badgeCount
check(Policy.badgeCount(fromTitle: "(3) Messenger") == 3, "badge 3")
check(Policy.badgeCount(fromTitle: "(12+) Messenger") == 12, "badge 12+")
check(Policy.badgeCount(fromTitle: "Messenger") == 0, "badge none")
check(Policy.badgeCount(fromTitle: "(0) x") == 0, "badge zero")
check(Policy.badgeCount(fromTitle: " (3) x") == 0, "badge leading space")

// linkAction
check(Policy.linkAction(for: u("https://example.com/"), isLinkClick: true) == .openExternally(u("https://example.com/")), "external click opens externally")
check(Policy.linkAction(for: u("https://example.com/"), isLinkClick: false) == .allow, "external non-click allowed")
check(Policy.linkAction(for: u("https://www.messenger.com/t/1"), isLinkClick: true) == .allow, "internal click allowed")
check(Policy.linkAction(for: u("mailto:a@b.com"), isLinkClick: true) == .openExternally(u("mailto:a@b.com")), "mailto external")
check(Policy.linkAction(for: u("about:blank"), isLinkClick: true) == .allow, "about:blank allowed")
check(Policy.linkAction(for: u("blob:https://www.messenger.com/abc"), isLinkClick: true) == .allow, "blob allowed")
check(Policy.linkAction(for: u("https://l.facebook.com/l.php?u=https%3A%2F%2Fexample.com%2Fx"), isLinkClick: true) == .openExternally(u("https://example.com/x")), "wrapped link unwrapped and external")

// uniqueName
check(Policy.uniqueName("a.pdf", existing: { _ in false }) == "a.pdf", "unique: no collision")
check(Policy.uniqueName("a.pdf", existing: { $0 == "a.pdf" }) == "a 2.pdf", "unique: a 2.pdf")
check(Policy.uniqueName("a.pdf", existing: { ["a.pdf", "a 2.pdf"].contains($0) }) == "a 3.pdf", "unique: a 3.pdf")
check(Policy.uniqueName("notes", existing: { $0 == "notes" }) == "notes 2", "unique: extensionless")
check(Policy.uniqueName("notes", existing: { ["notes", "notes 2"].contains($0) }) == "notes 3", "unique: extensionless 3")

print("PolicyTests: \(total - failures)/\(total) passed")
if failures > 0 { exit(1) }
