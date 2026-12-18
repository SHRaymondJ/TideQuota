import Foundation

enum TideLanguage {
    #if WIDGET
    static var widgetPreference = "system"
    #endif
    static var preference: String {
        if let flag = ProcessInfo.processInfo.environment["TIDE_PREVIEW_LANGUAGE"], ["zh","en"].contains(flag) { return flag }
        #if WIDGET
        return widgetPreference
        #else
        return UserDefaults.standard.string(forKey:"language") ?? "system"
        #endif
    }
    static var english: Bool {
        let choice = preference
        return choice == "system" ? !(Locale.preferredLanguages.first ?? "en").hasPrefix("zh") : choice == "en"
    }
}

func L(_ zh:String,_ en:String) -> String { TideLanguage.english ? en : zh }


/// A duration is a property of a quota window. Only its reported reset date
/// tells us how much of that duration remains.
enum ResetCountdown: Equatable {
    case unknown, pending, underMinute, minutes(Int), hours(Int, Int), days(Int, Int)

    init(until reset: Date?, at now: Date) {
        guard let reset, let seconds = Int(exactly: reset.timeIntervalSince(now).rounded(.down))
        else { self = .unknown; return }
        guard reset > now else { self = .pending; return }
        switch seconds {
        case ..<60: self = .underMinute
        case ..<3600: self = .minutes(seconds / 60)
        case ..<86400: self = .hours(seconds / 3600, seconds / 60 % 60)
        default: self = .days(seconds / 86400, seconds / 3600 % 24)
        }
    }

    var label: String { text(compact: false) }
    var cardLabel: String { text(compact: true) }

    private func text(compact: Bool) -> String {
        let duration: String
        switch self {
        case .unknown: return L("重置待定", compact ? "—" : "Reset unknown")
        case .pending: return L("等待重置", compact ? "Pending" : "Reset pending")
        case .underMinute: return L("1分钟内重置", compact ? "<1m" : "Resets in <1m")
        case let .minutes(m):
            duration = L("\(m)分钟", "\(m)m")
        case let .hours(h, m):
            duration = L("\(h)小时", "\(h)h") + (m == 0 ? "" : L("\(m)分", " \(m)m"))
        case let .days(d, h):
            duration = L("\(d)天", "\(d)d") + (h == 0 ? "" : L("\(h)小时", " \(h)h"))
        }
        return L(duration + "后重置", compact ? duration : "Resets in " + duration)
    }
}

struct QuotaWindow: Codable, Equatable {
    let title: String
    let remaining: Double
    let reset: Date?
    var minutes: Int? = nil

    static func durationTitle(_ minutes: Int) -> String {
        if minutes % 1440 == 0 { return L("\(minutes / 1440)天", "\(minutes / 1440)d") }
        if minutes % 60 == 0 { return L("\(minutes / 60)小时", "\(minutes / 60)h") }
        return L("\(minutes)分钟", "\(minutes)m")
    }
    var shortTitle: String {
        if let minutes, minutes > 0 { return Self.durationTitle(minutes) }
        // Original v2 snapshots stored the localized title alone.
        switch title {
        case "5 小时", "5h": return Self.durationTitle(300)
        case "7 天", "7d": return Self.durationTitle(10080)
        default: return title
        }
    }
    fileprivate static func amount(_ n: Double) -> String {
        guard n.isFinite, (0...100).contains(n) else { return "—" }
        if n > 0 && n < 1 { return "<1%" }
        if n > 99 && n < 100 { return ">99%" }
        return "\(Int(n.rounded()))%"
    }
    var label: String { Self.amount(remaining) }
}

struct Reading: Codable, Equatable {
    let name: String
    let remaining: Double?
    let observed: Date?
    let reset: Date?
    let period: String
    let note: String
    var account: String? = nil
    var owner: String? = nil
    var windows: [QuotaWindow]? = nil
    var accountChanged: Bool? = nil
    enum Setup: String, Codable { case missingClient, reviewFolder }
    var setup: Setup? = nil
    var missingWindow: Bool? = nil
    var transient: Bool? = nil
    var cached: Bool? = nil
    var needsLogin: Bool? = nil
    // Retry an unverified account without ever authorizing cached usage.
    var unverified: Bool? = nil
    var shouldRetry: Bool { unverified == true || transient == true }

    static func missingClient(_ name: String, _ message: String) -> Self {
        Reading(name: name, remaining: nil, observed: nil, reset: nil, period: "", note: message, setup: .missingClient)
    }

