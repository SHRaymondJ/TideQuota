import Foundation

enum QuotaCommand {
    static func invoke(_ url: URL, _ args: [String], folder: URL, timeout: TimeInterval,
                       onExit: (Int32, Data) -> Void = { _,_ in },
                       onTimeout: () -> Void = {}) -> Data? {
        let process = Process(), pipe = Pipe()
        process.executableURL = url
        process.arguments = args
        process.environment = Tools.environment(url)
        process.currentDirectoryURL = folder
        process.standardOutput = pipe
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        // Drain while running. A full stdout pipe must not stall the CLI.
        let fd = pipe.fileHandleForReading.fileDescriptor
        defer {
            if process.isRunning {
                process.terminate()
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
            try? pipe.fileHandleForReading.close()
        }
        guard fcntl(fd, F_SETFL, O_NONBLOCK) != -1 else { return nil }
        let until = ProcessInfo.processInfo.systemUptime + timeout
        var result = Data(), buffer = [UInt8](repeating:0,count:8192)
        var poller = pollfd(fd:fd,events:Int16(POLLIN),revents:0)
        while ProcessInfo.processInfo.systemUptime < until {
            let status = poll(&poller, 1, 75)
            if status < 0 && errno != EINTR { return nil }
            if status <= 0 { continue }
            let bytes = Darwin.read(fd, &buffer, buffer.count)
            if bytes == 0 {
                while process.isRunning && ProcessInfo.processInfo.systemUptime < until {
                    Thread.sleep(forTimeInterval:0.01)
                }
                if process.isRunning && result.isEmpty { onTimeout() }
                guard !process.isRunning, process.terminationReason == .exit else { return nil }
                guard process.terminationStatus == 0 else {
                    // Some status commands report signed-out JSON with exit 1.
                    // A failed command's stdout can never become a quota reading.
                    onExit(process.terminationStatus, result)
                    return nil
                }
                return result
            }
            if bytes < 0 {
                if errno == EAGAIN || errno == EINTR { continue }
                return nil
            }
            guard result.count + bytes <= 1_048_576 else { return nil }
            result.append(contentsOf: buffer.prefix(bytes))
        }
        // A partial reply may contain an authentication or format error.
        if process.isRunning && result.isEmpty { onTimeout() }
        return nil
    }

    struct Bucket {
        let title: String
        let left: Double
        let reset: Date?
        var minutes: Int? = nil
    }

    static func reading(_ name:String, _ list:[Bucket], _ note:String, now:Date) -> Reading? {
        let valid = list.filter { $0.left.isFinite && (0...100).contains($0.left) && ($0.reset ?? .distantFuture) > now }
        // With two exhausted limits both have to recover. An unknown reset
        // cannot be promised at the other window's (known) time.
        guard let limit = valid.min(by: { a, b in
            if a.left == 0 && b.left == 0 {
                return (a.reset ?? .distantFuture) > (b.reset ?? .distantFuture)
            }
            return a.left < b.left
        }) else { return nil }
        let windows = valid.map { QuotaWindow(title:$0.title,remaining:$0.left,reset:$0.reset,minutes:$0.minutes) }
        let summary = windows.map { b in
            let date = b.reset.map { reset in
                let time = reset.localStamp(.distantPast)
                return L("  ·  \(time) 重置", "  ·  Resets \(time)")
            } ?? L("  ·  重置时间未知", "  ·  Reset unknown")
            return L("\(b.title)余 \(b.label)", "\(b.title) · \(b.label) left") + date
        }.joined(separator:"\n")
        return Reading(name:name,remaining:limit.left,observed:now,reset:limit.reset,period:limit.title,
                       note:note+summary,windows:windows,missingWindow:valid.count < list.count ? true : nil)
    }
}

enum Gravity {
    struct Report: Decodable {
        struct Command: Decodable {
            struct Quota: Decodable {
                struct Group: Decodable {
                    struct Bucket: Decodable {
                        let window: String
                        let remaining_fraction: Double?
                        let reset_time: String?
                    }
                    let name: String
                    let buckets: [Bucket]
                }
                let groups: [Group]
            }
            let data: Quota
        }
        let command: Command
    }

    static func parse(_ data:Data, now:Date) -> Reading? {
        guard let report = try? JSONDecoder().decode(Report.self,from:data),
              let group = report.command.data.groups.first(where: { $0.name.lowercased().contains("gemini") }) else { return nil }
        let formatter = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let buckets = group.buckets.sorted { $0.window < $1.window }.compactMap { b -> QuotaCommand.Bucket? in
            guard let f = b.remaining_fraction, (0...1).contains(f), ["weekly","5h"].contains(b.window) else { return nil }
            let reset = b.reset_time.flatMap { fractional.date(from:$0) ?? formatter.date(from:$0) }
            let weekly = b.window == "weekly"
            return .init(title:weekly ? L("7 天", "7d") : L("5 小时", "5h"), left:f*100,
                         reset:reset, minutes:weekly ? 10080 : 300)
        }
        guard var result = QuotaCommand.reading("Antigravity",buckets,"Gemini · ",now:now) else { return nil }
        let reported = Set(result.windows?.compactMap(\.minutes) ?? [])
        if reported != [300, 10080] { result.missingWindow = true }
        return result
    }

}

enum ClaudeUsage {
    struct Item: Decodable {
        let window: String
        let used: Int
        let reset: String
        let zone: String
    }

    static func resetDate(_ item:Item, now:Date) -> Date? {
        guard let zone = TimeZone(identifier:item.zone) else { return nil }
        var cal = Calendar(identifier:.gregorian)
        cal.timeZone = zone
        let parser = DateFormatter()
        parser.locale = Locale(identifier:"en_US_POSIX")
        parser.timeZone = zone
        parser.defaultDate = cal.startOfDay(for:now)
        let weekly = item.window == "weekly"
        let day = weekly ? "MMM d 'at' " : ""
        parser.dateFormat = day + (item.reset.contains(":") ? "h:mma" : "ha")
        guard var reset = parser.date(from:item.reset) else { return nil }
        if reset <= now {
            guard let next = cal.date(byAdding:weekly ? .year:.day,value:1,to:reset) else { return nil }
            reset = next
        }
        guard reset.timeIntervalSince(now) <= (weekly ? 8*86400 : 6*3600) else { return nil }
        return reset
    }

    static func parse(_ data:Data, now:Date) -> Reading? {
        guard let rows = try? JSONDecoder().decode([Item].self,from:data),
              Set(rows.map(\.window)) == ["5h","weekly"] else { return nil }
        let parsed = rows.map { item in
            QuotaCommand.Bucket(title:item.window=="5h" ? L("5 小时", "5h") : L("7 天", "7d"),
                                left:100-Double(item.used),reset:resetDate(item,now:now),minutes:item.window=="5h" ? 300 : 10080)
        }
        return QuotaCommand.reading("Claude",parsed,"",now:now)
    }
}
