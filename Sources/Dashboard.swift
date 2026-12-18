import SwiftUI
import AppKit
import ServiceManagement

let pearl = Color(red:0.92,green:0.975,blue:1)
let muted = Color(red:0.66,green:0.75,blue:0.81)
let mint = Color(red:0.41,green:0.96,blue:0.90)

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
            Text(window.shortTitle).frame(width:44,alignment:.leading).minimumScaleFactor(0.8)
            GeometryReader { g in
                Capsule().fill(.white.opacity(0.09))
                Capsule().fill(LinearGradient(colors:[tone.opacity(0.60),tone],startPoint:.leading,endPoint:.trailing))
                    .frame(width:g.size.width*max(0,min(window.remaining/100,1)))
            }.frame(height:5)
            Text(window.label).fontWeight(.semibold).foregroundStyle(pearl)
                .frame(width:48,alignment:.trailing)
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
        let row = store.value.rows[index].validated(at:Date())
        let busy = store.running.contains(index)
        let tone = tones[index]
        let windows = row.windows ?? []
        let last = row.observed?.localStamp() ?? ""
        let status: String = {
            if busy { return L("正在同步","Syncing") }
            if row.cached == true { return L("上次 ","Last ") + last }
            if row.needsLogin == true || row.shouldRetry { return row.label }
            if row.observed != nil && row.percent == nil { return L("已过期","Expired") }
            return last.isEmpty ? L("待连接","Not ready") : L(last+" 更新","Updated "+last)
        }()
        HStack(spacing:19) {
            ZStack {
                Image(decorative:Lens.image(index,percent:row.percent),scale:3)
                    .resizable().interpolation(.high)
                    .shadow(color:tone.opacity(row.percent != nil ? 0.19:0.04),radius:12,y:4)
                if row.percent != nil {
                    Text(row.label).font(.system(size:row.label.count >= 4 ? 20:24,weight:.bold,design:.rounded))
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
                    Text(status)
                        .font(.system(size:11.5,weight:.regular)).monospacedDigit().foregroundStyle(busy ? tone:muted)
                    Button { store.refresh(true,only:index) } label: {
                        Image(systemName:"arrow.clockwise").frame(width:24,height:24).contentShape(Rectangle())
                    }.buttonStyle(.plain).foregroundStyle(tone).disabled(busy)
                        .accessibilityLabel(L("刷新 ","Refresh ")+row.name).help(L("仅刷新 ","Only refresh ")+row.name)
                }
                if row.cached == true {
                    Text(L("本次未连上，显示上次读数","Offline · Showing last known quota"))
                        .foregroundStyle(.orange).font(.system(size:12))
                } else if row.needsLogin == true {
                    Text(L("Claude Code 当前未登录","Signed out of Claude Code"))
                        .foregroundStyle(muted).font(.system(size:12))
                } else if row.setup != nil {
                    Text(row.setup == .missingClient ? L("未找到客户端 · 可选","Client not found · Optional") : L("首次使用 · 独立目录","First use · Dedicated folder"))
                        .foregroundStyle(muted).font(.system(size:12))
                } else if let account = row.account, !hideAccount {
                    Text(account).foregroundStyle(muted).font(.system(size:12)).lineLimit(1).privacySensitive()
                } else {
                    Text(busy && row.owner == nil ? L("核对当前账号…","Checking account…") : (row.owner == nil ? L("暂未取得用量","Usage unavailable") : L("当前登录账号","Signed in")))
                        .foregroundStyle(muted).font(.system(size:12))
                }
                if windows.count == 1 && !store.showTrends {
                    Spacer(minLength:4)
                    Text(row.hasMissingWindow ? L("另一周期待核验","Another window is unavailable") : L("当前仅返回一个额度周期","One quota window reported"))
                        .font(.system(size:11.5)).foregroundStyle(muted)
                }
                Spacer(minLength:6)
                if store.showTrends && row.percent != nil {
                    Trend(store:store, reading:row, tone:tone)
                } else if !windows.isEmpty {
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
                    if row.needsLogin == true && index == 1 {
                        VStack(alignment:.leading,spacing:3) {
                            Button {
                                let board = NSPasteboard.general
                                board.clearContents()
                                copied = board.setString("claude auth login --claudeai", forType:.string)
                            } label: {
                                Label(copied ? L("已复制，粘贴到终端运行","Copied · Run in Terminal") : L("复制终端登录命令","Copy login command"),systemImage:copied ? "checkmark" : "doc.on.doc")
                            }.foregroundStyle(mint).buttonStyle(.plain).font(.system(size:12,weight:.semibold))
                            Text(row.note).font(.system(size:11.5)).foregroundStyle(pearl).lineLimit(1).minimumScaleFactor(0.83)
                        }.frame(height:38,alignment:.center)
                    } else if row.setup == .reviewFolder {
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
            }.frame(height:99)
        }.padding(.leading,17).padding(.trailing,16).frame(height:125)
        .background(LinearGradient(colors:[tone.opacity(0.105),.white.opacity(0.041),.white.opacity(0.026)],startPoint:.leading,endPoint:.trailing),in:RoundedRectangle(cornerRadius:21,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:21,style:.continuous).strokeBorder(LinearGradient(colors:[tone.opacity(0.24),.white.opacity(0.075)],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:0.85))
    }
}

struct Details: View {
    @ObservedObject var store: Store
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:9) {
                VStack(alignment:.leading,spacing:4) {
                    Text(store.preferences ? L("偏好设置","Settings") : L("潮汐额度","TideQuota")).font(.system(size:24,weight:.bold))
                    Text(store.preferences ? "TideQuota   /   "+Store.version :
                         store.showTrends ? L("最近 24 小时 · 各时点最低余量","Last 24 hours · Lowest remaining quota") :
                            L("剩余额度  ·  水球显示各周期中的较低值","Lowest remaining quota per service"))
                        .font(.system(size:12)).foregroundStyle(muted).lineLimit(1).minimumScaleFactor(0.88)
                }
                Spacer(minLength:3)
                if !store.preferences {
                    Button { store.showTrends.toggle() } label: {
                        Image(systemName:store.showTrends ? "list.bullet" : "chart.xyaxis.line")
                    }.buttonStyle(TinyButton(size:32)).help(store.showTrends ? L("各周期额度","Quota windows") : L("24 小时趋势","24-hour trends"))
                        .accessibilityLabel(store.showTrends ? L("返回额度","Show quotas"):L("查看趋势","Show trends"))
                    Button { store.refresh(true) } label: {
                        HStack(spacing:5) {
                            Image(systemName:store.busy ? "ellipsis":"arrow.clockwise").fontWeight(.semibold)
                            Text(store.busy ? L("刷新中","Syncing") : L("全部刷新","Refresh all")).fontWeight(.semibold)
                        }.font(.system(size:12.5)).frame(width:99,height:32)
                            .foregroundStyle(Color(red:0.02,green:0.15,blue:0.18))
                            .background(LinearGradient(colors:[mint,Color(red:0.49,green:0.84,blue:1)],startPoint:.topLeading,endPoint:.bottomTrailing),in:Capsule())
                            .contentShape(Capsule())
                    }.buttonStyle(.plain).disabled(store.busy).keyboardShortcut("r")
                }
                Button { store.preferences.toggle(); store.inspectSettings() } label: {
                    Image(systemName:store.preferences ? "chevron.backward" : "gearshape")
                }.buttonStyle(TinyButton(size:32)).accessibilityLabel(store.preferences ? L("返回","Back"):L("偏好设置","Settings"))
                Button { store.hideDetails() } label: { Image(systemName:"xmark") }
                    .buttonStyle(TinyButton(size:32)).accessibilityLabel(L("关闭","Close")).keyboardShortcut(.cancelAction)
            }.padding(.horizontal,4).frame(height:80)
            if store.preferences {
                Preferences(store:store).frame(height:395)
            } else {
                VStack(spacing:10) { ForEach(0..<3,id:\.self) { ProviderRow(store:store,index:$0) } }
            }
            HStack(spacing:7) {
                if store.failed {
                    Image(systemName:"exclamationmark.triangle").foregroundStyle(.orange)
                    Text(L("本机摘要写入失败，组件可能未更新。","Could not save widget data."))
                } else if let offer = store.offer, !store.preferences {
                    UpdateButton(store:store,version:offer.version)
                    if store.updatePhase == .failed { Text(L("安装未完成","Install incomplete")) }
                } else {
                    Image(systemName:store.configured == true ? "checkmark.circle" : "rectangle.righthalf.inset.filled").foregroundStyle(mint)
                    Text(store.configured == true ? L("已添加小组件","Widget added") : L("通知中心 → 编辑小组件 → 潮汐额度","Notification Center → Edit Widgets → TideQuota"))
                }
                Spacer()
                Button(L("退出应用","Quit")) { NSApplication.shared.terminate(nil) }.buttonStyle(.plain)
                    .keyboardShortcut("q").disabled(store.updatePhase.installing).help(L("退出后暂停后台更新","Quitting pauses background updates"))
            }.font(.system(size:12)).foregroundStyle(muted).frame(height:47).padding(.horizontal,5)
        }.padding(.horizontal,19).frame(width:524)
            .background(Water()).clipShape(RoundedRectangle(cornerRadius:27,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:27,style:.continuous).strokeBorder(.white.opacity(0.16)))
            .foregroundStyle(pearl).environment(\.colorScheme,.dark).preferredColorScheme(.dark)
    }
}

