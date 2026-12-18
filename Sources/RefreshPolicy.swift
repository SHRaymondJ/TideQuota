import Foundation

enum RefreshPolicy {
    static func providers(_ order: [Int]?) -> [Int] {
        var seen = Set<Int>()
        let safe = (order ?? []).filter { Snapshot.names.indices.contains($0) && seen.insert($0).inserted }
        return safe.isEmpty ? Array(Snapshot.names.indices) : safe
    }

    static func interval(setting: Int, lastUse: Date, failures: Int, now: Date, recovering: Bool = false) -> TimeInterval {
        // Give a short interruption two chances to recover, then back off
        // normally. Explicit sign-outs and configuration errors don't retry fast.
        if recovering && failures == 1 { return 24 }
        if recovering && failures == 2 { return 120 }
        let base: TimeInterval
        if [120,300,600].contains(setting) {
            base = Double(setting)
        } else {
            let idle = now.timeIntervalSince(lastUse)
            base = idle < 600 ? 120 : (idle < 3600 ? 300 : 600)
        }
        return min(900, base * Double(1 << max(0,min(3,failures))))
    }

    static func due(_ reading: Reading, last: Date, interval: TimeInterval, now: Date, pendingReset: Date? = nil) -> Bool {
        let age = now.timeIntervalSince(last)
        if age < 0 || age >= interval { return true }
        let resets = (reading.windows?.compactMap(\.reset) ?? []) + [reading.reset,pendingReset].compactMap { $0 }
        return age >= 30 && resets.contains { $0 <= now && $0 > last }
    }

    static func merge(_ incoming: Reading, previous: Reading, at now: Date) -> Reading {
        let prior = previous.validated(at:now)
        guard incoming.transient == true, incoming.remaining == nil, incoming.accountChanged != true,
              incoming.setup == nil, incoming.needsLogin != true, incoming.unverified != true, incoming.name == prior.name,
              let owner = incoming.owner, !owner.isEmpty, owner == prior.owner,
              prior.percent != nil, !prior.hasMissingWindow else { return incoming.validated(at:now) }
        var copy = prior
        copy.cached = true
        return copy
    }

    static func destination(_ url: URL, bundle: String) -> Int? {
        guard url.scheme?.lowercased() == bundle.lowercased(), url.host == "refresh",
              let parts = URLComponents(url:url,resolvingAgainstBaseURL:false),
              let raw = parts.queryItems?.first(where: { $0.name == "provider" })?.value,
              let i = Int(raw), Snapshot.names.indices.contains(i) else { return nil }
        return i
    }
}
