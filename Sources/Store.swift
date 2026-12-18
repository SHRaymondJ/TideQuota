import AppKit
import SwiftUI
import WidgetKit
import ServiceManagement
import UserNotifications

@MainActor
final class Store: ObservableObject {
    @Published var value = Snapshot.blank
    @Published var failed = false
    @Published var permissionNote = ""
    @Published var insights = QuotaInsights()
    @Published var updatePhase = UpdatePhase.idle
    @Published var offer: TideRelease?
    @Published var settingsTab = 0
    @Published var showTrends = false
    var authorization: Task<Bool,Never>?
    private var dueAt = [Date?](repeating:nil,count:3)
    private var lastUse = Date()
    private var failures = [Int](repeating:0,count:3)
    private var saveRetry: DispatchWorkItem?
    private var pausedForInstall: Bool { updatePhase == .restarting }
    var selected: [Int] { RefreshPolicy.providers(value.selection) }

    func choose(_ providers:[Int]) {
        value.selection = RefreshPolicy.providers(providers)
        UserDefaults.standard.set(value.selection,forKey:"selection")
        persist(immediate:true)
    }

    func viewed() { lastUse = Date() }

    func refreshOldRows() {
        let now = Date()
        for i in Snapshot.names.indices where !running.contains(i) {
            let sample = value.rows[i].observed ?? lastStart[i]
            if now.timeIntervalSince(sample) > 45 { refresh(true,only:i) }
        }
    }

    func updateClock() {
        let now = Date()
        let current = value.current(now)
        if current != value { value = current }
    }

    @Published var deskVisible = false
    @Published var preferences = false
    @Published var loginEnabled = false
    @Published var loginNote = ""
    @Published var configured: Bool?
    @Published private(set) var running = Set<Int>()
    var busy: Bool { !running.isEmpty }
    var toggleDesktop: () -> Void = {}
    var showDetails: () -> Void = {}
    var hideDetails: () -> Void = {}
    private var lastStart = [Date](repeating:.distantPast,count:3)
    private var generation = [Int](repeating:0,count:3)
    private var retry = Set<Int>()
    private var rechecked = Set<Int>()
    private var lastClaudeCheck = Date.distantPast
    private var checkingClaude = false
    private var lastGravityCheck = Date()
    private var checkingGravity = false
    private var authStamp = Store.codexStamp()
    private var widgetReload: DispatchWorkItem?
    private var lastWidgetWrite = Date.distantPast

