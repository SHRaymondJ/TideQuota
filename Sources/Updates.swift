import AppKit
import Foundation
import WidgetKit

enum UpdatePhase: Equatable {
    case idle, checking, current, checkingFailed, downloading, verifying, restarting, failed
    var installing: Bool { self == .downloading || self == .verifying || self == .restarting }
    var busy: Bool { installing || self == .checking }
    var label: String {
        switch self {
        case .idle: return L("检查更新","Check for updates")
        case .checking: return L("正在检查…","Checking…")
        case .current: return L("已是最新版","Up to date")
        case .checkingFailed: return L("检查失败，重试","Check failed · Retry")
        case .downloading: return L("下载中…","Downloading…")
        case .verifying: return L("正在校验…","Verifying…")
        case .restarting: return L("正在重启…","Restarting…")
        case .failed: return L("更新未完成","Update incomplete")
        }
    }
}

extension Store {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "2.1.3"
    }
    var supportsInstall: Bool {
        Bundle.main.bundleIdentifier == TideRelease.officialID &&
        UpdateInstaller.supported(Bundle.main.bundleURL)
    }

    func checkRelease(manual: Bool = false, now: Date = Date()) {
        let defaults = UserDefaults.standard
        guard !updatePhase.busy else { return }
        if !manual {
            guard defaults.bool(forKey:"automaticChecks") else { return }
            if let next = defaults.object(forKey:"nextCheck") as? Date,
               now < next, next.timeIntervalSince(now) <= 86400 { return }
        }
        updatePhase = .checking
        Task {
            do {
                let release = try await TideRelease.check(installed:Self.version)
                guard manual || defaults.bool(forKey:"automaticChecks") else { updatePhase = .idle; return }
                defaults.set(now.addingTimeInterval(86400),forKey:"nextCheck")
                defaults.set(try release.map { try JSONEncoder().encode($0) },forKey:"latestRelease")
                offer = release
                updatePhase = release == nil ? .current : .idle
                if let release, !manual { notifyRelease(release.version) }
                if value.updateVersion != release?.version { persist(immediate:true) }
            } catch {
                defaults.set(now.addingTimeInterval(3600),forKey:"nextCheck")
                updatePhase = manual ? .checkingFailed : .idle
            }
        }
    }

    func automaticChecks(_ enabled:Bool) {
        let prefs = UserDefaults.standard
        prefs.set(enabled,forKey:"automaticChecks")
        prefs.removeObject(forKey:"nextCheck")
        if enabled {
            checkRelease()
        } else if !updatePhase.installing {
            prefs.removeObject(forKey:"latestRelease")
            offer = nil
            persist(immediate:true)
        }
    }

    func restoreRelease() {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey:"automaticChecks"),
              let data = defaults.data(forKey:"latestRelease"), data.count <= 1_000_000,
              let r = try? JSONDecoder().decode(TideRelease.self,from:data),
              (try? r.newer(than:Self.version)) == true else { return }
        offer = r
    }

    func startUpdate() {
        guard !updatePhase.busy, let release = offer,
              (try? release.newer(than:Self.version)) == true else { return }
        guard supportsInstall, updatePhase != .failed,
              (try? release.asset(release.imageName + ".sig")) != nil else {
            NSWorkspace.shared.open(TideRelease.latest)
            return
        }
        updatePhase = .downloading
        Task {
            let app = Bundle.main.bundleURL
            var staged: URL?
            var swapped = false
            do {
                let (image,signature) = try await release.download()
                updatePhase = .verifying
                let candidate = try await Task.detached(priority:.userInitiated) {
                    try UpdateInstaller.stage(image,release:release,signature:signature,beside:app)
                }.value
                staged = candidate
                guard UpdateInstaller.supported(app) else { throw UpdateFailure.location }
                updatePhase = .restarting
                try UpdateInstaller.swap(app,candidate)
                swapped = true
                let config = NSWorkspace.OpenConfiguration()
                config.createsNewApplicationInstance = true
                config.arguments = ["--after-update"]
                let launched = try await NSWorkspace.shared.openApplication(at:app,configuration:config)
                guard launched.processIdentifier != getpid(), launched.bundleIdentifier == TideRelease.officialID,
                      !launched.isTerminated else { throw UpdateFailure.launch }
                // The previous bundle is our own installation. Recycle it only after launch.
                try? FileManager.default.trashItem(at:candidate.deletingLastPathComponent(),resultingItemURL:nil)
                NSApp.terminate(nil)
            } catch {
                if let staged {
                    if swapped {
                        do { try UpdateInstaller.swap(app,staged) }
                        catch {
                            NSWorkspace.shared.activateFileViewerSelecting([staged])
                            updatePhase = .failed
                            return
                        }
                    }
                    try? FileManager.default.removeItem(at:staged.deletingLastPathComponent())
                }
                updatePhase = .failed
            }
        }
    }
}
