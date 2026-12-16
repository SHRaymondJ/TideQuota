import SwiftUI
import AppKit
import ServiceManagement

private let pearl = Color(red:0.92,green:0.975,blue:1)
private let muted = Color(red:0.66,green:0.75,blue:0.81)
private let mint = Color(red:0.41,green:0.96,blue:0.90)

private struct Water: View {
    var body: some View {
        ZStack(alignment:.top) {
            LinearGradient(colors:[Color(red:0.036,green:0.116,blue:0.177),Color(red:0.034,green:0.064,blue:0.111)],startPoint:.topLeading,endPoint:.bottomTrailing)
            RadialGradient(colors:[.cyan.opacity(0.21),.clear],center:.topLeading,startRadius:0,endRadius:320)
            RadialGradient(colors:[.indigo.opacity(0.18),.clear],center:.bottomTrailing,startRadius:0,endRadius:270)
            Canvas { ctx,size in
                let w = size.width
                for i in 0..<34 {
                    let d = CGFloat(i)/34
                    var p = Path()
                    p.move(to: CGPoint(x:0,y:70+d*35))
                    p.addCurve(to: CGPoint(x:w,y:15+d*77),
                               control1:CGPoint(x:w*0.55,y:167-d*87),
                               control2:CGPoint(x:w*0.62,y:-67+d*144))
                    ctx.stroke(p,with:.linearGradient(Gradient(colors:[.clear,mint.opacity(0.20-d*0.14),.blue.opacity(0.08)]),startPoint:.zero,endPoint:CGPoint(x:w,y:15)),lineWidth:0.65)
                }
            }.frame(height:113).accessibilityHidden(true)
        }
    }
}

private struct TinyButton: ButtonStyle {
    let size: CGFloat
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.system(size:size*0.44,weight:.semibold))
            .frame(width:size,height:size).foregroundStyle(pearl)
            .background(.white.opacity(configuration.isPressed ? 0.22 : 0.075),in:Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.1)))
            .contentShape(Circle())
    }
}

private struct Gauge: View {
    let window: QuotaWindow
    let tone: Color
    let now: Date
    var reset: String {
        guard let time = window.reset else { return L("重置时间未知","No reset time") }
        if time <= now { return L("等待重置","Reset pending") }
        let day = Calendar.current.isDate(time,inSameDayAs:now)
        return L((day ? "今天 " : "") + time.localStamp(now) + " 重置", "Resets " + time.localStamp(now))
    }
    var body: some View {
        HStack(spacing:8) {
            Text(window.title).frame(width:44,alignment:.leading).minimumScaleFactor(0.8)
            GeometryReader { g in
                Capsule().fill(.white.opacity(0.09))
                Capsule().fill(LinearGradient(colors:[tone.opacity(0.60),tone],startPoint:.leading,endPoint:.trailing))
                    .frame(width:g.size.width*max(0,min(window.remaining/100,1)))
            }.frame(height:5)
            Text("\(Int(window.remaining.rounded()))%").fontWeight(.semibold).foregroundStyle(pearl)
                .frame(width:38,alignment:.trailing)
            Text(reset).font(.system(size:11.5)).minimumScaleFactor(0.86).frame(width:128,alignment:.trailing)
        }.font(.system(size:12)).foregroundStyle(muted).monospacedDigit().lineLimit(1)
            .accessibilityElement(children:.combine)
    }
}

