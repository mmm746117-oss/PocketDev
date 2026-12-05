#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p PortableTests/Sources PortableTests/Tests
cp App/{WorkspaceFiles,LocalCommands,CommandSession,CodeIntelligence,IndexCapabilities,WorkspaceIndex,LocalIntelligence,LanguageServerProtocol,LSPBridgeRequest,AgentProtocol,AgentContext,AgentEditBatch}.swift PortableTests/Sources/
cp Tests/{WorkspaceTests,WorkspaceIndexTests,LocalIntelligenceTests,LanguageServerProtocolTests,LSPBridgeRequestTests,AgentProtocolTests,AgentEditBatchTests}.swift PortableTests/Tests/
swift test --package-path PortableTests
