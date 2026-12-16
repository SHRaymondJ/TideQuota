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


struct QuotaWindow: Codable, Equatable {
    let title: String
    let remaining: Double
    let reset: Date?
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
        if let p = percent { return "\(p)%" }
        if setup == .missingClient { return L("未安装","No CLI") }
        if setup == .reviewFolder { return L("待设置","Set up") }
        return observed == nil ? L("待同步", "Pending") : L("已过期", "Expired")
    }
    func validated(at date: Date) -> Self {
        guard percent != nil else { return self }
        guard let seen = observed, seen <= date.addingTimeInterval(300),
              reset.map({ $0 > date }) ?? true, date.timeIntervalSince(seen) < 1800 else {
            return Reading(name: name, remaining: nil, observed: observed, reset: reset, period: period, note: L("等待新额度记录。", "Waiting for fresh usage data."), account: account, owner: owner, accountChanged: accountChanged)
        }
        return self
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
