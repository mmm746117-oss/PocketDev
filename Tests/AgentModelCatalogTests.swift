import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import PocketDev

final class AgentModelCatalogTests: XCTestCase {
    func testCompatiblePreservesOriginAndUsesBodylessGet() async throws {
        let result = try await AgentModelCatalog.load(provider: .compatible,
            endpoint: "https://provider.example:8443/custom%20tenant/v1/chat/completions", key: "fixture-key") { request in
            XCTAssertEqual(request.url?.absoluteString, "https://provider.example:8443/custom%20tenant/v1/models")
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertNil(request.httpBody)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture-key")
            return Data(#"{"data":[{"id":"org/coder:latest"},{"id":"bad id"},{"id":"a"},{"id":"a"}]}"#.utf8)
        }
        XCTAssertEqual(result.models, ["a", "org/coder:latest"])
        XCTAssertFalse(result.limited)

        for endpoint in ["http://provider.example/v1/chat/completions",
                         "https://user:pass@provider.example/v1/chat/completions",
                         "https://provider.example/v1/chat/completions?token=opaque",
                         "https://provider.example/v1/chat/completions#fragment",
                         "https://provider.example/v1/chat%2Fcompletions"] {
            XCTAssertThrowsError(try AgentModelCatalog.url(provider: .compatible, endpoint: endpoint))
        }
        XCTAssertThrowsError(try AgentModelCatalog.url(provider: .anthropic, endpoint: "https://provider.example/v1/messages"))
        XCTAssertThrowsError(try AgentModelCatalog.url(provider: .gemini, endpoint: "https://provider.example/v1beta/models/"))
    }

    func testAnthropicPaginationAndGeminiFiltering() async throws {
        var pages = 0
        let claude = try await AgentModelCatalog.load(provider: .anthropic,
            endpoint: AgentProtocol.Provider.anthropic.defaultEndpoint, key: "fixture-key") { request in
            pages += 1
            XCTAssertEqual(request.url?.host, "api.anthropic.com")
            XCTAssertEqual(request.url?.path, "/v1/models")
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "fixture-key")
            XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2023-06-01")
            let query = URLComponents(url: try XCTUnwrap(request.url), resolvingAgainstBaseURL: false)?.queryItems
            XCTAssertEqual(query?.first { $0.name == "after_id" }?.value, pages == 1 ? nil : "last")
            return Data((pages == 1
                ? #"{"data":[{"id":"claude-a"}],"has_more":true,"last_id":"last"}"#
                : #"{"data":[{"id":"claude-b"}],"has_more":false}"#).utf8)
        }
        XCTAssertEqual(claude.models, ["claude-a", "claude-b"])
        XCTAssertEqual(pages, 2)

        pages = 0
        let gemini = try await AgentModelCatalog.load(provider: .gemini,
            endpoint: AgentProtocol.Provider.gemini.defaultEndpoint, key: "fixture-key") { request in
            pages += 1
            let url = try XCTUnwrap(request.url)
            XCTAssertEqual(url.host, "generativelanguage.googleapis.com")
            XCTAssertEqual(url.path, "/v1beta/models")
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-goog-api-key"), "fixture-key")
            XCTAssertFalse(url.absoluteString.contains("fixture-key"))
            if pages == 2 { XCTAssertTrue(url.absoluteString.contains("%2B")) }
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            XCTAssertEqual(query?.first { $0.name == "pageToken" }?.value, pages == 1 ? nil : "a+=/?&")
            return Data((pages == 1
                ? #"{"models":[{"name":"models/embedding","supportedGenerationMethods":["embedContent"]}],"nextPageToken":"a+=/?&"}"#
                : #"{"models":[{"name":"models/gemini-example","supportedGenerationMethods":["generateContent"]},{"name":"models/bad/path","supportedGenerationMethods":["generateContent"]}]}"#).utf8)
        }
        XCTAssertEqual(gemini.models, ["gemini-example"])
        XCTAssertEqual(pages, 2)
    }

    func testLimitsAndInvalidCursor() async throws {
        var pages = 0
        let limited = try await AgentModelCatalog.load(provider: .anthropic,
            endpoint: AgentProtocol.Provider.anthropic.defaultEndpoint, key: "fixture-key") { _ in
            pages += 1
            return Data(#"{"data":[{"id":"claude-a"}],"has_more":true,"last_id":"cursor-\#(pages)"}"#.utf8)
        }
        XCTAssertEqual(pages, 4)
        XCTAssertTrue(limited.limited)
        XCTAssertEqual(limited.models, ["claude-a"])

        do {
            _ = try await AgentModelCatalog.load(provider: .gemini,
                endpoint: AgentProtocol.Provider.gemini.defaultEndpoint, key: "fixture-key") { _ in
                Data(#"{"nextPageToken":"repeat"}"#.utf8)
            }
            XCTFail("Expected repeated cursor rejection")
        } catch AgentModelCatalog.Failure.malformed {}

        do {
            _ = try await AgentModelCatalog.load(provider: .compatible,
                endpoint: AgentProtocol.Provider.compatible.defaultEndpoint, key: "fixture-key") { _ in
                Data(repeating: 32, count: AgentModelCatalog.byteLimit + 1)
            }
            XCTFail("Expected oversized response rejection")
        } catch AgentProtocol.Failure.limit {}
    }
}
