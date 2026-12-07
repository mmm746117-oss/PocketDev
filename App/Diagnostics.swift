import SwiftUI
import UniformTypeIdentifiers

enum DiagnosticSuite {
    static func check(_ name: String, _ body: () async throws -> String) async -> DiagnosticResult {
        let start = Date()
        do {
            let detail = try await body()
            return DiagnosticResult(name: name, outcome: "PASS", detail: detail, milliseconds: Date().timeIntervalSince(start)*1000)
        } catch {
            return DiagnosticResult(name: name, outcome: "FAIL", detail: error.localizedDescription, milliseconds: Date().timeIntervalSince(start)*1000)
        }
    }
    static func require(_ condition: Bool, _ detail: String) throws {
        if !condition { throw NSError(domain: "PocketDev.Diagnostics", code: 1, userInfo: [NSLocalizedDescriptionKey: detail]) }
    }
    static func skip(_ name: String) -> DiagnosticResult {
        DiagnosticResult(name: name, outcome: "SKIP", detail: "Not included in this build", milliseconds: 0)
    }
    static func online() async -> [DiagnosticResult] {
        #if NATIVE_GIT
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("PocketDev-Online-" + UUID().uuidString)
        do { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
        catch { return [DiagnosticResult(name: "Online test workspace", outcome: "FAIL", detail: error.localizedDescription, milliseconds: 0)] }
        defer { try? FileManager.default.removeItem(at: root) }
        let git = GitService(root: root)
        let url = "https://github.com/octocat/Hello-World.git"
        let clone = await check("Public HTTPS clone") {
            let result = await git.run(.clone(url, "sample", "", ""))
            try require(result.status == 0, result.output)
            return result.output
        }
        guard clone.outcome == "PASS" else {
            return [clone] + ["HTTPS fetch", "Clean upstream pull", "Remote destination protection"].map { DiagnosticResult(name: $0, outcome: "SKIP", detail: "Public clone prerequisite failed", milliseconds: 0) }
        }
        let child = GitService(root: root.appendingPathComponent("sample"))
        let fetch = await check("HTTPS fetch") {
            let result = await child.run(.fetch("", "", url))
            try require(result.status == 0, result.output)
            return result.output
        }
        let pull = await check("Clean upstream pull") {
            let result = await child.run(.pull("", "", url))
            try require(result.status == 0, result.output)
            return result.output
        }
        let safety = await check("Remote destination protection") {
            let rejected = await child.run(.fetch("diagnostic", "non-secret-test-value", "https://example.invalid/other.git"))
            try require(rejected.status != 0 && rejected.output.contains("destination mismatch"), rejected.output)
            let origin = await child.run(.origin)
            try require(origin.status == 0 && origin.output.contains(url), origin.output)
            let duplicate = await child.run(.addOrigin("https://example.invalid/other.git"))
            try require(duplicate.status != 0, "Existing origin replaced")
            let unchanged = await child.run(.origin)
            try require(unchanged.status == 0 && unchanged.output == origin.output, unchanged.output)
            return "Mismatched credentials rejected; existing origin preserved."
        }
        return [clone, fetch, pull, safety]
        #else
        return [skip("Online Git")]
        #endif
    }
    static func run() async -> [DiagnosticResult] {
        var results: [DiagnosticResult] = []
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("PocketDev-Diagnostics-"+UUID().uuidString, isDirectory: true).resolvingSymlinksInPath()
        do { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
        catch { return [DiagnosticResult(name: "Temporary workspace", outcome: "FAIL", detail: error.localizedDescription, milliseconds: 0)] }
        defer { try? FileManager.default.removeItem(at: root) }
        results.append(await check("Workspace persistence and traversal") {
            let file = try WorkspaceFiles.create(root: root, path: "src/input.txt")
            try "alpha\nbeta\n".write(to: file, atomically: true, encoding: .utf8)
            let actual = try String(contentsOf: file, encoding: .utf8)
            try require(actual == "alpha\nbeta\n", actual)
            let rejected = (try? WorkspaceFiles.create(root: root, path: "../escape")) == nil
            try require(rejected, "Traversal accepted")
            return "Atomic write, read and traversal rejection"
        })
        results.append(await check("Local commands") {
            let engine = CommandSession(root: root)
            let actual = try await engine.execute("cat src/input.txt")
            try require(actual.contains("alpha") && actual.contains("beta"), actual)
            return actual
        })
        #if NATIVE_SHELL
        results.append(await check("Native shell pipeline") {
            guard let lease = RuntimeGate.shared.acquire() else { throw NSError(domain: "Runtime busy", code: 1) }
            defer { RuntimeGate.shared.release(lease) }
            let engine = NativeShellBackend(root: root)
            let output = try await engine.execute("cat src/input.txt | grep alpha > result.txt")
            let actual = try String(contentsOf: root.appendingPathComponent("result.txt"), encoding: .utf8)
            try require(actual == "alpha\n" && !output.contains("[exit"), output + actual)
            return actual
        })
        #else
        results.append(skip("Native shell pipeline"))
        #endif
        #if NATIVE_PYTHON
        results.append(await check("CPython arithmetic and imports") {
            guard let lease = RuntimeGate.shared.acquire() else { throw NSError(domain: "Runtime busy", code: 1) }
            defer { RuntimeGate.shared.release(lease) }
            let library = Bundle.main.resourceURL!.appendingPathComponent("python3.13")
            PDResetPythonConsole()
            defer { PDResetPythonConsole() }
            let status = await CommandPanel.python.execute(source: "import sys, os\nprint(sys.executable)\nprint(\"math framework exists:\", os.path.isfile(os.path.join(os.path.dirname(sys.executable), \"Frameworks/math.framework/math\")))\nimport math\nprint(sum(range(101)), math.isqrt(81))", library: library)
            let actual = PDDrainPythonOutput() + status
            try require(actual.contains("5050 9") && !actual.contains("[exit"), actual)
            return actual
        })
        #else
        results.append(skip("CPython arithmetic and imports"))
        #endif
        #if NATIVE_GIT
        results.append(await check("Offline Git lifecycle") {
            let git = GitService(root: root)
            let initResult = await git.run(.initialize)
            try require(initResult.status == 0, initResult.output)
            let staged = await git.run(.stage("src/input.txt"))
            try require(staged.status == 0, staged.output)
            let commit = await git.run(.commit(name: "Diagnostics", email: "test@example.invalid", message: "Self test"))
            try require(commit.status == 0, commit.output)
            let empty = await git.run(.commit(name: "Diagnostics", email: "test@example.invalid", message: "Empty"))
            try require(empty.status != 0, "Empty commit accepted")
            let branch = await git.run(.createBranch("diagnostics-branch"))
            try require(branch.status == 0, branch.output)
            let branches = await git.run(.branches)
            try require(branches.status == 0 && branches.output.contains("diagnostics-branch"), branches.output)
            try "changed\n".write(to: root.appendingPathComponent("src/input.txt"), atomically: true, encoding: .utf8)
            let diff = await git.run(.diff(false))
            try require(diff.status == 0 && diff.output.contains("+changed"), diff.output)
            let rejected = await git.run(.switchBranch("diagnostics-branch"))
            try require(rejected.status != 0, "Dirty checkout accepted")
            let all = await git.run(.stageAll)
            try require(all.status == 0, all.output)
            let unstaged = await git.run(.unstageAll)
            try require(unstaged.status == 0, unstaged.output)
            let stagedDiff = await git.run(.diff(true))
            try require(stagedDiff.status == 0 && stagedDiff.output == "No changes.", stagedDiff.output)
            let restaged = await git.run(.stageAll)
            try require(restaged.status == 0, restaged.output)
            let second = await git.run(.commit(name: "Diagnostics", email: "test@example.invalid", message: "Second"))
            try require(second.status == 0, second.output)
            let switched = await git.run(.switchBranch("diagnostics-branch"))
            try require(switched.status == 0, switched.output)
            let restored = try String(contentsOf: root.appendingPathComponent("src/input.txt"), encoding: .utf8)
            try require(restored == "alpha\nbeta\n", restored)
            return commit.output + "\nBranch, diff, stage all and checkout verified"
        })
        #else
        results.append(skip("Offline Git lifecycle"))
        #endif
        results.append(await check("Native JavaScriptCore") {
            let js = JavaScriptRuntime()
            let first = await js.execute("var n = 42; console.log(n)")
            try require(first.succeeded && first.output.contains("42"), first.output)
            let second = await js.execute("n * 2")
            try require(second.succeeded && second.output.contains("84"), second.output)
            let failure = await js.execute("throw new Error('diagnostic')")
            try require(!failure.succeeded && failure.output.contains("diagnostic"), failure.output)
            let reset = await js.execute("typeof n", reset: true)
            try require(reset.succeeded && reset.output.contains("undefined"), reset.output)
            return "Console, persistent context, exceptions and reset verified."
        })
        results.append(await check("JavaScript workspace access") {
            let file = try WorkspaceFiles.create(root: root, path: "js-data.json")
            try Data("{\"answer\":42}".utf8).write(to: file)
            let js = JavaScriptRuntime(root: root)
            let read = await js.execute("workspace.readJSON('js-data.json').answer")
            try require(read.succeeded && read.output.contains("42"), read.output)
            for path in ["../js-data.json", "/etc/passwd", ".git/config"] {
                let denied = await js.execute("workspace.readText('\(path)')")
                try require(!denied.succeeded, "Unexpected read: " + path)
            }
            return "JSON read and forbidden path rejection verified."
        })
        results.append(await check("JavaScript local modules") {
            let helper = try WorkspaceFiles.create(root: root, path: "jsmodules/helper.js")
            try Data("module.exports = { double: n => n * 2 };".utf8).write(to: helper)
            let entry = try WorkspaceFiles.create(root: root, path: "jsmodules/entry.js")
            try Data("module.exports = require('./helper').double(21);".utf8).write(to: entry)
            let js = JavaScriptRuntime(root: root)
            let result = await js.execute("require('./jsmodules/entry')")
            try require(result.succeeded && result.output.contains("42"), result.output)
            let denied = await js.execute("require('../outside')")
            try require(!denied.succeeded, "Traversal module unexpectedly loaded")
            return "Nested local module and traversal rejection verified."
        })
        results.append(await check("Offline code intelligence") {
            let language = CodeIntelligence.Language.detect(URL(fileURLWithPath: "sample.py"))
            let symbols = CodeIntelligence.symbols(in: "class Example:\n    def process(self):\n        pass", language: language)
            try require(language == .python && symbols.map(\.name) == ["Example", "process"] && symbols.map(\.line) == [1, 2], "Incorrect declaration index")
            let candidates = CodeIntelligence.completions(prefix: "pr", symbols: symbols, language: language)
            try require(candidates.contains("print") && candidates.contains("process"), "Missing completion candidates")
            return "Language detection, declaration lines and prefix suggestions verified."
        })
        results.append(await check("Workspace search and navigation") {
            let file = try WorkspaceFiles.create(root: root, path: "search-fixture/example.py")
            try Data("Needle\r\nother\r\nneedle\n".utf8).write(to: file)
            let excluded = try WorkspaceFiles.create(root: root, path: "node_modules/search.txt")
            try Data("needle".utf8).write(to: excluded)
            let insensitive = try WorkspaceSearch.find(root: root, query: "needle")
            try require(insensitive.matches.count == 2 && insensitive.matches.map(\.line) == [1, 3] && insensitive.matches.allSatisfy { $0.file == file }, "Incorrect matches or exclusion")
            let sensitive = try WorkspaceSearch.find(root: root, query: "needle", caseSensitive: true)
            try require(sensitive.matches.count == 1 && sensitive.matches.first?.line == 3, "Case-sensitive search failed")
            try require(EditorJump.range(in: "Needle\r\nother\r\nneedle\n", line: 3)?.location == 15, "CRLF navigation failed")
            return "Cross-file search, case matching, generated directory exclusion and CRLF line navigation verified."
        })
        results.append(await check("Persistent workspace symbol index") {
            let fixture = root.appendingPathComponent("index-fixture", isDirectory: true)
            try FileManager.default.createDirectory(at: fixture, withIntermediateDirectories: true)
            let database = root.appendingPathComponent(".diagnostic-index/symbols.sqlite")
            let first = try WorkspaceFiles.create(root: fixture, path: "a.py")
            let second = try WorkspaceFiles.create(root: fixture, path: "b.py")
            let excluded = try WorkspaceFiles.create(root: fixture, path: "node_modules/excluded.py")
            try Data("def process():\r\n    pass\r\n".utf8).write(to: first)
            try Data("def project():\n    pass\n".utf8).write(to: second)
            try Data("def prohibited(): pass".utf8).write(to: excluded)
            let t0 = Date()
            let cold = try await WorkspaceIndexService.shared.refresh(root: fixture, database: database)
            let coldMS = Date().timeIntervalSince(t0) * 1000
            let t1 = Date()
            let warm = try await WorkspaceIndexService.shared.refresh(root: fixture, database: database)
            let warmMS = Date().timeIntervalSince(t1) * 1000
            try require(cold.parsed == 2 && warm.parsed == 0 && warm.reused == 2, "Incremental reuse failed")
            let candidates = try WorkspaceIndex.completions(database: database, prefix: "pr", language: .python, excluding: "a.py")
            try require(candidates == ["project"], "Cross-file prefix/exclusion failed: " + candidates.joined(separator: ","))
            let found = try WorkspaceIndex.declarations(database: database, query: "cess")
            try require(found.count == 1 && found.first?.path == "a.py" && found.first?.line == 1, "Persistent declaration lookup failed")
            let ranked = CodeIntelligence.completions(prefix: "pr", symbols: [.init(name: "process", line: 1)], language: .python, workspace: ["project","process"])
            try require(ranked == ["process","project","print"], "Ranking/deduplication failed")
            try Data("def updated(): pass\n".utf8).write(to: first, options: .atomic)
            try FileManager.default.removeItem(at: second)
            let changed = try await WorkspaceIndexService.shared.refresh(root: fixture, database: database)
            let current = try WorkspaceIndex.declarations(database: database, query: "")
            try require(changed.parsed == 1 && changed.removed == 1 && current.map(\.name) == ["updated"], "Update/deletion failed")
            return String(format: "2 files; cold %.1f ms, unchanged %.1f ms; reuse, ranking, persistence, exclusion and deletion passed. FTS5=%@, trigram=%@", coldMS, warmMS, cold.fts5 ? "yes" : "no", cold.trigram ? "yes" : "no")
        })
        results.append(await check("Offline Python static intelligence") {
            let sample = "items = []\ndef work(items: str):\n    items.up"
            let completion = LocalIntelligence.completion(source:sample,cursor:sample.utf16.count,prefix:"up",language:.python)
            try require(completion.override == ["upper"], "Scoped member completion failed")
            let reference = "value = 1\r\n# value\r\nprint('value')\r\nprint(value)"
            let result = LocalIntelligence.inspect(source:reference,cursor:reference.utf16.count-1,language:.python)
            try require(result?.binding?.type == "int" && result?.references.map(\.line) == [1,4], "Static reference resolution failed")
            return "Scoped annotation/literal completion, declaration and masked candidate references; no code executed."
        })
        results.append(await check("LSP wire protocol and UTF-16 positions") {
            let frame = try LanguageServerProtocol.encode(["jsonrpc":"2.0","id":1,"result":"🐈"])
            var decoder = LanguageServerProtocol.Decoder()
            let head = try decoder.push(Data(frame.prefix(7)))
            let tail = try decoder.push(Data(frame.dropFirst(7)))
            let position = try LanguageServerProtocol.Position.fromOffset(5,source:"a🐈\r\nb")
            try require(head.isEmpty && tail.count == 1 && tail.first?["result"] as? String == "🐈" && position.line == 1 && position.character == 0, "Framing or UTF-16 conversion failed")
            return "Fragmented LSP JSON-RPC frame and CRLF/UTF-16 coordinates verified; no language server connected."
        })
        results.append(await check("Live intelligence request safety") {
            let denied = (try? LSPBridgeRequest.endpoint("http://example.invalid/lsp")) == nil
            let traversal = (try? LSPBridgeRequest.body(path:"../secret.py",source:"x",cursor:1,language:.python,method:.hover)) == nil
            let items:[[String:Any]] = [["label":"print"],["label":"process","command":["command":"run"]],["label":"project","insertTextFormat":2]]
            try require(denied && traversal && LSPBridgeRequest.insertionCandidates(items,prefix:"pr") == ["print"], "Unsafe bridge request or completion accepted")
            return "HTTPS-only endpoint, traversal rejection and plain-identifier insertion verified. No network request or source upload."
        })
        results.append(await check("JavaScript nested CommonJS entry and arguments") {
            let entry = try WorkspaceFiles.create(root:root,path:"js-entry/sub/main.js")
            let sibling = try WorkspaceFiles.create(root:root,path:"js-entry/lib/index.cjs")
            try Data("module.exports = {answer: 42};".utf8).write(to:sibling)
            let source = "console.log(require('../lib').answer, __filename, __dirname, process.argv[2]);"
            try Data(source.utf8).write(to:entry)
            let js = JavaScriptRuntime(root:root)
            let result = await js.execute(source,entryPath:"js-entry/sub/main.js",arguments:["hello"])
            let denied = await js.execute("require('../../../outside')",entryPath:"js-entry/sub/main.js")
            try require(result.succeeded && result.output.contains("42 js-entry/sub/main.js js-entry/sub hello") && !denied.succeeded,"Nested entry or traversal test failed: " + result.output)
            return "Real JavaScriptCore CommonJS nested directory lookup, process.argv, relative metadata and traversal denial passed."
        })
        #if NATIVE_WASM
        results.append(await check("Native WebAssembly interpreter") {
            let sum = await WasmRuntime.execute(bytes:WasmRuntime.addFixture,export:"add",args:[19,23])
            let spin = await WasmRuntime.execute(bytes:WasmRuntime.spinFixture,export:"spin",args:[])
            let invalid = await WasmRuntime.execute(bytes:Data("not wasm".utf8),export:"add",args:[])
            try require(sum.succeeded && sum.output == "42" && !spin.succeeded && spin.output.lowercased().contains("fuel") && !invalid.succeeded, "Wasm result, fuel or validation failed")
            let metadata = await WasmRuntime.numeric(bytes:WasmRuntime.addFixture,export:nil)
            let dynamic = await WasmRuntime.numeric(bytes:WasmRuntime.addFixture,export:"add",arguments:"19 23")
            let bad = await WasmRuntime.numeric(bytes:WasmRuntime.addFixture,export:"add",arguments:"19")
            try require(metadata.succeeded && metadata.output == "add\ti32,i32\ti32" && dynamic.succeeded && dynamic.output == "i32: 42" && !bad.succeeded, "Dynamic Wasm export inspection or typed invocation failed")
            return "Native import-free Wasm returned 42; signature inspection, typed calls, wrong arity, infinite loop fuel and invalid binary verified."
        })
        #endif
        results.append(await check("Coding agent offline safety and protocol") {
            let request = try AgentProtocol.payload(provider:.compatible,endpoint:AgentProtocol.Provider.compatible.defaultEndpoint,key:"fixture-key",model:"fixture",mode:.explain,prompt:"Explain",path:"private.py",source:nil,maxTokens:1024)
            let body = String(decoding:request.body,as:UTF8.self)
            let proposal = try AgentProtocol.proposal(#"{"explanation":"fix","replacement":"new"}"#)
            let stale = (try? AgentProtocol.validateEdit(expected:"old",current:"changed",replacement:proposal.replacement)) == nil
            try require(!body.contains("private.py") && !body.contains("fixture-key") && stale && proposal.replacement == "new","Agent consent or stale edit validation failed")
            return "Provider payload, omitted file context, strict proposal and stale-edit rejection verified offline. No model call or credential required."
        })
        results.append(await check("Coding agent reference context boundaries") {
            let path = "agent-fixture/example.py"
            let file = try WorkspaceFiles.create(root:root,path:path)
            try Data("print(42)".utf8).write(to:file)
            let snapshot = try AgentContext.read(root:root,path:path)
            let denied = (try? AgentContext.read(root:root,path:"../example.py")) == nil
            let duplicate = (try? AgentContext.validate([snapshot,snapshot],activePath:"main.py",activeSource:nil)) == nil
            try require(snapshot.text == "print(42)" && denied && duplicate,"Context boundary failure")
            return "Explicit text snapshot, traversal rejection and duplicate rejection verified; no API calls."
        })
        results.append(await check("Coding agent approved multi-file changes") {
            let paths = ["agent-batch/a.py","agent-batch/b.py"]
            var snapshots:[AgentContext.Snapshot] = []
            for path in paths {
                let file = try WorkspaceFiles.create(root:root,path:path)
                try Data("old".utf8).write(to:file)
                snapshots.append(.init(path:path,text:"old"))
            }
            let plan = try AgentEditBatch.parse(#"{"explanation":"fixture","changes":[{"path":"agent-batch/a.py","replacement":"one"},{"path":"agent-batch/b.py","replacement":"two"}]}"#,allowed:snapshots)
            do {
                try AgentEditBatch.apply(root:root,plan:plan,allowed:snapshots) { data,url in
                    if url.lastPathComponent == "b.py" { throw CocoaError(.fileWriteNoPermission) }
                    try data.write(to:url,options:.atomic)
                }
                throw NSError(domain:"Expected rollback",code:1)
            } catch let e as AgentEditBatch.Failure {
                try require(e.message.contains("rolled back"),e.message)
            }
            let a = try AgentContext.read(root:root,path:paths[0])
            try require(a.text == "old","Rollback failed")
            try AgentEditBatch.apply(root:root,plan:plan,allowed:snapshots)
            let b = try AgentContext.read(root:root,path:paths[1])
            try require(b.text == "two","Batch write failed")
            return "Two-file replacement, injected write failure and rollback verified; no user files or API calls."
        })
        results.append(await check("Remote execution request boundaries") {
            let request = try RemoteRunProtocol.body(language:.rust,operation:.compile,source:"fn main() {}")
            let result = try RemoteRunProtocol.parse(Data(#"{"status":"ok","output":"fixture","milliseconds":1}"#.utf8))
            let invalid = (try? RemoteRunProtocol.endpoint("http://localhost/run")) == nil
            let wrongOperation = (try? RemoteRunProtocol.body(language:.python,operation:.compile,source:"pass")) == nil
            try require(!request.isEmpty && result.output == "fixture" && invalid && wrongOperation,"Remote protocol boundary failure")
            let files:[AgentContext.Snapshot]=[.init(path:"main.c",text:"int main(){}"),.init(path:"helper.h",text:"int answer(void);")]
            let bundle=try RemoteRunProtocol.projectBody(language:.c,operation:.run,entry:"main.c",files:files)
            let denied=(try? RemoteRunProtocol.projectBody(language:.c,operation:.run,entry:"main.c",files:files+[.init(path:"../bad.c",text:"")])) == nil
            try require(!bundle.isEmpty && denied,"Remote bundle validation failed")
            return "Offline single-file and bundle payload, path, endpoint and response checks verified; no remote connection or source upload."
        })
        results.append(await check("Workspace Pro folder explorer and safe file operations") {
            let folder=root.appendingPathComponent("explorer-fixture",isDirectory:true)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            _=try WorkspaceFiles.create(root:folder,path:"src/main.py")
            _=try WorkspaceFiles.createFolder(root:folder,path:"empty")
            let entries=try WorkspaceFiles.explorer(root:folder).entries
            let collapsed=WorkspaceFiles.visibleEntries(entries,expanded:[]).map(\.path)
            let opened=WorkspaceFiles.visibleEntries(entries,expanded:["src"]).map(\.path)
            try require(collapsed==["empty","src"] && opened==["empty","src","src/main.py"],"Explorer hierarchy mismatch")
            let refused=(try? WorkspaceFiles.removeEntry(root:folder,path:"src",directory:true)) == nil
            _=try WorkspaceFiles.renameFile(root:folder,path:"src/main.py",newName:"app.py")
            try WorkspaceFiles.removeEntry(root:folder,path:"empty",directory:true)
            try require(refused && FileManager.default.fileExists(atPath:folder.appendingPathComponent("src/app.py").path),"Unsafe file operation")
            return "Real empty directories, expansion, safe rename, empty-folder removal and nonempty-folder rejection verified."
        })
        results.append(await check("Managed projects and staged import") {
            let docs=root.appendingPathComponent("projects-fixture",isDirectory:true)
            try FileManager.default.createDirectory(at:docs,withIntermediateDirectories:true)
            let original=try ProjectLibrary.root(documents:docs,name:ProjectLibrary.legacy)
            try Data("keep".utf8).write(to:original.appendingPathComponent("main.py"))
            try ProjectLibrary.create(documents:docs,name:"Isolated")
            let isolated=try ProjectLibrary.root(documents:docs,name:"Isolated")
            _=try ProjectLibrary.importFile(original.appendingPathComponent("main.py"),into:isolated)
            let duplicate=(try? ProjectLibrary.importFile(original.appendingPathComponent("main.py"),into:isolated)) == nil
            try require(duplicate && (try? Data(contentsOf:isolated.appendingPathComponent("main.py"))) == Data("keep".utf8),"Project import or collision failure")
            try require((try ProjectLibrary.names(documents:docs)).count==2,"Project enumeration failure")
            return "Separate project roots and no-overwrite import verified; default workspace retained."
        })
        results.append(await check("Workspace layout and command discovery") {
            let layout = WorkspaceLayout(mode: .focus, explorerWidth: 10, assistantWidth: 500)
            let state = EditorSession.store("", project: "fixture", tabs: ["a.swift"], active: "a.swift",
                                            layout: layout, split: "b.swift", splitVertical: true,
                                            positions: ["b.swift": .init(cursor: 4, scrollY: 90)])
            let reopened = EditorSession.restore(state, project: "fixture", available: ["a.swift", "b.swift"])
            try require(reopened.layout?.explorerWidth == 180 && reopened.layout?.assistantWidth == 460 &&
                        reopened.split == "b.swift" && reopened.splitVertical == true &&
                        reopened.positions?["b.swift"]?.scrollY == 90, "Layout or second editor restore failed")
            try require(WorkspaceFuzzyQuery("ga").score(primary: "GitHub Actions") == 400 &&
                        WorkspaceFuzzyQuery("a.sw").rankPaths(["README.md", "src/a.swift"]) == ["src/a.swift"],
                        "Command discovery or Quick Open ranking failed")
            return "Project session, panel bounds and fuzzy discovery fixtures passed."
        })
        results.append(await check("Explorer duplicate protects existing files") {
            let file = try WorkspaceFiles.create(root: root, path: "copy-fixture/source.bin")
            let bytes = Data([0, 255, 10])
            try bytes.write(to: file)
            let duplicate = try WorkspaceFiles.copyFile(root: root, path: "copy-fixture/source.bin", destination: "copy-fixture/duplicate.bin")
            let blocked = (try? WorkspaceFiles.copyFile(root: root, path: "copy-fixture/source.bin", destination: "copy-fixture/DUPLICATE.bin")) == nil
            let copyBytes = try Data(contentsOf: duplicate)
            let sourceBytes = try Data(contentsOf: file)
            try require(blocked && copyBytes == bytes && sourceBytes == bytes,
                        "Duplicate bytes or destination collision protection failed")
            return "Binary source preserved and occupied destination rejected."
        })
        results.append(await check("AI edit syntax preflight") {
            try await AgentEditSyntax.validate(path: "fixture.json", replacement: #"{"literal":"\\n"}"#)
            let malformedJSON = (try? await AgentEditSyntax.validate(path: "fixture.json", replacement: #"{\n"x":1}"#)) == nil
            let malformedCommonJS = (try? await AgentEditSyntax.validate(path: "fixture.cjs", replacement: "const =")) == nil
            try require(malformedJSON && malformedCommonJS, "An invalid JSON or CommonJS proposal passed preflight.")
            if WorkspaceTaskRunner.pythonAvailable {
                try await AgentEditSyntax.validate(path: "fixture.py", replacement: "raise RuntimeError('a syntax check must not run this')\n")
                let malformedPython = (try? await AgentEditSyntax.validate(path: "fixture.py", replacement: "def run():\\n    pass")) == nil
                try require(malformedPython, "Escaped structural Python line breaks passed preflight.")
                return "JSON, CommonJS and CPython rejected malformed proposals. The Python fixture was compiled without running it."
            }
            return "JSON and CommonJS rejected malformed proposals. This build has no bundled CPython."
        })
        results.append(await check("Editor find, replace and UTF-16 navigation") {
            let source="😀 cat CAT scatter\r\ncat\n"
            let options=EditorFind.Options(wholeWord:true)
            let hits=try EditorFind.search(source,query:"cat",options:options).hits
            let replaced=try EditorFind.replace(source,query:"cat",options:options,replacement:"dog")
            try require(hits.map(\.range.location)==[3,7,20] && replaced=="😀 dog dog scatter\r\ndog\n","Find or replacement mismatch")
            try require(EditorFind.lineOffset(source,line:2)==20,"CRLF line offset mismatch")
            return "Whole-word search, case matching, UTF-16 ranges, replacement and CRLF navigation verified."
        })
        results.append(await check("Editor snippets and JSON formatting") {
            let rows=[EditorProductivity.Snippet(name:"Print",body:"print(42)")]
            let decoded=EditorProductivity.decodeSnippets(try EditorProductivity.encodeSnippets(rows))
            let formatted=try EditorProductivity.formatJSON(#"{"a":1e+03,"a":-0}"#,indent:2)
            try require(decoded==rows && formatted=="{\n  \"a\": 1e+03,\n  \"a\": -0\n}\n","Snippet persistence or JSON token preservation failure")
            return "Snippet serialization and whitespace-only JSON formatting verified."
        })
        results.append(await check("Workspace replacement and tab session isolation") {
            let folder=root.appendingPathComponent("replace-fixture",isDirectory:true)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            try Data("cat CAT scatter".utf8).write(to:folder.appendingPathComponent("a.py"))
            try Data("cat".utf8).write(to:folder.appendingPathComponent("b.py"))
            let plan=try WorkspaceReplace.prepare(root:folder,query:"cat",options:.init(wholeWord:true),replacement:"dog")
            try require(!plan.limited && plan.changes.count==2, "Replacement plan mismatch (changes \(plan.changes.count), scanned \(plan.scanned), skipped \(plan.skipped), limited \(plan.limited))")
            try WorkspaceReplace.apply(root:folder,plan:plan,selected:["a.py"])
            let actual=try String(contentsOf:folder.appendingPathComponent("a.py"),encoding:.utf8)
            let other=try String(contentsOf:folder.appendingPathComponent("b.py"),encoding:.utf8)
            let session=EditorSession.store("[]",project:"One",tabs:["a.py","b.py"],active:"a.py")
            let restored=EditorSession.restore(session,project:"One",available:["b.py"])
            try require(actual=="dog dog scatter" && other=="cat" && restored.tabs==["b.py"] && restored.active==nil,"Replacement or tab restoration mismatch")
            return "Selective replacement and missing-path-safe session restoration verified."
        })
        results.append(await check("Editor syntax detection and sampled overview") {
            let map=try EditorOverview.build("😀\r\n    abc\n\tfoo\n")
            try require(EditorSyntax.allCases.count-1==34 && EditorSyntax.detect("src/main.TSX") == .tsx && map.lineCount==4 && map.rows.map(\.indent)==[0,4,4] && map.line(at:1)==4,"Syntax mode or overview mismatch")
            return "34 syntax mode mappings and Unicode line overview verified; native grammar rendering is a manual UI check."
        })
        results.append(await check("Line commands and selective occurrences") {
            let source="😀\r\n    cat\r\nlast"
            guard let edit=try EditorLineEdit.prepare(source,selection:NSRange(location:4,length:9),operation:.duplicate,indent:4,prefix:nil) else{throw CocoaError(.fileWriteUnknown)}
            let result=(source as NSString).replacingCharacters(in:edit.range,with:edit.replacement)
            let text="cat cat cat"
            let hits=try EditorFind.search(text,query:"cat",options:.init()).hits
            let replaced=try EditorFind.replace(text,query:"cat",options:.init(),replacement:"dog",selectedRanges:Set([hits[0].range,hits[2].range]))
            try require(result=="😀\r\n    cat\r\n    cat\r\nlast" && replaced=="dog cat dog","Line operation or selective replacement mismatch")
            return "Unicode line editing and nonadjacent occurrence replacement verified."
        })
        results.append(await check("AI streaming response completion guard") {
            var stream=AgentStream()
            let wire="data: "+#"{"choices":[{"delta":{"content":"hello"},"finish_reason":"stop"}]}"#+"\n\ndata: [DONE]\n\n"
            for byte in wire.utf8{try stream.feed(byte)}
            let complete=try stream.finish()
            var interrupted=AgentStream()
            for byte in wire.components(separatedBy:"data: [DONE]").first!.utf8{try interrupted.feed(byte)}
            try require(complete.text=="hello" && (try? interrupted.finish())==nil,"Streaming completion guard failure")
            return "Final answer requires stop and DONE; incomplete streams cannot become proposals."
        })
        results.append(await check("AI provider model discovery request") {
            let catalog = try await AgentModelCatalog.load(provider: .compatible,
                endpoint: "https://provider.example/tenant/v1/chat/completions", key: "fixture-key") { request in
                try require(request.url?.absoluteString == "https://provider.example/tenant/v1/models" &&
                    request.httpMethod == "GET" && request.httpBody == nil &&
                    request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-key",
                    "Model metadata request had unexpected destination, method or headers")
                return Data(#"{"data":[{"id":"org/coder"},{"id":"org/coder"},{"id":"invalid model"}]}"#.utf8)
            }
            try require(catalog.models == ["org/coder"] && !catalog.limited, "Model catalog parsing mismatch")
            return "Model metadata request and response verified using an offline fixture."
        })
        results.append(await check("Workspace Trash recovery") {
            let project = root.appendingPathComponent("trash-fixture-project", isDirectory: true)
            let storage = root.appendingPathComponent("trash-fixture-storage", isDirectory: true)
            try FileManager.default.createDirectory(at: project, withIntermediateDirectories: false)
            let file = try WorkspaceFiles.create(root: project, path: "data.bin")
            let expected = Data([0, 255, 1])
            try expected.write(to: file)
            let entry = try WorkspaceTrash.move(root: project, storage: storage, path: "data.bin", directory: false)
            let listing = try WorkspaceTrash.list(storage: storage)
            try require(!FileManager.default.fileExists(atPath: file.path) && listing.entries == [entry], "Trash did not retain the item.")
            try WorkspaceTrash.restore(entry, root: project, storage: storage)
            let restored = try Data(contentsOf: file)
            try require(restored == expected, "Restored bytes differ.")
            return "Disposable binary file moved to Trash and restored byte-for-byte."
        })
        results.append(await check("Versioned project tasks") {
            let project = root.appendingPathComponent("project-task-fixture", isDirectory: true)
            try FileManager.default.createDirectory(at: project, withIntermediateDirectories: false)
            let manifest = try WorkspaceFiles.create(root: project, path: WorkspaceTaskFile.path)
            let config = try WorkspaceFiles.create(root: project, path: "settings.json")
            let definition = #"{"version":1,"tasks":[{"id":"check","name":"Check settings","kind":"validate_json","path":"settings.json"}]}"#
            try Data(definition.utf8).write(to: manifest)
            try Data(#"{"ready":true}"#.utf8).write(to: config)
            let catalog = try WorkspaceTaskFile.load(root: project)
            guard let task = catalog.tasks.first else { throw CocoaError(.fileReadCorruptFile) }
            let review = try WorkspaceTaskFile.review(task, catalog: catalog, root: project)
            try WorkspaceTaskFile.verify(review, root: project)
            let outcome = try await WorkspaceTaskRunner.run(task.step, source: review.source, root: project)
            try require(outcome.passed, outcome.output)
            return "A disposable project manifest selected and ran a real JSON validation task."
        })
        return results
    }
}

struct DiagnosticDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct DiagnosticsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var results: [DiagnosticResult] = []
    @State private var busy = false
    @State private var exporting = false
    @State private var document = DiagnosticDocument(data: Data())
    @State private var error: String?
    @State private var feedback = UXFeedback()
    @State private var showFeedback = false
    @State private var confirmDetailedExport = false
    @State private var exportName = "PocketDev-diagnostics-summary"
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("Run All Tests (Offline + Online)") {
                        busy = true
                        Task {
                            results = []
                            results = await DiagnosticSuite.run()
                            results += await DiagnosticSuite.online()
                            busy = false
                        }
                    }.disabled(busy)
                    Button("Run Offline Tests Only") {
                        busy = true
                        Task {
                            results = await DiagnosticSuite.run()
                            busy = false
                        }
                    }.accessibilityIdentifier("diagnostics.run-offline").disabled(busy)
                    if busy { ProgressView("Running native tests…") }
                    Text("Online tests clone a public sample into temporary storage. No push or credentials.") .font(.caption)
                    Text("Uses disposable files. Manual UI and interactive input checks are not included.")
                        .font(.caption)
                }
                Section("Results") {
                    LabeledContent("Build", value: Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "unknown")
                    if !results.isEmpty {
                        Text("\(results.filter { $0.outcome == "PASS" }.count)/\(results.count) passed · \(results.filter { $0.outcome == "FAIL" }.count) failed · \(results.filter { $0.outcome == "SKIP" }.count) skipped").font(.headline)
                    }
                    ForEach(results) { result in
                        VStack(alignment: .leading) {
                            Text(result.outcome + " — " + result.name).font(.headline)
                            Text(result.detail).font(.caption.monospaced()).textSelection(.enabled)
                            Text(String(format: "%.1f ms", result.milliseconds)).font(.caption)
                        }
                    }
                }
                exportSection
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Diagnostics")
            .toolbar { Button("Done") { dismiss() }.disabled(busy) }
            .interactiveDismissDisabled(busy)
            .confirmationDialog("Export diagnostic details?", isPresented: $confirmDetailedExport, titleVisibility: .visible) {
                Button("Export with details") { export(detailed: true) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Details may include file paths, test output or error messages. Review the saved report before sharing it.")
            }
            .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: exportName) { result in
                if case .failure(let failure) = result { error = failure.localizedDescription }
            }
        }
    }
    private var exportSection: some View {
        Section("Export and feedback") {
            DisclosureGroup("Optional feedback", isExpanded: $showFeedback) {
                Picker("Workflow", selection: $feedback.workflow) {
                    ForEach(UXFeedback.Workflow.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Picker("Result", selection: $feedback.result) {
                    ForEach(UXFeedback.Result.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Picker("Main difficulty", selection: $feedback.difficulty) {
                    ForEach(UXFeedback.Difficulty.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }.disabled(busy)
            Button("Export summary") { export(detailed: false) }
                .accessibilityIdentifier("diagnostics.export-summary")
                .disabled(busy || (results.isEmpty && feedback.isEmpty))
            Text("Saves build information, test names, outcomes, timings, and your optional feedback to a file you choose.")
                .font(.caption)
            Button("Export with details…") { confirmDetailedExport = true }
                .disabled(busy || results.isEmpty)
        }
    }

    private func export(detailed: Bool) {
        do {
            let report = DiagnosticReport(
                version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown",
                build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown",
                revision: Bundle.main.object(forInfoDictionaryKey: "PocketDevRevision") as? String ?? "unknown",
                osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
                date: Date(),
                results: results
            )
            document = DiagnosticDocument(data: try report.export(detailed: detailed, feedback: feedback))
            exportName = detailed ? "PocketDev-diagnostics" : "PocketDev-diagnostics-summary"
            exporting = true
        } catch {
            self.error = error.localizedDescription
        }
    }
}
