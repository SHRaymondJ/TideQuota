import Foundation
import Darwin

enum ClaudeSource {
    private struct Status: Decodable {
        let loggedIn: Bool
        let authMethod, email, orgId: String?
    }

    private struct Account {
        let key, label: String
    }

    // Never inspect recent Claude sessions or run commands inside a user project.
    // All installations use the same dedicated location across version upgrades.
    static var workspace: URL? {
        let fm = FileManager.default
        guard let root = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        var directory = root
        for name in ["TideQuota", "Claude"] {
            directory.appendPathComponent(name, isDirectory: true)
            do {
                try fm.createDirectory(at: directory, withIntermediateDirectories: false,
                                       attributes: [.posixPermissions: 0o700])
            } catch {
                guard (error as? CocoaError)?.code == .fileWriteFileExists else { return nil }
            }
            guard let info = try? fm.attributesOfItem(atPath: directory.path),
                  info[.type] as? FileAttributeType == .typeDirectory,
                  info[.ownerAccountID] as? UInt32 == getuid() else { return nil }
        }
        return directory
    }

    private static var executable: URL? { Tools.find("claude", extra: ["~/.claude/local/claude"]) }

    // Only retain a redacted label and an opaque account + organization key.
    private enum Probe {
        case verified(Account), signedOut, unsupported, unknown
        var account: Account? {
            if case let .verified(account) = self { return account }
            return nil
        }
    }

    private static func probe(_ cli: URL, in directory: URL) -> Probe {
        var signedOut = false
        let json = QuotaCommand.invoke(cli, ["--safe-mode", "auth", "status", "--json"],
                                      folder: directory, timeout: 5, onExit: { code, bytes in
            signedOut = code == 1 && (try? JSONDecoder().decode(Status.self, from: bytes))?.loggedIn == false
        })
        guard let json, let status = try? JSONDecoder().decode(Status.self, from: json)
        else { return signedOut ? .signedOut : .unknown }
        guard status.loggedIn else { return .signedOut }
        guard status.authMethod == "claude.ai",
              let email = status.email?.trimmingCharacters(in: .whitespacesAndNewlines),
              email.contains("@") else { return .unsupported }
        return .verified(Account(key: Identity.key("claude|" + email.lowercased() + "|" + (status.orgId ?? "")),
                                 label: Identity.mask(email)))
    }

    static func currentKey() -> String? {
        guard let cli = executable, let directory = workspace else { return nil }
        return probe(cli, in: directory).account?.key
    }

    static func fetch(onIdentity: (String?) -> Void = { _ in }) -> Reading {
        fetch(using: executable, onIdentity: onIdentity)
    }

    static func fetch(using cli: URL?, onIdentity: (String?) -> Void = { _ in }) -> Reading {
        func missing(_ reason: String, _ user: Account? = nil, accountChanged: Bool? = nil) -> Reading {
            Reading(name: "Claude", remaining: nil, observed: nil, reset: nil, period: "", note: reason,
                    account: user?.label, owner: user?.key, accountChanged: accountChanged)
        }
        guard let cli else {
            onIdentity(nil)
            return .missingClient("Claude", L("按需安装 Claude Code，登录订阅账号。", "Install Claude Code and sign in with a subscription."))
        }
        guard let directory = workspace else {
            onIdentity(nil)
            return missing(L("无法创建独立的额度查询目录。", "Cannot create the dedicated quota folder."))
        }
        func unavailable(_ status: Probe) -> Reading {
            switch status {
            case .signedOut:
                var row = missing(L("在 Claude Code 输入 /login，登录后将自动刷新。", "Run /login in Claude Code. Usage will refresh automatically."))
                row.needsLogin = true
                return row
            case .unknown:
                var row = missing(L("暂时无法确认 Claude 账号，将自动重试。", "Can't verify Claude yet. Retrying automatically."))
                row.unverified = true
                return row
            case .unsupported, .verified:
                return missing(L("请在 Claude Code 使用 Claude 订阅账号。", "Use a Claude subscription in Claude Code."))
            }
        }
        let initial = probe(cli, in: directory)
        onIdentity(initial.account?.key)
        guard let before = initial.account else { return unavailable(initial) }
        let result = usage(cli, in: directory)
        let final = probe(cli, in: directory)
        guard let after = final.account else {
            onIdentity(nil)
            return unavailable(final)
        }
        guard before.key == after.key else {
            onIdentity(nil)
            return missing(L("账号已变化，请重新刷新。", "Account changed. Refresh again."), accountChanged: true)
        }
        switch result {
        case .value(var reading):
            reading.account = after.label
            reading.owner = after.key
            return reading
        case .blocked: return missing(L("请先打开 Claude Code，完成登录或首次设置。", "Open Claude Code to finish setup or sign in."), after)
        case .timeout:
            var row = missing(L("Claude 额度查询超时，请稍后刷新。", "Claude usage timed out. Refresh later."), after)
            row.transient = true
            return row
        case .unavailable: return missing(L("未读到额度，请在 Claude Code 中检查 /usage。", "Check /usage in Claude Code."), after)
        case .untrusted:
            var row = missing(L("在终端粘贴，核对专用目录后再确认。", "Paste in Terminal and review the folder."), after)
            row.setup = .reviewFolder
            return row
        }
    }

    private enum Outcome { case value(Reading), untrusted, blocked, unavailable, timeout }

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
                buckets.append(.init(title: L("5 小时", "5h"), left: 100, reset: nil, minutes: 300))
                continue
            }
            guard let m = window.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let usedRange = Range(m.range(at: 1), in: line),
                  let used = Int(line[usedRange]), used <= 100,
                  let resetRange = Range(m.range(at: 2), in: line),
                  let zoneRange = Range(m.range(at: 3), in: line) else { return nil }
            let item = ClaudeUsage.Item(window: name, used: used, reset: String(line[resetRange]), zone: String(line[zoneRange]))
            let reset = ClaudeUsage.resetDate(item, now: now)
            buckets.append(.init(title: name == "weekly" ? L("7 天", "7d") : L("5 小时", "5h"),
                                 left: Double(100 - used), reset: reset, minutes: name == "weekly" ? 10080 : 300))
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
            if ["select a theme", "sign in to", "login required", "do you want", "/login", "401 unauthorized",
                "authentication error", "403 forbidden", "token expired"]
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
        // Never reuse a reading for a partial screen, a login prompt, or a
        // stalled startup. Only the acknowledged /usage request may time out.
        if stage == .report, input.isEmpty, process.isRunning, ProcessInfo.processInfo.systemUptime >= end {
            return .timeout
        }
        return .unavailable
    }
}
