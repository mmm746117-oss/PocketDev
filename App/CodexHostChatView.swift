import SwiftUI
import Foundation

/// TLS is mandatory and system certificate validation is retained. No redirects or shared cookies.
private final class CodexHostSessionDelegate:NSObject,URLSessionTaskDelegate,@unchecked Sendable {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {
        completionHandler(nil)
    }
}

@MainActor
private final class CodexHostClient:ObservableObject {
    @Published private(set) var output=""
    @Published private(set) var status="Disconnected"
    @Published private(set) var busy=false
    @Published private(set) var canStop=false
    private var session:URLSession?
    private var socket:URLSessionWebSocketTask?
    private var work:Task<Void,Never>?
    private var threadID:String?
    private var turnID:String?
    private var scope:String?
    private var stopRequested=false
    private var generation=UUID()
    private func append(_ text:String) {
        output += text
        if output.utf8.count>128*1024 {output=String(output.suffix(32*1024))}
    }
    private func send(_ object:[String:Any],over socket:URLSessionWebSocketTask) async throws {
        try await socket.send(.string(try CodexHostProtocol.encode(object)))
    }
    private func receive(_ socket:URLSessionWebSocketTask) async throws -> [String:Any] {
        let message=try await socket.receive()
        switch message {
        case .string(let text):return try CodexHostProtocol.decode(text)
        case .data(let data):
            guard data.count<=CodexHostProtocol.maximumMessageBytes,let text=String(data:data,encoding:.utf8) else{throw CodexHostProtocol.Failure.message}
            return try CodexHostProtocol.decode(text)
        @unknown default:throw CodexHostProtocol.Failure.message
        }
    }
    private func result(_ id:Int,over socket:URLSessionWebSocketTask) async throws -> [String:Any] {
        for _ in 0..<128 {
            let msg=try await receive(socket)
            if msg["method"] != nil {
                if let requestID=msg["id"] {try await send(CodexHostProtocol.deny(requestID),over:socket)}
                continue
            }
            if msg["id"] as? Int==id {
                guard msg["error"]==nil,let result=msg["result"] as? [String:Any] else{throw CodexHostProtocol.Failure.rpc}
                return result
            }
        }
        throw CodexHostProtocol.Failure.message
    }
    func start(endpoint:String,token:String,workspace:String,prompt:String,write:Bool) {
        guard !busy else{return}
        let run=UUID();generation=run
        busy=true;canStop=false;stopRequested=false;turnID=nil;status="Connecting to official Codex host…"
        work=Task { [weak self] in
            guard let self else{return}
            defer {
                if self.generation==run {
                    self.closeTransport()
                    self.busy=false;self.canStop=false;self.turnID=nil
                }
            }
            do {
                let url=try CodexHostProtocol.endpoint(endpoint)
                guard CodexHostProtocol.validToken(token) else{throw CodexHostProtocol.Failure.credential}
                guard CodexHostProtocol.validWorkspace(workspace) else{throw CodexHostProtocol.Failure.workspace}
                let newScope=endpoint+"\n"+workspace+"\n"+String(write)
                if self.scope != newScope {self.threadID=nil;self.output="";self.scope=newScope}
                let config=URLSessionConfiguration.ephemeral
                config.httpShouldSetCookies=false;config.httpCookieStorage=nil;config.urlCredentialStorage=nil
                config.timeoutIntervalForRequest=90;config.timeoutIntervalForResource=900
                let session=URLSession(configuration:config,delegate:CodexHostSessionDelegate(),delegateQueue:nil)
                var request=URLRequest(url:url)
                request.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
                let socket=session.webSocketTask(with:request)
                socket.maximumMessageSize=CodexHostProtocol.maximumMessageBytes
                self.session=session;self.socket=socket;socket.resume()
                try await self.send(CodexHostProtocol.request(1,"initialize",["clientInfo":["name":"pocketdev","title":"PocketDev","version":"0.1"]]),over:socket)
                _=try await self.result(1,over:socket)
                try await self.send(["method":"initialized"],over:socket)
                try await self.send(CodexHostProtocol.request(2,"account/read",["refreshToken":false]),over:socket)
                let account=try await self.result(2,over:socket)
                guard CodexHostProtocol.accountIsChatGPT(account) else{throw CodexHostProtocol.Failure.account}
                var params=CodexHostProtocol.threadParams(workspace:workspace,write:write)
                let method:String
                if let id=self.threadID {params["threadId"]=id;params["excludeTurns"]=true;method="thread/resume"}
                else{method="thread/start"}
                try await self.send(CodexHostProtocol.request(3,method,params),over:socket)
                let result=try await self.result(3,over:socket)
                let thread=try CodexHostProtocol.validateThread(result,workspace:workspace,write:write)
                self.threadID=thread
                try Task.checkCancellation()
                guard self.generation==run else{throw CancellationError()}
                self.append("\n\nYou: "+prompt+"\n\nCodex: ")
                self.status="Running on authorized host"
                try await self.send(CodexHostProtocol.request(4,"turn/start",[
                    "threadId":thread,"input":[["type":"text","text":prompt,"text_elements":[]]],
                    "cwd":workspace,"approvalPolicy":"never","sandboxPolicy":CodexHostProtocol.sandbox(workspace:workspace,write:write)
                ]),over:socket)
                // Notifications may arrive before the turn/start response.
                for _ in 0..<16384 {
                    try Task.checkCancellation()
                    let msg=try await self.receive(socket)
                    if let method=msg["method"] as? String {
                        if let id=msg["id"] {try await self.send(CodexHostProtocol.deny(id),over:socket);continue}
                        guard let p=msg["params"] as? [String:Any],p["threadId"] as? String==thread else{continue}
                        if method=="turn/started",let turn=p["turn"] as? [String:Any] {self.turnID=turn["id"] as? String;self.canStop=self.turnID != nil}
                        if method=="item/agentMessage/delta",let id=p["turnId"] as? String,id==self.turnID,
                           let delta=p["delta"] as? String {self.append(delta)}
                        if method=="item/started",let id=p["turnId"] as? String,id==self.turnID,
                           let item=p["item"] as? [String:Any],let type=item["type"] as? String,
                           ["commandExecution","fileChange","mcpToolCall"].contains(type) {self.status="Host activity: "+type}
                        if method=="turn/completed",let turn=p["turn"] as? [String:Any],let id=turn["id"] as? String,id==self.turnID {
                            let state=turn["status"] as? String ?? "unknown"
                            self.status=state=="completed" ? "Codex turn completed on host":"Host turn ended: "+state
                            return
                        }
                    } else if msg["id"] as? Int==4 {
                        guard msg["error"]==nil,let r=msg["result"] as? [String:Any],
                              let turn=r["turn"] as? [String:Any],let id=turn["id"] as? String else{throw CodexHostProtocol.Failure.rpc}
                        self.turnID=id;self.canStop=true
                    }
                }
                throw CodexHostProtocol.Failure.unfinished
            } catch is CancellationError {
                if self.generation==run {self.status="Disconnected. Host completion is unconfirmed."}
            } catch {
                if self.generation==run {
                    self.status=(error as? CodexHostProtocol.Failure)?.localizedDescription ?? "Host connection failed or ended. Check the host before retrying."
                    self.threadID=nil
                }
            }
        }
    }
    func interrupt() {
        guard busy,!stopRequested,let socket,let threadID,let turnID else{return}
        stopRequested=true;canStop=false;status="Requesting host interruption…"
        let run=generation
        Task {
            do {try await send(CodexHostProtocol.request(5,"turn/interrupt",["threadId":threadID,"turnId":turnID]),over:socket)}
            catch {if generation==run {status="Interrupt delivery failed. Stop the task on the host."}}
        }
    }
    private func closeTransport() {
        socket?.cancel(with:.goingAway,reason:nil);session?.invalidateAndCancel();socket=nil;session=nil
    }
    func disconnect() {
        interrupt()
        generation=UUID();work?.cancel();work=nil;closeTransport();busy=false;canStop=false;threadID=nil;scope=nil
        status="Disconnected. Check the host for unfinished operations."
    }
    func clear() {guard !busy else{return};threadID=nil;scope=nil;output="";status="New conversation"}
}

