import Foundation
import JavaScriptCore

final class JavaScriptRuntime: @unchecked Sendable {
    struct Result: Sendable {
        let output: String
        let succeeded: Bool
        let accepted: Bool

        init(output: String, succeeded: Bool, accepted: Bool = true) {
            self.output = output
            self.succeeded = succeeded
            self.accepted = accepted
        }
    }
    private let queue = DispatchQueue(label: "PocketDev.JavaScript")
    private var context: JSContext?
    private var transcript = ""
    private var failure = false
    private var bytesRead = 0
    private var readCount = 0
    private let root: URL?
    init(root: URL? = nil) { self.root = root?.resolvingSymlinksInPath().standardizedFileURL }

    func execute(_ source: String, reset: Bool = false, entryPath: String? = nil, arguments: [String] = []) async -> Result {
        guard source.utf8.count <= 2_000_000, arguments.count <= 64,
              arguments.reduce(0, { $0 + $1.utf8.count }) <= 8192 else {
            return Result(output: "Source exceeds 2 MB.", succeeded: false)
        }
        guard !Task.isCancelled, let lease = RuntimeGate.shared.acquire() else {
            return Result(output: "Another runtime is busy or cancelled.", succeeded: false, accepted: false)
        }
        defer { RuntimeGate.shared.release(lease) }
        return await withCheckedContinuation { continuation in
            queue.async {
                self.transcript = ""
                self.failure = false
                self.bytesRead = 0; self.readCount = 0
                if reset || entryPath != nil { self.context = nil }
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
                        function normalize(path, parent) {
                            if (typeof path !== 'string' || path.length > 4096 || !(path.startsWith('./') || path.startsWith('../')))
                                throw new Error('Only explicit relative local modules are supported');
                            const parts = parent.split('/').filter(Boolean);
                            for (const p of path.split('/')) {
                                if (p === '.') continue;
                                if (p === '..') {
                                    if (!parts.length) throw new Error('Module escapes workspace');
                                    parts.pop(); continue;
                                }
                                if (!p || p.startsWith('.') || p.includes(String.fromCharCode(92)) || p.includes(':') || p.includes(String.fromCharCode(0)))
                                    throw new Error('Invalid module path');
                                parts.push(p);
                            }
                            if (!parts.length) throw new Error('Invalid module path');
                            return parts.join('/');
                        }
                        function directory(key) { return key.slice(0, key.lastIndexOf('/') + 1); }
                        function resolve(path, parent) {
                            const base = normalize(path, parent);
                            const known = /\\.(js|cjs|json)$/.test(base);
                            const keys = known ? [base] : [base + '.js', base + '.cjs', base + '.json', base + '/index.js', base + '/index.cjs'];
                            for (const key of keys) {
                                if (cache.has(key)) return [key, null];
                                try { return [key, read(key)]; } catch (_) {}
                            }
                            throw new Error('Local module not found or read limit reached');
                        }
                        function evaluate(key, source, module) {
                            if (key.endsWith('.json')) module.exports = JSON.parse(source);
                            else compile('module', 'exports', 'require', '__filename', '__dirname', source)(
                                module, module.exports, p => load(p, directory(key)), key, directory(key).replace(/\\/$/, ''));
                            return module.exports;
                        }
                        function load(path, parent = '') {
                            const [key, source] = resolve(path, parent);
                            if (cache.has(key)) return cache.get(key).exports;
                            if (cache.size >= 128) throw new Error('Module cache limit reached');
                            const module = { exports: {} };
                            cache.set(key, module);
                            try { return evaluate(key, source, module); }
                            catch (error) { cache.delete(key); throw error; }
                        }
                        globalThis.require = path => load(path);
                        globalThis.__pdRunEntry = (key, source, args) => {
                            const module = { exports: {} };
                            cache.set(key, module);
                            // A small documented CLI argument shim, not Node process.
                            globalThis.process = Object.freeze({argv: Object.freeze(['pocketdev-js', key, ...args])});
                            try { evaluate(key, source, module); }
                            catch (error) { cache.delete(key); throw error; }
                        };
                    })();
                    """)
                    context.evaluateScript("globalThis.console = { log: (...args) => __pdLog(args.map(String).join(' ')), error: (...args) => __pdLog(args.map(String).join(' ')) };")
                }
                if let entryPath {
                    let parts = entryPath.split(separator:"/",omittingEmptySubsequences:false)
                    guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains("\\") && !$0.contains(":") && !$0.contains("\0") }) else {
                        continuation.resume(returning:Result(output:"Invalid script path.",succeeded:false)); return
                    }
                    _ = self.context?.objectForKeyedSubscript("__pdRunEntry")?.call(withArguments:[entryPath,source,arguments])
                } else if let value = self.context?.evaluateScript(source), !value.isUndefined, !self.failure {
                    self.append(value.toString() ?? "")
                }
                continuation.resume(returning: Result(output: self.transcript, succeeded: !self.failure))
            }
        }
    }

    private func readWorkspace(_ path: String) throws -> String {
        guard let root, path.utf8.count <= 4096, readCount < 256, bytesRead < 4_194_304 else { throw CocoaError(.fileReadNoPermission) }
        readCount += 1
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
        let cap = min(1_048_576,4_194_304-bytesRead)
        let data = try handle.read(upToCount:cap+1) ?? Data()
        bytesRead += min(data.count,cap)
        guard data.count <= cap, let value = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadCorruptFile) }
        return value
    }
    private func append(_ value: String) {
        let limit = 65536
        guard transcript.utf8.count < limit else { return }
        let remaining = limit - transcript.utf8.count
        transcript += String(decoding: value.utf8.prefix(max(0, remaining - 1)), as: UTF8.self) + "\n"
    }
}
