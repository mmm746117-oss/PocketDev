import SwiftUI
import UIKit

/// Only the minimap subscribes to viewport changes. Native scrolling does not invalidate the workspace.
final class EditorOverviewViewport: ObservableObject {
    struct Sample:Equatable {
        let path:String
        let metrics:EditorOverview.Viewport
    }
    @Published private(set) var sample:Sample?
    private weak var scrollView:UIScrollView?
    private var path=""
    private var pending:Sample?
    private var scheduled=false

    func report(_ view:UIScrollView,path:String) {
        guard view.window != nil, !path.isEmpty else{return}
        scrollView=view;self.path=path
        let inset=view.adjustedContentInset
        let metrics=EditorOverview.Viewport(offset:Double(view.contentOffset.y+inset.top),
            content:Double(view.contentSize.height+inset.top+inset.bottom),visible:Double(view.bounds.height))
        pending=Sample(path:path,metrics:metrics)
        guard !scheduled else{return}
        scheduled=true
        DispatchQueue.main.async { [weak self] in
            guard let self else{return}
            self.scheduled=false
            if self.sample != self.pending { self.sample=self.pending }
        }
    }

    func seek(_ progress:Double,path:String) {
        guard progress.isFinite,self.path==path,let view=scrollView,view.window != nil else{return}
        let inset=view.adjustedContentInset
        let extent=max(0,view.contentSize.height+inset.top+inset.bottom-view.bounds.height)
        let y=CGFloat(max(0,min(1,progress)))*extent-inset.top
        guard abs(view.contentOffset.y-y)>0.5 else{return}
        view.setContentOffset(CGPoint(x:view.contentOffset.x,y:y),animated:false)
        report(view,path:path)
    }
}

struct EditorOverviewView:View {
    let source:String
    let path:String
    @ObservedObject var viewport:EditorOverviewViewport
    @State private var map:EditorOverview.Map?
    @State private var dragAnchor:Double?

    private var metrics:EditorOverview.Viewport {
        if let sample=viewport.sample,sample.path==path{return sample.metrics}
        return .init(offset:0,content:1,visible:1)
    }

    var body:some View {
        GeometryReader { geometry in
            if let map {
                let height=min(max(1,geometry.size.height),max(1,CGFloat(map.lineCount)*2.5))
                let marker=min(height,max(4,height*CGFloat(metrics.visibleFraction)))
                let top=CGFloat(metrics.progress)*max(0,height-marker)
                ZStack(alignment:.top) {
                    OverviewInk(map:map).equatable()
                    Rectangle().fill(Color.accentColor.opacity(0.18))
                        .overlay(Rectangle().strokeBorder(Color.accentColor.opacity(0.6),lineWidth:1))
                        .frame(height:marker)
                        .offset(y:top)
                        .allowsHitTesting(false)
                }
                .frame(height:height)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance:0)
                    .onChanged { value in
                        if dragAnchor==nil {
                            let y=value.startLocation.y
                            dragAnchor=Double(y>=top && y<=top+marker ? y-top:marker/2)
                        }
                        viewport.seek(EditorOverview.Viewport.seek(y:Double(value.location.y),height:Double(height),
                            marker:Double(marker),anchor:dragAnchor ?? Double(marker/2)),path:path)
                    }
                    .onEnded { _ in dragAnchor=nil })
                .frame(maxHeight:.infinity,alignment:.top)
            }
        }
        .frame(width:40)
        .background(.bar)
        .accessibilityLabel("Code overview")
        .accessibilityIdentifier("editor.minimap")
        .accessibilityValue("\(Int(metrics.progress*100)) percent scrolled")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:viewport.seek(metrics.progress+0.1,path:path)
            case .decrement:viewport.seek(metrics.progress-0.1,path:path)
            @unknown default:break
            }
        }
        .task(id:source) {
            do {
                try await Task.sleep(for:.milliseconds(150))
                let snapshot=source
                let worker=Task.detached(priority:.utility){try EditorOverview.build(snapshot)}
                let result=try await withTaskCancellationHandler{try await worker.value}onCancel:{worker.cancel()}
                try Task.checkCancellation()
                map=result
            }catch{}
        }
    }
}

private struct OverviewInk:View,Equatable {
    let map:EditorOverview.Map
    var body:some View {
        Canvas(rendersAsynchronously:true){context,size in
            let height=max(1,size.height-2),width=max(1,size.width-8)
            var ink=Path()
            for row in map.rows where row.width>0 {
                let y=1+CGFloat(row.line-1)/CGFloat(max(1,map.lineCount-1))*height
                let x=4+CGFloat(row.indent)/160*width
                let length=max(1,min(width-CGFloat(row.indent)/160*width,CGFloat(row.width)/160*width))
                ink.addRect(CGRect(x:x,y:min(size.height-1,y),width:length,height:1))
            }
            context.fill(ink,with:.color(.secondary.opacity(0.65)))
        }
    }
}
