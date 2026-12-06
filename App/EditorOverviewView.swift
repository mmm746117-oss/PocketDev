import SwiftUI

struct EditorOverviewView:View {
    let source:String
    let activeLine:Int
    let jump:(Int)->Void
    @State private var map:EditorOverview.Map?
    var body:some View {
        GeometryReader{geometry in
            Canvas{context,size in
                guard let map else{return}
                let height=max(1,size.height-4)
                let width=max(1,size.width-8)
                for row in map.rows where row.width>0 {
                    let y=2+CGFloat(row.line-1)/CGFloat(max(1,map.lineCount-1))*height
                    let x=4+CGFloat(row.indent)/160*width
                    let length=max(1,min(width-CGFloat(row.indent)/160*width,CGFloat(row.width)/160*width))
                    context.fill(Path(CGRect(x:x,y:min(size.height-1,y),width:length,height:1)),with:.color(.secondary.opacity(0.65)))
                }
                let marker=2+CGFloat(max(0,min(activeLine-1,map.lineCount-1)))/CGFloat(max(1,map.lineCount-1))*height
                context.fill(Path(CGRect(x:0,y:max(0,min(size.height-4,marker-2)),width:size.width,height:4)),with:.color(.accentColor.opacity(0.6)))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onEnded{value in
                if let map {jump(map.line(at:Double(value.location.y/max(1,geometry.size.height))))}
            })
        }.frame(width:54).background(.bar)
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
            map=nil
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
