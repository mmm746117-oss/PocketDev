import SwiftUI

/// Attach immutable, explicitly reviewed saved snapshots. Never implicitly scan/upload a project.
struct ChatAttachmentsView:View {
    let root:URL
    let paths:[String]
    let activePath:String?
    let activeSource:String?
    @Binding var snapshots:[AgentContext.Snapshot]
    @Environment(\.dismiss) private var dismiss
    @State private var query=""
    @State private var preview:AgentContext.Snapshot?
    @State private var status=""
    @State private var busy=false
    private var candidates:[String]{
        Array(paths.lazy.filter{AgentContext.validPath($0) && $0.lowercased() != activePath?.lowercased() && (query.isEmpty || $0.localizedCaseInsensitiveContains(query))}.prefix(300))
    }
    var body:some View{
        NavigationStack{
            Form{
                Section("Attached snapshots"){
                    Text("\(snapshots.count) / \(AgentContext.maxFiles) files · \(snapshots.reduce(0){$0+$1.text.utf8.count}) bytes").font(.caption)
                    ForEach(snapshots){file in
                        DisclosureGroup(file.path){
                            Text(file.text).font(.caption.monospaced()).textSelection(.enabled)
                            Button("Remove",role:.destructive){snapshots.removeAll{$0.path==file.path}}
                        }
                    }
                    Button("Remove all",role:.destructive){snapshots=[]}.disabled(snapshots.isEmpty || busy)
                }
                if let preview{
                    Section("Review before attaching"){
                        Text(preview.path).font(.caption)
                        Text(preview.text).font(.caption.monospaced()).textSelection(.enabled)
                        Button("Attach reviewed snapshot"){attach(preview)}
                        Button("Discard preview"){self.preview=nil}
                    }.disabled(busy)
                }
                Section("Find project files"){
                    TextField("Filter file paths",text:$query).autocorrectionDisabled().textInputAutocapitalization(.never)
                    ForEach(candidates,id:\.self){path in
                        Button(path){read(path)}.disabled(busy || snapshots.contains{$0.path==path})
                    }
                }
                if busy{ProgressView()}
                if !status.isEmpty{Text(status).font(.caption)}
                Text("Saved file contents only. Attachments are read-only for the chat edit mode. Review each snapshot; filename filtering is not a secret scanner. They are sent only when you authorize the request.").font(.caption)
            }.navigationTitle("Project Context").toolbar{Button("Done"){dismiss()}}
        }
    }
    private func read(_ path:String){
        busy=true;status="";preview=nil
        let base=root
        Task{@MainActor in
            defer{busy=false}
            do{preview=try await Task.detached(priority:.utility){try AgentContext.read(root:base,path:path)}.value}
            catch{status=error.localizedDescription}
        }
    }
    private func attach(_ snapshot:AgentContext.Snapshot){
        do{
            let next=snapshots+[snapshot]
            try AgentContext.validate(next,activePath:activePath ?? "",activeSource:activeSource)
            snapshots=next;preview=nil;status=""
        }catch{status=error.localizedDescription}
    }
}
