import SwiftUI
import WidgetKit
import os
import AppIntents
import AppKit

// The widget remains read-only. Ask only the enclosing app to update its own
// cache. Never activate a window or invoke an agent from an extension.
struct RefreshQuotaIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh TideQuota"
    static var isDiscoverable: Bool = false
    static var supportedModes: IntentModes { .background }

    func perform() async throws -> some IntentResult {
        let app = Bundle.main.bundleURL.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        guard let bundleID = Bundle.main.bundleIdentifier, bundleID.hasSuffix(".Widget"),
              let url = URL(string:String(bundleID.dropLast(7)) + "://refresh") else { return .result() }
        let start = Date()
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.addsToRecentItems = false
        do {
            _ = try await NSWorkspace.shared.open([url], withApplicationAt:app, configuration:config)
            // Wait briefly for the app to publish progress. WidgetKit reloads
            // the timeline when perform returns; later samples reload separately.
            for _ in 0..<18 {
                let state = Snapshot.load()
                if let requested = state.requested, requested >= start || state.isPending(0,at:Date()) { break }
                try await Task.sleep(for:.milliseconds(70))
            }
        } catch {
            Logger(subsystem:"app.tidequota.mac",category:"Widget").error("Refresh handoff failed")
        }
        return .result()
    }
}

struct TideEntry: TimelineEntry {
    let date: Date
    let value: Snapshot
    let preview: Bool
}

struct TideSource: TimelineProvider {
    private let log = Logger(subsystem: "app.tidequota.mac", category: "Widget")
    func placeholder(in context: Context) -> TideEntry {
        TideEntry(date: Date(), value: .blank, preview: true)
    }
    func getSnapshot(in context: Context, completion: @escaping (TideEntry) -> Void) {
        let v = Snapshot.load()
        TideLanguage.widgetPreference = v.language ?? "system"
        log.notice("Snapshot loaded: \(v.time != .distantPast, privacy: .public)")
        completion(TideEntry(date: Date(), value: v.current(Date()), preview: context.isPreview && v.time == .distantPast))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<TideEntry>) -> Void) {
        let now = Date(), v = Snapshot.load()
        TideLanguage.widgetPreference = v.language ?? "system"
        let reload = now.addingTimeInterval(v.pending?.isEmpty == false ? 60 : 900)
        var dates = Set([now])
        if let start = v.requested, v.pending?.isEmpty == false, start.addingTimeInterval(56) > now {
            dates.insert(start.addingTimeInterval(56))
        }
        for item in v.rows {
            for d in [item.reset, item.observed?.addingTimeInterval(1800), item.observed?.addingTimeInterval(610)].compactMap({$0}) where d > now && d < now.addingTimeInterval(86400) {
                dates.insert(d)
            }
        }
        log.notice("Timeline loaded: \(v.time != .distantPast, privacy: .public)")
        completion(Timeline(entries: dates.sorted().map { TideEntry(date: $0, value: v.current($0), preview: false) }, policy: .after(reload)))
    }
}

@main struct TideWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Snapshot.kind, provider: TideSource()) { entry in
            TideCard(snapshot: entry.value, now: entry.date, demo: entry.preview)
                .containerBackground(for: .widget) { OceanGlass() }
                .widgetURL(URL(string:String((Bundle.main.bundleIdentifier ?? "app.tidequota.mac.Widget").dropLast(7)) + "://details"))
        }
        .configurationDisplayName("TideQuota")
        .description("Refresh in place or tap an orb for details.")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
        .containerBackgroundRemovable(false)
    }
}
