import SwiftUI
import AppKit
import WidgetKit
import UserNotifications

final class DetailWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class DesktopView: NSHostingView<DesktopSurface> {
    private var anchor: NSPoint?
    private var origin: NSPoint = .zero
    private var tracked: NSTrackingArea?
    private var pending: Timer?
    private var pop: NSPanel?
    private var dragged = false
    override func hitTest(_ point:NSPoint) -> NSView? { bounds.contains(point) ? self : nil }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracked { removeTrackingArea(tracked) }
        let area = NSTrackingArea(rect:bounds,options:[.activeAlways,.mouseEnteredAndExited,.inVisibleRect],owner:self,userInfo:nil)
        tracked = area
        addTrackingArea(area)
    }
    override func mouseEntered(with event:NSEvent) {
        cancelPreview()
        pending = Timer.scheduledTimer(timeInterval:0.40,target:self,selector:#selector(preview),userInfo:nil,repeats:false)
    }
    @objc func preview() {
        guard let w = window, w.isVisible,anchor == nil else { return }
        if NSApp.windows.contains(where:{ $0 is DetailWindow && $0.isVisible }) { return }
        let host = NSHostingView(rootView:QuickLook(store:rootView.store))
        let pane = NSPanel(contentRect:NSRect(origin:.zero,size:host.fittingSize),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        pane.contentView = host
        pane.isOpaque = false
        pane.backgroundColor = .clear
        pane.hasShadow = true
        pane.hidesOnDeactivate = false
        pane.level = NSWindow.Level(rawValue:w.level.rawValue+1)
        pane.ignoresMouseEvents = true
        pane.collectionBehavior = [.canJoinAllSpaces,.stationary,.ignoresCycle]
        placeNextToCard(pane,card:w)
        pane.orderFrontRegardless()
        pop = pane
    }
    func cancelPreview() {
        pending?.invalidate()
        pending = nil
        pop?.orderOut(nil)
        pop = nil
    }
    override func mouseExited(with event:NSEvent) { cancelPreview() }
    var previewVisible: Bool { pop?.isVisible == true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        cancelPreview()
        anchor = NSEvent.mouseLocation
        origin = window?.frame.origin ?? .zero
        dragged = false
    }
    override func mouseDragged(with event: NSEvent) {
        moveCard(to:NSEvent.mouseLocation)
    }
    func moveCard(to point:NSPoint) {
        guard let a = anchor,let win = window else { return }
        let dx = point.x-a.x, dy = point.y-a.y
        if abs(dx)+abs(dy)>3 { dragged = true }
        if dragged { win.setFrameOrigin(NSPoint(x:origin.x+dx,y:origin.y+dy)) }
    }
    override func mouseUp(with event: NSEvent) {
        guard anchor != nil else { return }
        anchor = nil
        if dragged, let win = window {
            let area = win.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? win.frame
            win.setFrameOrigin(NSPoint(x:min(max(win.frame.minX,area.minX),area.maxX-win.frame.width),y:min(max(win.frame.minY,area.minY),area.maxY-win.frame.height)))
            if !CommandLine.arguments.contains("--check-windows") { UserDefaults.standard.set(NSStringFromPoint(win.frame.origin),forKey:"origin") }
        } else { rootView.store.showDetails() }
    }
    override func rightMouseDown(with event: NSEvent) {
        cancelPreview()
        let m = NSMenu()
        for (name, sel) in [(L("查看详情","Details"),#selector(details)),(L("重新读取","Refresh"),#selector(sync)),(L("隐藏桌面卡片","Hide Desktop Card"),#selector(hide)),(L("退出潮汐额度","Quit TideQuota"),#selector(quit))] {
            m.addItem(withTitle:name,action:sel,keyEquivalent:"").target = self
        }
        NSMenu.popUpContextMenu(m,with:event,for:self)
    }
    @objc func details() { rootView.store.showDetails() }
    @objc func sync() { rootView.store.refresh(true) }
    @objc func hide() { rootView.store.toggleDesktop() }
    @objc func quit() { NSApplication.shared.terminate(nil) }
}

struct DesktopSurface: View {
    @ObservedObject var store: Store
    var body: some View {
        TimelineView(.periodic(from:.now,by:30)) { tick in
            CardSurface(snapshot:store.value.current(tick.date),now:tick.date)
        }.frame(width:344,height:164)
            .accessibilityElement(children:.combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { store.showDetails() }
    }
}

@MainActor
final class Agent: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter,
            willPresent notification:UNNotification,withCompletionHandler completionHandler:@escaping (UNNotificationPresentationOptions)->Void) {
        completionHandler([.banner,.list])
    }

    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter, didReceive response:UNNotificationResponse,
            withCompletionHandler completionHandler:@escaping ()->Void) {
        let update = response.notification.request.identifier == "release"
        Task { @MainActor in
            self.present()
            if update { self.store.preferences = true; self.store.settingsTab = 2 }
            completionHandler()
        }
    }
    private let store = Store()
    private var detail: NSWindow?
    private var desk: NSPanel?
    private var timer: Timer?
    private var didLaunch = false
    private var receivedURL = false
    private let testing = CommandLine.arguments.contains("--check-windows")
    func applicationDidFinishLaunching(_ notification: Notification) {
        store.toggleDesktop = { [weak self] in self?.displayDesk(!(self?.store.deskVisible ?? false)) }
        store.showDetails = { [weak self] in self?.present() }
        store.hideDetails = { [weak self] in self?.detail?.orderOut(nil) }
        if testing {
            displayDesk(true)
            DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { self.checkWindows() }
            return
        }
        UNUserNotificationCenter.current().delegate = self
        if CommandLine.arguments.contains("--after-update"), store.supportsInstall {
            let app = Bundle.main.bundleURL
            let trash = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
            let retired = UpdateInstaller.retirePreviousWidgets(beside: app, trash: trash)
            // Check once more in case the old updater was still moving its bundle.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                let late = UpdateInstaller.retirePreviousWidgets(beside: app, trash: trash)
                guard retired + late > 0 else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    WidgetCenter.shared.reloadAllTimelines()
                }
            }
        }
        store.setupServices()
        store.inspectSettings()
        if !store.busy { store.refresh(true) }
        timer = Timer.scheduledTimer(withTimeInterval:12,repeats:true) { [weak self] _ in
            Task { @MainActor in self?.store.tick() }
        }
        timer?.tolerance = 2
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(activate),name:NSWorkspace.didActivateApplicationNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(wake),name:NSWorkspace.didWakeNotification,object:nil)
        NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
               event.charactersIgnoringModifiers == "w", self?.detail?.isKeyWindow == true {
                self?.store.hideDetails()
                return nil
            }
            return event
        }
        let args = CommandLine.arguments
        if args.contains("--desktop") || UserDefaults.standard.bool(forKey:"desk") {
            displayDesk(true)
        }
        let event = NSAppleEventManager.shared().currentAppleEvent
        let login = event?.paramDescriptor(forKeyword:keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if !args.contains("--quiet") && !login && !receivedURL {
            // Launch Services may deliver a widget URL just after didFinishLaunching.
            DispatchQueue.main.asyncAfter(deadline:.now()+0.25) { [weak self] in
                guard let self, !self.receivedURL else { return }
                self.present()
            }
        }
        didLaunch = true
    }
    private func checkWindows() {
        guard let desk,let v = desk.contentView as? DesktopView, desk.isVisible else { fatalError("missing panel") }
        let pt = NSPoint(x:130,y:90)
        precondition(v.hitTest(pt) === v)
        let start = desk.frame.origin
        v.preview()
        precondition(v.previewVisible)
        func click(_ kind:NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with:kind,location:pt,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:desk.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
        }
        desk.sendEvent(click(.leftMouseDown))
        desk.sendEvent(click(.leftMouseUp))
        precondition(!v.previewVisible && detail?.isVisible == true)
        print("panel",desk.frame,"level",desk.level.rawValue,"details",detail!.frame)
        store.hideDetails()
        precondition(!detail!.isVisible)
        desk.sendEvent(click(.leftMouseDown))
        let mouse = NSEvent.mouseLocation
        v.moveCard(to:NSPoint(x:mouse.x+18,y:mouse.y+16))
        desk.sendEvent(click(.leftMouseUp))
        precondition(desk.frame.origin != start && !detail!.isVisible)
        desk.setFrameOrigin(start)
        print("drag ok, expected layer", CGWindowLevelForKey(.desktopIconWindow)+1,"actual",desk.level.rawValue)
        store.toggleDesktop()
        precondition(!desk.isVisible)
        store.toggleDesktop()
        precondition(desk.isVisible)
        print("hover/click/close/toggle ok")
        NSApp.terminate(nil)
    }
    @objc func activate(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let id = app.bundleIdentifier?.lowercased() else { return }
        if id.contains("antigravity") || id.contains("claude") || id.contains("codex") {
            store.checkSoon()
        }
    }
    @objc func wake() { store.refresh(true) }
    func application(_ app:NSApplication, open urls:[URL]) {
        guard let id = Bundle.main.bundleIdentifier, let url = urls.first(where:{ $0.scheme?.lowercased() == id.lowercased() }),
              let route = url.host else { return }
        receivedURL = true
        switch route {
        case "refresh": store.refresh(true,only:RefreshPolicy.destination(url,bundle:id))
        case "details": present()
        default: break
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if didLaunch { present() }
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    private func present() {
        store.preferences = false
        store.showTrends = false
        store.viewed()
        if !testing {
            store.inspectSettings()
            store.refreshOldRows()
        }
        if detail == nil {
            let host = NSHostingView(rootView:Details(store:store))
            host.sizingOptions = [.intrinsicContentSize,.minSize,.maxSize]
            let panel = DetailWindow(contentRect:NSRect(origin:.zero,size:host.fittingSize),styleMask:[.borderless],backing:.buffered,defer:false)
            panel.title = L("潮汐额度","TideQuota")
            panel.isReleasedWhenClosed = false
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.isMovableByWindowBackground = true
            panel.contentView = host
            panel.center()
            detail = panel
        }
        NSApp.activate(ignoringOtherApps:true)
        if let desk, desk.isVisible, let detail, !detail.isVisible {
            (desk.contentView as? DesktopView)?.cancelPreview()
            placeNextToCard(detail,card:desk)
        }
        detail?.makeKeyAndOrderFront(nil)
    }
    private func displayDesk(_ show:Bool) {
        store.deskVisible = show
        if !testing { UserDefaults.standard.set(show,forKey:"desk") }
        guard show else { (desk?.contentView as? DesktopView)?.cancelPreview(); desk?.orderOut(nil); return }
        if desk == nil {
            let rect = NSScreen.main?.visibleFrame ?? NSRect(x:0,y:0,width:1280,height:800)
            var origin = NSPoint(x:rect.minX+24,y:rect.minY+24)
            let size = NSSize(width:344,height:164)
            if let position = UserDefaults.standard.string(forKey:"origin") {
                let saved = NSPointFromString(position)
                if NSScreen.screens.contains(where:{$0.visibleFrame.contains(NSRect(origin:saved,size:size))}) { origin = saved }
            }
            let w = NSPanel(contentRect:NSRect(origin:origin,size:size),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            w.title = L("潮汐额度 · 桌面","TideQuota · Desktop")
            w.isFloatingPanel = false
            w.level = NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.desktopIconWindow))+1)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hidesOnDeactivate = false
            w.isReleasedWhenClosed = false
            w.hasShadow = true
            w.collectionBehavior = [.canJoinAllSpaces,.stationary,.ignoresCycle]
            w.contentView = DesktopView(rootView:DesktopSurface(store:store))
            desk = w
        }
        desk?.orderFrontRegardless()
    }
}