private struct ProviderRow: View {
    @ObservedObject var store: Store
    let index: Int
    @State private var copied = false
    @AppStorage("privateMode") private var hideAccount = false
    var body: some View {
        let row = store.value.rows[index]
        let busy = store.running.contains(index)
        let tone = tones[index]
        let windows = row.windows ?? []
        let last = row.observed?.localStamp() ?? ""
        HStack(spacing:19) {
            ZStack {
                Image(decorative:Lens.image(index,percent:row.percent),scale:3)
                    .resizable().interpolation(.high)
                    .shadow(color:tone.opacity(row.percent != nil ? 0.19:0.04),radius:12,y:4)
                if let percent = row.percent {
                    Text("\(percent)%").font(.system(size:percent == 100 ? 21:24,weight:.bold,design:.rounded))
                        .monospacedDigit().foregroundStyle(.white).shadow(color:.black.opacity(0.8),radius:3,y:1)
                } else if busy {
                    Image(systemName:"ellipsis").font(.system(size:22,weight:.bold)).foregroundStyle(tone)
                        .symbolEffect(.variableColor.iterative,options:.repeating)
                } else {
                    Image(systemName:"minus").font(.title2).foregroundStyle(muted)
                }
            }.frame(width:83,height:83)
                .accessibilityLabel(row.name+L(" 剩余"," remaining ")+(busy && row.percent == nil ? L("正在同步","Syncing"):row.label))
            VStack(alignment:.leading,spacing:0) {
                HStack(alignment:.center,spacing:7) {
                    Text(row.name).font(.system(size:17.5,weight:.semibold))
                    if index == 2 { Text("Gemini").font(.system(size:11,weight:.medium)).foregroundStyle(tone) }
                    Spacer(minLength:3)
                    Text(busy ? L("正在同步","Syncing") : (last.isEmpty ? L("待连接","Not ready"):L(last+" 更新","Updated "+last)))
                        .font(.system(size:11.5,weight:.regular)).monospacedDigit().foregroundStyle(busy ? tone:muted)
                    Button { store.refresh(true,only:index) } label: {
                        Image(systemName:"arrow.clockwise").frame(width:24,height:24).contentShape(Rectangle())
                    }.buttonStyle(.plain).foregroundStyle(tone).disabled(busy)
                        .accessibilityLabel(L("刷新 ","Refresh ")+row.name).help(L("仅刷新 ","Only refresh ")+row.name)
                }
                if row.setup != nil {
                    Text(row.setup == .missingClient ? L("未找到客户端 · 可选","Client not found · Optional") : L("首次使用 · 独立目录","First use · Dedicated folder"))
                        .foregroundStyle(muted).font(.system(size:12))
                } else if let account = row.account, !hideAccount {
                    Text(account).foregroundStyle(muted).font(.system(size:12)).lineLimit(1).privacySensitive()
                } else {
                    Text(busy && row.owner == nil ? L("核对当前账号…","Checking account…") : (row.owner == nil ? L("暂未取得用量","Usage unavailable") : L("当前登录账号","Signed in")))
                        .foregroundStyle(muted).font(.system(size:12))
                }
                if windows.count == 1 {
                    Spacer(minLength:4)
                    Text(L("当前仅返回一个额度周期","One quota window reported"))
                        .font(.system(size:11.5)).foregroundStyle(muted)
                }
                Spacer(minLength:6)
                if !windows.isEmpty {
                    VStack(spacing:7) {
                        ForEach(windows.indices,id:\.self) { j in Gauge(window:windows[j],tone:tone,now:Date()) }
                    }
                } else if busy {
                    VStack(alignment:.leading,spacing:10) {
                        ForEach([0.9,0.67],id:\.self) { width in
                            GeometryReader { geo in Capsule().fill(tone.opacity(0.14)).frame(width:geo.size.width*width) }.frame(height:6)
                        }
                    }.padding(.vertical,7).accessibilityHidden(true)
                } else {
                    if row.setup == .reviewFolder {
                        VStack(alignment:.leading,spacing:3) {
                            HStack(spacing:14) {
                                Button {
                                    let board = NSPasteboard.general
                                    board.clearContents()
                                    copied = board.setString(#"cd "$HOME/Library/Application Support/TideQuota/Claude" && claude --safe-mode"#, forType:.string)
                                } label: {
                                    Label(copied ? L("已复制","Copied") : L("复制设置命令","Copy setup command"),systemImage:copied ? "checkmark" : "doc.on.doc")
                                }
                                Button(L("查看目录","Show folder")) {
                                    if let dir = ClaudeSource.workspace { NSWorkspace.shared.open(dir) }
                                }
                            }.foregroundStyle(mint).buttonStyle(.plain).font(.system(size:12,weight:.semibold))
                            Text(row.note).font(.system(size:11.5)).foregroundStyle(pearl).lineLimit(1).minimumScaleFactor(0.87)
                        }.frame(height:38,alignment:.center)
                    } else {
                        Text(row.note).font(.system(size:12.5)).foregroundStyle(pearl).lineLimit(2)
                            .fixedSize(horizontal:false,vertical:true).frame(height:38,alignment:.center)
                    }
                }
            }.frame(height:91)
        }.padding(.leading,17).padding(.trailing,16).frame(height:121)
        .background(LinearGradient(colors:[tone.opacity(0.105),.white.opacity(0.041),.white.opacity(0.026)],startPoint:.leading,endPoint:.trailing),in:RoundedRectangle(cornerRadius:21,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:21,style:.continuous).strokeBorder(LinearGradient(colors:[tone.opacity(0.24),.white.opacity(0.075)],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:0.85))
    }
}

struct Details: View {
    @ObservedObject var store: Store
    @AppStorage("language") private var language = "system"
    @AppStorage("frequency") private var interval = 300
    @AppStorage("privateMode") private var hideAccount = false

    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:10) {
                VStack(alignment:.leading,spacing:4) {
                    Text(store.preferences ? L("偏好设置","Settings") : L("潮汐额度","TideQuota")).font(.system(size:25,weight:.bold))
                    Text(store.preferences ? L("潮汐额度   /   2.0","TideQuota   /   2.0") : L("剩余额度  ·  水球显示各周期中的较低值","Lowest remaining quota per service"))
                        .font(.system(size:12)).foregroundStyle(muted)
                }
                Spacer()
                if !store.preferences {
                    Button { store.refresh(true) } label: {
                        HStack(spacing:6) {
                            Image(systemName:store.busy ? "ellipsis":"arrow.clockwise").fontWeight(.semibold)
                            Text(store.busy ? "\(3-store.running.count)/3" : L("全部刷新","Refresh all")).fontWeight(.semibold)
                        }.font(.system(size:12.5)).frame(width:93,height:32)
                            .foregroundStyle(Color(red:0.02,green:0.15,blue:0.18))
                            .background(LinearGradient(colors:[mint,Color(red:0.49,green:0.84,blue:1)],startPoint:.topLeading,endPoint:.bottomTrailing),in:Capsule())
                            .contentShape(Capsule())
                    }.buttonStyle(.plain).disabled(store.busy).keyboardShortcut("r")
                }
                Button { store.preferences.toggle(); store.inspectSettings() } label: {
                    Image(systemName:store.preferences ? "chevron.backward" : "gearshape")
                }.buttonStyle(TinyButton(size:32)).keyboardShortcut(",").help(store.preferences ? L("返回额度","Back to quotas") : L("偏好设置","Settings"))
                Button { store.hideDetails() } label: {
                    Image(systemName:"xmark")
                }.buttonStyle(TinyButton(size:32)).keyboardShortcut(.cancelAction).help(L("关闭窗口，保留后台同步","Close window and keep syncing"))
            }.padding(.horizontal,4).frame(height:83)
            if store.preferences { settings }
            else {
                VStack(spacing:10) { ForEach(0..<3,id:\.self) { ProviderRow(store:store,index:$0) } }
            }
            HStack(spacing:7) {
                if store.failed {
                    Image(systemName:"exclamationmark.triangle").foregroundStyle(.orange)
                    Text(L("本机摘要写入失败，组件可能未更新。","Could not save widget data."))
                } else {
                    Image(systemName:store.configured == true ? "checkmark.circle" : "rectangle.righthalf.inset.filled").foregroundStyle(mint)
                    Text(store.configured == true ? L("已添加小组件","Widget added") : L("通知中心 → 编辑小组件 → 潮汐额度","Notification Center → Edit Widgets → TideQuota"))
                }
                Spacer()
                Button(L("退出应用","Quit")) { NSApplication.shared.terminate(nil) }.buttonStyle(.plain)
                    .keyboardShortcut("q").help(L("退出后暂停后台更新","Quitting pauses background updates"))
            }.font(.system(size:12)).foregroundStyle(muted).frame(height:49).padding(.horizontal,5)
        }.padding(.horizontal,19).frame(width:496)
            .background(Water()).clipShape(RoundedRectangle(cornerRadius:27,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:27,style:.continuous).strokeBorder(.white.opacity(0.16)))
            .foregroundStyle(pearl).environment(\.colorScheme,.dark).preferredColorScheme(.dark)
    }

    private func options(_ values:[String], selected:Int, action:@escaping(Int)->Void) -> some View {
        HStack(spacing:2) {
            ForEach(values.indices,id:\.self) { n in
                Button { action(n) } label: {
                    Text(values[n]).font(.system(size:12,weight:.medium))
                    .frame(minWidth:44).padding(.horizontal,7).frame(height:26)
                    .foregroundStyle(selected == n ? mint:pearl)
                    .background(selected == n ? mint.opacity(0.15):.clear,in:RoundedRectangle(cornerRadius:8))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(selected == n ? [.isSelected] : [])
            }
        }.padding(3).background(.black.opacity(0.18),in:RoundedRectangle(cornerRadius:11))
    }
    private var settings: some View {
        VStack(alignment:.leading,spacing:13) {
            HStack {
                Label(L("语言","Language"),systemImage:"globe")
                Spacer()
                options([L("系统","Auto"),"中文","English"],selected:["system","zh","en"].firstIndex(of:language) ?? 0) {
                    language = ["system","zh","en"][$0]
                    store.changedLanguage()
                }
            }
            HStack {
                Label(L("后台自动更新","Auto-refresh"),systemImage:"clock.arrow.circlepath")
                Spacer()
                options([L("2 分钟","2 min"),L("5 分钟","5 min"),L("10 分钟","10 min")],selected:[120,300,600].firstIndex(of:interval) ?? 1) {
                    interval = [120,300,600][$0]
                }
            }
            Divider()
            Toggle(isOn:Binding(get:{store.loginEnabled},set:{store.login($0)})) {
                Label(L("登录 Mac 时启动","Launch at login"),systemImage:"power")
            }
            if !store.loginNote.isEmpty {
                Button(store.loginNote) { SMAppService.openSystemSettingsLoginItems() }.foregroundStyle(mint).buttonStyle(.plain).font(.caption)
            }
            Toggle(isOn:$hideAccount) { Label(L("隐藏账号标识","Hide account labels"),systemImage:"eye.slash") }
            Toggle(isOn:Binding(get:{store.deskVisible},set:{if $0 != store.deskVisible { store.toggleDesktop() }})) {
                Label(L("显示额外的桌面卡片","Show extra desktop card"),systemImage:"macwindow")
            }
            Divider()
            Text(L("通知中心小组件","Notification Center")).font(.system(size:15,weight:.semibold))
            Text(L("点按右上角的刷新按钮，直接更新额度。点按水球查看详情。系统会根据使用情况安排显示时间。","Refresh in place with the top-right button. Click an orb for details. macOS schedules widget updates."))
                .font(.system(size:13)).foregroundStyle(muted).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            Text(L("切换账号后，可在对应命令行工具确认登录，再点全部刷新。","After switching accounts, confirm the CLI login and refresh."))
                .font(.system(size:12)).foregroundStyle(muted).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
        }.toggleStyle(OceanToggle()).tint(mint).font(.system(size:14)).padding(22).frame(height:383)
            .background(.white.opacity(0.047),in:RoundedRectangle(cornerRadius:21))
    }
}

private struct OceanToggle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack {
                configuration.label
                Spacer()
                Capsule().fill(configuration.isOn ? mint : Color.white.opacity(0.22))
                    .frame(width:39,height:23)
                    .overlay(alignment:configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white).frame(width:19,height:19).shadow(radius:1.5).padding(2)
                    }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityValue(configuration.isOn ? L("开启","On") : L("关闭","Off"))
    }
}
