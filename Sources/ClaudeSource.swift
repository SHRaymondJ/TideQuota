import Foundation
import Darwin

enum ClaudeSource {
    private struct Status: Decodable {
        let loggedIn: Bool
        let authMethod, email, orgId, configDirectory: String?
    }

    private struct Account {
        let key, label: String
        let config: URL
    }

    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    private static var executable: URL? { Tools.find("claude", extra: ["~/.claude/local/claude"]) }

    // Only retain a redacted label and an opaque account + organization key.
    private static func account(_ cli: URL, in directory: URL) -> Account? {
        guard let json = QuotaCommand.invoke(cli, ["--safe-mode", "auth", "status", "--json"],
                                            folder: directory, timeout: 5),
              let status = try? JSONDecoder().decode(Status.self, from: json),
              status.loggedIn, status.authMethod == "claude.ai",
              let email = status.email?.trimmingCharacters(in: .whitespacesAndNewlines),
              email.contains("@") else { return nil }
        let config = status.configDirectory.flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0) : nil }
        return Account(key: Identity.key("claude|" + email.lowercased() + "|" + (status.orgId ?? "")),
                       label: Identity.mask(email), config: config ?? home.appendingPathComponent(".claude"))
    }

    static func currentKey() -> String? {
        executable.flatMap { account($0, in: home)?.key }
    }

    static func fetch() -> Reading { fetch(using: executable) }

    static func fetch(using cli: URL?) -> Reading {
        func missing(_ reason: String, _ user: Account? = nil, accountChanged: Bool? = nil) -> Reading {
            Reading(name: "Claude", remaining: nil, observed: nil, reset: nil, period: "", note: reason,
                    account: user?.label, owner: user?.key, accountChanged: accountChanged)
        }
        guard let cli else { return missing(L("请安装 Claude Code，并登录订阅账号。", "Install Claude Code and sign in with a subscription.")) }
        guard let before = account(cli, in: home) else {
            return missing(L("未识别 Claude Code 订阅账号，请检查登录状态。", "Check your Claude Code subscription sign-in."))
        }
        for directory in workspaces(before.config) {
            guard directory == home || account(cli, in: directory)?.key == before.key else { continue }
            let result = usage(cli, in: directory)
            if case .untrusted = result { continue }
            guard let after = account(cli, in: home), before.key == after.key else {
                return missing(L("账号已变化，请重新刷新。", "Account changed. Refresh again."), accountChanged: true)
            }
            switch result {
            case .value(var reading):
                reading.account = after.label
                reading.owner = after.key
                return reading
            case .blocked: return missing(L("请先打开 Claude Code，完成登录或首次设置。", "Open Claude Code to finish setup or sign in."), after)
            case .unavailable: return missing(L("未读到额度，请在 Claude Code 中检查 /usage。", "Check /usage in Claude Code."), after)
            case .untrusted: break
            }
        }
        return missing(L("请在已信任的项目中打开 Claude Code，再刷新。", "Open Claude Code in a trusted project, then refresh."), before)
    }

    // Use only Claude's small session descriptors, never transcripts or auth files.
    // Keep no path in the widget cache. The CLI makes its own trust decision.
    private static func workspaces(_ config: URL) -> [URL] {
        struct Session: Decodable { let cwd: String }
        let fm = FileManager.default
        let root = config.appendingPathComponent("sessions")
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey, .fileSizeKey]
        let urls = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys),
                                                options: [.skipsHiddenFiles])) ?? []
        let recent: [(URL, Date)] = urls.compactMap { url in
            guard url.pathExtension == "json", let v = try? url.resourceValues(forKeys: keys),
                  v.isRegularFile == true, (v.fileSize ?? .max) <= 65_536,
                  let modified = v.contentModificationDate else { return nil }
            return (url, modified)
        }
        var result = [URL]()
        for (url, _) in recent.sorted(by: { $0.1 > $1.1 }).prefix(12) {
            guard let data = try? Data(contentsOf: url),
                  let cwd = try? JSONDecoder().decode(Session.self, from: data).cwd,
                  cwd.hasPrefix("/") else { continue }
            let folder = URL(fileURLWithPath: cwd, isDirectory: true).standardizedFileURL
            guard folder.path != "/", !result.contains(folder), fm.isReadableFile(atPath: folder.path) else { continue }
            result.append(folder)
            if result.count == 2 { break }
        }
        if !result.contains(home) { result.append(home) }
        return result
    }

    private enum Outcome { case value(Reading), untrusted, blocked, unavailable }

    private static let escape = try! NSRegularExpression(pattern: #"\x1b(?:\[[0-9;?:<>]*[ -/]*[@-~]|\][^\x07]*\x07)"#)
    private static let window = try! NSRegularExpression(
        pattern: #"(?<![\d.])(\d{1,3})%\s*used\s+Resets\s+((?:[A-Za-z]{3}\s+\d{1,2}\s+at\s+)?\d{1,2}(?::\d\d)?[ap]m)\s*\(([A-Za-z_/+0-9-]+)\)"#,
        options: .caseInsensitive)

    static func parse(_ screen: String, now: Date) -> Reading? {
        let labels = [("Current session", "5h"), ("Current week (all models)", "weekly")]
        var buckets: [QuotaCommand.Bucket] = []
        for (label, name) in labels {
            guard let section = screen.range(of: label, options: .caseInsensitive) else { return nil }
            let rest = screen[section.upperBound...].prefix(360)
            let next = rest.range(of: "Current ", options: .caseInsensitive)?.lowerBound
            let line = String(rest.prefix(upTo: next ?? rest.endIndex))
            // An idle session can have no running reset clock. Only accept the
            // complete 0% row when the next section proves the row has ended.
            guard line.filter({ $0 == "%" }).count == 1 else { return nil }
            if name == "5h", let next,
               rest[next...].lowercased().hasPrefix("current week (all models)"),
               line.range(of: #"(?:^|\s)0%\s+used\s*$"#, options: [.regularExpression, .caseInsensitive]) != nil {
                buckets.append(.init(title: L("5 小时", "5h"), left: 100, reset: nil))
                continue
            }
            guard let m = window.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let usedRange = Range(m.range(at: 1), in: line),
                  let used = Int(line[usedRange]), used <= 100,
                  let resetRange = Range(m.range(at: 2), in: line),
                  let zoneRange = Range(m.range(at: 3), in: line) else { return nil }
            let item = ClaudeUsage.Item(window: name, used: used, reset: String(line[resetRange]), zone: String(line[zoneRange]))
            let reset = ClaudeUsage.resetDate(item, now: now)
            buckets.append(.init(title: name == "weekly" ? L("7 天", "7d") : L("5 小时", "5h"), left: Double(100 - used), reset: reset))
        }
        return QuotaCommand.reading("Claude", buckets, "", now: now)
    }

    // Only send /usage to an idle, safe-mode terminal. Never confirm a dialog.
    private static func usage(_ cli: URL, in directory: URL) -> Outcome {
        var master: Int32 = -1, slave: Int32 = -1
        var size = winsize(ws_row: 46, ws_col: 132, ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&master, &slave, nil, nil, &size) == 0 else { return .unavailable }
        let terminal = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
        let process = Process()
        defer {
            try? terminal.close()
            close(master)
            if process.isRunning {
                process.terminate()
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }
        process.executableURL = cli
        process.currentDirectoryURL = directory
        process.arguments = ["--safe-mode"]
        var env = Tools.environment(cli)
        env["TERM"] = "xterm-256color"
        env["DISABLE_AUTOUPDATER"] = "1"
        env["NO_COLOR"] = nil
        process.environment = env
        process.standardInput = terminal
        process.standardOutput = terminal
        process.standardError = terminal
        do { try process.run() } catch { return .unavailable }
        try? terminal.close()

        var input = Data(), buffer = [UInt8](repeating: 0, count: 16_384)
        var poller = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
        var end = ProcessInfo.processInfo.systemUptime + 7
        enum Stage { case prompt, echo, report }
        var stage = Stage.prompt
        while ProcessInfo.processInfo.systemUptime < end && input.count < 262_144 {
            let status = poll(&poller, 1, 80)
            if status < 0 && errno == EINTR { continue }
            if status == 0 { continue }
            guard status > 0 else { break }
            let bytes = Darwin.read(master, &buffer, buffer.count)
            if bytes < 0 && errno == EINTR { continue }
            guard bytes > 0 else { break }
            input.append(contentsOf: buffer.prefix(bytes))
            let raw = String(decoding: input, as: UTF8.self)
            let text = escape.stringByReplacingMatches(in: raw, range: NSRange(raw.startIndex..., in: raw), withTemplate: " ")
                .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            let lower = text.lowercased()
            if ["quick safety check", "i trust", "trust this"].contains(where: lower.contains) { return .untrusted }
            if ["select a theme", "sign in to", "login required", "do you want", "/login", "401 unauthorized"]
                .contains(where: lower.contains) { return .blocked }
            switch stage {
            case .prompt:
                if text.contains("❯") && text.contains("Claude Code") && lower.contains("safe mode") {
                    guard Darwin.write(master, "/usage", 6) == 6 else { return .unavailable }
                    stage = .echo
                    input.removeAll(keepingCapacity: true)
                }
            case .echo:
                if text.range(of: #"❯\s*/\s*u\s*s\s*a\s*g\s*e\b"#, options: .regularExpression) != nil {
                    guard Darwin.write(master, "\r", 1) == 1 else { return .unavailable }
                    // Allow a slow network response only once /usage was acknowledged.
                    end = ProcessInfo.processInfo.systemUptime + 18
                    stage = .report
                    input.removeAll(keepingCapacity: true)
                }
            case .report:
                if let reading = parse(text, now: Date()) { return .value(reading) }
            }
        }
        return .unavailable
    }
}
