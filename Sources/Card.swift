import SwiftUI

let tones: [Color] = [Color(red:0.24,green:0.95,blue:0.92), Color(red:1,green:0.65,blue:0.39), Color(red:0.61,green:0.69,blue:1)]

struct OceanGlass: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red:0.041,green:0.16,blue:0.23),Color(red:0.008,green:0.061,blue:0.106),Color(red:0.035,green:0.136,blue:0.21)],startPoint:.topLeading,endPoint:.bottomTrailing)
            RadialGradient(colors: [.cyan.opacity(0.20), .clear],center: .init(x:0.03,y:-0.2),startRadius:0,endRadius:135)
            RadialGradient(colors: [.blue.opacity(0.15), .clear],center: .init(x:0.87,y:0.04),startRadius:0,endRadius:112)
            RadialGradient(colors: [.cyan.opacity(0.26), .clear],center: .init(x:0.87,y:1.24),startRadius:0,endRadius:93)
        }
    }
}

struct TideCard: View {
    let snapshot: Snapshot
    let now: Date
    var demo = false
    var refresh: (() -> Void)? = nil
    var provider: Int? = nil

    private func item(_ i: Int) -> CardItem {
        let row = demo ? sample(i) : snapshot.rows[i].validated(at: now)
        return CardItem(id: i, row: row, pending: !demo && snapshot.isPending(i, at: now))
    }

    private func sample(_ i: Int) -> Reading {
        let short = QuotaWindow(title: "5h", remaining: [79,64,65][i], reset: now.addingTimeInterval(6900), minutes: 300)
        let week = QuotaWindow(title: "7d", remaining: [91,42,78][i], reset: now.addingTimeInterval(202500), minutes: 10080)
        let low = short.remaining < week.remaining ? short : week
        return Reading(name: Snapshot.names[i], remaining: low.remaining, observed: now,
                       reset: low.reset, period: low.title, note: "", windows: [short, week])
    }

    private func status(_ items: [CardItem]) -> String {
        if demo { return L("示例","Preview") }
        let pending = items.filter(\.pending)
        if !pending.isEmpty {
            let count = items.filter { $0.pending || snapshot.targets?.contains($0.id) == true }.count
            if count == 1 { return L("同步中", "Syncing") }
            return L("同步中 ", "Syncing ") + "\(count - pending.count)/\(count)"
        }
        let dates = items.compactMap { $0.row.percent == nil ? nil : $0.row.observed }
        guard let first = dates.min() else {
            return L("点按查看原因", "Tap for details")
        }
        let stamp = first.localStamp(now)
        if dates.count < items.count {
            return "\(dates.count)/\(items.count)" + L(" 可用", " available")
        }
        if items.allSatisfy({ $0.row.cached == true }) { return L("缓存 ", "Cached ") + stamp }
        if items.count == 1, items[0].row.hasMissingWindow { return L("部分周期缺失", "Partial data") }
        if now.timeIntervalSince(first) >= 600 { return L("较早 ", "Older ") + stamp }
        if items.contains(where: { $0.row.cached == true }) || dates.max()?.localStamp(now) != stamp {
            return L("最早 ", "Oldest ") + stamp
        }
        return L("更新 ", "As of ") + stamp
    }

    private func showUpdate(_ items: [CardItem]) -> Bool {
        guard !demo, snapshot.updateVersion?.isEmpty == false, !items.isEmpty else { return false }
        return items.allSatisfy {
            !$0.pending && $0.row.percent != nil && !$0.row.hasMissingWindow && $0.row.cached != true
                && $0.row.observed.map { now.timeIntervalSince($0) < 600 } == true
        }
    }

    @ViewBuilder private func refreshButton(_ busy: Bool, scale s: CGFloat) -> some View {
        let small = provider != nil
        let label = HStack(spacing: 4*s) {
            Image(systemName: busy ? "ellipsis" : "arrow.clockwise")
                .font(.system(size: (small ? 12 : 11)*s, weight: .bold))
            if !small && !busy {
                Text(L("刷新","Sync")).font(.system(size: 11.5*s, weight: .semibold))
            }
        }
        .frame(width: (small || busy ? 24 : 58)*s, height: 24*s)
        .foregroundStyle(.cyan.opacity(busy ? 0.52 : 0.96))
        .background(.cyan.opacity(0.13), in: Capsule())
        .overlay(Capsule().strokeBorder(.cyan.opacity(0.27), lineWidth: 0.7))
        .frame(width: (small || busy ? 30 : 62)*s, height: 30*s)
        .contentShape(Rectangle())
        let action = small ? L("刷新该服务的额度","Refresh this service") : L("刷新额度","Refresh quotas")
        #if WIDGET
        Button(intent: RefreshQuotaIntent(provider: provider)) { label }
            .buttonStyle(.plain).disabled(busy || demo).accessibilityLabel(action)
        #else
        if let refresh {
            Button(action: refresh) { label }
                .buttonStyle(.plain).disabled(busy).accessibilityLabel(action)
        } else if demo || small {
            label.accessibilityHidden(true)
        }
        #endif
    }

