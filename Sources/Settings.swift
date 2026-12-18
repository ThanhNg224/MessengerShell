import Foundation

enum Settings {
    // messenger.com still serves the standalone Messenger app to accounts that have a session there, with no
    // Facebook chrome and about 13% less memory than facebook.com/messages (measured with tools/bench.py).
    // facebook.com/messages stays available for accounts that messenger.com forwards to Facebook.
    static let defaultStartURL = "https://www.messenger.com/"
    static let startURLChoices: [(title: String, url: String)] = [
        ("messenger.com", "https://www.messenger.com/"),
        ("facebook.com/messages", "https://www.facebook.com/messages/"),
    ]

    private static let d = UserDefaults.standard

    static var startURL: URL {
        get { URL(string: d.string(forKey: "startURL") ?? defaultStartURL) ?? URL(string: defaultStartURL)! }
        set { d.set(newValue.absoluteString, forKey: "startURL") }
    }

    /// "system" | "light" | "dark"
    static var appearance: String {
        get { d.string(forKey: "appearance") ?? "system" }
        set { d.set(newValue, forKey: "appearance") }
    }

    /// Clip Facebook's own top bar (home, search, account) out of view so the window is chat only.
    static var hideFacebookBar: Bool {
        get { d.object(forKey: "hideFacebookBar") == nil ? true : d.bool(forKey: "hideFacebookBar") }
        set { d.set(newValue, forKey: "hideFacebookBar") }
    }

    static var zoom: Double {
        get { let z = d.double(forKey: "zoom"); return z == 0 ? 1.0 : min(max(z, 0.5), 2.0) }
        set { d.set(min(max(newValue, 0.5), 2.0), forKey: "zoom") }
    }
}
