import SwiftUI

/// Docked chat: no autonomous actions; an exact snapshot is captured only at send.
struct WorkspaceChatView:View {
    let root:URL
    let availablePaths:[String]
    let path:String?
    let source:String?
    let apply:(String,String,String)->Bool
    let advanced:()->Void
    let close:()->Void
    @AppStorage("chatProvider") private var provider=AgentProtocol.Provider.compatible
    @AppStorage("chatEndpoint") private var endpoint=AgentProtocol.Provider.compatible.defaultEndpoint
    @AppStorage("chatModel") private var model=""
    @AppStorage("chatTokens") private var tokens=8192
    @AppStorage("chatStreaming") private var streaming=true
    @State private var partial=""
    @State private var usage:AgentStream.Usage?
    @State private var attachments:[AgentContext.Snapshot]=[]
    @State private var showAttachments=false
    @State private var key=""
    @State private var prompt=""
    @State private var turns:[AgentContext.Turn]=[]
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
    var body:some View {
        VStack(spacing:0) {
            HStack {
                Label("AI Chat",systemImage:"sparkles").font(.headline)
                Spacer()
                Button{settings=true}label:{Image(systemName:"gearshape").accessibilityLabel("AI settings")}.disabled(busy)
                Menu {
                    Button("Advanced multi-file agent"){advanced()}.disabled(busy)
                    Button("Clear conversation",role:.destructive){turns=[];proposal=nil;captured=nil;partial="";usage=nil;status="";consent=false}.disabled(busy)
                }label:{Image(systemName:"ellipsis.circle")}
                Button(action:close){Image(systemName:"xmark").accessibilityLabel("Close AI chat")}
            }.padding(10)
            Divider()
            ScrollViewReader{proxy in
                ScrollView{
                    LazyVStack(alignment:.leading,spacing:12){
                        if turns.isEmpty {Text("Ask a coding question or propose an edit to the active file. Configure your own API key first.").font(.caption).foregroundStyle(.secondary)}
                        ForEach(Array(turns.enumerated()),id:\.offset){item in
                            VStack(alignment:.leading,spacing:6){
                                Text("You").font(.caption.bold()).foregroundStyle(.secondary)
                                Text(item.element.question).textSelection(.enabled)
                                Text("Assistant").font(.caption.bold()).foregroundStyle(.secondary)
                                Text(item.element.answer).textSelection(.enabled)
                            }.font(.footnote).padding(8).frame(maxWidth:.infinity,alignment:.leading).background(Color.secondary.opacity(0.08),in:RoundedRectangle(cornerRadius:8))
                        }
                        if let proposal,let captured {
                            VStack(alignment:.leading,spacing:8){
                                Text("Review: "+captured.path).font(.headline)
                                Text(proposal.explanation)
                                Text(AgentDiff.preview(before:captured.text,after:proposal.replacement)).font(.caption.monospaced()).textSelection(.enabled)
                                DisclosureGroup("Full replacement"){Text(proposal.replacement).font(.caption.monospaced()).textSelection(.enabled);Toggle("Reviewed complete file",isOn:$reviewed)}
                                Button("Apply to editor"){if apply(captured.path,captured.text,proposal.replacement){self.proposal=nil;self.captured=nil;status="Applied. Save to write to disk."}else{status="Active file changed. Edit not applied.";reviewed=false}}.disabled(!reviewed || busy)
                            }.font(.footnote).padding(8)
                        }
                        if busy && !partial.isEmpty {
                            VStack(alignment:.leading,spacing:6){
                                Text(edit ? "Receiving proposal (unverified)":"Assistant · streaming").font(.caption.bold())
                                if !edit {Text(partial).font(.footnote).textSelection(.enabled)}
                                else{Text("\(partial.utf8.count) bytes received").font(.caption)}
                            }.frame(maxWidth:.infinity,alignment:.leading)
                        }
                        if let usage{Text("Provider usage: \(usage.input) input · \(usage.output) output tokens").font(.caption2).foregroundStyle(.secondary)}
                        if !status.isEmpty {Text(status).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)}
                        if busy{ProgressView("Requesting model…")}
                        Color.clear.frame(height:1).id("end")
                    }.padding(10)
                }.onChange(of:turns.count){_,_ in proxy.scrollTo("end",anchor:.bottom)}
            }
            Divider()
            VStack(alignment:.leading,spacing:6){
                Picker("Mode",selection:$edit){Text("Ask").tag(false);Text("Edit").tag(true)}.pickerStyle(.segmented).onChange(of:edit){_,v in includeFile=v;consent=false}
                Toggle("Include active file",isOn:$includeFile).disabled(edit || source==nil).font(.caption)
                if includeFile,let path,let source {
                    Button("Review "+path+" (\(source.utf8.count) bytes)"){contextPreview=source;reviewContext=true}.font(.caption).lineLimit(2)
                }
                Button("Project context (\(attachments.count) files)",systemImage:"paperclip"){showAttachments=true}.font(.caption)
                Toggle("Include recent conversation",isOn:$includeHistory).font(.caption)
                TextEditor(text:$prompt).font(.body).frame(height:86).overlay(RoundedRectangle(cornerRadius:6).stroke(Color.secondary.opacity(0.25)))
                Toggle("Authorize this request",isOn:$consent).font(.caption)
                HStack{
                    if busy {Button("Cancel",role:.cancel){task?.cancel()}}
                    Spacer()
                    Button("Send",systemImage:"arrow.up.circle.fill"){send()}.buttonStyle(.borderedProminent)
                        .disabled(busy || !consent || key.isEmpty || model.isEmpty || prompt.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || (edit && source==nil))
                }
            }.padding(10).disabled(busy)
            if busy {Button("Cancel request",role:.cancel){task?.cancel()}.padding(6)}
        }
        .onChange(of:prompt){_,_ in consent=false}
        .onChange(of:model){_,_ in consent=false;turns=[];proposal=nil;captured=nil}
        .onChange(of:tokens){_,_ in consent=false}
        .onChange(of:streaming){_,_ in consent=false}
        .onChange(of:attachments){_,_ in consent=false}
        .onChange(of:includeFile){_,_ in consent=false}
        .onChange(of:includeHistory){_,_ in consent=false}
        .onChange(of:path){_,_ in consent=false}
        .onChange(of:source){_,_ in consent=false}
        .onChange(of:reviewContext){_,v in if !v{contextPreview=""}}
        .onDisappear{task?.cancel();key="";contextPreview="";partial=""}
        .sheet(isPresented:$showAttachments){
            ChatAttachmentsView(root:root,paths:availablePaths,activePath:includeFile ? path:nil,activeSource:includeFile ? source:nil,snapshots:$attachments,taskPrompt:prompt)
        }
        .sheet(isPresented:$reviewContext){NavigationStack{ScrollView{Text(contextPreview).font(.caption.monospaced()).textSelection(.enabled).padding()}.navigationTitle("Active file context").toolbar{Button("Done"){reviewContext=false}}}}
        .sheet(isPresented:$settings){
            NavigationStack {
                Form {
                    Button("NVIDIA Build preset"){provider = .compatible;endpoint="https://integrate.api.nvidia.com/v1/chat/completions";model="";key="";turns=[];proposal=nil;captured=nil;consent=false}
                    Picker("Provider",selection:$provider){ForEach(AgentProtocol.Provider.allCases,id:\.self){Text($0.rawValue).tag($0)}}.onChange(of:provider){_,v in endpoint=v.defaultEndpoint;key="";turns=[];proposal=nil;captured=nil;consent=false}
                    TextField("HTTPS endpoint",text:$endpoint).textInputAutocapitalization(.never).autocorrectionDisabled().disabled(provider != .compatible).onChange(of:endpoint){_,_ in key="";turns=[];proposal=nil;captured=nil;consent=false}
                    SecureField("API key",text:$key).textInputAutocapitalization(.never).autocorrectionDisabled().onChange(of:key){_,_ in consent=false}
                    TextField("Model identifier",text:$model).textInputAutocapitalization(.never).autocorrectionDisabled()
                    if provider == .compatible {
                        Toggle("Stream responses",isOn:$streaming)
                        Text("Compatible Chat Completions endpoints only. Disable streaming for models without SSE support.").font(.caption)
                    }
                    Picker("Output tokens",selection:$tokens){ForEach([2048,4096,8192,16384,32768],id:\.self){Text(String($0)).tag($0)}}
                    Button("Load saved key"){credential(0)}
                    Button("Save key to Keychain"){credential(1)}.disabled(key.isEmpty)
                    Button("Forget saved key",role:.destructive){credential(2)}
                    Text(status).font(.caption)
                    Text("Keys are session-only unless saved explicitly. No automatic source upload. Provider quotas and supported token limits vary.").font(.caption)
                }.navigationTitle("AI configuration").toolbar{Button("Done"){consent=false;settings=false}}
            }.interactiveDismissDisabled(false)
        }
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
        guard !busy,consent else{return}
        let q=prompt,p=provider,url=endpoint,k=key,m=model,limit=tokens,mode:AgentProtocol.Mode=edit ? .edit:.explain
        let snapshot:AgentContext.Snapshot? = includeFile && path != nil && source != nil ? .init(path:path!,text:source!):nil
        let history=includeHistory ? AgentContext.boundedHistory(turns):[]
        let refs=attachments,useStream=streaming && p == .compatible
        consent=false;busy=true;status="";proposal=nil;captured=nil;reviewed=false;partial="";usage=nil
        task=Task{@MainActor in
            defer{busy=false;partial=""}
            do {
                let payload=try AgentProtocol.payload(provider:p,endpoint:url,key:k,model:m,mode:mode,prompt:q,path:snapshot?.path ?? "",source:snapshot?.text,maxTokens:limit,contextFiles:refs,history:history,stream:useStream)
                let text:String
                if useStream {
                    let result=try await AgentHTTPClient().stream(payload,onUpdate:{value in partial=value})
                    text=result.text;usage=result.usage
                }else{
                    let data=try await AgentHTTPClient().send(payload)
                    text=try AgentProtocol.text(provider:p,data:data)
                }
                try Task.checkCancellation()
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
