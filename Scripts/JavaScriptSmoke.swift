import Foundation

@main struct JavaScriptSmoke {
    static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:root) }
        let module = try WorkspaceFiles.create(root:root,path:"lib/index.cjs")
        try Data("module.exports = {answer:42}".utf8).write(to:module)
        let js = JavaScriptRuntime(root:root)
        let value = await js.execute("console.log(require('../lib').answer, process.argv[2], __dirname)",entryPath:"src/main.js",arguments:["hello"])
        guard value.succeeded, value.output.contains("42 hello src") else { fatalError(value.output) }
        let denied = await js.execute("require('../../outside')",entryPath:"src/main.js")
        guard !denied.succeeded else { fatalError("Traversal accepted") }
        let repl = await js.execute("1+2",reset:true)
        guard repl.succeeded, repl.output.contains("3") else { fatalError(repl.output) }
        print("JavaScriptCore nested entry, CLI arguments, traversal rejection and REPL PASS")
    }
}
