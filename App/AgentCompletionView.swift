import SwiftUI

struct AgentCompletionRequest:Identifiable {
    let id=UUID()
    let file:URL
    let source:String
    let cursor:Int
    let context:AgentCompletion.Context
}

struct AgentCompletionView:View {
    let context:AgentCompletion.Context
    let apply:(String)->Bool
    @Environment(\.dismiss) private var dismiss
    @AppStorage("chatProvider") private var provider=AgentProtocol.Provider.compatible
    @AppStorage("chatEndpoint") private var endpoint=AgentProtocol.Provider.compatible.defaultEndpoint
    @AppStorage("chatModel") private var model=""
    @AppStorage("chatStreaming") private var streaming=true
    @State private var key=""
    @State private var authorized=false
    @State private var busy=false
    @State private var suggestion:String?
    @State private var status=""
    @State private var task:Task<Void,Never>?
    @State private var received=0
    @State private var usage: AgentProtocol.Usage?
    @State private var budget=1024
    var body:some View{
        NavigationStack{
            Form{
                Section("Configured model"){
                    Text(provider.rawValue)
                    Text(endpoint).font(.caption).textSelection(.enabled)
                    Text(model.isEmpty ? "Configure a model in AI Chat settings first.":model).font(.caption)
                    SecureField("Session API key",text:$key).autocorrectionDisabled().textInputAutocapitalization(.never)
                    Button("Load saved key"){
                        do{key=try AgentKeychain.load(provider:provider,endpoint:endpoint) ?? "";status=key.isEmpty ? "No saved key.":"Key loaded."}catch{status=error.localizedDescription}
                    }
                    Picker("Output token budget",selection:$budget){ForEach([512,1024,2048,4096],id:\.self){Text(String($0)).tag($0)}}
                }.disabled(busy)
                Section("Exact outgoing context"){
                    Text(context.path).font(.caption.monospaced())
                    DisclosureGroup("Before cursor · \(context.before.utf8.count) bytes"){
                        Text(context.before).font(.caption.monospaced()).textSelection(.enabled)
                    }
                    DisclosureGroup("After cursor · \(context.after.utf8.count) bytes"){
                        Text(context.after).font(.caption.monospaced()).textSelection(.enabled)
                    }
                    Text("Only these surrounding code excerpts are sent. No history or other files. Review for sensitive information first.").font(.caption)
                    Toggle("Authorize this request",isOn:$authorized)
                    Button("Generate code suggestion"){run()}.disabled(!authorized || key.isEmpty || model.isEmpty || busy)
                }.disabled(busy)
                if busy{
                    ProgressView("Receiving suggestion (\(received) bytes)")
                    Button("Cancel",role:.cancel){task?.cancel()}
                }
                if let suggestion{
                    Section("Suggested insertion"){
                        Text(suggestion.isEmpty ? "(No insertion suggested)":suggestion).font(.body.monospaced()).textSelection(.enabled)
                        Button("Insert at captured cursor"){
                            if apply(suggestion){dismiss()}else{status="The file or cursor changed. Open completion again.";self.suggestion=nil}
                        }.disabled(suggestion.isEmpty || busy)
                        Button("Discard",role:.cancel){self.suggestion=nil}
                    }
                }
                if let usage { Text(usage.summary).font(.caption).foregroundStyle(.secondary) }
                if !status.isEmpty{Text(status).font(.caption).textSelection(.enabled)}
            }.navigationTitle("AI Code Completion")
            .toolbar{Button("Done"){task?.cancel();dismiss()}}
            .onChange(of:key){_,_ in invalidate()}
            .onChange(of:provider){_,_ in key="";invalidate()}
            .onChange(of:endpoint){_,_ in key="";invalidate()}
            .onChange(of:model){_,_ in invalidate()}
            .onChange(of:budget){_,_ in invalidate()}
            .onChange(of:streaming){_,_ in invalidate()}
            .onDisappear{task?.cancel();key=""}
        }
    }
    private func invalidate(){task?.cancel();authorized=false;suggestion=nil}
    private func run(){
        guard authorized,!busy else{return}
        let p=provider,url=endpoint,k=key,m=model,limit=budget,useStream=streaming
        authorized=false;busy=true;received=0;usage=nil;suggestion=nil;status=""
        task=Task{@MainActor in
            defer{busy=false}
            do{
                let payload=try AgentProtocol.payload(provider:p,endpoint:url,key:k,model:m,mode:.explain,prompt:"Suggest a code insertion at the cursor.",path:"",source:nil,maxTokens:limit,stream:useStream,completionContext:context)
                let completion = try await AgentHTTPClient().complete(payload) { received = $0.utf8.count }
                try Task.checkCancellation()
                guard provider==p,endpoint==url,model==m,key==k else{throw CancellationError()}
                usage = completion.usage
                suggestion=try AgentCompletion.parse(completion.text)
            }catch{status=Task.isCancelled ? "Cancelled.":error.localizedDescription}
        }
    }
}
