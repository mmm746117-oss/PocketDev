import SwiftUI

struct ProjectAgentView:View {
    let root:URL
    let paths:[String]
    let apply:(AgentProjectPlan.Plan,[AgentContext.Snapshot],[String],Set<String>) async throws->Void
    let applyFileOperation: (AgentFileOperation.Action, AgentContext.Snapshot) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("chatProvider") private var provider=AgentProtocol.Provider.compatible
    @AppStorage("chatEndpoint") private var endpoint=AgentProtocol.Provider.compatible.defaultEndpoint
    @AppStorage("chatModel") private var model=""
    @AppStorage("chatTokens") private var tokens=8192
    @AppStorage("chatStreaming") private var streaming=true
    @State private var key=""
    @State private var prompt=""
    @State private var newPaths=""
    @State private var files:[AgentContext.Snapshot]=[]
    @State private var showFiles=false
    @State private var authorized=false
    @State private var plan:AgentProjectPlan.Plan?
    @State private var captured:[AgentContext.Snapshot]=[]
    @State private var destinations:[String]=[]
    @State private var selected:Set<String>=[]
    @State private var confirm=false
    @State private var busy=false
    @State private var applying=false
    @State private var status=""
    @State private var received=0
    @State private var usage: AgentProtocol.Usage?
    @State private var task:Task<Void,Never>?
    private var requestedPaths:[String]{newPaths.components(separatedBy:.newlines).filter{!$0.isEmpty}}
    var body:some View{
        NavigationStack{
            Form{
                Section("Provider"){
                    Picker("Provider",selection:$provider){ForEach(AgentProtocol.Provider.allCases,id:\.self){Text($0.rawValue).tag($0)}}
                    TextField("HTTPS endpoint",text:$endpoint).autocorrectionDisabled().textInputAutocapitalization(.never).disabled(provider != .compatible)
                    TextField("Model",text:$model).autocorrectionDisabled().textInputAutocapitalization(.never)
                    AgentModelPicker(provider: $provider, endpoint: $endpoint, key: $key, model: $model)
                    SecureField("API key",text:$key).autocorrectionDisabled().textInputAutocapitalization(.never)
                    Button("Load saved key"){
                        do{key=try AgentKeychain.load(provider:provider,endpoint:endpoint) ?? "";status=key.isEmpty ? "No saved key.":"Key loaded."}catch{status=error.localizedDescription}
                    }
                    Picker("Output tokens",selection:$tokens){ForEach([2048,4096,8192,16384,32768],id:\.self){Text(String($0)).tag($0)}}
                }.disabled(busy || applying)
                Section("Authorized files"){
                    Button("Review existing files (\(files.count))"){showFiles=true}
                    reviewedFileRows
                    Text("New files — one exact relative path per line. Parent folders must already exist.").font(.caption)
                    TextEditor(text:$newPaths).font(.body.monospaced()).frame(minHeight:75)
                    Text("Up to eight total targets; six existing and six new maximum. Existing attachments may be modified only after review. No automatic file upload or execution.").font(.caption)
                    TextEditor(text:$prompt).frame(minHeight:100)
                    Toggle("Authorize sending these snapshots and paths",isOn:$authorized)
                    Button("Propose project changes"){run()}.disabled(!authorized || key.isEmpty || model.isEmpty || prompt.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }.disabled(busy || applying)
                if busy{ProgressView("Receiving proposal (\(received) bytes)");Button("Cancel",role:.cancel){task?.cancel()}}
                if applying{ProgressView("Writing reviewed files…")}
                if let usage { Text(usage.summary).font(.caption).foregroundStyle(.secondary) }
                if !status.isEmpty{Text(status).font(.caption).textSelection(.enabled)}
                if let plan{
                    Section("Review project proposal"){
                        Text(plan.explanation).textSelection(.enabled)
                        ForEach(plan.changes){change in
                            DisclosureGroup((destinations.contains(change.path) ? "Create ":"Edit ")+change.path){
                                if let old=captured.first(where:{$0.path==change.path}){
                                    Text(AgentDiff.preview(before:old.text,after:change.replacement)).font(.caption.monospaced()).textSelection(.enabled)
                                    DisclosureGroup("Original snapshot"){Text(old.text).font(.caption.monospaced()).textSelection(.enabled)}
                                }
                                Text(change.replacement.isEmpty ? "(empty file)":change.replacement).font(.caption.monospaced()).textSelection(.enabled)
                                Toggle("Reviewed; apply this file",isOn:Binding(get:{selected.contains(change.path)},set:{if $0{selected.insert(change.path)}else{selected.remove(change.path)}}))
                            }
                        }
                        Button("Apply \(selected.count) reviewed files"){confirm=true}.disabled(selected.isEmpty)
                        Text("Writes are checked against saved snapshots. New files never intentionally overwrite. Ordinary errors trigger best-effort rollback; not a crash-atomic transaction.").font(.caption)
                    }.disabled(busy || applying)
                }
            }.navigationTitle("Project Agent")
            .toolbar{Button("Done"){task?.cancel();dismiss()}.disabled(applying)}
            .interactiveDismissDisabled(applying)
            .sheet(isPresented:$showFiles){ChatAttachmentsView(root:root,paths:paths,activePath:nil,activeSource:nil,snapshots:$files,taskPrompt:prompt)}
            .confirmationDialog("Write selected project files?",isPresented:$confirm,titleVisibility:.visible){
                Button("Apply reviewed changes",role:.destructive){perform()}
                Button("Cancel",role:.cancel){}
            }
            .onChange(of:provider){_,v in endpoint=v.defaultEndpoint;key="";invalidate()}
            .onChange(of:endpoint){_,_ in key="";invalidate()}
            .onChange(of:model){_,_ in invalidate()}
            .onChange(of:key){_,_ in invalidate()}
            .onChange(of:tokens){_,_ in invalidate()}
            .onChange(of:streaming){_,_ in invalidate()}
            .onChange(of:prompt){_,_ in invalidate()}
            .onChange(of:newPaths){_,_ in invalidate()}
            .onChange(of:files){_,_ in invalidate()}
            .onDisappear{task?.cancel();key=""}
        }
    }
    private var reviewedFileRows: some View {
        ForEach(files) { snapshot in
            NavigationLink {
                AgentFileOperationView(snapshot: snapshot, apply: applyFileOperation) { dismiss() }
            } label: {
                Label(snapshot.path, systemImage: "doc")
                    .font(.caption.monospaced())
            }
            .accessibilityHint("Review, move, or recoverably remove this local file")
        }
    }

    private func invalidate(){task?.cancel();authorized=false;plan=nil;selected=[]}
    private func run(){
        guard authorized,!busy,!applying else{return}
        let base=root,refs=files,create=requestedPaths,q=prompt,p=provider,url=endpoint,k=key,m=model,t=tokens,useStream=streaming
        invalidate();busy=true;received=0;usage=nil;status=""
        task=Task{@MainActor in
            defer{busy=false}
            do{
                try await Task.detached(priority:.utility){try AgentProjectPlan.preflight(root:base,existing:refs,create:create)}.value
                try Task.checkCancellation()
                let payload=try AgentProtocol.payload(provider:p,endpoint:url,key:k,model:m,mode:.explain,prompt:q,path:"",source:nil,maxTokens:t,contextFiles:refs,stream:useStream,projectCreatePaths:create)
                let completion = try await AgentHTTPClient().complete(payload) { received = $0.utf8.count }
                try Task.checkCancellation()
                guard provider==p,endpoint==url,model==m,key==k,tokens==t,
                      useStream==streaming else{throw CancellationError()}
                usage = completion.usage
                let result=try AgentProjectPlan.parse(completion.text,existing:refs,create:create)
                captured=refs;destinations=create;plan=result
            }catch{status=Task.isCancelled ? "Cancelled.":error.localizedDescription}
        }
    }
    private func perform(){
        guard let plan,!applying,!busy,!selected.isEmpty else{return}
        let refs=captured,create=destinations,approved=selected
        applying=true
        Task{@MainActor in
            defer{applying=false}
            do{try await apply(plan,refs,create,approved);dismiss()}
            catch{status=error.localizedDescription}
        }
    }
}
