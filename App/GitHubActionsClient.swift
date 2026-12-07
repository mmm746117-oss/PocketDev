import CryptoKit
import Foundation

final class GitHubActionsClient: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func metadata<T: Decodable>(_ type: T.Type, operation: GitHubActionsProtocol.Operation,
                                repository: GitHubActionsProtocol.Repository, token: String) async throws -> T {
        let request = try GitHubActionsProtocol.request(operation, repository: repository, token: token)
        let response = try await read(request, status: [200], limit: 2 * 1024 * 1024)
        return try GitHubActionsProtocol.decode(type, from: response.data)
    }

    func dispatch(workflow: Int, ref: String, inputs: [String: String] = [:], repository: GitHubActionsProtocol.Repository, token: String) async throws -> Int? {
        let request = try GitHubActionsProtocol.request(.dispatch(workflow: workflow, ref: ref, inputs: inputs), repository: repository, token: token)
        let response = try await read(request, status: [200, 204], limit: 64 * 1024)
        if response.http.statusCode == 204 { return nil }
        let receipt = try GitHubActionsProtocol.decode(GitHubActionsProtocol.DispatchReceipt.self, from: response.data)
        guard receipt.workflowRunId > 0 else { throw GitHubActionsProtocol.Failure.response }
        return receipt.workflowRunId
    }

    func cancel(run: Int, repository: GitHubActionsProtocol.Repository, token: String) async throws {
        let request = try GitHubActionsProtocol.request(.cancel(run), repository: repository, token: token)
        _ = try await read(request, status: [202], limit: 64 * 1024)
    }

    func export(_ artifact: GitHubActionsProtocol.Artifact, repository: GitHubActionsProtocol.Repository, token: String) async throws -> Data {
        guard artifact.mayExport, let checksum = artifact.sha256 else { throw GitHubActionsProtocol.Failure.archive }
        let request = try GitHubActionsProtocol.request(.archive(artifact.id), repository: repository, token: token)
        let redirect = try await read(request, status: [302], limit: 0)
        guard let location = redirect.http.value(forHTTPHeaderField: "Location") else { throw GitHubActionsProtocol.Failure.archive }
        let asset = try GitHubActionsProtocol.assetRequest(location)
        let response = try await read(asset, status: [200], limit: artifact.sizeInBytes)
        let data = response.data
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard data.count == artifact.sizeInBytes, actual == checksum,
              data.starts(with: [0x50, 0x4b, 0x03, 0x04]) else { throw GitHubActionsProtocol.Failure.archive }
        return data
    }

    private func read(_ request: URLRequest, status: Set<Int>, limit: Int) async throws -> (data: Data, http: HTTPURLResponse) {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 180
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw GitHubActionsProtocol.Failure.response }
        guard status.contains(http.statusCode) else { throw GitHubActionsProtocol.Failure.http(http.statusCode) }
        if limit == 0 { return (Data(), http) }
        guard http.expectedContentLength <= Int64(limit) else { throw GitHubActionsProtocol.Failure.archive }
        var data = Data()
        if http.expectedContentLength > 0 { data.reserveCapacity(Int(http.expectedContentLength)) }
        for try await byte in bytes {
            guard data.count < limit else { throw GitHubActionsProtocol.Failure.archive }
            data.append(byte)
            if data.count & 0x3fff == 0 { try Task.checkCancellation() }
        }
        try Task.checkCancellation()
        return (data, http)
    }
}