    nonisolated static func codexStamp() -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let folder = ProcessInfo.processInfo.environment["CODEX_HOME"].map{ URL(fileURLWithPath:$0) } ?? home.appendingPathComponent(".codex")
        let attr = try? FileManager.default.attributesOfItem(atPath:folder.appendingPathComponent("auth.json").path)
        let changed = (attr?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let inode = (attr?[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
        return "\(inode):\(changed)"
    }

    func inspectSettings() {
        let state = SMAppService.mainApp.status
        loginEnabled = state == .enabled
        loginNote = state == .requiresApproval ? L("请在系统设置的登录项中允许潮汐额度。","Allow TideQuota under Login Items in System Settings.") : ""
        WidgetCenter.shared.getCurrentConfigurations { [weak self] result in
            guard case let .success(items) = result else { return }
            let found = items.contains { $0.kind == Snapshot.kind || $0.kind == Snapshot.kind + "Single" }
            Task { @MainActor in self?.configured = found }
        }
    }
    func login(_ enabled:Bool) {
        Task {
            do {
                if enabled { try SMAppService.mainApp.register() }
                else { try await SMAppService.mainApp.unregister() }
                inspectSettings()
            } catch {
                inspectSettings()
                loginNote = L("请把应用移到“应用程序”，再检查系统登录项。","Move the app to Applications, then check Login Items.")
            }
        }
    }

    func checkSoon() {
        if Date().timeIntervalSince(lastGravityCheck) > 30 { lastGravityCheck = .distantPast }
        if Date().timeIntervalSince(lastClaudeCheck) > 15 { lastClaudeCheck = .distantPast }
    }

    func changedLanguage() {
        var snapshot = value
        snapshot.language = TideLanguage.preference
        value = snapshot
        persist(immediate:true)
        refresh(true)
    }
    func tick() {
        guard !pausedForInstall else { return }
        let now = Date()
        checkRelease(now:now)
        updateClock()
        let stamp = Self.codexStamp()
        if authStamp != stamp {
            authStamp = stamp
            invalidate(0)
        }
        if !checkingClaude, !running.contains(1), now.timeIntervalSince(lastClaudeCheck) >= 45 {
            checkingClaude = true
            lastClaudeCheck = now
            let previous = value.rows[1].owner
            let epoch = generation[1]
            DispatchQueue.global(qos:.utility).async { [weak self] in
                let current = ClaudeSource.currentKey()
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.checkingClaude = false
                    if self.generation[1] == epoch && previous != current {
                        self.recheckIdentity(1, current: current)
                    }
                }
            }
        }
        if !checkingGravity && !running.contains(2) && now.timeIntervalSince(lastGravityCheck) >= 105 {
            lastGravityCheck = now
            checkingGravity = true
            let previous = value.rows[2].owner
            let epoch = generation[2]
            DispatchQueue.global(qos:.utility).async { [weak self] in
                let current = GravitySource.currentKey()
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.checkingGravity = false
                    if self.generation[2] == epoch && current != previous {
                        self.recheckIdentity(2, current: current)
                    }
                }
            }
        }
        refresh(false)
        if value.rows.contains(where: { $0.observed != nil }) { objectWillChange.send() }
    }
    private func recheckIdentity(_ i: Int, current: String?) {
        if current == nil || value.rows[i].unverified == true {
            // Recheck before treating a single failed probe as an account
            // switch. refresh hides the previous reading immediately.
            refresh(true, only: i)
        } else {
            invalidate(i)
        }
    }