/// Genuine remote Codex, deliberately distinct from API-provider chat.
/// No automatic iPad file transfer; the host workspace is the execution target.
struct CodexHostChatView:View {
    let allowed:Bool
    let close:()->Void
    @StateObject private var client=CodexHostClient()
    @State private var endpoint=""
    @State private var token=""
    @State private var workspace=""
    @State private var prompt=""
    @State private var write=false
    @State private var confirm=false
    @State private var configuring=true
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Button(action:close){Image(systemName:"chevron.left")}.accessibilityLabel("Back to provider chat")
                Label("Codex · Host",systemImage:"sparkles").font(.headline)
                Spacer()
                Button{configuring=true}label:{Image(systemName:"gearshape")}.disabled(client.busy)
            }.padding(10)
            Divider()
            if !allowed {Text("Trust this workspace before connecting to a Codex host.").font(.caption).padding(10)}
            ScrollView {
                Text(client.output.isEmpty ? "Connect to an official Codex app-server on your own computer. Sign into Codex on that host first. Local iPad files are not synchronized.":client.output)
                    .font(.callout).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(10)
            }
            Text(client.status).font(.caption).foregroundStyle(.secondary).padding(.horizontal,10)
            if client.busy {
                HStack {
                    Button("Stop",action:client.interrupt).disabled(!client.canStop)
                    Spacer()
                    Button("Disconnect",role:.destructive,action:client.disconnect)
                }.padding(10)
            } else {
                TextField("Ask Codex…",text:$prompt,axis:.vertical).lineLimit(2...5).padding(10)
                HStack {
                    Text(write ? "Host edits":"Read-only host").font(.caption)
                    Spacer()
                    Button("New",action:client.clear)
                    Button{confirm=true}label:{Image(systemName:"arrow.up.circle.fill").font(.title2)}
                        .disabled(!allowed || prompt.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || prompt.utf8.count>16384)
                }.padding(10)
            }
        }
        .sheet(isPresented:$configuring) {
            NavigationStack {
                Form {
                    Text("Use your own private authenticated Codex host with a trusted TLS certificate. The token is a host capability token, not your ChatGPT token.").font(.caption)
                    TextField("wss:// host endpoint",text:$endpoint).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Host capability token",text:$token).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Exact absolute host workspace",text:$workspace).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Toggle("Allow host workspace edits",isOn:$write)
                    Text("Host-side sandbox stays enabled; additional approval requests are denied. Host edits are not automatically copied to your iPad. Credentials are session-only.").font(.caption)
                }.navigationTitle("Codex connection").toolbar {Button("Done"){configuring=false}}
            }
        }
        .confirmationDialog("Send to Codex host?",isPresented:$confirm,titleVisibility:.visible) {
            Button("Start host turn") {
                guard allowed,!client.busy else{return}
                let value=prompt;prompt=""
                client.start(endpoint:endpoint,token:token,workspace:workspace,prompt:value,write:write)
            }
            Button("Cancel",role:.cancel){}
        } message: {
            Text("Host: "+endpoint+"\nWorkspace: "+workspace+"\n"+(write ? "Allow sandboxed host edits and commands.":"Read-only host; no escalation.")+"\nUses the host's ChatGPT account. No iPad files automatically uploaded.")
        }
        .onChange(of:allowed){_,value in if !value{client.disconnect();token=""}}
        .onChange(of:endpoint){_,_ in client.clear();token=""}
        .onChange(of:token){_,_ in client.clear()}
        .onChange(of:workspace){_,_ in client.clear()}
        .onChange(of:write){_,_ in client.clear()}
        .onDisappear{client.disconnect();token=""}
    }
}