@main struct TideApp {
    @MainActor static func main() {
        UserDefaults.standard.register(defaults:["frequency":0,"threshold":10,"automaticChecks":true])
        let app = NSApplication.shared
        app.appearance = NSAppearance(named:.darkAqua)
        if let index = CommandLine.arguments.firstIndex(of:"--verify"),index+1<CommandLine.arguments.count {
            let folder = URL(fileURLWithPath:CommandLine.arguments[index+1])
            let model = Store()
            model.value = .blank
            let now = Date()
            func render<V:View>(_ view:V,_ filename:String) {
                let renderer = ImageRenderer(content:view)
                renderer.scale = 3
                guard let image = renderer.cgImage,let png = NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]) else { fatalError(L("无法渲染","Could not render")) }
                try! png.write(to:folder.appendingPathComponent(filename+".png"))
            }
            render(CardSurface(snapshot:.blank,now:now,demo:true).frame(width:344,height:164),"Demo")
            render(CardSurface(snapshot:model.value,now:now).frame(width:344,height:164),"Blank")
            render(Details(store:model),"Details")
            render(QuickLook(store:model),"Hover")
            model.preferences = true
            render(Details(store:model),"Settings")
            model.settingsTab = 1
            render(Details(store:model),"Layout")
            model.settingsTab = 2
            render(Details(store:model),"Alerts")
            model.preferences = false
            model.configured = true
            model.value = Snapshot.example(now)
            render(Details(store:model),"Example")
            render(SingleCardSurface(snapshot:model.value,now:now,provider:2).frame(width:164,height:164),"Single")
            for j in (0...8).reversed() {
                let date = now.addingTimeInterval(Double(-j)*300)
                for r in model.value.rows {
                    let amount = (r.remaining ?? 0)+Double(j)*1.7
                    let window = QuotaWindow(title:r.period,remaining:amount,reset:r.reset,minutes:r.name == "Claude" ? 300 : 10080)
                    let sample = Reading(name:r.name,remaining:amount,observed:date,reset:r.reset,period:r.period,note:"",owner:"sample",windows:[window])
                    _ = model.insights.record(sample,at:date,threshold:10)
                }
            }
            for k in 0..<3 { model.value.rows[k].owner = "sample" }
            model.showTrends = true
            render(Details(store:model),"Trends")
            model.showTrends = false
            render(CardSurface(snapshot:model.value,now:now,refresh:{}).frame(width:344,height:164),"Widget")
            model.value.rows[1] = Reading(name:"Claude",remaining:nil,observed:nil,reset:nil,period:"",note:L("在终端粘贴，核对专用目录后再确认。","Paste in Terminal and review the folder."),setup:.reviewFolder)
            model.value.rows[2] = .missingClient("Antigravity",L("按需安装 Antigravity CLI（agy）并登录。","Install Antigravity CLI (agy) and sign in to enable it."))
            render(Details(store:model),"FirstRun")
            render(CardSurface(snapshot:model.value,now:now,refresh:{}).frame(width:344,height:164),"FirstWidget")
            model.value = .blank
            render(Details(store:model),"Empty")
            let iso = ISO8601DateFormatter()
            let point = iso.date(from:"2026-12-16T04:40:49Z")!
            let a = ClaudeUsage.Item(window:"weekly",used:97,reset:"Dec 20 at 1am",zone:"America/New_York")
            let b = ClaudeUsage.Item(window:"5h",used:6,reset:"1:30am",zone:"America/New_York")
            precondition(ClaudeUsage.resetDate(a,now:point) == iso.date(from:"2026-12-20T06:00:00Z"))
            precondition(ClaudeUsage.resetDate(b,now:point) == iso.date(from:"2026-12-16T06:30:00Z"))
            let stale = Reading(name:"Codex",remaining:75,observed:point,reset:point.addingTimeInterval(10),period:"",note:"")
            precondition(stale.validated(at:point.addingTimeInterval(11)).percent == nil)
            precondition(Gravity.parse(Data("{}".utf8),now:point) == nil)
            print("time, missing and expiry checks ok")
            let levels = [0,1,50,99,100]
            for k in 0..<3 { for level in levels { precondition(Lens.image(k,percent:level).width == 288) } }
            print("render ok",model.value.rows.map { $0.name+" "+$0.label })
            return
        }
        if CommandLine.arguments.contains("--widget-status") {
            // Query configured widgets, not just PlugInKit's list of installed extensions.
            WidgetCenter.shared.getCurrentConfigurations { result in
                switch result {
                case .success(let widgets):
                    let count = widgets.filter { $0.kind == Snapshot.kind && $0.family == .systemMedium }.count
                    let small = widgets.filter { $0.kind == Snapshot.kind + "Single" && $0.family == .systemSmall }.count
                    print("configured widgets, medium:", count, "small:",small)
                    exit(count+small > 0 ? 0 : 2)
                case .failure(let error):
                    print("WidgetKit query failed:", error.localizedDescription)
                    exit(1)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { exit(3) }
            RunLoop.main.run()
        }
        if CommandLine.arguments.contains("--sample") {
            Task { @MainActor in
                let start = Date()
                var valid = 0
                await withTaskGroup(of:Reading.self) { group in
                    for i in 0..<3 { group.addTask { Store.fetch(i) } }
                    for await row in group {
                        print(row.name,"seconds",Date().timeIntervalSince(start),"account",row.owner != nil,"valid",row.percent != nil,"windows",row.windows?.count ?? 0)
                        if row.percent != nil && row.owner != nil { valid += 1 }
                    }
                }
                exit(valid == 3 ? 0:1)
            }
            RunLoop.main.run()
        }
        let delegate = Agent()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

extension Snapshot {
    static func example(_ now:Date) -> Snapshot {
        var rows = [Reading]()
        for i in 0..<3 {
            let a = QuotaCommand.Bucket(title:L("5 小时","5h"),left:[87.0,42,78][i],reset:now.addingTimeInterval([5100.0,10800,8400][i]),minutes:300)
            let b = QuotaCommand.Bucket(title:L("7 天","7d"),left:[79.0,61,65][i],reset:now.addingTimeInterval([173700.0,96400,265200][i]),minutes:10080)
            var row = QuotaCommand.reading(names[i],[a,b],"",now:now)!
            row.account = ["mi•••@e•••.com","yu•••@e•••.com","ar•••@e•••.com"][i]
            rows.append(row)
        }
        return Snapshot(time:now,rows:rows)
    }
}
