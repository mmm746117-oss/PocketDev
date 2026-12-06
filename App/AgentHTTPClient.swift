import Foundation

/// Session-only credentials and normal TLS trust. Redirects are rejected.
final class AgentHTTPClient: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
    func complete(_ payload: AgentProtocol.Payload,
                  onUpdate: @MainActor @Sendable (String) -> Void = { _ in }) async throws -> AgentProtocol.Completion {
        if payload.streaming { return try await stream(payload, onUpdate: onUpdate) }
        let data = try await send(payload)
        try Task.checkCancellation()
        return try AgentProtocol.completion(provider: payload.provider, data: data)
    }

    private func send(_ payload:AgentProtocol.Payload) async throws -> Data {
        var request = URLRequest(url: payload.url)
        request.httpMethod = "POST"
        request.httpBody = payload.body
        for (name, value) in payload.headers { request.setValue(value, forHTTPHeaderField: name) }
        return try await read(request, limit: 512 * 1024)
    }

    func modelCatalog(provider: AgentProtocol.Provider, endpoint: String, key: String) async throws -> AgentModelCatalog.Result {
        try await AgentModelCatalog.load(provider: provider, endpoint: endpoint, key: key) { request in
            try await self.read(request, limit: AgentModelCatalog.byteLimit, timeout: 12)
        }
    }

    private func read(_ request: URLRequest, limit: Int, timeout: TimeInterval = 90) async throws -> Data {
        let session = makeSession(timeout: timeout)
        defer { session.invalidateAndCancel() }
        let (bytes,response) = try await session.bytes(for:request)
        guard let http = response as? HTTPURLResponse else { throw AgentProtocol.Failure.response }
        guard http.statusCode == 200 else { throw HTTPFailure(status:http.statusCode) }
        guard http.expectedContentLength <= Int64(limit) else { throw AgentProtocol.Failure.limit }
        var data = Data()
        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count < limit else { throw AgentProtocol.Failure.limit }
            data.append(byte)
        }
        return data
    }
    /// No automatic retry: retries can duplicate provider cost.
    private func stream(_ payload:AgentProtocol.Payload,onUpdate:@MainActor @Sendable (String)->Void) async throws -> AgentProtocol.Completion {
        let session = makeSession(timeout: 90)
        defer{session.invalidateAndCancel()}
        var request=URLRequest(url:payload.url)
        request.httpMethod="POST";request.httpBody=payload.body
        for (k,v) in payload.headers{request.setValue(v,forHTTPHeaderField:k)}
        let (bytes,response)=try await session.bytes(for:request)
        guard let http=response as? HTTPURLResponse else{throw AgentStream.Failure.malformed}
        guard http.statusCode==200 else{throw HTTPFailure(status:http.statusCode)}
        guard http.mimeType?.lowercased()=="text/event-stream" else{throw AgentStream.Failure.malformed}
        guard http.expectedContentLength<=Int64(AgentStream.wireLimit) else{throw AgentStream.Failure.limit}
        var parser=AgentStream(provider: payload.provider)
        var last=ProcessInfo.processInfo.systemUptime
        var sentCount=0
        for try await byte in bytes{
            try Task.checkCancellation()
            try parser.feed(byte)
            if byte==10 || byte==13 {
                let now=ProcessInfo.processInfo.systemUptime
                if now-last>=0.08 && parser.textBytes != sentCount{
                    await onUpdate(parser.text)
                    sentCount=parser.textBytes;last=now
                }
                if parser.done{break}
            }
        }
        try Task.checkCancellation()
        let result=try parser.finish()
        await onUpdate(result.text)
        return result
    }
    private func makeSession(timeout: TimeInterval) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout * 2
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    struct HTTPFailure: LocalizedError {
        let status:Int
        var errorDescription:String? { "Provider HTTP \(status). Check model, API key, quota and endpoint." }
    }
}
