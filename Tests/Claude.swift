import Foundation

func integration() {
    let start = Date()
    let key = ClaudeSource.currentKey()
    let checked = Date()
    let value = ClaudeSource.fetch()
    print("key", key != nil, Int(checked.timeIntervalSince(start) * 1000), "ms")
    print("fetch", Int(Date().timeIntervalSince(checked) * 1000), "ms", "matching", value.owner != nil && value.owner == key, "masked", value.account?.contains("•••") == true, "quota", value.percent != nil, "reset", value.reset != nil)
}

func unit() throws {
    let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
    let fake = root.appendingPathComponent("fake-cli")
    func mark(_ filename:String)->Bool { FileManager.default.fileExists(atPath: root.appendingPathComponent(filename).path) }
    let screen = "Current session 15% used Resets 3:45am (America/New_York) Current week (all models) 99% used Resets Dec 19 at 5am (America/New_York)"
    let now = ISO8601DateFormatter().date(from: "2026-12-16T06:00:00Z")!
    let valid = ClaudeSource.parse(screen, now: now)
    precondition(valid?.percent == 1 && valid?.reset != nil)
    for rejected in [screen.replacingOccurrences(of: "15%", with: "101%"), screen.replacingOccurrences(of: "15% used", with: ""), screen.replacingOccurrences(of: "Current session", with: "Current week (Sonnet only)") ] {
        precondition(ClaudeSource.parse(rejected, now: now) == nil)
    }
    let idle = "Current session 0% used Current week (all models) 19% used Resets Dec 19 at 5am (America/New_York) Current week (Sonnet only) 98% used Resets Dec 19 at 5am (America/New_York)"
    let resting = ClaudeSource.parse(idle, now: now)
    precondition(resting?.percent == 81 && resting?.windows?.map(\.remaining) == [100, 81])
    precondition(resting?.windows?.first?.reset == nil && resting?.windows?.last?.reset != nil)
    for bad in ["", "10% used", "100% used", "0% used Resets", "60% used 0% used"] {
        precondition(ClaudeSource.parse(idle.replacingOccurrences(of: " 0% used", with: " " + bad), now: now) == nil)
    }
    precondition(ClaudeSource.parse(idle.replacingOccurrences(of: " (all models)", with: " (Opus only)"), now: now) == nil)
    let ambiguous = idle.replacingOccurrences(of: "19% used Resets", with: "19% used Sonnet only 92% used Resets")
    precondition(ClaudeSource.parse(ambiguous, now: now) == nil)
    precondition(ClaudeSource.fetch(using: nil).setup == .missingClient)
    precondition(ClaudeSource.workspace?.lastPathComponent == "Claude")
    for mode in ["normal", "slow", "blocked", "loggedout", "expired", "expiresDuring", "brokenStatus", "failedIdentity", "apikey", "partial", "changed", "stalled"] {
        try mode.write(to: root.appendingPathComponent("mode"), atomically: true, encoding: .utf8)
        let start=Date()
        let r = ClaudeSource.fetch(using: fake)
        let elapsed = Date().timeIntervalSince(start)
        print(mode, Int(elapsed * 1000), "ms", r.percent != nil, r.account != nil)
        if mode == "normal" || mode == "slow" {
            precondition(r.percent == 25 && r.owner != nil && r.account?.contains("•••") == true)
            precondition(!String(decoding:try! JSONEncoder().encode(r), as: UTF8.self).contains("example.invalid"))
        } else {
            precondition(r.percent == nil && !mark("unsafe"))
        }
        precondition(!mark("wrong-directory"))
        if mode == "blocked" { precondition(r.setup == .reviewFolder) }
        if ["loggedout", "expired", "expiresDuring"].contains(mode) {
            precondition(r.needsLogin == true && r.owner == nil && r.transient != true)
            precondition(r.note.contains("/login") && r.label == L("请登录","Sign in"))
        } else { precondition(r.needsLogin != true) }
        if ["failedIdentity","brokenStatus"].contains(mode) {
            precondition(r.unverified == true && r.transient != true && r.owner == nil)
        }
        if mode == "changed" { precondition(r.owner == nil && mark("switched")) }
        if mode == "stalled" { precondition(elapsed < 9) }
    }
    // A pre-existing symlink must not redirect a query into a personal project.
    if let folder = ClaudeSource.workspace {
        let isolated = root.appendingPathComponent("home").resolvingSymlinksInPath()
        precondition(folder.resolvingSymlinksInPath().path.hasPrefix(isolated.path + "/"))
        let moved = root.appendingPathComponent("original-workspace")
        try FileManager.default.moveItem(at:folder, to:moved)
        try FileManager.default.createSymbolicLink(at:folder, withDestinationURL:moved)
        precondition(ClaudeSource.workspace == nil)
    } else { preconditionFailure("Missing dedicated folder") }
    print("passed")
}

@main
enum ClaudeChecks {
    static func main() throws {
        if CommandLine.arguments.contains("--live") {
            integration()
        } else {
            try unit()
        }
    }
}
