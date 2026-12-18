import Foundation

@main
enum Test {
    static func time(_ minute: Int) -> Date {
        Date(timeIntervalSince1970: 1_728_000_000 + Double(minute) * 60)
    }

    static func reading(_ minute: Int, _ balance: Double, weekly: Double? = nil,
                        reset: Int? = 300, owner: String = "private-account-id",
                        name: String = "Codex") -> Reading {
        var windows = [QuotaWindow(title: "session-private", remaining: balance,
                                    reset: reset.map(time), minutes: 300)]
        if let weekly {
            windows.append(QuotaWindow(title: "weekly-private", remaining: weekly,
                                       reset: time(10080), minutes: 10080))
        }
        let minimum = windows.min { $0.remaining < $1.remaining }!
        return Reading(name: name, remaining: minimum.remaining, observed: time(minute),
                       reset: minimum.reset, period: minimum.title, note: "private-note",
                       account: "private@example.com", owner: owner, windows: windows)
    }

    static func main() throws {
        try alertsAndRestart()
        isolation()
        estimates()
        retention()
        print("Insights offline checks passed.")
    }

    static func alertsAndRestart() throws {
        var state = QuotaInsights()
        func observe(_ row: Reading, _ limit: Int = 20) -> [QuotaAlert] {
            state.record(row, at: row.observed!, threshold: limit)
        }

        precondition(observe(reading(0, 20.1)).isEmpty)
        precondition(observe(reading(1, 20)) == [.low])
        let data = try JSONEncoder().encode(state)
        let json = String(decoding: data, as: UTF8.self)
        precondition(!json.contains("private") && !json.contains("@"))
        state = try JSONDecoder().decode(QuotaInsights.self, from: data)
        precondition(observe(reading(2, 19)).isEmpty)
        precondition(observe(reading(3, 21)).isEmpty)
        precondition(observe(reading(4, 19)).isEmpty)
        precondition(observe(reading(5, 22)).isEmpty)
        precondition(observe(reading(6, 19)) == [.low])
        precondition(observe(reading(7, 0.4)).isEmpty)
        precondition(observe(reading(8, 1)).isEmpty)
        precondition(observe(reading(9, 0)).isEmpty)
        state = try JSONDecoder().decode(QuotaInsights.self, from: JSONEncoder().encode(state))

        var uncertain = reading(10, 80)
        uncertain.cached = true
        precondition(observe(uncertain).isEmpty)
        uncertain.cached = nil
        uncertain.missingWindow = true
        precondition(observe(uncertain).isEmpty)
        uncertain.missingWindow = nil
        uncertain.transient = true
        precondition(observe(uncertain).isEmpty)
        precondition(observe(reading(10, 100, reset: 10)).isEmpty)
        precondition(state.record(reading(10, 80), at: time(40), threshold: 20).isEmpty)
        precondition(state.record(reading(50, 80), at: time(40), threshold: 20).isEmpty)
        precondition(observe(reading(41, 0.2)) == [.recovered])
        precondition(observe(reading(41, 0)).isEmpty)
        precondition(observe(reading(42, 90)).isEmpty)
        precondition(observe(reading(43, 25), 30).isEmpty)

        state.clear("Codex")
        precondition(observe(reading(44, 0, weekly: 0)).isEmpty)
        precondition(observe(reading(45, 100, weekly: 0)).isEmpty)
        precondition(observe(reading(46, 100, weekly: 5)) == [.recovered])
        precondition(observe(reading(47, 100, weekly: 0)).isEmpty)
        precondition(observe(reading(48, 100)).isEmpty) // weekly window missing
    }

