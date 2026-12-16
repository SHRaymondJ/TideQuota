import SwiftUI

let tones: [Color] = [Color(red:0.24,green:0.95,blue:0.92), Color(red:1,green:0.65,blue:0.39), Color(red:0.61,green:0.69,blue:1)]

struct OceanGlass: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red:0.041,green:0.16,blue:0.23),Color(red:0.008,green:0.061,blue:0.106),Color(red:0.035,green:0.136,blue:0.21)],startPoint:.topLeading,endPoint:.bottomTrailing)
            RadialGradient(colors: [.cyan.opacity(0.20), .clear],center: .init(x:0.03,y:-0.2),startRadius:0,endRadius:135)
            RadialGradient(colors: [.blue.opacity(0.15), .clear],center: .init(x:0.87,y:0.04),startRadius:0,endRadius:112)
            RadialGradient(colors: [.cyan.opacity(0.26), .clear],center: .init(x:0.87,y:1.24),startRadius:0,endRadius:93)
        }
    }
}

struct TideCard: View {
    let snapshot: Snapshot
    let now: Date
    var demo = false
    var refresh: (() -> Void)? = nil
    private var active: Bool { (0..<3).contains { snapshot.isPending($0,at:now) } }
    private var header: String {
        if demo { return L("示例","Preview") }
        let n = (0..<3).filter { snapshot.isPending($0,at:now) }.count
        if n > 0 { return L("同步中  \(3-n)/3","Syncing \(3-n)/3") }
        let dates = snapshot.rows.filter { $0.percent != nil }.compactMap(\.observed)
        guard let latest = dates.max() else { return L("点按查看原因","Tap for details") }
        if dates.count < 3 { return L("已更新 \(dates.count)/3","\(dates.count)/3 updated") }
        if let first = dates.min(), now.timeIntervalSince(first) > 600 { return L("部分数据较早","Older readings") }
        return L("\(latest.localStamp(now)) 更新","\(latest.localStamp(now))")
    }

    @ViewBuilder private func badge(_ scale:CGFloat) -> some View {
        HStack(spacing:5*scale) {
            Image(systemName:active ? "ellipsis" : "arrow.clockwise")
                .font(.system(size:11*scale,weight:.bold))
            Text(active ? L("同步","Busy") : L("刷新","Sync")).font(.system(size:11.5*scale,weight:.semibold))
        }.frame(width:58*scale,height:24*scale)
            .foregroundStyle(Color(red:0.70,green:0.99,blue:1))
            .background(.cyan.opacity(active ? 0.23 : 0.12),in:Capsule())
            .overlay(Capsule().strokeBorder(.cyan.opacity(0.27),lineWidth:0.7))
            .frame(width:66*scale,height:34*scale).contentShape(Rectangle())
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let s = min(w/344, h/164)
            let diameter = min(89*s, w*0.271)
            let outer = w*0.052
            let items = snapshot.rows
            ZStack {
                HStack(spacing:0) {
                    Text(L("剩余额度","Quota left")).font(.system(size:15*s,weight:.semibold))
                    Spacer()
                    Text(header).font(.system(size:11*s,weight:.medium)).monospacedDigit()
                        .foregroundStyle(.white.opacity(0.73)).lineLimit(1)
                    #if WIDGET
                    Button(intent:RefreshQuotaIntent()) { badge(s) }
                        .buttonStyle(.plain).accessibilityLabel(L("原地刷新额度","Refresh in place"))
                    #else
                    if let refresh {
                        Button(action:refresh) { badge(s) }.buttonStyle(.plain)
                            .accessibilityLabel(L("刷新额度","Refresh quotas")).disabled(active)
                    } else if demo { badge(s) }
                    #endif
                }.padding(.horizontal,outer).position(x:w/2,y:22*s)
                ForEach(0..<3, id:\.self) { k in
                    let r = items[k]
                    let loading = !demo && snapshot.isPending(k,at:now)
                    let value = demo ? [79,42,65][k] : r.percent
                    let x = w*0.5+CGFloat(k-1)*w*0.307
                    let y = h*0.515
                    ZStack {
                        Image(decorative: Lens.image(k,percent:value), scale:3)
                            .resizable().interpolation(.high)
                            .shadow(color:tones[k].opacity(value == nil ? 0.04:0.18),radius:8*s,y:3*s)
                        Text(value.map { "\($0)%" } ?? (loading ? L("同步中","Syncing") : r.label))
                            .font(.system(size:(value == nil ? 14 : (value == 100 ? 21:24))*s,weight:.bold,design:.default))
                            .monospacedDigit().tracking(-0.6*s)
                            .shadow(color:.black.opacity(0.82),radius:2*s,y:1*s)
                            .foregroundStyle(.white.opacity(value == nil ? 0.74:1))
                            .offset(y:1*s)
                    }.frame(width:diameter,height:diameter).position(x:x,y:y)
                    Text(r.name)
                        .font(.system(size:13.4*s,weight:.semibold))
                        .lineLimit(1).minimumScaleFactor(0.84)
                        .frame(width:w*0.301)
                        .position(x:x,y:y+diameter/2+13*s)
                }
            }.frame(width:w,height:h).foregroundStyle(.white)
        }
    }
}

struct CardSurface: View {
    let snapshot: Snapshot
    let now: Date
    var demo = false
    var refresh: (() -> Void)? = nil
    var body: some View {
        TideCard(snapshot:snapshot,now:now,demo:demo,refresh:refresh)
            .background(OceanGlass())
            .clipShape(RoundedRectangle(cornerRadius:25,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:25,style:.continuous).strokeBorder(LinearGradient(colors:[.white.opacity(0.84),.cyan.opacity(0.19),.white.opacity(0.26),.cyan.opacity(0.52)],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:0.8))
    }
}
