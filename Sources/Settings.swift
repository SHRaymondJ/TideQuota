import SwiftUI
import AppKit
import ServiceManagement

struct Preferences: View {
    @ObservedObject var store: Store
    @AppStorage("language") private var language = "system"
    @AppStorage("frequency") private var interval = 0
    @AppStorage("privateMode") private var hideAccount = false
    @AppStorage("automaticChecks") private var automatic = true
    @AppStorage("releaseAlerts") private var releases = false
    @AppStorage("lowAlerts") private var low = false
    @AppStorage("recoveryAlerts") private var recovered = false
    @AppStorage("threshold") private var threshold = 10
    @State private var cleared = false

    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            HStack(spacing:4) {
                let names = [L("通用","General"),L("小组件","Widgets"),L("通知与更新","Alerts & updates")]
                ForEach(names.indices,id:\.self) { i in
                    Button {
                        store.settingsTab = i
                    } label: {
                        Text(names[i]).font(.system(size:13,weight:.semibold)).frame(maxWidth:.infinity).frame(height:30)
                            .background(store.settingsTab == i ? mint.opacity(0.14):.clear,in:Capsule())
                            .foregroundStyle(store.settingsTab == i ? mint : muted)
                            .contentShape(Capsule())
                    }.buttonStyle(.plain).accessibilityAddTraits(store.settingsTab == i ? .isSelected:[])
                }
            }.padding(3).background(.black.opacity(0.18),in:Capsule())
            switch store.settingsTab {
            case 1: widgets
            case 2: alerts
            default: general
            }
            Spacer(minLength:0)
        }.font(.system(size:13)).toggleStyle(SlideSwitch()).controlSize(.small).tint(mint)
            .padding(18).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .background(.white.opacity(0.045),in:RoundedRectangle(cornerRadius:21))
            .overlay(RoundedRectangle(cornerRadius:21).strokeBorder(.white.opacity(0.08)))
    }

    private func choices<Value:Equatable>(_ title:String, items:[String],values:[Value],selection:Binding<Value>) -> some View {
        HStack(spacing:6) {
            if !title.isEmpty { Text(title); Spacer() }
            HStack(spacing:2) {
                ForEach(items.indices,id:\.self) { n in
                    let active = selection.wrappedValue == values[n]
                    Button { selection.wrappedValue = values[n] } label: {
                        Text(items[n]).font(.system(size:12,weight:.medium)).padding(.horizontal,10).frame(height:26)
                            .foregroundStyle(active ? mint:pearl)
                            .background(active ? mint.opacity(0.16):.clear,in:RoundedRectangle(cornerRadius:7))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected:[])
                }
            }.padding(2).background(.black.opacity(0.14),in:RoundedRectangle(cornerRadius:9))
        }
    }

    private func caption(_ text:String) -> some View {
        Text(text).font(.system(size:12)).foregroundStyle(muted).lineSpacing(3)
            .fixedSize(horizontal:false,vertical:true)
    }

    @ViewBuilder private var general: some View {
        choices(L("语言","Language"),items:[L("跟随系统","System"),"中文","English"],values:["system","zh","en"],selection:$language)
            .onChange(of:language) { store.changedLanguage() }
        choices(L("后台刷新","Refresh"),items:[L("智能","Smart"),L("2 分钟","2 min"),L("5 分钟","5 min"),L("10 分钟","10 min")],values:[0,120,300,600],selection:$interval)
        caption(interval == 0 ? L("最近查看过额度时约每 2 分钟刷新，空闲后逐步延至 10 分钟。","Checks every 2 minutes after you view quotas, easing to 10 minutes when idle.") :
            L("多次失败后将放慢重试。随时可以手动刷新。","Retries slow down after repeated failures. You can always refresh manually."))
        Divider()
        Toggle(L("登录 Mac 时启动","Launch at login"),isOn:Binding(get:{store.loginEnabled},set:store.login))
        if !store.loginNote.isEmpty {
            Button(store.loginNote) { SMAppService.openSystemSettingsLoginItems() }.foregroundStyle(mint).buttonStyle(.plain).font(.caption)
        }
        Toggle(L("隐藏账号标识","Hide account labels"),isOn:$hideAccount)
        Toggle(L("显示额外的桌面卡片","Show extra desktop card"),isOn:Binding(get:{store.deskVisible},set:{if $0 != store.deskVisible { store.toggleDesktop() }}))
        Divider()
        HStack {
            caption(L("仅在本机保留最近 24 小时的额度趋势。","Quota history stays on this Mac for up to 24 hours."))
            Spacer()
            Button(cleared ? L("已清除","Cleared") : L("清除历史","Clear history")) {
                store.clearHistory()
                cleared = true
            }.disabled(cleared)
        }
    }

    private var widgets: some View {
        let selected = store.selected
        let order = selected + Snapshot.names.indices.filter { !selected.contains($0) }
        return VStack(alignment:.leading,spacing:12) {
            Text(L("中号组件与桌面卡片","Medium widget & desktop card")).fontWeight(.semibold)
            ForEach(order,id:\.self) { i in
                let position = selected.firstIndex(of:i)
                HStack {
                    Circle().fill(tones[i]).frame(width:8,height:8)
                    Text(i == 2 ? "Antigravity · Gemini" : Snapshot.names[i])
                    Spacer()
                    if let n = position {
                        ForEach([-1,1],id:\.self) { delta in
                            Button {
                                var next = selected
                                guard next.indices.contains(n+delta) else { return }
                                next.swapAt(n,n+delta)
                                store.choose(next)
                            } label: {
                                Image(systemName:delta == -1 ? "arrow.up" : "arrow.down")
                                    .frame(width:22,height:22).contentShape(Rectangle())
                            }.disabled(!selected.indices.contains(n+delta)).buttonStyle(.plain)
                                .accessibilityLabel((delta == -1 ? L("上移 ","Move up ") : L("下移 ","Move down "))+Snapshot.names[i])
                        }
                    }
                    Toggle(Snapshot.names[i],isOn:Binding(get:{position != nil},set:{ enabled in
                        store.choose(enabled ? selected+[i] : selected.filter { $0 != i })
                    })).labelsHidden().toggleStyle(SlideSwitch(hidden:true)).disabled(selected.count == 1 && position != nil)
                }.frame(height:31)
            }
            caption(L("至少保留一家。调整后自动保存，系统可能延迟显示。","Keep at least one service. Changes save automatically. macOS may take a moment."))
            Divider()
            Text(L("小号组件 · 单项","Small widget · Single")).fontWeight(.semibold)
            caption(L("在通知中心添加「潮汐额度 · 单项」，右键点它，选择「编辑小组件」来固定一家服务。可以添加多个。","Add TideQuota · Single in Notification Center. Control-click it and choose Edit Widget to pin one service. Add more copies as needed."))
            caption(L("点刷新只更新额度。点水球打开详情。","Refresh stays in place. Click an orb for details."))
        }
    }

    @ViewBuilder private var alerts: some View {
        VStack(alignment:.leading,spacing:10) {
            Toggle(L("额度恢复后通知","Notify when quota recovers"),isOn:Binding(get:{recovered},set:{store.setNotification("recoveryAlerts",enabled:$0)}))
            HStack {
                Text(L("低额度提醒","Low quota alert"))
                Spacer()
                choices("",items:["5%","10%","20%"],values:[5,10,20],selection:$threshold)
                Toggle(L("低额度提醒","Low quota alert"),isOn:Binding(get:{low},set:{store.setNotification("lowAlerts",enabled:$0)})).labelsHidden().toggleStyle(SlideSwitch(hidden:true))
            }
            Divider()
            Toggle(L("每天检查新版本","Check for updates daily"),isOn:Binding(get:{automatic},set:{store.automaticChecks($0)})).disabled(store.updatePhase.installing)
            Toggle(L("有新版本时发送系统通知","Send a notification for new versions"),isOn:Binding(get:{releases},set:{store.setNotification("releaseAlerts",enabled:$0)})).disabled(!automatic)
            caption(L("仅向 GitHub 查询公开版本，不发送额度或账号。点更新后才会下载。","Checks public releases on GitHub without quota or account data. Downloads start only when you choose Update."))
            if !store.permissionNote.isEmpty { caption(store.permissionNote) }
            Divider()
            HStack {
                Text("TideQuota  \(Store.version)").monospacedDigit()
                Spacer()
                if let release = store.offer {
                    UpdateButton(store:store,version:release.version)
                } else {
                    Button(store.updatePhase.label) { store.checkRelease(manual:true) }
                        .disabled(store.updatePhase.busy)
                }
            }
            if store.updatePhase == .failed {
                caption(L("未能完成安装。请从官方发布页下载并核对版本。","Installation did not finish. Get the verified build from GitHub Releases."))
            } else if store.offer != nil && !store.supportsInstall {
                caption(L("此安装位置或定制版本需要手动升级。","This location or custom build requires a manual update."))
            }
        }
    }
}