    static func isolation() {
        var state = QuotaInsights()
        let old = reading(0, 0)
        let other = reading(0, 75, name: "Claude")
        let new = reading(5, 90, owner: "different")
        for row in [old, other, new] {
            precondition(state.record(row, at: row.observed!, threshold: 20).isEmpty)
        }
        precondition(state.trend(old, at: time(5)).isEmpty)
        precondition(state.trend(new, at: time(5)).count == 1)
        var switched = new
        switched.accountChanged = true
        state.reconcile(switched)
        precondition(state.trend(new, at: time(5)).isEmpty)
        precondition(state.trend(other, at: time(5)).count == 1)
        var inconclusive = Reading.unavailable("Claude")
        inconclusive.unverified = true
        precondition(state.record(inconclusive, at:time(5), threshold:20).isEmpty)
        precondition(state.trend(inconclusive, at:time(5)).isEmpty)
        precondition(state.trend(other, at:time(5)).count == 1)
        state.reconcile(.unavailable("Claude"))
        precondition(state.trend(other, at: time(5)).isEmpty)
        var unknown = reading(6, 0)
        unknown.owner = nil
        precondition(state.record(unknown, at: time(6), threshold: 20).isEmpty)
        precondition(state.trend(unknown, at: time(6)).isEmpty)
    }

    static func estimates() {
        var state = QuotaInsights()
        func sample(_ row: Reading) -> Date? {
            _ = state.record(row, at: row.observed!, threshold: 20)
            return state.forecast(row, at: row.observed!)
        }
        precondition(sample(reading(0, 70, weekly: 15)) == nil)
        precondition(sample(reading(5, 60, weekly: 14)) == nil)
        let current = reading(10, 50, weekly: 13)
        precondition(sample(current) == time(35))
        precondition(state.forecastWindow(current, at: time(10))?.minutes == 300)
        precondition(state.trend(current, at: time(10)).map(\.remaining) == [15, 14, 13])
        precondition(state.forecast(reading(10, 50, weekly: 13, owner: "different"), at: time(10)) == nil)
        precondition(state.forecast(current, at: time(25)) == nil)
        var cached = current
        cached.cached = true
        precondition(state.forecast(cached, at: time(10)) == nil)
        precondition(sample(reading(15, 40, reset: 315)) == nil)
        precondition(sample(reading(20, 30, reset: 315)) == nil)
        precondition(sample(reading(25, 20, reset: 315)) == time(35))
        precondition(sample(reading(30, 80, reset: 315)) == nil)
        precondition(sample(reading(55, 70, reset: 315)) == nil)

        state.clear("Codex")
        precondition(sample(reading(0, 90, weekly: 70)) == nil)
        precondition(sample(reading(5, 89, weekly: 60)) == nil)
        let weeklyLimit = reading(10, 88, weekly: 50)
        precondition(sample(weeklyLimit) == time(35))
        precondition(state.forecastWindow(weeklyLimit, at: time(10))?.minutes == 10080)

        for (values, reset) in [([80.0, 80, 40], 300), ([80, 79, 40], 300),
                                ([80, 78, 76], 15), ([80, 79, 78], 300)] {
            state.clear("Codex")
            for (index, balance) in values.enumerated() {
                precondition(sample(reading(index * 5, balance, reset: reset)) == nil)
            }
        }
        state.clear("Codex")
        precondition(sample(reading(0, 60, reset: nil)) == nil)
        precondition(sample(reading(5, 50, reset: nil)) == nil)
        precondition(sample(reading(10, 40, reset: nil)) == nil)
    }

    static func retention() {
        var state = QuotaInsights()
        for minute in 0...1500 {
            _ = state.record(reading(minute, 75, reset: nil), at: time(minute), threshold: 20)
        }
        let row = reading(1500, 75, reset: nil)
        let points = state.trend(row, at: time(1500))
        precondition(points.count == 288 && points.first!.date > time(60) && points.last!.date == time(1500))
        state.prune(at: time(2940))
        precondition(state.trend(row, at: time(2940)).isEmpty)
        precondition(state.record(reading(2940, 1, reset: nil), at: time(2940), threshold: 20).isEmpty)
    }
}
