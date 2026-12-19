import Foundation
import Darwin

/// Offline only. The Codex subprocess is this executable with synthetic RPC replies.
@main
enum ReadingChecks {
    static func main() throws {
        if CommandLine.arguments.contains("app-server") {
            fakeServer(ProcessInfo.processInfo.environment["TIDE_READING_CASE"] ?? "")
            return
        }
        let now = ISO8601DateFormatter().date(from: "2026-12-16T06:00:00Z")!
        countdowns(now)
        try windows(now)
        providers(now)
        codex()
        print("Reading, expiry, identity and timeout checks passed")
    }

    static func countdowns(_ now: Date) {
        func countdown(_ seconds: Double) -> ResetCountdown {
            ResetCountdown(until: now.addingTimeInterval(seconds), at: now)
        }
        precondition(ResetCountdown(until: nil, at: now).label == L("重置待定", "Reset unknown"))
        precondition(countdown(-1) == .pending && countdown(0) == .pending)
        precondition(countdown(0.1) == .underMinute && countdown(59) == .underMinute)
        precondition(countdown(60).label == L("1分钟后重置", "Resets in 1m"))
        precondition(countdown(3599) == .minutes(59))
        precondition(countdown(3600).label == L("1小时后重置", "Resets in 1h"))
        precondition(countdown(6900).label == L("1小时55分后重置", "Resets in 1h 55m"))
        precondition(countdown(86399) == .hours(23,59))
        precondition(countdown(86400).label == L("1天后重置", "Resets in 1d"))
        precondition(countdown(331980).label == L("3天20小时后重置", "Resets in 3d 20h"))

        precondition(countdown(331980).cardLabel == L("3天20小时后重置", "3d 20h"))
        precondition(countdown(6900).cardLabel == L("1小时55分后重置", "1h 55m"))
        precondition(countdown(59).cardLabel == L("1分钟内重置", "<1m"))
        precondition(ResetCountdown(until:nil, at:now).cardLabel == L("重置待定", "—"))

        let short = now.addingTimeInterval(270)
        let week = now.addingTimeInterval(331980)
        let row = QuotaCommand.reading("Codex", [
            .init(title:"5h", left:70, reset:short, minutes:300),
            .init(title:"7d", left:23, reset:week, minutes:10080)
        ], "", now:now)!
        precondition(row.reset == week)
        let medium = row.countdownDates(from: now, showWindows:false)
        let single = row.countdownDates(from: now, showWindows:true)
        precondition(medium.count == 1 && single.contains(medium[0]))
        precondition(single.prefix(4) == [60,120,180,240].map { now.addingTimeInterval($0) }[...])
        precondition(single.allSatisfy { $0 < now.addingTimeInterval(1800) })
        let noDate = Reading(name:"Claude", remaining:100, observed:now, reset:nil, period:"5h", note:"")
        precondition(noDate.countdownDates(from:now, showWindows:false).isEmpty)
        let next = now.addingTimeInterval(1799)
        precondition(row.countdownDates(from:next, showWindows:true).isEmpty)
    }

