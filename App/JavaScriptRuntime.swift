import Foundation
import JavaScriptCore

final class JavaScriptRuntime: @unchecked Sendable {
    struct Result: Sendable {
        let output: String
        let succeeded: Bool
    }
    private let queue = DispatchQueue(label: "PocketDev.JavaScript")
    private var context: JSContext?
    private var transcript = ""
    private var failure = false
    private let root: URL?
    init(root: URL? = nil) { self.root = root?.resolvingSymlinksInPath().standardizedFileURL }

    func execute(_ source: String, reset: Bool = false) async -> Result {
        guard source.utf8.count <= 2_000_000 else {
            return Result(output: "Source exceeds 2 MB.", succeeded: false)
        }
        guard !Task.isCancelled, let lease = RuntimeGate.shared.acquire() else {
            return Result(output: "Another runtime is busy or cancelled.", succeeded: false)
        }
        defer { RuntimeGate.shared.release(lease) }
        return await withCheckedContinuation { continuation in
            queue.async {
                self.transcript = ""
                self.failure = false
                if reset { self.context = nil }
                if self.context == nil {
                    guard let context = JSContext() else {
                        continuation.resume(returning: Result(output: "JavaScriptCore initialization failed.", succeeded: false))
                        return
                    }
                    self.context = context
                    context.exceptionHandler = { [weak self] _, exception in
                        self?.failure = true
                        self?.append(exception?.toString() ?? "JavaScript exception")
                    }
                    let log: @convention(block) (String) -> Void = { [weak self] value in self?.append(value) }
                    context.setObject(log, forKeyedSubscript: "__pdLog" as NSString)
                    let read: @convention(block) (String) -> String? = { [weak self] path in
                        guard let self else { return nil }
                        return try? self.readWorkspace(path)
                    }
                    context.setObject(read, forKeyedSubscript: "__pdRead" as NSString)
                    context.evaluateScript("""
                    globalThis.workspace = Object.freeze({
                        readText(path) {
                            if (typeof path !== 'string') throw new TypeError('Expected relative path');
                            const value = __pdRead(path);
                            if (typeof value !== 'string') throw new Error('Workspace read denied or failed');
                            return value;
                        },
                        readJSON(path) { return JSON.parse(this.readText(path)); }
                    });
                    """)
                    context.evaluateScript("""
                    (() => {
                        const read = workspace.readText;
                        const cache = new Map();
                        const compile = Function;
                        function load(path, parent = '') {
                            if (typeof path !== 'string' || !path.startsWith('./'))
                                throw new Error('Only explicit relative local modules are supported');
                            const parts = path.slice(2).split('/');
                            if (parts.some(p => !p || p.startsWith('.') || p.includes(String.fromCharCode(92))))
                                throw new Error('Invalid module path');
                            let key = parent + parts.join('/');
                            if (!key.endsWith('.js') && !key.endsWith('.json')) key += '.js';
                            if (cache.has(key)) return cache.get(key).exports;
                            if (cache.size >= 128) throw new Error('Module cache limit reached');
                            const source = read(key);
                            const module = { exports: {} };
                            cache.set(key, module);
                            try {
                                if (key.endsWith('.json')) module.exports = JSON.parse(source);
                                else {
                                    const directory = key.slice(0, key.lastIndexOf('/') + 1);
                                    compile('module', 'exports', 'require', source)(module, module.exports, p => load(p, directory));
                                }
                                return module.exports;
                            } catch (error) {
                                cache.delete(key);
                                throw error;
                            }
                        }
                        globalThis.require = path => load(path);
                    })();
                    """)
                    context.evaluateScript("globalThis.console = { log: (...args) => __pdLog(args.map(String).join(' ')), error: (...args) => __pdLog(args.map(String).join(' ')) };")
                }
                if let value = self.context?.evaluateScript(source), !value.isUndefined, !self.failure {
                    self.append(value.toString() ?? "")
                }
                continuation.resume(returning: Result(output: self.transcript, succeeded: !self.failure))
            }
        }
    }

    private func readWorkspace(_ path: String) throws -> String {
        guard let root, path.utf8.count <= 4096 else { throw CocoaError(.fileReadNoPermission) }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains("\\") && !$0.contains("\0") }) else {
            throw CocoaError(.fileReadNoPermission)
        }
        var file = root
        for part in parts {
            file.appendPathComponent(String(part))
            guard try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
                throw CocoaError(.fileReadNoPermission)
            }
        }
        guard try WorkspaceFiles.safeFile(root: root, file: file) else { throw CocoaError(.fileReadNoPermission) }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 1_048_577) ?? Data()
        guard data.count <= 1_048_576, let value = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadCorruptFile) }
        return value
    }
    private func append(_ value: String) {
        let limit = 65536
        guard transcript.utf8.count < limit else { return }
        let remaining = limit - transcript.utf8.count
        transcript += String(decoding: value.utf8.prefix(max(0, remaining - 1)), as: UTF8.self) + "\n"
    }
}
