import SwiftUI

struct EditorOverviewView:View {
    let source:String
    let activeLine:Int
    let jump:(Int)->Void
    @State private var map:EditorOverview.Map?
    @GestureState private var dragFraction:Double?
    var body:some View {
        GeometryReader{geometry in
            ZStack(alignment:.top) {
                if let map {
                    OverviewInk(map:map).equatable()
                    let fraction = dragFraction ?? Double(max(0,min(activeLine-1,map.lineCount-1)))/Double(max(1,map.lineCount-1))
                    Rectangle().fill(Color.accentColor.opacity(0.6)).frame(height:3)
                        .offset(y:CGFloat(fraction)*max(0,geometry.size.height-3))
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0)
                .updating($dragFraction){ value,state,_ in
                    state = max(0,min(1,Double(value.location.y/max(1,geometry.size.height))))
                }
                .onEnded{value in
                    if let map {jump(map.line(at:Double(value.location.y/max(1,geometry.size.height))))}
                })
        }.frame(width:40).background(.bar)
        .accessibilityLabel("Code overview")
        .accessibilityValue("Line \(activeLine) of \(map?.lineCount ?? 1)")
        .accessibilityAdjustableAction{direction in
            guard let map else{return}
            let step=max(1,map.lineCount/20)
            switch direction{
            case .increment:jump(min(map.lineCount,activeLine+step))
            case .decrement:jump(max(1,activeLine-step))
            @unknown default:break
            }
        }
        .task(id:source){
            do{
                try await Task.sleep(for:.milliseconds(180))
                let snapshot=source
                let worker=Task.detached(priority:.utility){try EditorOverview.build(snapshot)}
                let result=try await withTaskCancellationHandler{try await worker.value}onCancel:{worker.cancel()}
                try Task.checkCancellation()
                map=result
            }catch{}
        }
    }
}

/// Static sampled ink is independent of the interactive marker. One batched path per redraw.
private struct OverviewInk:View, Equatable {
    let map:EditorOverview.Map
    var body:some View {
        Canvas(rendersAsynchronously:true){context,size in
            let height=max(1,size.height-4), width=max(1,size.width-8)
            var ink=Path()
            for row in map.rows where row.width>0 {
                let y=2+CGFloat(row.line-1)/CGFloat(max(1,map.lineCount-1))*height
                let x=4+CGFloat(row.indent)/160*width
                let length=max(1,min(width-CGFloat(row.indent)/160*width,CGFloat(row.width)/160*width))
                ink.addRect(CGRect(x:x,y:min(size.height-1,y),width:length,height:1))
            }
            context.fill(ink,with:.color(.secondary.opacity(0.65)))
        }
    }
}
