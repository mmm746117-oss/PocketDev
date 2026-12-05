import SwiftUI

struct RemoteRunView:View {
    let path:String
    let source:String
    @Environment(\.dismiss) private var dismiss
    @State private var endpoint=""
    @State private var token=""
    @State private var operation=RemoteRunProtocol.Operation.compile
    @State private var consent=false
    @State private var busy=false
    @State private var output=""
    @State private var task:Task<Void,Never>?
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
                    Toggle("Authorize this source upload and remote job",isOn:$consent)
                    Button("Submit job") { submit() }.disabled(!consent || language==nil)
                    Text("One source file, no other files or custom commands. Host runs trusted code with limited resources, not a sandbox. Cancelling the request does not guarantee remote cancellation.").font(.caption).foregroundStyle(.secondary)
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
    private func submit() {
        guard let language else { return }
        let url=endpoint,key=token,mode=operation
        busy=true;consent=false;output=""
        task=Task { @MainActor in
            defer { busy=false }
            do {
                let body=try RemoteRunProtocol.body(language:language,operation:mode,source:source)
                let result=try await RemoteRunClient().run(endpoint:url,token:key,body:body)
                try Task.checkCancellation()
                output="\(result.status) · \(result.milliseconds) ms\n"+result.output
            } catch is CancellationError { output="Request cancelled. Host job may continue until its limit." }
            catch { output="Remote request failed. Check connection, TLS, token and toolchain. No local files changed." }
        }
    }
}