    private func medium(_ items: [CardItem], scale s: CGFloat) -> some View {
        VStack(spacing: 4*s) {
            HStack(spacing: 6*s) {
                Text(L("剩余额度","Quota left")).font(.system(size: 15*s, weight: .semibold))
                if showUpdate(items) {
                    Label(L("有新版","Update"), systemImage: "arrow.down.circle")
                        .labelStyle(.titleAndIcon)
                        .font(.system(size: 10*s, weight: .semibold))
                        .foregroundStyle(.cyan)
                        .accessibilityHint(L("点按查看更新详情","Open details to review the update"))
                }
                Spacer(minLength: 0)
                Text(status(items)).font(.system(size: 11.5*s, weight: .medium)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.76)).minimumScaleFactor(0.8)
                refreshButton(items.contains(where: \.pending), scale: s)
            }
            .padding(.leading, 9*s).padding(.trailing, 6*s)
            if items.count == 1, let first = items.first {
                HStack(spacing: 18*s) {
                    first.orb(98*s)
                    VStack(alignment: .leading, spacing: 8*s) {
                        Text(first.name).font(.system(size: 16*s, weight: .semibold))
                        first.windowList(now, scale: 1.15*s)
                    }
                }
                .padding(.horizontal, 14*s)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(first.spoken(now, includeStatus: false))
            } else {
                HStack(spacing: 0) {
                    ForEach(items) { item in
                        VStack(spacing: 3*s) {
                            item.orb(78*s)
                            Text(item.name)
                                .font(.system(size: 13*s, weight: .semibold)).minimumScaleFactor(0.8)
                            item.caption(now, scale: s).padding(.horizontal, 4*s)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(item.spoken(now))
                    }
                }
            }
        }
        .padding(.horizontal, 9*s)
        .frame(maxWidth: 344*s, maxHeight: 164*s)
    }

    private func small(_ item: CardItem, scale s: CGFloat) -> some View {
        VStack(spacing: 2*s) {
            HStack(spacing: 1*s) {
                Text(item.name).font(.system(size: (item.id == 2 && !TideLanguage.english ? 11 : 13)*s, weight: .semibold))
                    .minimumScaleFactor(0.8)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                refreshButton(item.pending, scale: s)
            }
            VStack(spacing: 2*s) {
                item.orb((item.windows.isEmpty ? 84 : 64)*s)
                Text(status([item])).font(.system(size: 10*s, weight: .medium)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.76))
                if !item.windows.isEmpty { item.windowList(now, scale: s) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.spoken(now, includeStatus: false) + ", " + status([item]))
        }
        .padding(.horizontal, 11*s).frame(maxWidth: 164*s, maxHeight: 164*s)
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            if let provider, Snapshot.names.indices.contains(provider), snapshot.rows.indices.contains(provider) {
                small(item(provider), scale: min(size.width, size.height) / 164)
                    .position(x: size.width/2, y: size.height/2)
            } else {
                medium(snapshot.cardSelection.map(item), scale: min(size.width/344, size.height/164))
                    .position(x: size.width/2, y: size.height/2)
            }
        }
        .foregroundStyle(.white).lineLimit(1)
    }
}

extension Snapshot {
    var cardSelection: [Int] {
        var order = [Int]()
        for i in selection ?? [] where Self.names.indices.contains(i) && rows.indices.contains(i) && !order.contains(i) {
            order.append(i)
        }
        return order.isEmpty ? Self.names.indices.filter(rows.indices.contains) : order
    }
}

private extension QuotaWindow {
    var cardTitle: String {
        switch minutes {
        case 300: return L("短期", "Short")
        case 10080: return L("每周", "Week")
        default: return shortTitle
        }
    }
}

private struct CardItem: Identifiable {
    let id: Int
    let row: Reading
    let pending: Bool

    var name: String { id == 2 ? L("Antigravity · Gemini", "Antigravity") : row.name }
    private var label: String { row.percent == nil && pending ? "…" : row.label }

