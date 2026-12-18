import Foundation

enum QuotaAlert: String, Codable {
    case low, recovered
}

struct QuotaPoint: Codable, Equatable {
    let date: Date
    let remaining: Double
}

/// The chart follows the orb's minimum. Projections follow each window separately.
/// Only numeric observations and an owner digest survive a restart.
struct QuotaInsights: Codable {
    private struct Series: Codable {
        let owner: String
        var points: [QuotaPoint] = []
        var cycles: [Cycle] = []
        var coverage: [Int] = []
        var threshold: Int?
        var low = false
    }

    private var history: [String: Series] = [:]

    private static func owner(_ reading: Reading) -> String? {
        guard Snapshot.names.contains(reading.name), let key = reading.owner,
              !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return Identity.key("insights\u{0}" + reading.name + "\u{0}" + key)
    }

    mutating func clear(_ name: String) {
        history.removeValue(forKey: name)
    }

    mutating func reconcile(_ reading: Reading) {
        guard let previous = history[reading.name] else { return }
        // An inconclusive probe hides the trend (owner mismatch) but should
        // not erase it. A definitive logout or different account still does.
        if reading.owner == nil && reading.unverified == true && reading.accountChanged != true &&
            reading.setup == nil && reading.needsLogin != true && reading.remaining == nil { return }
        if reading.accountChanged == true || previous.owner != Self.owner(reading)
            || (reading.percent == nil && reading.cached != true && reading.transient != true) {
            clear(reading.name)
        }
    }

    mutating func prune(at now: Date) {
        for name in Array(history.keys) {
            history[name]?.points.removeAll { now.timeIntervalSince($0.date) >= 86400 }
            history[name]?.cycles.removeAll { cycle in
                cycle.reset <= now || now.timeIntervalSince(cycle.points.last?.date ?? .distantPast) > 1200
            }
            if history[name]?.points.isEmpty == true { clear(name) }
        }
    }

    private static func freshPoint(_ reading: Reading, at now: Date) -> QuotaPoint? {
        guard reading.cached != true, reading.transient != true, reading.accountChanged != true,
              reading.setup == nil, let date = reading.observed, date <= now else { return nil }
        let current = reading.validated(at: now)
        guard !current.hasMissingWindow, current.percent != nil, let amount = current.remaining else { return nil }
        return QuotaPoint(date: date, remaining: amount)
    }

    mutating func record(_ reading: Reading, at now: Date, threshold: Int) -> [QuotaAlert] {
        prune(at: now)
        reconcile(reading)
        guard let owner = Self.owner(reading), let point = Self.freshPoint(reading, at: now) else { return [] }
        var series = history[reading.name] ?? Series(owner: owner)
        let previous = series.points.last
        if let previous, previous.date >= point.date { return [] }

        let windows = reading.windows ?? []
        let coverage = windows.map { $0.minutes ?? 0 }.sorted()
        let comparable = previous != nil && coverage == series.coverage
        let amount = point.remaining
        let limit = Double(threshold)
        var alerts: [QuotaAlert] = []
        if !comparable || threshold != series.threshold {
            series.low = amount <= limit
        } else if amount <= limit {
            if !series.low { alerts.append(.low) }
            series.low = true
        } else if amount >= min(100, limit + 2) {
            // A small correction near the threshold shouldn't cause another alert.
            series.low = false
        }
        if comparable, previous?.remaining == 0, amount > 0 { alerts.append(.recovered) }
        series.threshold = threshold
        series.coverage = coverage
        Self.sample(point, in: &series.points, seconds: 300, maximum: 288)
        let old = series.cycles
        series.cycles = windows.compactMap { window -> Cycle? in
            // Durations identify windows across locale changes. Ambiguous duplicates
            // cannot safely be joined to earlier samples.
            guard let minutes = window.minutes, minutes > 0,
                  coverage.filter({ $0 == minutes }).count == 1,
                  let reset = window.reset, reset.timeIntervalSince(point.date) <= Double(minutes) * 60 + 60
            else { return nil }
            var cycle = old.first { $0.matches(window, at: point.date) } ?? Cycle(minutes: minutes, reset: reset)
            cycle.append(QuotaPoint(date: point.date, remaining: window.remaining))
            return cycle
        }
        history[reading.name] = series
        return alerts
    }

    func trend(_ reading: Reading, at now: Date) -> [QuotaPoint] {
        guard reading.accountChanged != true, let series = history[reading.name],
              series.owner == Self.owner(reading) else { return [] }
        return series.points.filter { $0.date <= now && now.timeIntervalSince($0.date) < 86400 }
    }

    func forecast(_ reading: Reading, at now: Date) -> Date? {
        projection(reading, at: now)?.date
    }

    func forecastWindow(_ reading: Reading, at now: Date) -> QuotaWindow? {
        projection(reading, at: now)?.window
    }

    private func projection(_ reading: Reading, at now: Date) -> (window: QuotaWindow, date: Date)? {
        guard let point = Self.freshPoint(reading, at: now), point.remaining > 0,
              now.timeIntervalSince(point.date) < 900, let series = history[reading.name],
              series.owner == Self.owner(reading), series.points.last == point else { return nil }
        var first: (window: QuotaWindow, date: Date)?
        for window in reading.windows ?? [] {
            guard let cycle = series.cycles.first(where: { $0.matches(window, at: point.date) }),
                  cycle.points.last?.remaining == window.remaining,
                  let date = cycle.estimate(), date > now, date < (window.reset ?? now),
                  date < (first?.date ?? .distantFuture) else { continue }
            first = (window, date)
        }
        return first
    }

    private static func sample(_ point: QuotaPoint, in points: inout [QuotaPoint],
                               seconds: TimeInterval, maximum: Int) {
        if let last = points.last,
           floor(last.date.timeIntervalSince1970 / seconds) == floor(point.date.timeIntervalSince1970 / seconds) {
            points.removeLast()
        }
        points.append(point)
        if points.count > maximum { points.removeFirst(points.count - maximum) }
    }

    private struct Cycle: Codable {
        let minutes: Int
        let reset: Date
        var points: [QuotaPoint] = []

        func matches(_ window: QuotaWindow, at date: Date) -> Bool {
            guard minutes == window.minutes, let boundary = window.reset, reset > date else { return false }
            return abs(reset.timeIntervalSince(boundary)) <= 60
        }

        mutating func append(_ point: QuotaPoint) {
            if let last = points.last,
               point.remaining > last.remaining || point.date.timeIntervalSince(last.date) > 1200 {
                points.removeAll()
            }
            points.removeAll { point.date.timeIntervalSince($0.date) > 3600 }
            QuotaInsights.sample(point, in: &points, seconds: 120, maximum: 31)
        }

        func estimate() -> Date? {
            guard points.count >= 3, let start = points.first, let end = points.last else { return nil }
            let elapsed = end.date.timeIntervalSince(start.date)
            let drop = start.remaining - end.remaining
            guard elapsed >= 600, drop >= 1, end.remaining > 0 else { return nil }
            // Require consumption across multiple intervals, including recent activity.
            let changes = zip(points, points.dropFirst()).filter { $0.remaining > $1.remaining }
            guard changes.count >= 2, let latest = changes.last, end.date.timeIntervalSince(latest.1.date) <= 600,
                  changes.allSatisfy({ $0.remaining - $1.remaining <= drop * 0.75 }) else { return nil }
            return end.date.addingTimeInterval(elapsed * end.remaining / drop)
        }
    }
}
