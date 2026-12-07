import SwiftUI

/// Docked chat: no autonomous actions; an exact snapshot is captured only at send.
struct WorkspaceChatView:View {
    let projectName:String
    @Binding var session:AgentChatArchive.Session
    let root:URL
    let availablePaths:[String]
    let path:String?
    let source:String?
    let apply:(String,String,String)->Bool
    let projectAgent: () -> Void
    let advanced:()->Void
    let close:()->Void
    @AppStorage("chatProvider") private var provider=AgentProtocol.Provider.compatible
    @AppStorage("chatEndpoint") private var endpoint=AgentProtocol.Provider.compatible.defaultEndpoint
    @AppStorage("chatModel") private var model=""
    @AppStorage("chatTokens") private var tokens=8192
    @AppStorage("chatStreaming") private var streaming=true
    @State private var partial=""
    @State private var usage:AgentProtocol.Usage?
    @State private var attachments:[AgentContext.Snapshot]=[]
    @State private var showAttachments=false
    @State private var key=""
    @State private var prompt=""
    @State private var deleteArchive=false
    @State private var confirmSaveArchive=false
    @State private var confirmRestoreArchive=false
    private var scope:AgentChatArchive.Scope{.init(provider:provider.rawValue,endpoint:endpoint,model:model)}
    private var turns:[AgentContext.Turn]{
        get{session.scope==scope ? session.turns:[]}
        nonmutating set{session=AgentChatArchive.Session(scope:scope,turns:newValue)}
    }
    @State private var includeHistory=false
    @State private var includeFile=false
    @State private var edit=false
    @State private var settings=false
    @State private var reviewContext=false
    @State private var contextPreview=""
    @State private var consent=false
    @State private var busy=false
    @State private var status=""
    @State private var task:Task<Void,Never>?
    @State private var proposal:AgentProtocol.Proposal?
    @State private var captured:AgentContext.Snapshot?
    @State private var reviewed=false
    var body: some View {
        chatLifecycle
            .confirmationDialog("Save this conversation locally?", isPresented: $confirmSaveArchive, titleVisibility: .visible) {
                Button("Save transcript") { archive(0) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Replaces this project's previous saved transcript. Includes completed questions and answers, which may contain code or sensitive information. API credentials, attachments and edit approvals are not separately saved.")
            }
            .confirmationDialog("Restore saved conversation?", isPresented: $confirmRestoreArchive, titleVisibility: .visible) {
                Button("Restore transcript") { archive(1) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Replaces the current conversation only if the saved provider, endpoint and model match.")
            }
            .confirmationDialog("Delete this project's saved conversation?", isPresented: $deleteArchive, titleVisibility: .visible) {
                Button("Delete local transcript", role: .destructive) { archive(2) }
                Button("Cancel", role: .cancel) {}
            }
            .sheet(isPresented: $settings) { providerSettings }
            .sheet(isPresented: $showAttachments) { attachmentPicker }
            .sheet(isPresented: $reviewContext) { contextSheet }
    }

    private var chatLifecycle: some View {
        VStack(spacing: 0) {
            chatHeader
            Divider()
            transcript
            Divider()
            composer
            if busy { Button("Cancel request", role: .cancel) { task?.cancel() }.padding(6) }
        }
        .onAppear { syncScope() }
        .onChange(of: scope) { old, next in
            task?.cancel()
            if old.provider != next.provider || old.endpoint != next.endpoint { key = "" }
            syncScope()
        }
        .onChange(of: prompt) { _, _ in consent = false }
        .onChange(of: tokens) { _, _ in consent = false }
        .onChange(of: streaming) { _, _ in consent = false }
        .onChange(of: attachments) { _, _ in consent = false }
        .onChange(of: includeFile) { _, _ in consent = false }
        .onChange(of: includeHistory) { _, _ in consent = false }
        .onChange(of: path) { _, _ in consent = false }
        .onChange(of: source) { _, _ in consent = false }
        .onChange(of: reviewContext) { _, visible in if !visible { contextPreview = "" } }
        .onDisappear { task?.cancel(); key = ""; contextPreview = ""; partial = "" }
    }

    private var chatHeader: some View {
        HStack {
            Label("AI Chat", systemImage: "sparkles").font(.headline)
            Spacer()
            Button {
                settings = true
            } label: {
                Image(systemName: "gearshape").accessibilityLabel("AI settings")
            }.disabled(busy)
            Menu {
                Button("Advanced coding tools") { advanced() }.disabled(busy || source == nil)
                Button("Save conversation locally") { confirmSaveArchive = true }.disabled(busy || turns.isEmpty)
                Button("Restore saved conversation") { confirmRestoreArchive = true }.disabled(busy)
                Button("Delete saved conversation", role: .destructive) { deleteArchive = true }.disabled(busy)
                Button("Clear conversation", role: .destructive) {
                    turns = []; proposal = nil; captured = nil; partial = ""; usage = nil; status = ""; consent = false
                }.disabled(busy)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            Button(action: close) { Image(systemName: "xmark").accessibilityLabel("Close AI chat") }
        }.padding(10)
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if turns.isEmpty {
                        Text("Ask a coding question or propose an edit to the active file. Configure your own API key first.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(turns.indices, id: \.self) { index in chatTurn(turns[index]) }
                    if let proposal, let captured { proposalReview(proposal, captured: captured) }
                    if busy && !partial.isEmpty { streamingProgress }
                    if let usage { Text(usage.summary).font(.caption2).foregroundStyle(.secondary) }
                    if !status.isEmpty { Text(status).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
                    if busy { ProgressView("Requesting model…") }
                    Color.clear.frame(height: 1).id("end")
                }.padding(10)
            }.onChange(of: turns.count) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
        }
    }

    private func chatTurn(_ turn: AgentContext.Turn) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("You").font(.caption.bold()).foregroundStyle(.secondary)
            Text(turn.question).textSelection(.enabled)
            Text("Assistant").font(.caption.bold()).foregroundStyle(.secondary)
            Text(turn.answer).textSelection(.enabled)
        }
        .font(.footnote)
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    private func proposalReview(_ proposal: AgentProtocol.Proposal, captured: AgentContext.Snapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Review: " + captured.path).font(.headline)
            Text(proposal.explanation)
            Text(AgentDiff.preview(before: captured.text, after: proposal.replacement))
                .font(.caption.monospaced()).textSelection(.enabled)
            DisclosureGroup("Full replacement") {
                Text(proposal.replacement).font(.caption.monospaced()).textSelection(.enabled)
                Toggle("Reviewed complete file", isOn: $reviewed)
            }
            Button("Apply to editor") {
                if apply(captured.path, captured.text, proposal.replacement) {
                    self.proposal = nil
                    self.captured = nil
                    status = "Applied. Save to write to disk."
                } else {
                    status = "Active file changed. Edit not applied."
                    reviewed = false
                }
            }.disabled(!reviewed || busy)
        }.font(.footnote).padding(8)
    }

    private var streamingProgress: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(edit ? "Receiving proposal (unverified)" : "Assistant · streaming").font(.caption.bold())
            if edit { Text("\(partial.utf8.count) bytes received").font(.caption) }
            else { Text(partial).font(.footnote).textSelection(.enabled) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var canSend: Bool {
        !busy && consent && !key.isEmpty && !model.isEmpty &&
            !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (!edit || source != nil)
    }

    private var chatMode: some View {
        Picker("Mode", selection: $edit) {
            Text("Ask").tag(false)
            Text("Edit").tag(true)
        }
        .pickerStyle(.segmented)
        .onChange(of: edit) { _, value in includeFile = value; consent = false }
    }

    private var agentButton: some View {
        Button("Agent", action: projectAgent)
            .buttonStyle(.bordered)
            .accessibilityLabel("Open Project Agent")
            .accessibilityHint("Propose and review changes across project files")
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    chatMode
                    agentButton
                }
                VStack(alignment: .leading, spacing: 6) {
                    chatMode
                    agentButton
                }
            }
            Toggle("Include active file", isOn: $includeFile).disabled(edit || source == nil).font(.caption)
            if includeFile, let path, let source {
                Button("Review \(path) (\(source.utf8.count) bytes)") {
                    contextPreview = source
                    reviewContext = true
                }.font(.caption).lineLimit(2)
            }
            Button("Project context (\(attachments.count) files)", systemImage: "paperclip") {
                showAttachments = true
            }.font(.caption)
            Toggle("Include recent conversation", isOn: $includeHistory).font(.caption)
            TextEditor(text: $prompt).font(.body).frame(height: 86)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
            Toggle("Authorize this request", isOn: $consent).font(.caption)
            HStack {
                Spacer()
                Button("Send", systemImage: "arrow.up.circle.fill") { send() }
                    .buttonStyle(.borderedProminent).disabled(!canSend)
            }
        }.padding(10).disabled(busy)
    }

    private var attachmentPicker: some View {
        ChatAttachmentsView(root: root, paths: availablePaths, activePath: includeFile ? path : nil,
                            activeSource: includeFile ? source : nil, snapshots: $attachments, taskPrompt: prompt)
    }

    private var contextSheet: some View {
        NavigationStack {
            ScrollView { Text(contextPreview).font(.caption.monospaced()).textSelection(.enabled).padding() }
                .navigationTitle("Active file context")
                .toolbar { Button("Done") { reviewContext = false } }
        }
    }

    private var providerSettings: some View {
        NavigationStack {
            Form {
                Button("NVIDIA Build preset"){provider = .compatible;endpoint="https://integrate.api.nvidia.com/v1/chat/completions";model="";key="";syncScope()}
                Picker("Provider",selection:$provider){ForEach(AgentProtocol.Provider.allCases,id:\.self){Text($0.rawValue).tag($0)}}.onChange(of:provider){_,v in endpoint=v.defaultEndpoint;key="";syncScope()}
                TextField("HTTPS endpoint",text:$endpoint).textInputAutocapitalization(.never).autocorrectionDisabled().disabled(provider != .compatible).onChange(of:endpoint){_,_ in key="";syncScope()}
                SecureField("API key",text:$key).textInputAutocapitalization(.never).autocorrectionDisabled().onChange(of:key){_,_ in consent=false}
                TextField("Model identifier",text:$model).textInputAutocapitalization(.never).autocorrectionDisabled()
                AgentModelPicker(provider: $provider, endpoint: $endpoint, key: $key, model: $model)
                Toggle("Stream responses",isOn:$streaming)
                Text("Disable streaming for models or endpoints without event-stream support.").font(.caption)
                Picker("Output tokens",selection:$tokens){ForEach([2048,4096,8192,16384,32768],id:\.self){Text(String($0)).tag($0)}}
                Button("Load saved key"){credential(0)}
                Button("Save key to Keychain"){credential(1)}.disabled(key.isEmpty)
                Button("Forget saved key",role:.destructive){credential(2)}
                Text(status).font(.caption)
                Text("Keys are session-only unless saved explicitly. Completed chat turns survive panel changes during this project session. Save or restore a local transcript from the chat menu. No automatic source upload. Provider quotas and token limits vary.").font(.caption)
            }.navigationTitle("AI configuration").toolbar{Button("Done"){consent=false;settings=false}}
        }.interactiveDismissDisabled(false)
    }

    private func syncScope(){
        if session.scope != scope{
            session.select(scope)
            proposal=nil;captured=nil;reviewed=false;usage=nil;partial="";consent=false
        }
    }
    private func archive(_ action:Int){
        guard !busy else{return}
        do{
            let url=try AgentChatArchive.location(project:projectName)
            if action==0{
                guard session.scope==scope else{throw AgentChatArchive.Failure.mismatch}
                try AgentChatArchive.save(session,at:url)
                status="Conversation saved locally (up to 12 completed turns, 512 KiB)."
            }else if action==1{
                session=try AgentChatArchive.load(at:url,scope:scope)
                proposal=nil;captured=nil;reviewed=false;usage=nil;partial="";consent=false
                status="Saved conversation restored."
            }else{
                try AgentChatArchive.remove(at:url)
                status="Saved transcript deleted. Current conversation remains open."
            }
        }catch{status=error.localizedDescription}
    }
    private func credential(_ action:Int){
        do{
            if action==0{key=try AgentKeychain.load(provider:provider,endpoint:endpoint) ?? "";status=key.isEmpty ? "No saved key.":"Key loaded."}
            else if action==1{try AgentKeychain.save(key,provider:provider,endpoint:endpoint);status="Key saved."}
            else{try AgentKeychain.remove(provider:provider,endpoint:endpoint);key="";status="Key removed."}
        }catch{status=error.localizedDescription}
        consent=false
    }
    private func send(){
        guard !busy,consent,session.scope==scope else{return}
        let requestScope=scope
        let q=prompt,p=provider,url=endpoint,k=key,m=model,limit=tokens,mode:AgentProtocol.Mode=edit ? .edit:.explain
        let snapshot:AgentContext.Snapshot? = includeFile && path != nil && source != nil ? .init(path:path!,text:source!):nil
        let history=includeHistory ? AgentContext.boundedHistory(turns):[]
        let refs=attachments,useStream=streaming
        consent=false;busy=true;status="";proposal=nil;captured=nil;reviewed=false;partial="";usage=nil
        task=Task{@MainActor in
            defer{busy=false;partial=""}
            do {
                let payload=try AgentProtocol.payload(provider:p,endpoint:url,key:k,model:m,mode:mode,prompt:q,path:snapshot?.path ?? "",source:snapshot?.text,maxTokens:limit,contextFiles:refs,history:history,stream:useStream)
                let completion = try await AgentHTTPClient().complete(payload) { partial = $0 }
                try Task.checkCancellation()
                guard scope==requestScope,session.scope==requestScope else{throw CancellationError()}
                let text = completion.text
                usage = completion.usage
                if mode == .edit {
                    let next=try AgentProtocol.proposal(text)
                    proposal=next;captured=snapshot
                    turns=Array((turns+[.init(question:q,answer:next.explanation)]).suffix(12))
                }else{turns=Array((turns+[.init(question:q,answer:text)]).suffix(12))}
                prompt=""
            }catch is CancellationError{status="Cancelled."}
            catch{status=error.localizedDescription}
        }
    }
}