    func orb(_ diameter: CGFloat) -> some View {
        ZStack {
            Image(decorative: Lens.image(id, percent: row.percent), scale: 3)
                .resizable().interpolation(.high)
                .saturation(row.cached == true ? 0.48 : 1)
                .shadow(color: tones[id].opacity(row.percent == nil ? 0.04 : 0.18), radius: diameter*0.09)
            Text(label)
                .font(.system(size: diameter*(row.percent == nil ? 0.175 : 0.27), weight: .bold))
                .minimumScaleFactor(0.73).monospacedDigit().tracking(-0.4)
                .frame(width: diameter*0.86)
                .foregroundStyle(.white.opacity(row.percent == nil ? 0.76 : 1))
                .shadow(color: .black.opacity(0.8), radius: 2, y: 1)
        }
        .frame(width: diameter, height: diameter)
    }

    private func notice(_ now: Date) -> String? {
        if row.cached == true, let seen = row.observed { return L("缓存 ", "Cached ") + seen.localStamp(now) }
        if row.percent == nil {
            guard !pending, let seen = row.observed else { return "" }
            return L("上次 ", "Last ") + seen.localStamp(now)
        }
        if row.hasMissingWindow { return L("部分周期缺失","Partial data") }
        return nil
    }

    private func countdown(_ reset: Date?, at now: Date, scale s: CGFloat) -> some View {
        HStack(spacing: 4*s) {
            if TideLanguage.english {
                Image(systemName: "timer").font(.system(size: 10*s, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
            }
            Text(ResetCountdown(until: reset, at: now).cardLabel)
                .allowsTightening(true).minimumScaleFactor(0.76)
        }
    }

    func caption(_ now: Date, scale s: CGFloat) -> some View {
        Group {
            if let message = notice(now) {
                Text(message)
            } else {
                countdown(row.reset, at: now, scale: s)
            }
        }
        .font(.system(size: (TideLanguage.english ? 12.5 : 11)*s, weight: .medium)).monospacedDigit()
        .foregroundStyle(row.cached == true || row.hasMissingWindow ? .orange : .white.opacity(0.86))
        .minimumScaleFactor(0.78).frame(height: (TideLanguage.english ? 15 : 13)*s)
    }

    var windows: [QuotaWindow] {
        if let windows = row.windows, !windows.isEmpty {
            return windows.sorted { ($0.minutes ?? Int.max) < ($1.minutes ?? Int.max) }
        }
        guard let value = row.remaining else { return [] }
        return [QuotaWindow(title: row.shortPeriod, remaining: value, reset: row.reset)]
    }

    func windowList(_ now: Date, scale s: CGFloat) -> some View {
        VStack(spacing: 2*s) {
            ForEach(Array(windows.prefix(2).enumerated()), id: \.offset) { _, window in
                HStack(spacing: 2*s) {
                    if windows.count > 1 {
                        Text(window.cardTitle).frame(width: (TideLanguage.english ? 32 : 24)*s, alignment: .leading)
                    }
                    Text(window.label).foregroundStyle(tones[id]).fontWeight(.bold)
                        .frame(width: 30*s, alignment: .trailing)
                    countdown(window.reset, at: now, scale: s)
                        .font(.system(size: (TideLanguage.english ? 12 : 11)*s, weight: .medium))
                        .foregroundStyle(.white.opacity(0.86))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .minimumScaleFactor(0.78).monospacedDigit().frame(height: 15*s)
            }
        }
        .font(.system(size: 11*s, weight: .medium))
        .frame(maxWidth: .infinity, minHeight: 32*s)
    }

    func spoken(_ now: Date, includeStatus: Bool = true) -> String {
        var parts = [name]
        if !pending && (row.percent == nil || windows.isEmpty) { parts.append(label) }
        if includeStatus {
            if pending { parts.append(L("同步中","Syncing")) }
            if let message = notice(now), !message.isEmpty { parts.append(message) }
        }
        for window in windows {
            parts.append(window.shortTitle + " " + window.label)
            parts.append(ResetCountdown(until: window.reset, at: now).label)
        }
        return parts.joined(separator: ", ")
    }
}

struct CardSurface: View {
    let snapshot: Snapshot
    let now: Date
    var demo = false
    var refresh: (() -> Void)? = nil
    var body: some View {
        TideCard(snapshot: snapshot, now: now, demo: demo, refresh: refresh).cardBackground()
    }
}

struct SingleCardSurface: View {
    let snapshot: Snapshot
    let now: Date
    let provider: Int
    var demo = false
    var body: some View {
        TideCard(snapshot: snapshot, now: now, demo: demo, provider: provider).cardBackground()
    }
}

private extension View {
    func cardBackground() -> some View {
        background(OceanGlass())
            .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 25, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.26), .white.opacity(0.04), .cyan.opacity(0.18)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
    }
}