struct UpdateButton: View {
    @ObservedObject var store: Store
    let version: String
    var body: some View {
        let manual = store.updatePhase == .failed || !store.supportsInstall ||
            (try? store.offer?.asset("TideQuota-\(version)-macOS.dmg.sig")) == nil
        let label = manual ? L("查看新版 ","View release ")+version : L("更新并重启 ","Update & restart ")+version
        Button {
            store.startUpdate()
        } label: {
            Label(store.updatePhase.busy ? store.updatePhase.label : label,systemImage:"arrow.down.circle.fill")
                .foregroundStyle(mint).fontWeight(.semibold)
        }.buttonStyle(.plain).disabled(store.updatePhase.busy)
    }
}

private struct SlideSwitch: ToggleStyle {
    @Environment(\.isEnabled) var enabled
    var hidden = false
    func makeBody(configuration:Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack {
                if !hidden { configuration.label; Spacer() }
                Capsule().fill(configuration.isOn ? mint : Color.white.opacity(0.22))
                    .frame(width:37,height:22)
                    .overlay(alignment:configuration.isOn ? .trailing:.leading) {
                        Circle().fill(configuration.isOn ? Color(red:0.06,green:0.22,blue:0.25):.white)
                            .frame(width:18,height:18).padding(2)
                    }
            }.opacity(enabled ? 1:0.6).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityRepresentation {
            Toggle(isOn:configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}
