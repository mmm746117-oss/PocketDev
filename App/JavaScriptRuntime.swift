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
                    context.evaluateScript("globalThis.console = { log: (...args) => __pdLog(args.map(String).join(' ')), error: (...args) => __pdLog(args.map(String).join(' ')) };")
                }
                if let value = self.context?.evaluateScript(source), !value.isUndefined, !self.failure {
                    self.append(value.toString() ?? "")
                }
                continuation.resume(returning: Result(output: self.transcript, succeeded: !self.failure))
            }
        }
    }

    private func append(_ value: String) {
        let limit = 65536
        guard transcript.utf8.count < limit else { return }
        let remaining = limit - transcript.utf8.count
        transcript += String(decoding: value.utf8.prefix(max(0, remaining - 1)), as: UTF8.self) + "\n"
    }
}
