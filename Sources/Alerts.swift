import AppKit
import UserNotifications

@MainActor
extension Store {
    func setupServices() {
        let prefs = UserDefaults.standard
        restoreRelease()
        value.selection = RefreshPolicy.providers(prefs.array(forKey:"selection") as? [Int])
        if let data = prefs.data(forKey:"insights"), data.count < 1_000_000,
           let restored = try? JSONDecoder().decode(QuotaInsights.self,from:data) {
            insights = restored
            insights.prune(at:Date())
            saveHistory()
        }
        if prefs.bool(forKey:"automaticChecks") { checkRelease() }
    }

    func clearHistory() {
        insights = QuotaInsights()
        UserDefaults.standard.removeObject(forKey:"insights")
    }

    func saveHistory() {
        guard let bytes = try? JSONEncoder().encode(insights) else { return }
        UserDefaults.standard.set(bytes,forKey:"insights")
    }

    func record(_ row:Reading, now:Date) {
        let prefs = UserDefaults.standard
        let threshold = prefs.integer(forKey:"threshold")
        let alerts = insights.record(row,at:now,threshold:threshold)
        saveHistory()
        guard row.cached != true else { return }
        let name = row.name == "Antigravity" ? "Antigravity · Gemini" : row.name
        for alert in alerts {
            switch alert {
            case .low where prefs.bool(forKey:"lowAlerts"):
                notify("quota.\(row.name)",title:L("\(name) 额度偏低","\(name) running low"),
                       body:L("\(row.shortPeriod)剩余 \(row.label)","\(row.shortPeriod) · \(row.label) remaining"))
            case .recovered where prefs.bool(forKey:"recoveryAlerts"):
                notify("quota.\(row.name)",title:L("\(name) 额度已恢复","\(name) quota restored"),
                       body:L("当前剩余 \(row.label)","\(row.label) remaining"))
            default: break
            }
        }
    }

    func setNotification(_ key:String, enabled:Bool) {
        let prefs = UserDefaults.standard
        prefs.set(enabled,forKey:key)
        if !enabled { permissionNote = ""; return }
        Task {
            let center = UNUserNotificationCenter.current()
            let status = await center.notificationSettings().authorizationStatus
            let allowed: Bool
            if status == .notDetermined {
                if authorization == nil {
                    authorization = Task { (try? await center.requestAuthorization(options:[.alert])) == true }
                }
                allowed = await authorization?.value == true
                authorization = nil
            } else {
                allowed = status == .authorized || status == .provisional
            }
            guard prefs.bool(forKey:key) else { return }
            if !allowed {
                prefs.set(false,forKey:key)
                permissionNote = L("通知已关闭，请在系统设置中允许。","Allow notifications in System Settings.")
            } else {
                permissionNote = ""
                if key == "releaseAlerts", let latest = offer { notifyRelease(latest.version) }
            }
        }
    }

    func notifyRelease(_ version:String) {
        let prefs = UserDefaults.standard
        guard prefs.bool(forKey:"releaseAlerts"),prefs.string(forKey:"notifiedRelease") != version else { return }
        notify("release",title:L("潮汐额度 \(version) 已发布","TideQuota \(version) is available"),
               body:L("点按查看并更新，保留现有设置。","Click to review and update. Your settings stay in place."),version:version)
    }

    private func notify(_ id:String, title:String, body:String,version:String? = nil) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier:id,content:content,trigger:nil)
        UNUserNotificationCenter.current().add(request) { error in
            if error == nil, let version { UserDefaults.standard.set(version,forKey:"notifiedRelease") }
        }
    }
}