    static func windows(_ now: Date) throws {
        let early = now.addingTimeInterval(20), late = now.addingTimeInterval(120)
        func read(_ left: Double, _ week: Double, _ end: Date?) -> Reading {
            QuotaCommand.reading("Codex", [
                .init(title:"5h", left:left, reset:early, minutes:300),
                .init(title:"7d", left:week, reset:end, minutes:10080)
            ], "", now:now)!
        }
        for (value, label) in [(0.0,"0%"), (0.01,"<1%"), (0.99,"<1%"), (1,"1%"), (99,"99%"),
                               (99.01,">99%"), (99.8,">99%"), (100,"100%")] {
            let r = read(value, 100, late)
            precondition(r.label == label && r.windows?.first?.label == label)
        }
        let empty = read(0, 0, late)
        precondition(empty.reset == late && empty.shortPeriod == L("7天","7d"))
        precondition(read(0, 0, nil).reset == nil)
        precondition(read(0, 0, now.addingTimeInterval(1)).reset == early)
        let secondaryReset = empty.validated(at:early)
        precondition(secondaryReset.percent == 0 && secondaryReset.hasMissingWindow)
        precondition(secondaryReset.windows?.map(\.minutes) == [10080])
        precondition(secondaryReset.validated(at:late).percent == nil)
        let after = read(5, 80, late).validated(at:early)
        precondition(after.percent == nil && after.windows?.first?.label == "80%")
        precondition(after.label == L("待更新", "Stale"))
        precondition(after.validated(at:late).windows?.isEmpty == true)
        let unknown = read(70, 15, nil)
        precondition(unknown.validated(at:now.addingTimeInterval(1799)).label == "15%")
        precondition(unknown.validated(at:now.addingTimeInterval(1800)).percent == nil)
        precondition(unknown.validated(at:now.addingTimeInterval(1800)).label == L("待更新", "Stale"))
        precondition(Reading.unavailable("Codex").label == L("待同步", "Pending"))
        precondition(unknown.validated(at:now.addingTimeInterval(-301)).percent == nil)
        let one = QuotaCommand.reading("Codex", [.init(title:"90m",left:4,reset:nil,minutes:90)], "", now:now)!
        precondition(!one.hasMissingWindow && one.shortPeriod == L("90分钟","90m"))
        let old = Data(#"{"version":2,"time":0,"rows":[{"name":"Codex","period":"5h","remaining":17,"observed":0,"note":"","windows":[{"title":"5h","remaining":17}]}]}"#.utf8)
        let decoded = try JSONDecoder().decode(Snapshot.self,from:old)
        precondition(decoded.rows[0].shortPeriod == L("5小时","5h"))
        precondition(decoded.selection == nil && decoded.targets == nil && decoded.updateVersion == nil)
        var snapshot = Snapshot(time:now,rows:[one],selection:[0],targets:[0],updateVersion:"2.1.0")
        snapshot.rows[0].cached = true
        let roundtrip = try JSONDecoder().decode(Snapshot.self,from:JSONEncoder().encode(snapshot))
        precondition(snapshot == roundtrip)
    }

    static func providers(_ now: Date) {
        let gemini = Data(#"{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"window":"weekly","remaining_fraction":0.002,"reset_time":"2026-12-16T06:00:00.500Z"}]}]}}}"#.utf8)
        let row = Gravity.parse(gemini,now:now)!
        precondition(row.hasMissingWindow && row.label == "<1%" && row.note.contains("Gemini"))
        precondition(row.reset == now.addingTimeInterval(0.5))
        precondition(row.validated(at:now.addingTimeInterval(0.5)).percent == nil)
        let a = Data("Signed in as first@example.invalid (Google OAuth).".utf8)
        let b = Data("Signed in as second@example.invalid (Google OAuth).".utf8)
        func timeout(_ confirmation: Data?) -> Reading {
            var statuses: [Data?] = [a, confirmation]
            return GravitySource.fetch(onIdentity:{ _ in },timedOut:{ true }) { args in
                if args == ["login","--status"] { return statuses.removeFirst() }
                precondition(statuses.count == 1 && args == ["usage","--json"])
                return nil
            }
        }
        let verified = timeout(a)
        precondition(verified.transient == true && verified.owner != nil && verified.percent == nil)
        precondition(timeout(nil).transient != true && timeout(b).accountChanged == true)
        let invalid = GravitySource.fetch(onIdentity:{ _ in }) { args in args.first == "login" ? a : nil }
        precondition(invalid.transient != true && invalid.owner == nil)
        let screen = "Current session 0% used Current week (all models) 19% used Resets Dec 19 at 5am (America/New_York)"
        let claude = ClaudeSource.parse(screen,now:now)!
        precondition(claude.windows?.map(\.minutes) == [300, 10080] && claude.windows?.first?.reset == nil)
        var events = [String?]()
        let absent = ClaudeSource.fetch(using:nil) { events.append($0) }
        precondition(events == [nil] && absent.transient != true)
    }

    static func codex() {
        let tool = URL(fileURLWithPath:CommandLine.arguments[0])
        for mode in ["deadline","network","auth","switch","unverified"] {
            setenv("TIDE_READING_CASE",mode,1)
            var keys = [String?]()
            let row = CodexSource.fetch(executable:tool,timeout:0.8) { keys.append($0) }
            precondition(row.percent == nil && !keys.isEmpty)
            if mode == "deadline" || mode == "network" {
                precondition(row.transient == true && row.owner != nil && keys == [row.owner])
            } else {
                precondition(row.transient != true && row.owner == nil)
                if mode == "switch" { precondition(row.accountChanged == true && keys.last! == nil) }
            }
        }
    }

    static func fakeServer(_ mode: String) {
        while let line = readLine(), let req = try? JSONSerialization.jsonObject(with:Data(line.utf8)) as? [String:Any] {
            guard let id = req["id"] as? Int else { continue }
            var reply: [String:Any] = ["id":id]
            switch id {
            case 0: reply["result"] = [:] as [String:Any]
            case 1, 3:
                var account: [String:Any] = ["userId": mode == "switch" && id == 3 ? "other" : "tester",
                                             "account":["type":"chatgpt","email":"mock@example.invalid"]]
                if mode != "unverified" { account["workspaceRouting"] = ["chatgptAccountId":"test-team"] }
                reply["result"] = account
            case 2:
                if mode == "deadline" { continue }
                reply["error"] = ["code":-32000,"message":mode == "auth" ? "Unauthorized" : "Network is unreachable"]
            default: return
            }
            var data = try! JSONSerialization.data(withJSONObject:reply)
            data.append(10)
            FileHandle.standardOutput.write(data)
        }
    }
}
