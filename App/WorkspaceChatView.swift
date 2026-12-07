import SwiftUI

/// Docked chat with session-scoped permission for current-file edits and explicit user sends.
struct WorkspaceChatView:View {
    let projectName:String
    @Binding var session:AgentChatArchive.Session
    let root:URL
    let allowWorkspaceContext: Bool
    let availablePaths:[String]
    let path:String?
    let source:String?
    let apply:(String,String,String) async throws -> Void
    let undo:(String,String,String) throws -> Void
    let projectAgent: () -> Void
    let advanced:()->Void
    let close:()->Void
    @Environment(\.workspaceScale) private var scale
    @ScaledMetric(relativeTo: .body) private var dynamicBodySize = 17.0
    @AppStorage("assistantFontSize") private var assistantFontSize = 15.0
    private var chatFont: Font { .system(size: scale.points(dynamicBodySize * min(24, max(12, assistantFontSize)) / 17)) }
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
    @State private var showCodexHost=false
    @State private var reviewContext=false
    @State private var contextPreview=""
    @State private var consent=false
    @State private var showSendReview=false
    @State private var reviewedInputs:[String]?
    @State private var autoEdit=false
    @State private var confirmAutoEdit=false
    @State private var lastEdit: (before:AgentContext.Snapshot,after:String)?
    @State private var busy=false
    @State private var validatingEdit = false
    @State private var status=""
    @State private var task:Task<Void,Never>?
    @State private var proposal:AgentProtocol.Proposal?
    @State private var captured:AgentContext.Snapshot?
    @State private var reviewed=false
    var body: some View {
        Group {
            if showCodexHost {
                CodexHostChatView(allowed:allowWorkspaceContext,close:{showCodexHost=false})
            } else { providerChat }
        }
    }
    private var providerChat:some View {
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
            .confirmationDialog("Send to AI provider?", isPresented: $showSendReview, titleVisibility: .visible) {
                Button("Send request") {
                    guard reviewedInputs == requestInputs, canSend else {
                        reviewedInputs=nil
                        status="Request changed. Review and send again."
                        return
                    }
                    reviewedInputs=nil
                    consent=true
                    send()
                }
                Button("Cancel", role: .cancel) { reviewedInputs=nil }
            } message: {
                Text(sendSummary)
            }
            .alert("Allow automatic edits for this session?",isPresented:$confirmAutoEdit) {
                Button("Allow auto edits") { autoEdit=true }
                Button("Cancel",role:.cancel) {}
            } message: {
                Text("When you send a prompt, the selected context goes to the configured provider. Valid, current-file edits are applied to the editor without a second approval. No automatic command execution, file deletion or remote work. You can undo the last edit and return to manual review anytime.")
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
        .onChange(of: allowWorkspaceContext) { _, allowed in
            if !allowed {
                task?.cancel()
                attachments = []
                includeFile = false
                includeHistory = false
                edit = false
                autoEdit = false
                reviewedInputs = nil
                consent = false
                captured = nil
                proposal = nil
            }
        }
        .onChange(of: scope) { old, next in
            task?.cancel()
            autoEdit=false;lastEdit=nil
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
        .onDisappear { task?.cancel(); key = ""; contextPreview = ""; partial = ""; reviewedInputs=nil; showSendReview=false; autoEdit=false; lastEdit=nil }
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
                Button("Codex · Connect to host",systemImage:"sparkles") {showCodexHost=true}.disabled(busy || !allowWorkspaceContext)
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
        }.padding(scale.points(10))
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: scale.points(12)) {
                    if turns.isEmpty {
                        if key.isEmpty || model.isEmpty {
                            Text("Connect a model to start coding with AI.").font(.caption).foregroundStyle(.secondary)
                            Button("Set up AI", systemImage:"gearshape") { settings=true }.buttonStyle(.bordered)
                        } else {
                            Text("Ask a question, propose an edit, or open Agent for project-wide changes.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    ForEach(turns.indices, id: \.self) { index in chatTurn(turns[index]) }
                    if let proposal, let captured { proposalReview(proposal, captured: captured) }
                    if let checkpoint=lastEdit {
                        Button("Undo last AI edit",systemImage:"arrow.uturn.backward") { undoEdit(checkpoint) }
                            .font(.caption).disabled(busy || path != checkpoint.before.path || source != checkpoint.after)
                    }
                    if busy && !partial.isEmpty { streamingProgress }
                    if let usage { Text(usage.summary).font(.caption2).foregroundStyle(.secondary) }
                    if !status.isEmpty { Text(status).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
                    if busy { ProgressView("Requesting model…") }
                    Color.clear.frame(height: 1).id("end")
                }.padding(scale.points(10))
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
        .font(chatFont)
        .padding(scale.points(8))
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
                guard !validatingEdit else { return }
                validatingEdit = true
                Task { @MainActor in
                    defer { validatingEdit = false }
                    do {
                        try await apply(captured.path, captured.text, proposal.replacement)
                        lastEdit=(captured,proposal.replacement)
                        self.proposal = nil
                        self.captured = nil
                        status = "Applied. Save to write to disk."
                    } catch {
                        status = error.localizedDescription
                        reviewed = false
                    }
                }
            }.disabled(!reviewed || busy || validatingEdit || !allowWorkspaceContext)
            if validatingEdit { ProgressView("Validating edit…") }
        }.font(chatFont).padding(scale.points(8))
    }

    private var streamingProgress: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(edit ? "Receiving proposal (unverified)" : "Assistant · streaming").font(.caption.bold())
            if edit { Text("\(partial.utf8.count) bytes received").font(.caption) }
            else { Text(partial).font(.footnote).textSelection(.enabled) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var canSend: Bool {
        !busy && !validatingEdit && !key.isEmpty && !model.isEmpty &&
            !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (!edit || (source != nil && includeFile))
    }

    // Approval is bound to the current inputs, including the exact selected source.
    private var requestInputs: [String] {
        var values = [String(allowWorkspaceContext), provider.rawValue, endpoint, model, key, prompt, String(tokens), String(streaming),
                      String(edit), String(includeFile), String(includeHistory)]
        if includeFile { values += [path ?? "", source ?? ""] }
        for item in attachments { values += [item.path, item.text] }
        if includeHistory { for turn in turns { values += [turn.question, turn.answer] } }
        return values
    }

    private var sendSummary: String {
        let active = includeFile ? (path ?? "None") : "None"
        let files = attachments.isEmpty ? "None" : attachments.map(\.path).joined(separator: ", ")
        return "Provider: \(provider.rawValue) · \(model)\nEndpoint: \(endpoint)\nActive file: \(active)\nAdditional files: \(files)\nConversation history: \(includeHistory ? "Included" : "Not included")\nYour prompt and selected context will leave this device."
    }

    private var composer: some View {
        VStack(alignment:.leading,spacing:scale.points(10)) {
            if !allowWorkspaceContext {
                Text("Restricted Mode · project context unavailable").font(.caption).foregroundStyle(.secondary)
            }
            if allowWorkspaceContext,includeFile,let path,let source {
                HStack(spacing:6) {
                    Button {
                        contextPreview=source
                        reviewContext=true
                    } label: { Label(path,systemImage:"doc.text").lineLimit(1) }
                    if !edit {
                        Button { includeFile=false } label: { Image(systemName:"xmark.circle.fill") }
                            .accessibilityLabel("Remove active file context")
                    }
                }.font(.caption)
            }
            if allowWorkspaceContext && !attachments.isEmpty {
                Button("\(attachments.count) attached files",systemImage:"paperclip"){showAttachments=true}.font(.caption)
            }
            if AgentProtocol.validKey(key) {
                AgentModelPicker(provider:$provider,endpoint:$endpoint,key:$key,model:$model,
                    title:model.isEmpty ? "Choose model":String(model.split(separator:"/").last ?? Substring(model)))
                    .font(.caption).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .accessibilityLabel("Choose AI model. Current model: "+model)
            }
            TextField(edit ? "Describe an edit…" : "Ask about your code…",text:$prompt,axis:.vertical)
                .font(chatFont).lineLimit(2...5).padding(scale.points(10))
                .background(Color.secondary.opacity(0.08),in:RoundedRectangle(cornerRadius:10))
                .accessibilityIdentifier("chat.prompt")
            composerControls
        }.padding(scale.points(12)).disabled(busy || validatingEdit)
    }

    private var composerControls:some View {
        ViewThatFits(in:.horizontal) {
            HStack(spacing:4) {
                modeControl
                if allowWorkspaceContext {
                    contextControl
                    permissionControl
                }
                Spacer(minLength:0)
                sendControl
            }
            VStack(alignment:.leading,spacing:2) {
                HStack(spacing:4) {
                    modeControl
                    if allowWorkspaceContext { contextControl }
                    Spacer(minLength:0)
                    sendControl
                }
                if allowWorkspaceContext { permissionControl }
            }
        }
    }

    private var modeControl:some View {
        Menu {
            Button("Ask",systemImage:"bubble.left"){edit=false;includeFile=false;consent=false}
            Button("Edit",systemImage:"pencil"){edit=true;includeFile=true;consent=false}.disabled(source==nil || !allowWorkspaceContext)
            Button("Open Project Agent",systemImage:"sparkles",action:projectAgent)
        } label: {
            Label(edit ? "Edit":"Ask",systemImage:"chevron.down")
                .font(.caption).fixedSize().frame(minWidth:44,minHeight:44)
        }.accessibilityLabel("AI mode")
    }

    private var contextControl:some View {
        Menu {
            Toggle("Attach active file",isOn:$includeFile).disabled(edit || source==nil)
            Button("Choose project files…",systemImage:"folder"){showAttachments=true}
            Toggle("Include recent conversation",isOn:$includeHistory)
        } label: {
            Image(systemName:"paperclip").frame(width:44,height:44)
        }.accessibilityLabel("AI context")
    }

    private var permissionControl:some View {
        Menu {
            Button("Review edits",systemImage:"hand.raised"){autoEdit=false}
            Button("Auto edit this session",systemImage:"checkmark.shield"){if !autoEdit{confirmAutoEdit=true}}
        } label: {
            Label(autoEdit ? "Auto":"Review",systemImage:autoEdit ? "checkmark.shield":"hand.raised")
                .font(.caption).fixedSize().frame(minWidth:44,minHeight:44)
        }.accessibilityLabel("AI permissions").accessibilityValue(autoEdit ? "Auto edit":"Review edits")
    }

    private var sendControl:some View {
        Button {
            reviewedInputs = requestInputs
            showSendReview = true
        } label: {
            Image(systemName:"arrow.up.circle.fill").font(.title2).frame(width:44,height:44)
        }.accessibilityLabel("Review and send").disabled(!canSend)
    }

    private func undoEdit(_ checkpoint:(before:AgentContext.Snapshot,after:String)) {
        do {
            try undo(checkpoint.before.path, checkpoint.after, checkpoint.before.text)
            lastEdit = nil
            status = "AI edit undone in editor. Save to write to disk."
        } catch { status = error.localizedDescription }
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
                Button("OpenAI API preset"){provider = .compatible;endpoint=AgentProtocol.Provider.compatible.defaultEndpoint;model="";key="";syncScope()}
                Picker("Provider",selection:$provider){ForEach(AgentProtocol.Provider.allCases,id:\.self){Text($0.rawValue).tag($0)}}.onChange(of:provider){_,v in endpoint=v.defaultEndpoint;key="";syncScope()}
                TextField("HTTPS endpoint",text:$endpoint).textInputAutocapitalization(.never).autocorrectionDisabled().disabled(provider != .compatible).onChange(of:endpoint){_,_ in key="";syncScope()}
                SecureField("API key",text:$key).textInputAutocapitalization(.never).autocorrectionDisabled().onChange(of:key){_,_ in consent=false;autoEdit=false}
                TextField("Model identifier",text:$model).textInputAutocapitalization(.never).autocorrectionDisabled()
                AgentModelPicker(provider: $provider, endpoint: $endpoint, key: $key, model: $model)
                Toggle("Stream responses",isOn:$streaming)
                Text("Disable streaming for models or endpoints without event-stream support.").font(.caption)
                Picker("Output tokens",selection:$tokens){ForEach([2048,4096,8192,16384,32768],id:\.self){Text(String($0)).tag($0)}}
                Button("Load saved key"){credential(0)}
                Button("Save key to Keychain"){credential(1)}.disabled(key.isEmpty)
                Button("Forget saved key",role:.destructive){credential(2)}
                Text(status).font(.caption)
                Text("Keys are session-only unless saved explicitly. Completed chat turns survive panel changes during this project session. Save or restore a local transcript from the chat menu. Source context is sent only by user request. Provider quotas and token limits vary. The OpenAI preset is an API connection, not ChatGPT account or Codex sign-in.").font(.caption)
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
        consent=false;autoEdit=false
    }
    private func send(){
        guard canSend,consent,session.scope==scope else{return}
        let requestScope=scope
        let q=prompt,p=provider,url=endpoint,k=key,m=model,limit=tokens,mode:AgentProtocol.Mode=allowWorkspaceContext && edit ? .edit:.explain
        let snapshot:AgentContext.Snapshot? = allowWorkspaceContext && includeFile && path != nil && source != nil ? .init(path:path!,text:source!):nil
        let history=allowWorkspaceContext && includeHistory ? AgentContext.boundedHistory(turns):[]
        let refs=allowWorkspaceContext ? attachments : [],useStream=streaming,applyAutomatically=allowWorkspaceContext && autoEdit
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
                    let next=try AgentProtocol.proposal(text,path:snapshot?.path)
                    if applyAutomatically, autoEdit, let snapshot {
                        do {
                            try await apply(snapshot.path, snapshot.text, next.replacement)
                            lastEdit = (snapshot, next.replacement)
                            status = "AI edit applied. Save or run to write to disk."
                        } catch is CancellationError {
                            throw CancellationError()
                        } catch {
                            status = error.localizedDescription
                            proposal = next
                            captured = snapshot
                        }
                    } else { proposal=next;captured=snapshot }
                    turns=Array((turns+[.init(question:q,answer:next.explanation)]).suffix(12))
                }else{turns=Array((turns+[.init(question:q,answer:text)]).suffix(12))}
                prompt=""
            }catch is CancellationError{status="Cancelled."}
            catch{status=error.localizedDescription}
        }
    }
}
