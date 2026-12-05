import SwiftUI

struct RemoteRunView:View {
    let path:String
    let source:String
    let root:URL
    let availablePaths:[String]
    @Environment(\.dismiss) private var dismiss
    @State private var endpoint=""
    @State private var token=""
    @State private var operation=RemoteRunProtocol.Operation.compile
    @State private var consent=false
    @State private var busy=false
    @State private var output=""
    @State private var task:Task<Void,Never>?
    @State private var projectMode=false
    @State private var references:[AgentContext.Snapshot]=[]
    @State private var chosen=""
    @State private var loading=false
    @State private var contextError=""
    private var language:RemoteRunProtocol.Language? { .detect(path) }
    var body:some View {
        NavigationStack {
            Form {
                Section("Private computer") {
                    TextField("https://your-host:8444/run",text:$endpoint).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onChange(of:endpoint){_,_ in token="";consent=false}
                    SecureField("Worker token (session only)",text:$token).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onChange(of:token){_,_ in consent=false}
                    Text("Use a trusted Linux/WSL computer, private LAN/VPN, and a TLS certificate trusted by iOS. Never expose the worker publicly.").font(.caption)
                }.disabled(busy)
                Section("Job") {
                    Text(path).font(.headline)
                    Text(language?.title ?? "Unsupported language")
                    Picker("Operation",selection:$operation) {
                        if language?.canCompile == true { Text("Compile only").tag(RemoteRunProtocol.Operation.compile) }
                        Text("Compile and run / execute").tag(RemoteRunProtocol.Operation.run)
                    }.onChange(of:operation){_,_ in consent=false}
                    DisclosureGroup("Source to send (\(source.utf8.count) bytes)") {
                        Text(source).font(.caption.monospaced()).textSelection(.enabled)
                    }
                    Toggle("Multi-file source bundle",isOn:$projectMode)
                        .onChange(of:projectMode){_,_ in consent=false}
                    if projectMode, let language {
                        Picker("Additional file",selection:$chosen) {
                            Text("Choose file").tag("")
                            ForEach(Array(availablePaths.lazy.filter{$0 != path && RemoteRunProtocol.validBundlePath($0,language:language)}.prefix(512)),id:\.self) { Text($0).tag($0) }
                        }
                        Button("Add snapshot"){ addFile() }.disabled(chosen.isEmpty || loading || references.count>=15)
                        ForEach(references){ file in
                            DisclosureGroup(file.path) {
                                Text(file.text).font(.caption.monospaced()).textSelection(.enabled)
                                Button("Remove",role:.destructive){references.removeAll{$0.path==file.path};consent=false}
                            }
                        }
                        Text("\(references.count+1)/16 files · \(references.reduce(source.utf8.count){$0+$1.text.utf8.count})/262144 bytes").font(.caption)
                        if loading { ProgressView() }
                        if !contextError.isEmpty { Text(contextError).font(.caption) }
                    }
                    Toggle("Authorize this source upload and remote job",isOn:$consent)
                    Button("Submit job") { submit() }.disabled(!consent || language==nil || loading)
                    Text("Only the displayed source snapshots are sent. Multi-file mode preserves relative paths; C/C++ compiles all selected translation units, Rust/Python/Node resolve local modules. No dependency installation or custom commands. Host runs trusted code with limited resources, not a sandbox. Cancelling the request does not guarantee remote cancellation.").font(.caption).foregroundStyle(.secondary)
                }.disabled(busy)
                if busy { Section { ProgressView("Remote job…"); Button("Cancel request",role:.cancel){task?.cancel()} } }
                if !output.isEmpty { Section("Job output") { Text(output).font(.caption.monospaced()).textSelection(.enabled) } }
            }
            .navigationTitle("Remote execution")
            .toolbar { Button("Done"){task?.cancel();dismiss()} }
            .onAppear { if language?.canCompile != true { operation = .run } }
            .onDisappear { task?.cancel();token="" }
        }
    }
    private func addFile() {
        guard let language, projectMode, !chosen.isEmpty, !references.contains(where:{$0.path==chosen}) else { return }
        let selected=chosen, base=root
        loading=true;consent=false;contextError=""
        Task { @MainActor in
            defer { loading=false;consent=false }
            do {
                let item=try await Task.detached(priority:.userInitiated){try AgentContext.read(root:base,path:selected)}.value
                let next=references+[item]
                _=try RemoteRunProtocol.projectBody(language:language,operation:.run,entry:path,files:[.init(path:path,text:source)]+next)
                references=next;chosen=""
            } catch { contextError="File rejected: "+error.localizedDescription }
        }
    }
    private func submit() {
        guard let language else { return }
        let url=endpoint,key=token,mode=operation
        let bundle=projectMode ? [AgentContext.Snapshot(path:path,text:source)]+references : nil
        busy=true;consent=false;output=""
        task=Task { @MainActor in
            defer { busy=false }
            do {
                let body:Data
                if let bundle { body=try RemoteRunProtocol.projectBody(language:language,operation:mode,entry:path,files:bundle) }
                else { body=try RemoteRunProtocol.body(language:language,operation:mode,source:source) }
                let result=try await RemoteRunClient().run(endpoint:url,token:key,body:body)
                try Task.checkCancellation()
                output="\(result.status) · \(result.milliseconds) ms\n"+result.output
            } catch is CancellationError { output="Request cancelled. Host job may continue until its limit." }
            catch { output="Remote request failed. Check connection, TLS, token and toolchain. No local files changed." }
        }
    }
}