    static func unavailable(_ name: String) -> Reading {
        Reading(name: name, remaining: nil, observed: nil, reset: nil, period: "", note: L("暂无额度记录", "No usage data yet"))
    }
    var percent: Int? {
        guard let n = remaining, n.isFinite, (0...100).contains(n) else { return nil }
        return Int(n.rounded())
    }
    var label: String {
        if let remaining, percent != nil { return QuotaWindow.amount(remaining) }
        if setup == .missingClient { return L("未安装","No CLI") }
        if setup == .reviewFolder { return L("待设置","Set up") }
        if needsLogin == true { return L("请登录","Sign in") }
        if shouldRetry { return L("待重试","Retry") }
        return observed == nil ? L("待同步", "Pending") : L("已过期", "Expired")
    }
    var shortPeriod: String {
        windows?.first { $0.title == period && $0.reset == reset }?.shortTitle ?? period
    }
    var hasMissingWindow: Bool { missingWindow == true }
    /// WidgetKit can render these entries from the existing snapshot without
    /// asking the provider for new readings. All columns share the same ticks.
    func countdownDates(from now: Date, showWindows: Bool) -> [Date] {
        guard let observed, observed <= now.addingTimeInterval(300) else { return [] }
        let dates: [Date]
        if showWindows, let windows, !windows.isEmpty {
            dates = windows.compactMap(\.reset)
        } else if let reset, percent != nil {
            dates = [reset]
        } else {
            return []
        }
        let expires = observed.addingTimeInterval(1800)
        var changes = [Date]()
        var previous = now
        while previous.addingTimeInterval(60) < expires {
            let tick = previous.addingTimeInterval(60)
            if dates.contains(where: { end in
                end > tick && ResetCountdown(until: end, at: tick) != ResetCountdown(until: end, at: previous)
            }) {
                changes.append(tick)
            }
            previous = tick
        }
        return changes
    }

    func validated(at date: Date) -> Self {
        guard remaining != nil || windows?.isEmpty == false else { return self }
        guard let seen = observed, seen <= date.addingTimeInterval(300),
              date.timeIntervalSince(seen) < 1800 else {
            return Reading(name: name, remaining: nil, observed: observed, reset: reset, period: period, note: L("等待新额度记录。", "Waiting for fresh usage data."), account: account, owner: owner, accountChanged: accountChanged)
        }
        let valid = windows?.filter { w in
            (0...100).contains(w.remaining) && (w.reset.map { $0 > date } ?? true)
        }
        let dropped = valid?.count != windows?.count
        // A reset does not prove the new balance. Keep the other window visible
        // in details, but never promote it to the main number on stale evidence.
        if percent == nil || reset.map({ $0 <= date }) == true {
            return Reading(name: name, remaining: nil, observed: seen, reset: reset, period: period,
                           note: L("等待新额度记录。", "Waiting for fresh usage data."),
                           account: account, owner: owner, windows: valid, accountChanged: accountChanged,
                           missingWindow: dropped || hasMissingWindow)
        }
        guard dropped else { return self }
        return Reading(name: name, remaining: remaining, observed: seen, reset: reset, period: period,
                       note: L("部分周期已重置，等待新读数。", "A window reset. Waiting for fresh usage data."),
                       account: account, owner: owner, windows: valid, accountChanged: accountChanged,
                       missingWindow: true, cached: cached)
    }
}

struct Snapshot: Codable, Equatable {
    static let kind = "TideRemaining"
    static let names = ["Codex", "Claude", "Antigravity"]
    static let blank = Snapshot(time: .distantPast, rows: names.map(Reading.unavailable))
    let time: Date
    var rows: [Reading]
    var pending: [Int]? = nil
    var requested: Date? = nil
    var version: Int? = 2
    var language: String? = nil
    var selection: [Int]? = nil
    var targets: [Int]? = nil
    var updateVersion: String? = nil

    func isPending(_ k:Int, at now: Date) -> Bool {
        guard let start = requested, now.timeIntervalSince(start) < 55 else { return false }
        return pending?.contains(k) ?? false
    }
    static var file: URL {
        let root = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        let id = (Bundle.main.bundleIdentifier ?? "app.tidequota.mac").replacingOccurrences(of:".Widget",with:"")
        return URL(fileURLWithPath: root).appendingPathComponent("Library/Caches/\(id)/summary.json")
    }
    static func load() -> Self {
        guard let data = try? Data(contentsOf: file), data.count < 65536,
              let value = try? JSONDecoder().decode(Self.self, from: data),
              value.version == 2, value.rows.map(\.name) == names else { return .blank }
        return value
    }
    func current(_ now: Date) -> Self {
        var result = self
        result.rows = rows.map { $0.validated(at: now) }
        return result
    }
    #if !WIDGET
    func save() throws {
        let path = Self.file
        try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(self).write(to: path, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600],ofItemAtPath:path.path)
    }
    #endif
}

extension Date {
    func localStamp(_ now: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = Calendar.current.isDate(self, inSameDayAs: now) ? "HH:mm" : "M/d HH:mm"
        return f.string(from: self)
    }
}
