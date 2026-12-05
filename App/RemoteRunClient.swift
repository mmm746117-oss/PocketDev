import Foundation

final class RemoteRunClient:NSObject,URLSessionTaskDelegate,@unchecked Sendable {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping @Sendable (URLRequest?)->Void) { completionHandler(nil) }
    func run(endpoint:String,token:String,body:Data)async throws->RemoteRunProtocol.Result {
        let url=try RemoteRunProtocol.endpoint(endpoint)
        try RemoteRunProtocol.token(token)
        let configuration=URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest=30
        configuration.timeoutIntervalForResource=40
        configuration.httpShouldSetCookies=false
        configuration.urlCache=nil
        configuration.urlCredentialStorage=nil
        let session=URLSession(configuration:configuration,delegate:self,delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        var request=URLRequest(url:url)
        request.httpMethod="POST"
        request.httpBody=body
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
        let (bytes,response)=try await session.bytes(for:request)
        guard let http=response as? HTTPURLResponse,http.statusCode==200,http.expectedContentLength<=524288 else { throw RemoteRunProtocol.Failure.response }
        var data=Data()
        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count<524288 else { throw RemoteRunProtocol.Failure.response }
            data.append(byte)
        }
        return try RemoteRunProtocol.parse(data)
    }
}