private struct Trend: View {
    @ObservedObject var store: Store
    let reading: Reading
    let tone: Color
    var body: some View {
        let now = Date()
        let points = store.insights.trend(reading,at:now)
        let caption = summary(points,now:now)
        VStack(alignment:.leading,spacing:4) {
            if points.count > 1 {
                Canvas { context,size in
                    let start = points[0].date
                    let duration = max(1,points.last!.date.timeIntervalSince(start))
                    var path = Path()
                    var previous: Date?
                    for p in points {
                        let x = size.width*p.date.timeIntervalSince(start)/duration
                        let y = 1+(size.height-2)*(1-p.remaining/100)
                        let v = CGPoint(x:x,y:y)
                        if let previous, p.date.timeIntervalSince(previous) < 1800 { path.addLine(to:v) }
                        else { path.move(to:v) }
                        previous = p.date
                        context.fill(Path(ellipseIn:CGRect(x:x-1.5,y:y-1.5,width:3,height:3)),with:.color(tone))
                    }
                    context.stroke(path,with:.color(tone),style:StrokeStyle(lineWidth:1.7,lineCap:.round,lineJoin:.round))
                }.frame(height:24).background(tone.opacity(0.05),in:RoundedRectangle(cornerRadius:4))
            }
            Text(caption).font(.system(size:11.5)).foregroundStyle(muted).lineLimit(2).minimumScaleFactor(0.86)
        }.accessibilityElement(children:.combine)
    }
    private func summary(_ points:[QuotaPoint],now:Date) -> String {
        if let time = store.insights.forecast(reading,at:now),let window = store.insights.forecastWindow(reading,at:now) {
            return L("按近期速度，\(window.shortTitle)额度可能在 \(time.localStamp(now)) 用尽","At this pace, \(window.shortTitle) may run out by \(time.localStamp(now))")
        }
        guard points.count > 1,let first = points.first,let last = points.last else {
            return L("正在积累读数，多次刷新后显示趋势。","Gathering samples. Trends appear after multiple readings.")
        }
        return first.date.localStamp(now)+" – "+last.date.localStamp(now)+"   ·   "+L("最低余量变化","Lowest remaining quota")
    }
}
