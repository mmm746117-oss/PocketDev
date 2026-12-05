import Foundation

/// No redirect, no credential persistence, normal system TLS certificate validation.
final class LSPBridgeClient: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
    func request(endpoint:String,token:String,body:Data) async throws -> Data {
        let url = try LSPBridgeRequest.endpoint(endpoint)
        try LSPBridgeRequest.validateToken(token)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 20
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        let session = URLSession(configuration:configuration,delegate:self,delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url:url)
        request.httpMethod = "POST"
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.setValue("Bearer " + token,forHTTPHeaderField:"Authorization")
        request.httpBody = body
        let (bytes,response) = try await session.bytes(for:request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.expectedContentLength <= 524288 else { throw LSPBridgeRequest.Failure.response }
        var data = Data()
        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count < 524288 else { throw LSPBridgeRequest.Failure.response }
            data.append(byte)
        }
        return data
    }
}
