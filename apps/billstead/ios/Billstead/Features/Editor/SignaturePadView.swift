import SwiftUI

struct SignaturePadView: View {
    @Binding var strokes: [[CGPoint]]
    @State private var current: [CGPoint] = []
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            VStack(spacing:24) {
                GeometryReader { geometry in
                    Canvas { context, size in
                        for stroke in strokes + [current] {
                            func point(_ p: CGPoint) -> CGPoint { CGPoint(x:p.x * size.width,y:p.y * size.height) }
                            guard var last = stroke.first else { continue }
                            var path = Path()
                            path.move(to:point(last))
                            for p in stroke.dropFirst() {
                                path.addQuadCurve(to:point(CGPoint(x:(last.x+p.x)/2,y:(last.y+p.y)/2)),control:point(last))
                                last = p
                            }
                            path.addLine(to:point(last))
                            context.stroke(path,with:.color(Theme.ink),style:StrokeStyle(lineWidth:2,lineCap:.round))
                        }
                    }
                    .background(Theme.surface).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance:0).onChanged { event in
                        let p = event.location
                        current.append(CGPoint(x:max(0,min(1,p.x/geometry.size.width)),y:max(0,min(1,p.y/geometry.size.height))))
                    }.onEnded { _ in
                        if current.count > 1 { strokes.append(current) }
                        current = []
                    })
                }.aspectRatio(2.2,contentMode:.fit).clipShape(RoundedRectangle(cornerRadius:Theme.control))
                HStack {
                    Button(tr("Clear"),role:.destructive) { strokes = [] }
                    Spacer()
                    Button(tr("Undo")) { _ = strokes.popLast() }.disabled(strokes.isEmpty)
                }
            }.padding().navigationTitle(tr("Signature")).background(Theme.canvas)
                .toolbar { Button(tr("Done")) { dismiss() } }
        }.presentationDetents([.medium,.large])
    }
}
