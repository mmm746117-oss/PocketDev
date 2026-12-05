#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p PortableTests/Sources PortableTests/Tests
cp App/{WorkspaceFiles,LocalCommands,CommandSession,CodeIntelligence,IndexCapabilities,WorkspaceIndex,LocalIntelligence,LanguageServerProtocol}.swift PortableTests/Sources/
cp Tests/{WorkspaceTests,WorkspaceIndexTests,LocalIntelligenceTests,LanguageServerProtocolTests}.swift PortableTests/Tests/
swift test --package-path PortableTests
