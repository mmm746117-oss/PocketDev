import SwiftUI

struct WorkspaceReplaceView: View {
    let root:URL
    let apply:(WorkspaceReplace.Plan,Set<String>) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query=""
    @State private var replacement=""
    @State private var options=EditorFind.Options()
    @State private var plan:WorkspaceReplace.Plan?
    @State private var selected:Set<String>=[]
    @State private var busy=false
    @State private var applying=false
    @State private var confirm=false
    @State private var status=""
    @State private var task:Task<Void,Never>?
    var body:some View {
        NavigationStack {
            Form {
                Section("Workspace replacement"){
                    TextField("Find",text:$query).autocorrectionDisabled().textInputAutocapitalization(.never)
                    TextField("Replace with",text:$replacement).autocorrectionDisabled().textInputAutocapitalization(.never)
                    Toggle("Match case",isOn:$options.caseSensitive)
                    Toggle("Whole word",isOn:$options.wholeWord)
                    Toggle("Regular expression",isOn:$options.regex)
                    Button("Prepare changes"){prepare()}.disabled(query.isEmpty || busy)
                    Text("Saved, visible UTF-8 files only. Hidden, generated, symbolic-link, binary and oversized entries are excluded. Up to 32 changed files, 256 KiB per file and 2,000 matches. Review each file before selecting it.").font(.caption)
                }.disabled(busy || applying)
                if busy{ProgressView("Scanning workspace…");Button("Cancel",role:.cancel){task?.cancel()}}
                if applying{ProgressView("Applying and verifying files…")}
                if !status.isEmpty{Text(status).font(.caption).textSelection(.enabled)}
                if let plan {
                    Section("Review \(plan.changes.count) files"){
                        Text("\(plan.scanned) text files scanned · \(plan.skipped) encountered entries skipped").font(.caption)
                        if plan.limited {
                            Text("Scan or change limit reached. Narrow the query; incomplete plans cannot be applied.").foregroundStyle(.orange)
                        }
                        ForEach(plan.changes){change in
                            DisclosureGroup(change.path+" · "+String(change.count)+" matches"){
                                Text(AgentProtocol.preview(before:change.before,after:change.after)).font(.caption.monospaced()).textSelection(.enabled)
                                DisclosureGroup("Original file"){Text(change.before).font(.caption.monospaced()).textSelection(.enabled)}
                                DisclosureGroup("Replacement file"){Text(change.after).font(.caption.monospaced()).textSelection(.enabled)}
                                Toggle("Apply this file",isOn:Binding(get:{selected.contains(change.path)},set:{if $0{selected.insert(change.path)}else{selected.remove(change.path)}}))
                                    .disabled(plan.limited || applying)
                            }
                        }
                        Button("Apply \(selected.count) selected files"){confirm=true}.disabled(plan.limited || selected.isEmpty || applying || busy)
                        Text("Each file is checked against the reviewed snapshot. Failed writes are rolled back where safe. This is not a crash-atomic multi-file transaction.").font(.caption)
                    }.disabled(applying)
                }
            }.navigationTitle("Replace in Workspace")
            .toolbar{Button("Done"){task?.cancel();dismiss()}.disabled(applying)}
            .interactiveDismissDisabled(applying)
            .onChange(of:query){_,_ in clear()}
            .onChange(of:replacement){_,_ in clear()}
            .onChange(of:options){_,_ in clear()}
            .onDisappear{if !applying{task?.cancel()}}
            .confirmationDialog("Apply selected replacements?",isPresented:$confirm,titleVisibility:.visible){
                Button("Apply \(selected.count) files",role:.destructive){perform()}
                Button("Cancel",role:.cancel){}
            }message:{Text("This writes the reviewed replacements directly to the selected saved workspace files.")}
        }
    }
    private func clear(){plan=nil;selected=[];status=""}
    private func prepare(){
        clear();busy=true
        let base=root,q=query,opts=options,value=replacement
        task=Task{@MainActor in
            defer{busy=false}
            let work=Task.detached(priority:.userInitiated){try WorkspaceReplace.prepare(root:base,query:q,options:opts,replacement:value)}
            do{
                let result=try await withTaskCancellationHandler{try await work.value}onCancel:{work.cancel()}
                try Task.checkCancellation()
                plan=result;status=result.changes.isEmpty ? "No changes found in scanned files.":"Review and select individual files."
            }catch{status=Task.isCancelled ? "Scan cancelled.":error.localizedDescription}
        }
    }
    private func perform(){
        guard let plan,!plan.limited,!selected.isEmpty,!applying else{return}
        let paths=selected
        applying=true
        Task{@MainActor in
            defer{applying=false}
            do{try await apply(plan,paths);dismiss()}
            catch{status=error.localizedDescription}
        }
    }
}
