import SwiftUI
import AppKit

struct QuickLook: View {
    @ObservedObject var store: Store
    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Text(L("额度详情", "Usage details")).fontWeight(.semibold)
                Spacer()
                Text(L("点击水球打开", "Click an orb to open")).foregroundStyle(.secondary).font(.system(size:11))
            }
            ForEach(0..<3,id:\.self) { index in
                let r = store.value.rows[index].validated(at:Date())
                Divider()
                HStack {
                    Circle().fill(tones[index]).frame(width:7,height:7)
                    Text(r.name).fontWeight(.semibold)
                    if index == 2 { Text("Gemini").foregroundStyle(.secondary) }
                    Spacer()
                    Text((r.cached == true ? L("上次 ","Last "):"")+r.label).fontWeight(.semibold).foregroundStyle(tones[index])
                }
                let detail = (r.windows ?? []).map { window in
                    let reset = window.reset.map { " · " + $0.localStamp() } ?? ""
                    return window.shortTitle + "  " + window.label + reset
                }.joined(separator:"\n")
                Text(detail.isEmpty ? r.note : detail).font(.system(size:12)).foregroundStyle(.white.opacity(0.76)).fixedSize(horizontal:false,vertical:true)
            }
        }.padding(17).frame(width:310).foregroundStyle(.white)
            .background(OceanGlass())
            .clipShape(RoundedRectangle(cornerRadius:20,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:20,style:.continuous).strokeBorder(.white.opacity(0.21)))
            .environment(\.colorScheme,.dark)
    }
}

func placeNextToCard(_ win:NSWindow, card:NSWindow) {
    guard let bounds = card.screen?.visibleFrame else { return }
    let source = card.frame
    let w = win.frame.width, h = win.frame.height
    var x = source.midX - w/2, y = source.maxY+10
    if y+h > bounds.maxY {
        if source.minY-h-10 >= bounds.minY {
            y = source.minY-h-10
        } else {
            x = source.maxX+10+w <= bounds.maxX ? source.maxX+10 : source.minX-w-10
            y = source.midY-h/2
        }
    }
    win.setFrameOrigin(NSPoint(x:max(bounds.minX,min(x,bounds.maxX-w)),y:max(bounds.minY,min(y,bounds.maxY-h))))
}
