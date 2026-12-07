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

    func testRouterMakesLocalAndNetworkOptionsExplicit() {
        let js = URL(fileURLWithPath: "/project/main.js")
        let source = ExecutionRouter.choices(file: js, pythonAvailable: false)
        XCTAssertEqual(source.filter(\.available).map(\.backend), [.local, .remoteWorker, .githubActions])
        let empty = ExecutionRouter.choices(file: nil, pythonAvailable: true)
        XCTAssertEqual(empty.filter(\.available).map(\.backend), [.githubActions])
        let python = URL(fileURLWithPath: "/project/main.py")
        XCTAssertFalse(ExecutionRouter.choices(file: python, pythonAvailable: false)[0].available)
        XCTAssertTrue(ExecutionRouter.choices(file: python, pythonAvailable: true)[0].available)
    }
}
