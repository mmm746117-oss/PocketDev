import XCTest
@testable import PocketDev

final class GitHubActionsTests: XCTestCase {
    func testGitHubRequestsConfineCredentialsAndRequireWriteIntent() throws {
        let repo = try GitHubActionsProtocol.Repository("owner/repo")
        for input in ["owner/../repo", "owner/repo?here", "owner/repo#", "owner/..", "/repo", "https://github.com/owner/repo"] {
            XCTAssertThrowsError(try GitHubActionsProtocol.Repository(input))
        }
        let browse = try GitHubActionsProtocol.request(.recentRuns, repository: repo, token: "")
        XCTAssertEqual(browse.url?.absoluteString, "https://api.github.com/repos/owner/repo/actions/runs?per_page=30")
        XCTAssertNil(browse.value(forHTTPHeaderField: "Authorization"))
        let log = try GitHubActionsProtocol.request(.jobLog(123), repository: repo, token: "fixture")
        XCTAssertEqual(log.url?.path, "/repos/owner/repo/actions/jobs/123/logs")
        XCTAssertEqual(log.httpMethod, "GET")
        XCTAssertThrowsError(try GitHubActionsProtocol.request(.jobLog(-1), repository: repo, token: "fixture"))
        XCTAssertThrowsError(try GitHubActionsProtocol.request(.cancel(42), repository: repo, token: ""))
        XCTAssertThrowsError(try GitHubActionsProtocol.request(.jobs(0), repository: repo, token: "example"))
        for input in ["-main", "main..other", "bad//path", "foo/.lock", "foo.lock", "foo\nmain"] {
            XCTAssertFalse(GitHubActionsProtocol.validRef(input))
        }
        let dispatch = try GitHubActionsProtocol.request(.dispatch(workflow: 23, ref: "release/v1.0"), repository: repo, token: "example")
        XCTAssertEqual(dispatch.httpMethod, "POST")
        XCTAssertEqual(dispatch.value(forHTTPHeaderField: "Authorization"), "Bearer example")
        XCTAssertEqual(dispatch.url?.path, "/repos/owner/repo/actions/workflows/23/dispatches")
        let body = try XCTUnwrap(dispatch.httpBody)
        XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: body), ["ref": "release/v1.0"])
        let receipt = try GitHubActionsProtocol.decode(GitHubActionsProtocol.DispatchReceipt.self,
                                                        from: Data(#"{"workflow_run_id":42}"#.utf8))
        XCTAssertEqual(receipt.workflowRunId, 42)
    }

    func testWorkflowInputsAreBoundedAndEncodedAsData() throws {
        let repo = try GitHubActionsProtocol.Repository("owner/repo")
        let inputs = try GitHubActionsProtocol.parseInputs(#"{"configuration":"Release","run_tests":"true"}"#)
        let request = try GitHubActionsProtocol.request(.dispatch(workflow: 42, ref: "main", inputs: inputs), repository: repo, token: "fixture")
        let data = try XCTUnwrap(request.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["ref"] as? String, "main")
        XCTAssertEqual(json["inputs"] as? [String: String], inputs)
        XCTAssertThrowsError(try GitHubActionsProtocol.parseInputs(#"{"run_tests":true}"#))
        XCTAssertThrowsError(try GitHubActionsProtocol.parseInputs(#"{"invalid key":"value"}"#))
        XCTAssertThrowsError(try GitHubActionsProtocol.request(.dispatch(workflow: 42, ref: "main", inputs: ["x": String(repeating: "a", count: 16_385)]), repository: repo, token: "fixture"))
    }

    func testSignedAssetBoundaryAndArtifactMetadata() throws {
        let asset = try GitHubActionsProtocol.assetRequest("https://example.blob.core.windows.net/out/archive?sig=fixture")
        XCTAssertNil(asset.value(forHTTPHeaderField: "Authorization"))
        for location in ["http://example.blob.core.windows.net/out", "https://localhost/out",
                         "https://example.blob.core.windows.net.evil.example/out",
                         "https://user@example.blob.core.windows.net/out",
                         "https://example.blob.core.windows.net:8080/out"] {
            XCTAssertThrowsError(try GitHubActionsProtocol.assetRequest(location))
        }
        let hash = String(repeating: "a", count: 64)
        let wire = #"{"artifacts":[{"id":42,"name":"test","size_in_bytes":25,"expired":false,"digest":"sha256:\#(hash)"}]}"#
        let artifacts = try GitHubActionsProtocol.decode(GitHubActionsProtocol.Artifacts.self, from: Data(wire.utf8))
        let artifact = try XCTUnwrap(artifacts.artifacts.first)
        XCTAssertTrue(artifact.mayExport)
        XCTAssertEqual(artifact.sha256, hash)
        XCTAssertFalse(GitHubActionsProtocol.Artifact(id: 1, name: "expired", sizeInBytes: 25,
                                                       expired: true, digest: artifact.digest).mayExport)
        XCTAssertFalse(GitHubActionsProtocol.Artifact(id: 1, name: "large", sizeInBytes: GitHubActionsProtocol.archiveLimit + 1,
                                                       expired: false, digest: artifact.digest).mayExport)
    }

    func testCodespacesRepositoryScopeAndBrowserHandoff() throws {
        let repo = try GitHubActionsProtocol.Repository("owner/repo")
        XCTAssertThrowsError(try GitHubActionsProtocol.request(.codespaces, repository: repo, token: ""))
        let request = try GitHubActionsProtocol.request(.codespaces, repository: repo, token: "fixture")
        XCTAssertEqual(request.url?.absoluteString, "https://api.github.com/repos/owner/repo/codespaces?per_page=30")
        XCTAssertEqual(request.httpMethod, "GET")
        let data = Data(#"{"codespaces":[{"id":2,"name":"sample-name","display_name":"Sample","state":"Available","web_url":"https://sample-name.github.dev"}]}"#.utf8)
        let session = try XCTUnwrap(try GitHubActionsProtocol.decode(GitHubActionsProtocol.Codespaces.self, from: data).codespaces.first)
        XCTAssertEqual(session.browserURL?.host, "sample-name.github.dev")
        for url in ["https://sample-name.github.dev.evil.example", "https://sample-name.github.dev/?token=example",
                    "https://github.com/codespaces/other-name", "http://sample-name.github.dev"] {
            let invalid = GitHubActionsProtocol.Codespace(id: 3, name: "sample-name", displayName: nil, state: "Available", webUrl: url)
            XCTAssertNil(invalid.browserURL)
        }
    }

    func testRouterMakesLocalAndNetworkOptionsExplicit() {
        let js = URL(fileURLWithPath: "/project/main.js")
        let source = ExecutionRouter.choices(file: js, pythonAvailable: false)
        XCTAssertEqual(source.filter(\.available).map(\.backend), [.local, .remoteWorker, .githubActions, .codespaces])
        let empty = ExecutionRouter.choices(file: nil, pythonAvailable: true)
        XCTAssertEqual(empty.filter(\.available).map(\.backend), [.githubActions, .codespaces])
        let python = URL(fileURLWithPath: "/project/main.py")
        XCTAssertFalse(ExecutionRouter.choices(file: python, pythonAvailable: false)[0].available)
        XCTAssertTrue(ExecutionRouter.choices(file: python, pythonAvailable: true)[0].available)
    }
    func testRoutingRequiresMatchingIntentAndAvailableRuntime() {
        let js = URL(fileURLWithPath: "/work/main.js")
        let rust = URL(fileURLWithPath: "/work/main.rs")
        let local = ExecutionRouter.choices(file: js, pythonAvailable: false)
        let worker = ExecutionRouter.choices(file: rust, pythonAvailable: false)
        let noFile = ExecutionRouter.choices(file: nil, pythonAvailable: false)
        XCTAssertEqual(ExecutionRouter.recommendation(for: .script, choices: local), .local)
        XCTAssertEqual(ExecutionRouter.recommendation(for: .script, choices: worker), .remoteWorker)
        XCTAssertNil(ExecutionRouter.recommendation(for: .script, choices: noFile))
        XCTAssertEqual(ExecutionRouter.recommendation(for: .workflow, choices: local), .githubActions)
        XCTAssertEqual(ExecutionRouter.recommendation(for: .environment, choices: noFile), .codespaces)
    }
    func testCapabilitiesDistinguishADetectedProjectManifestFromRunnableSource() {
        XCTAssertEqual(ExecutionCapabilities.projectTools(paths: [
            "Cargo.toml", "go.mod", "modules/package.json", "Desktop.sln", "Docs.md",
        ]), [.cargo, .go, .dotnet])
        let rust = ExecutionCapabilities.forFile(URL(fileURLWithPath: "/project/main.rs"), pythonAvailable: true)
        XCTAssertNil(rust.local)
        XCTAssertEqual(rust.workerOperations, [.compile, .run])
        let java = ExecutionCapabilities.forFile(URL(fileURLWithPath: "/project/Main.java"), pythonAvailable: true)
        XCTAssertNil(java.local)
        XCTAssertTrue(java.workerOperations.isEmpty)
    }

}
