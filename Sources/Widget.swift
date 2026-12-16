import SwiftUI
import WidgetKit
import os
import AppIntents
import AppKit

enum TideService: String, AppEnum {
    case codex, claude, antigravity

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Service")
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .codex: "Codex", .claude: "Claude", .antigravity: "Antigravity · Gemini"
    ]

    var index: Int {
        switch self {
        case .codex: return 0
        case .claude: return 1
        case .antigravity: return 2
        }
    }
}

struct SelectTideService: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Select a service"
    @Parameter(title: "Service", default: .codex) var service: TideService
}

// The widget remains read-only. Ask only the enclosing app to update its own
// cache. Never activate a window or invoke an agent from an extension.
struct RefreshQuotaIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh TideQuota"
    static var isDiscoverable: Bool = false
    static var supportedModes: IntentModes { .background }

    @Parameter(title: "Service") var provider: Int?
    init() {}
    init(provider: Int?) { self.provider = provider }

    func perform() async throws -> some IntentResult {
        let app = Bundle.main.bundleURL.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        guard let bundleID = Bundle.main.bundleIdentifier, bundleID.hasSuffix(".Widget"),
              var route = URLComponents(string: String(bundleID.dropLast(7)) + "://refresh") else { return .result() }
        if let provider {
            guard Snapshot.names.indices.contains(provider) else { return .result() }
            route.queryItems = [URLQueryItem(name: "provider", value: String(provider))]
        }
        guard let url = route.url else { return .result() }
        let start = Date()
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.addsToRecentItems = false
        do {
            _ = try await NSWorkspace.shared.open([url], withApplicationAt: app, configuration: config)
            // Wait briefly for the app to publish progress. WidgetKit reloads
            // the timeline when perform returns. Later samples reload separately.
            for _ in 0..<18 {
                let state = Snapshot.load()
                let relevant = provider.map { state.targets?.contains($0) ?? true } ?? true
                if relevant, let requested = state.requested, requested >= start { break }
                try await Task.sleep(for: .milliseconds(70))
            }
        } catch {
            Logger(subsystem: "app.tidequota.mac", category: "Widget").error("Refresh handoff failed")
        }
        return .result()
    }
}

struct TideEntry: TimelineEntry {
    let date: Date
    let value: Snapshot
    let preview: Bool
    var provider: Int? = nil

    static func snapshot(preview: Bool, provider: Int? = nil) -> Self {
        let value = Snapshot.load()
        TideLanguage.widgetPreference = value.language ?? "system"
        return Self(date: Date(), value: preview ? .blank : value, preview: preview, provider: provider)
    }

    static func timeline(provider: Int? = nil) -> Timeline<Self> {
        let entry = snapshot(preview: false, provider: provider)
        let now = entry.date, value = entry.value
        let ids = provider.map { [$0] } ?? value.cardSelection
        let pending = ids.contains { value.isPending($0, at: now) }
        let reload = now.addingTimeInterval(pending ? 60 : 900)
        var dates = Set([now])
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now))
        if let tomorrow { dates.insert(tomorrow) }
        if pending, let end = value.requested?.addingTimeInterval(55), end > now { dates.insert(end) }
        // An individual window can expire before the limiting one. Never leave
        // yesterday's balance in a second row while the host app is asleep.
        for i in ids where value.rows.indices.contains(i) {
            let row = value.rows[i]
            dates.formUnion(row.countdownDates(from: now, showWindows: ids.count == 1))
            var events = row.windows?.compactMap(\.reset) ?? []
            if let reset = row.reset { events.append(reset) }
            if let seen = row.observed {
                events.append(seen.addingTimeInterval(600))
                events.append(seen.addingTimeInterval(1800))
            }
            for date in events where date > now && date.timeIntervalSince(now) <= 86400 {
                dates.insert(date)
            }
        }
        return Timeline(entries: dates.sorted().map {
            Self(date: $0, value: value.current($0), preview: false, provider: provider)
        }, policy: .after(reload))
    }
}

struct TideSource: TimelineProvider {
    func placeholder(in context: Context) -> TideEntry {
        TideEntry(date: Date(), value: .blank, preview: true)
    }
    func getSnapshot(in context: Context, completion: @escaping (TideEntry) -> Void) {
        completion(.snapshot(preview: context.isPreview))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<TideEntry>) -> Void) {
        completion(TideEntry.timeline())
    }
}

struct SingleTideSource: AppIntentTimelineProvider {
    typealias Intent = SelectTideService
    func placeholder(in context: Context) -> TideEntry {
        TideEntry(date: Date(), value: .blank, preview: true, provider: 0)
    }
    func snapshot(for configuration: Intent, in context: Context) async -> TideEntry {
        .snapshot(preview: context.isPreview, provider: configuration.service.index)
    }
    func timeline(for configuration: Intent, in context: Context) async -> Timeline<TideEntry> {
        TideEntry.timeline(provider: configuration.service.index)
    }
}

private struct WidgetCard: View {
    let entry: TideEntry
    var body: some View {
        TideCard(snapshot: entry.value, now: entry.date, demo: entry.preview, provider: entry.provider)
            .containerBackground(for: .widget) { OceanGlass() }
            .widgetURL(URL(string: String((Bundle.main.bundleIdentifier ?? "app.tidequota.mac.Widget").dropLast(7)) + "://details"))
    }
}

// Keep the existing kind and its static configuration for installed cards.
struct TideWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Snapshot.kind, provider: TideSource()) { WidgetCard(entry: $0) }
            .configurationDisplayName("TideQuota")
            .description("Refresh in place or tap an orb for details.")
            .supportedFamilies([.systemMedium])
            .contentMarginsDisabled()
            .containerBackgroundRemovable(false)
    }
}

struct SingleTideWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Snapshot.kind + "Single", intent: SelectTideService.self, provider: SingleTideSource()) {
            WidgetCard(entry: $0)
        }
        .configurationDisplayName("TideQuota · Single")
        .description("Choose a service to see its quota and reset times.")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
        .containerBackgroundRemovable(false)
    }
}

@main struct TideWidgets: WidgetBundle {
    var body: some Widget {
        TideWidget()
        SingleTideWidget()
    }
}
