import AppKit
import SwiftUI
import WidgetKit
import ServiceManagement

@MainActor
final class Store: ObservableObject {
    @Published var value = Snapshot.blank
    @Published var failed = false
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
            let found = items.contains { $0.kind == Snapshot.kind }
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
        let now = Date()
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
                    if self.generation[1] == epoch && previous != current { self.invalidate(1) }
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
                    if self.generation[2] == epoch && current != previous { self.invalidate(2) }
                }
            }
        }
        refresh(false)
    }
    func invalidate(_ i:Int) {
        value.rows[i] = .unavailable(Snapshot.names[i])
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
        case 0: return CodexSource.fetch()
        case 1: return ClaudeSource.fetch()
        default: return GravitySource.fetch(onIdentity:onIdentity)
        }
    }

    func refresh(_ force:Bool, only:Int? = nil) {
        let now = Date()
        if force && only == nil && running.count > 0 && lastStart.allSatisfy({ now.timeIntervalSince($0) < 45 }) { return }
        let interval = UserDefaults.standard.integer(forKey:"frequency")
        let seconds = Double([120,300,600].contains(interval) ? interval : 300)
        let targets = (0..<3).filter { i in
            guard only == nil || only == i, !running.contains(i) else { return false }
            let age = now.timeIntervalSince(lastStart[i])
            let reset = value.rows[i].windows?.compactMap(\.reset).min()
            if force { return age > 1 || value.rows[i].owner == nil }
            return age >= seconds || (age >= 30 && reset.map { $0 <= now } == true)
        }
        guard !targets.isEmpty else { return }
        for i in targets {
            lastStart[i] = now
            if i == 1 { lastClaudeCheck = now }
            if i == 2 { lastGravityCheck = now }
            generation[i] += 1
            running.insert(i)
            if force { value.rows[i] = .unavailable(Snapshot.names[i]) }
        }
        value.requested = now
        persist(immediate:force)
        for i in targets {
            let ticket = generation[i]
            let oldKey = value.rows[i].owner
            DispatchQueue.global(qos:force ? .userInitiated : .utility).async { [weak self] in
                let result = Self.fetch(i) { [weak self] key in
                    guard let oldKey, key != oldKey else { return }
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.generation[i] == ticket, self.running.contains(i) else { return }
                        self.value.rows[i] = .unavailable(Snapshot.names[i])
                        self.persist(immediate:true)
                    }
                }
                DispatchQueue.main.async { [weak self] in self?.finish(result,index:i,ticket:ticket) }
            }
        }
    }

    private func finish(_ row:Reading,index i:Int,ticket:Int) {
        guard generation[i] == ticket else { return }
        if i == 0 {
            let stamp = Self.codexStamp()
            if stamp != authStamp { authStamp = stamp; if !rechecked.contains(i) { retry.insert(i) } }
        }
        running.remove(i)
        let switched = row.accountChanged == true
        if retry.remove(i) != nil || (switched && !rechecked.contains(i)) {
            rechecked.insert(i)
            value.rows[i] = .unavailable(Snapshot.names[i])
            refresh(true,only:i)
            return
        }
        rechecked.remove(i)
        value.rows[i] = row
        persist(immediate:running.isEmpty)
    }

    private func persist(immediate:Bool) {
        value = Snapshot(time:Date(),rows:value.rows,pending:running.sorted(),requested:value.requested,language:TideLanguage.preference)
        do { try value.save(); failed = false } catch { failed = true }
        widgetReload?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.lastWidgetWrite = Date()
            WidgetCenter.shared.reloadTimelines(ofKind:Snapshot.kind)
        }
        widgetReload = work
        let gap = Date().timeIntervalSince(lastWidgetWrite)
        DispatchQueue.main.asyncAfter(deadline:.now()+(immediate ? 0.03 : max(0.22,1.4-gap)),execute:work)
    }
}
