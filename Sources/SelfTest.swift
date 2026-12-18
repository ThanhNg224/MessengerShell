import AppKit

/// `MessengerShell --selftest [--selftest-url URL]`: loads the page, runs probes, prints one `SELFTEST {json}` line, exits.
/// Gives an agent (or CI) machine-readable evidence without screenshots.
enum SelfTest {
    static var isRequested: Bool {
        CommandLine.arguments.contains("--selftest") || CommandLine.arguments.contains("--selftest-layout")
    }

    static var visible: Bool { CommandLine.arguments.contains("--selftest-visible") }

    /// `--selftest-size 1800x1100`: content size, to price how memory scales with window area.
    static var windowSize: NSSize? {
        guard let i = CommandLine.arguments.firstIndex(of: "--selftest-size"), i + 1 < CommandLine.arguments.count else { return nil }
        let p = CommandLine.arguments[i + 1].split(separator: "x").compactMap { Double($0) }
        return p.count == 2 ? NSSize(width: p[0], height: p[1]) : nil
    }

    static var urlOverride: URL? {
        guard let i = CommandLine.arguments.firstIndex(of: "--selftest-url"), i + 1 < CommandLine.arguments.count else { return nil }
        return URL(string: CommandLine.arguments[i + 1])
    }

    static func run(web: WebController) {
        var notifyIds: [Int] = []
        var badge = -1
        var started = false
        web.onNotify = { id, _, _, _ in notifyIds.append(id) }
        web.onBadge = { badge = $0 }

        func finish(_ body: String, code: Int32) -> Never {
            print("SELFTEST " + body)
            fflush(stdout)
            // `--selftest-hold N` keeps the page alive N seconds so tools/bench.py can sample memory and CPU.
            if let i = CommandLine.arguments.firstIndex(of: "--selftest-hold"), i + 1 < CommandLine.arguments.count,
               let hold = Double(CommandLine.arguments[i + 1]) {
                RunLoop.main.run(until: Date().addingTimeInterval(hold))
            }
            exit(code)
        }
        func quote(_ s: String) -> String {
            let data = try? JSONSerialization.data(withJSONObject: [s])
            let arr = data.flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
            return String(arr.dropFirst().dropLast())
        }

        web.onFailedLoad = { error in finish("{\"error\":\(quote(error.localizedDescription))}", code: 2) }
        web.onFinishedLoad = {
            if started { return }
            started = true
            // Give the SPA time to render its first screen.
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                var layout = "null"
                if CommandLine.arguments.contains("--selftest-layout") {
                    web.evaluate(Scripts.layoutProbe) { layout = ($0 as? String) ?? "null" }
                }
                // `--selftest-eval FILE` runs a caller-written JS snippet (counts only, by convention) and prints `EVAL <json>`.
                if let i = CommandLine.arguments.firstIndex(of: "--selftest-eval"), i + 1 < CommandLine.arguments.count,
                   let js = try? String(contentsOfFile: CommandLine.arguments[i + 1], encoding: .utf8) {
                    web.evaluate(js) { print("EVAL " + (($0 as? String) ?? "null")); fflush(stdout) }
                }
                web.evaluate(Scripts.probe) { probe in
                    guard let probeJSON = probe as? String else {
                        finish("{\"error\":\"probe returned no result\"}", code: 1)
                    }
                    // Create our own synthetic notification so we never touch a real one on a logged-in page.
                    let create = "(function(){var n=new Notification('selftest',{body:'b',tag:'t'});window.__stClicked=false;window.__stTarget=false;n.onclick=function(){window.__stClicked=true};n.addEventListener('click',function(e){window.__stTarget=(e.target===n&&e.currentTarget===n)});return n._id;})()"
                    web.evaluate(create) { idValue in
                        let id = (idValue as? NSNumber)?.intValue ?? -1
                        web.evaluate("window.__msNotifClick(\(id)); window.__stClicked && window.__stTarget") { clicked in
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                                let clickOK = (clicked as? NSNumber)?.boolValue ?? false
                                // Other (real) notifications may arrive meanwhile; only our synthetic id must arrive exactly once.
                                let bridgeOK = id > 0 && notifyIds.filter { $0 == id }.count == 1
                                let body = "{\"probe\":\(probeJSON),\"bridgeOK\":\(bridgeOK),\"clickRoundTrip\":\(clickOK),\"badgeFromTitle\":\(badge),\"topClip\":\(Int(web.topClip)),\"layout\":\(layout)}"
                                finish(body, code: bridgeOK && clickOK ? 0 : 1)
                            }
                        }
                    }
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 50) {
            finish("{\"error\":\"timeout waiting for page load\"}", code: 3)
        }
        web.load(urlOverride ?? Settings.startURL)
    }
}
