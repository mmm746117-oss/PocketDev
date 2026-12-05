#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p PortableTests/Sources PortableTests/Tests
cp App/{WorkspaceFiles,LocalCommands,CommandSession,CodeIntelligence,IndexCapabilities,WorkspaceIndex,LocalIntelligence,LanguageServerProtocol,LSPBridgeRequest,AgentProtocol,AgentContext,AgentEditBatch,RemoteRunProtocol,ProjectLibrary,EditorFind,EditorProductivity}.swift PortableTests/Sources/
cp Tests/{WorkspaceTests,WorkspaceIndexTests,LocalIntelligenceTests,LanguageServerProtocolTests,LSPBridgeRequestTests,AgentProtocolTests,AgentEditBatchTests,RemoteRunProtocolTests,ProjectLibraryTests,EditorFindTests,EditorProductivityTests}.swift PortableTests/Tests/
swift test --package-path PortableTests
