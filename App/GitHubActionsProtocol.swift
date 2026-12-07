import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum GitHubActionsProtocol {
    static let archiveLimit = 64 * 1024 * 1024

    struct Repository: Equatable, Sendable {
        let name: String

        init(_ value: String) throws {
            let parts = value.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 2, (1...39).contains(parts[0].utf8.count),
                  (1...100).contains(parts[1].utf8.count),
                  parts[0].utf8.allSatisfy({ Self.alphanumeric($0) || $0 == 45 }),
                  parts[1].utf8.allSatisfy({ Self.alphanumeric($0) || [45, 46, 95].contains($0) }),
                  parts[1] != ".", parts[1] != ".." else { throw Failure.repository }
            name = value
        }

        private static func alphanumeric(_ byte: UInt8) -> Bool {
            (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
        }

        func webRun(_ id: Int) -> URL? {
            guard id > 0 else { return nil }
            return URL(string: "https://github.com/\(name)/actions/runs/\(id)")
        }
    }

    struct Workflows: Decodable { let workflows: [Workflow] }
    struct Workflow: Decodable, Identifiable {
        let id: Int
        let name: String
        let path: String
        let state: String
    }

    struct Runs: Decodable { let workflowRuns: [Run] }
    struct Run: Decodable, Identifiable {
        let id: Int
        let name: String?
        let runNumber: Int
        let headBranch: String?
        let headSha: String
        let status: String
        let conclusion: String?

        var mayCancel: Bool {
            id > 0 && ["queued", "in_progress", "waiting", "requested", "pending"].contains(status)
        }
    }

    struct Jobs: Decodable { let jobs: [Job] }
    struct Job: Decodable, Identifiable {
        let id: Int
        let name: String
        let status: String
        let conclusion: String?
    }

    struct Artifacts: Decodable { let artifacts: [Artifact] }
    struct Artifact: Decodable, Identifiable {
        let id: Int
        let name: String
        let sizeInBytes: Int
        let expired: Bool
        let digest: String?

        var sha256: String? {
            guard let digest, digest.hasPrefix("sha256:"), digest.utf8.count == 71 else { return nil }
            let hash = String(digest.dropFirst(7)).lowercased()
            guard hash.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
            return hash
        }

        var mayExport: Bool { id > 0 && !expired && (1...archiveLimit).contains(sizeInBytes) && sha256 != nil }
    }

    struct Codespaces: Decodable { let codespaces: [Codespace] }
    struct Codespace: Decodable, Identifiable {
        let id: Int
        let name: String
        let displayName: String?
        let state: String
        let webUrl: String?

        var browserURL: URL? {
            guard (1...100).contains(name.utf8.count),
                  name.utf8.allSatisfy({ (48...57).contains($0) || (97...122).contains($0) || $0 == 45 }),
                  let webUrl, let components = URLComponents(string: webUrl), components.scheme == "https",
                  components.user == nil, components.password == nil, components.port == nil,
                  components.query == nil, components.fragment == nil else { return nil }
            if components.host == name + ".github.dev", components.path.isEmpty || components.path == "/" {
                return components.url
            }
            if components.host == "github.com", components.path == "/codespaces/" + name {
                return components.url
            }
            return nil
        }
    }

    struct DispatchReceipt: Decodable { let workflowRunId: Int }

    enum Operation {
        case workflows, recentRuns, run(Int), jobs(Int), jobLog(Int), artifacts(Int), archive(Int), codespaces
        case dispatch(workflow: Int, ref: String, inputs: [String: String] = [:])
        case cancel(Int)
    }

    enum Failure: LocalizedError {
        case repository, ref, token, inputs, invalid, response, archive, http(Int)

        var errorDescription: String? {
            switch self {
            case .repository: return "Enter a GitHub repository as owner/repository."
            case .ref: return "Enter a valid Git branch or tag."
            case .token: return "Enter a valid GitHub token with access to this repository."
            case .inputs: return "Enter up to ten workflow inputs as a JSON object with string values, within 16 KiB."
            case .invalid: return "Invalid GitHub workflow, run or artifact identifier."
            case .response: return "GitHub returned an unexpected response."
            case .archive: return "The artifact expired, exceeded 64 MiB or could not be verified."
            case .http(let status):
                switch status {
                case 401: return "GitHub rejected the token. Check that it is valid."
                case 403, 429: return "GitHub denied access or rate-limited the request. Check repository permissions and try later."
                case 404: return "GitHub could not find this resource or the token cannot access it."
                case 409: return "The GitHub run changed. Refresh and try again."
                case 422: return "GitHub rejected these settings. Check the branch, workflow_dispatch trigger and required inputs."
                default: return "GitHub request failed (HTTP \(status))."
                }
            }
        }
    }

    static func request(_ operation: Operation, repository: Repository, token: String) throws -> URLRequest {
        guard token.utf8.count <= 256, token.utf8.allSatisfy({ (33...126).contains($0) }) else { throw Failure.token }
        var relativePath: String
        var query: [URLQueryItem] = []
        var body: Data?
        var method = "GET"
        var actionsPrefix = "/actions"
        func id(_ value: Int) throws -> String {
            guard value > 0 else { throw Failure.invalid }
            return String(value)
        }
        switch operation {
        case .workflows: relativePath = "/workflows"; query = [URLQueryItem(name: "per_page", value: "50")]
        case .codespaces:
            guard !token.isEmpty else { throw Failure.token }
            actionsPrefix = ""
            relativePath = "/codespaces"
            query = [URLQueryItem(name: "per_page", value: "30")]
        case .recentRuns: relativePath = "/runs"; query = [URLQueryItem(name: "per_page", value: "30")]
        case .run(let run): relativePath = "/runs/" + (try id(run))
        case .jobs(let run): relativePath = "/runs/" + (try id(run)) + "/jobs"; query = [URLQueryItem(name: "per_page", value: "50")]
        case .jobLog(let job): relativePath = "/jobs/" + (try id(job)) + "/logs"
        case .artifacts(let run): relativePath = "/runs/" + (try id(run)) + "/artifacts"; query = [URLQueryItem(name: "per_page", value: "50")]
        case .archive(let artifact): relativePath = "/artifacts/" + (try id(artifact)) + "/zip"
        case .dispatch(let workflow, let ref, let inputs):
            guard !token.isEmpty else { throw Failure.token }
            guard validRef(ref) else { throw Failure.ref }
            relativePath = "/workflows/" + (try id(workflow)) + "/dispatches"
            method = "POST"
            struct DispatchBody: Encodable {
                let ref: String
                let inputs: [String: String]?
            }
            try validateInputs(inputs)
            body = try JSONEncoder().encode(DispatchBody(ref: ref, inputs: inputs.isEmpty ? nil : inputs))
        case .cancel(let run):
            guard !token.isEmpty else { throw Failure.token }
            relativePath = "/runs/" + (try id(run)) + "/cancel"
            method = "POST"
        }

        var endpoint = URLComponents()
        endpoint.scheme = "https"
        endpoint.host = "api.github.com"
        endpoint.path = "/repos/" + repository.name + actionsPrefix + relativePath
        endpoint.queryItems = query.isEmpty ? nil : query
        guard let url = endpoint.url else { throw Failure.invalid }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        if !token.isEmpty { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        return request
    }

    static func parseInputs(_ source: String) throws -> [String: String] {
        if source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [:] }
        guard source.utf8.count <= 16_384,
              let inputs = try? JSONDecoder().decode([String: String].self, from: Data(source.utf8)) else {
            throw Failure.inputs
        }
        try validateInputs(inputs)
        return inputs
    }

    private static func validateInputs(_ inputs: [String: String]) throws {
        guard inputs.count <= 10, inputs.reduce(0, { $0 + $1.key.utf8.count + $1.value.utf8.count }) <= 16_384,
              inputs.allSatisfy({ key, value in
                  (1...100).contains(key.utf8.count) &&
                  key.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [45, 95].contains($0) }
                      && !value.contains("\0")
              }) else { throw Failure.inputs }
    }

    static func validRef(_ ref: String) -> Bool {
        (1...240).contains(ref.utf8.count) && !ref.hasPrefix("-") && !ref.hasSuffix(".") && !ref.contains("..") &&
        ref.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [45, 46, 47, 95].contains($0) } &&
        ref.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { !$0.isEmpty && !$0.hasPrefix(".") && !$0.hasSuffix(".lock") }
    }

    static func assetRequest(_ location: String) throws -> URLRequest {
        guard let components = URLComponents(string: location), components.scheme == "https",
              let host = components.host?.lowercased(), components.user == nil, components.password == nil,
              components.port == nil, components.fragment == nil,
              host.hasSuffix(".actions.githubusercontent.com") || host.hasSuffix(".blob.core.windows.net"),
              let url = components.url else { throw Failure.archive }
        return URLRequest(url: url)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do { return try decoder.decode(type, from: data) }
        catch { throw Failure.response }
    }
}
