import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum AgentModelCatalog {
    static let byteLimit = 512 * 1024
    private static let pageLimit = 4
    private static let modelLimit = 500

    struct Result: Equatable, Sendable {
        let models: [String]
        let limited: Bool
    }

    enum Failure: LocalizedError {
        case malformed

        var errorDescription: String? { "The provider returned an unsupported model catalog. You can enter a model ID manually." }
    }

    static func url(provider: AgentProtocol.Provider, endpoint: String) throws -> URL {
        let validated = try AgentProtocol.endpoint(provider: provider, input: endpoint, model: "catalog")
        guard var components = URLComponents(url: validated, resolvingAgainstBaseURL: false) else {
            throw AgentProtocol.Failure.endpoint
        }
        switch provider {
        case .compatible:
            // Work on the encoded path so a changed prefix cannot send credentials to a different route.
            let suffix = "/chat/completions"
            guard components.percentEncodedPath.hasSuffix(suffix) else { throw AgentProtocol.Failure.endpoint }
            components.percentEncodedPath = String(components.percentEncodedPath.dropLast(suffix.count)) + "/models"
        case .anthropic:
            components.path = "/v1/models"
        case .gemini:
            components.path = "/v1beta/models"
        }
        guard let url = components.url else { throw AgentProtocol.Failure.endpoint }
        return url
    }

    static func load(provider: AgentProtocol.Provider, endpoint: String, key: String,
                     fetch: (URLRequest) async throws -> Data) async throws -> Result {
        guard AgentProtocol.validKey(key) else { throw AgentProtocol.Failure.credential }
        let base = try url(provider: provider, endpoint: endpoint)
        var models = Set<String>()
        var seenCursors = Set<String>()
        var cursor: String?
        for page in 0..<pageLimit {
            try Task.checkCancellation()
            let request = try request(provider: provider, base: base, key: key, cursor: cursor)
            let data = try await fetch(request)
            try Task.checkCancellation()
            let (ids, nextCursor) = try parse(data, provider: provider)
            models.formUnion(ids)
            if models.count > modelLimit || (models.count == modelLimit && nextCursor != nil) {
                return Result(models: Array(models.sorted().prefix(modelLimit)), limited: true)
            }
            guard let nextCursor else { return Result(models: models.sorted(), limited: false) }
            guard seenCursors.insert(nextCursor).inserted else { throw Failure.malformed }
            if page == pageLimit - 1 { return Result(models: models.sorted(), limited: true) }
            cursor = nextCursor
        }
        throw Failure.malformed
    }

    private static func request(provider: AgentProtocol.Provider, base: URL, key: String,
                                cursor: String?) throws -> URLRequest {
        guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            throw AgentProtocol.Failure.endpoint
        }
        var headers = ["Accept": "application/json"]
        switch provider {
        case .compatible:
            headers["Authorization"] = "Bearer " + key
        case .anthropic:
            headers["x-api-key"] = key
            headers["anthropic-version"] = "2023-06-01"
            components.queryItems = [URLQueryItem(name: "limit", value: "100")]
            if let cursor { components.queryItems?.append(URLQueryItem(name: "after_id", value: cursor)) }
        case .gemini:
            headers["x-goog-api-key"] = key
            components.queryItems = [URLQueryItem(name: "pageSize", value: "100")]
            if let cursor { components.queryItems?.append(URLQueryItem(name: "pageToken", value: cursor)) }
        }
        // Form-style query decoders interpret a literal plus as a space.
        if let query = components.percentEncodedQuery {
            components.percentEncodedQuery = query.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = components.url else { throw AgentProtocol.Failure.endpoint }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.allHTTPHeaderFields = headers
        return request
    }

    private static func parse(_ data: Data, provider: AgentProtocol.Provider) throws -> ([String], String?) {
        guard data.count <= byteLimit else { throw AgentProtocol.Failure.limit }
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw Failure.malformed
        }

        let ids: [String]
        var cursor: String?
        switch provider {
        case .compatible, .anthropic:
            guard let entries = object["data"] as? [[String: Any]] else { throw Failure.malformed }
            ids = entries.compactMap { $0["id"] as? String }
            if provider == .anthropic, object["has_more"] as? Bool == true {
                guard let next = object["last_id"] as? String else { throw Failure.malformed }
                cursor = next
            }
        case .gemini:
            // The API can omit the empty array on a page with no models.
            guard let entries = (object["models"] ?? []) as? [[String: Any]],
                  object["error"] == nil else { throw Failure.malformed }
            ids = entries.compactMap { entry in
                guard let name = entry["name"] as? String, name.hasPrefix("models/"),
                      let methods = entry["supportedGenerationMethods"] as? [String],
                      methods.contains("generateContent") else { return nil }
                return String(name.dropFirst("models/".count))
            }
            if let next = object["nextPageToken"], !(next is NSNull) {
                guard let token = next as? String else { throw Failure.malformed }
                if !token.isEmpty { cursor = token }
            }
        }
        if let cursor, !(1...1024).contains(cursor.utf8.count) || cursor.utf8.contains(where: { !(33...126).contains($0) }) {
            throw Failure.malformed
        }
        return (ids.filter { AgentProtocol.validModel($0, for: provider) }, cursor)
    }
}