    private func forget(_ i:Int) {
        value.rows[i] = .unavailable(Snapshot.names[i])
        insights.clear(Snapshot.names[i])
        saveHistory()
        failures[i] = 0
        dueAt[i] = nil
        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers:["quota."+Snapshot.names[i]])
        }
    }

    func invalidate(_ i:Int) {
        forget(i)
        if running.contains(i) {
            // Discard the in-flight result before requesting the new account.
            retry.insert(i)
            persist(immediate:true)
        } else {
            refresh(true,only:i)
        }
    }

    nonisolated static func fetch(_ i:Int, onIdentity:@escaping (String?)->Void = { _ in }) -> Reading {
        switch i {
        case 0: return CodexSource.fetch(onIdentity:onIdentity)
        case 1: return ClaudeSource.fetch(onIdentity:onIdentity)
        default: return GravitySource.fetch(onIdentity:onIdentity)
        }
    }

    func refresh(_ force:Bool, only:Int? = nil) {
        let now = Date()
        guard !pausedForInstall else { return }
        if Self.codexStamp() != authStamp {
            authStamp = Self.codexStamp()
            forget(0)
            if running.contains(0) { retry.insert(0) }
            else { lastStart[0] = .distantPast }
            persist(immediate:true)
        }
        if force { lastUse = now }
        let interval = UserDefaults.standard.integer(forKey:"frequency")
        let targets = Snapshot.names.indices.filter { i in
            guard (only == nil || only == i), !running.contains(i) else { return false }
            if force { return now.timeIntervalSince(lastStart[i]) > 1 || value.rows[i].owner == nil }
            let recovering = value.rows[i].shouldRetry || value.rows[i].cached == true
            let seconds = RefreshPolicy.interval(setting:interval,lastUse:lastUse,failures:failures[i],now:now,recovering:recovering)
            return RefreshPolicy.due(value.rows[i],last:lastStart[i],interval:seconds,now:now,pendingReset:dueAt[i])
        }
        guard !targets.isEmpty else { return }
        value.targets = Set(running.isEmpty ? [] : value.targets ?? []).union(targets).sorted()
        let candidates = value.rows
        for i in targets {
            lastStart[i] = now
            if i == 1 { lastClaudeCheck = now }
            if i == 2 { lastGravityCheck = now }
            generation[i] += 1
            running.insert(i)
            dueAt[i] = nil
            // Never display a previous account while an identity probe is pending.
            value.rows[i] = .unavailable(Snapshot.names[i])
        }
        value.requested = now
        persist(immediate:force)
        for i in targets {
            let ticket = generation[i]
            let prior = candidates[i].validated(at:now)
            DispatchQueue.global(qos:force ? .userInitiated : .utility).async { [weak self] in
                let result = Self.fetch(i) { [weak self] key in
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.generation[i] == ticket, self.running.contains(i) else { return }
                        guard !self.retry.contains(i) else { return }
                        if let key, key == prior.owner, prior.percent != nil {
                            self.value.rows[i] = prior.validated(at:Date())
                        } else if let key, let old = prior.owner, key != old {
                            self.forget(i)
                        } else if self.value.rows[i].owner != nil {
                            self.value.rows[i] = .unavailable(Snapshot.names[i])
                        } else { return }
                        self.persist(immediate:true)
                    }
                }
                DispatchQueue.main.async { [weak self] in self?.finish(result,index:i,ticket:ticket) }
            }
        }
    }

    private func finish(_ row:Reading,index i:Int,ticket:Int) {
        guard generation[i] == ticket, running.contains(i), !pausedForInstall else { return }
        if i == 0 {
            let stamp = Self.codexStamp()
            if stamp != authStamp {
                authStamp = stamp
                retry.insert(i)
            }
        }
        running.remove(i)
        let switched = row.accountChanged == true
        if retry.remove(i) != nil || switched {
            forget(i)
            if rechecked.insert(i).inserted {
                refresh(true,only:i)
            } else {
                rechecked.remove(i)
                lastStart[i] = .distantPast
                persist(immediate:true)
            }
            return
        }
        rechecked.remove(i)
        let now = Date()
        let old = value.rows[i]
        if old.owner != nil && row.owner != old.owner && row.unverified != true { forget(i) }
        let result = RefreshPolicy.merge(row,previous:old,at:now)
        value.rows[i] = result
        dueAt[i] = ((result.windows?.compactMap(\.reset) ?? [])+[result.reset].compactMap { $0 }).filter { $0 > now }.min()
        failures[i] = row.percent == nil ? min(failures[i]+1,3) : 0
        if row.shouldRetry { lastStart[i] = now }
        record(result,now:now)
        persist(immediate:running.isEmpty)
    }

    func persist(immediate:Bool,attempt:Int = 0) {
        guard !pausedForInstall else { return }
        saveRetry?.cancel()
        widgetReload?.cancel()
        let now = Date()
        let previous = value
        value = Snapshot(time:now,rows:previous.rows,pending:running.sorted(),requested:previous.requested,
                         language:TideLanguage.preference,selection:previous.selection,targets:previous.targets,
                         updateVersion:offer?.version)
        do {
            try value.save()
            failed = false
        } catch {
            failed = true
            if attempt < 3 {
                let work = DispatchWorkItem { [weak self] in self?.persist(immediate:true,attempt:attempt+1) }
                saveRetry = work
                DispatchQueue.main.asyncAfter(deadline:.now()+Double(1 << attempt),execute:work)
            }
            return
        }
        let work = DispatchWorkItem { [weak self] in
            self?.lastWidgetWrite = Date()
            for kind in [Snapshot.kind, Snapshot.kind+"Single"] { WidgetCenter.shared.reloadTimelines(ofKind:kind) }
        }
        widgetReload = work
        let gap = Date().timeIntervalSince(lastWidgetWrite)
        DispatchQueue.main.asyncAfter(deadline:.now()+(immediate ? 0.03 : max(0.22,1.4-gap)),execute:work)
    }
}
