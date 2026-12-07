import Foundation

// Staged only. One long-lived thread owns CPython; never run on the UI actor.
final class PythonWorker: @unchecked Sendable {
    private final class State: @unchecked Sendable {
        let condition = NSCondition()
        var pending: [() -> Void] = []
        var stopped = false
        func loop() {
            while true {
                condition.lock()
                while pending.isEmpty && !stopped { condition.wait() }
                if pending.isEmpty && stopped { condition.unlock(); return }
                let job = pending.removeFirst()
                condition.unlock()
                autoreleasepool { job() }
            }
        }
    }
    private let state = State()
    private let thread: Thread
    init() {
        let shared = state
        thread = Thread { shared.loop() }
        thread.name = "PocketDev.CPython"
        thread.start()
    }
    struct Result: Sendable {
        let output: String
        let status: Int32
    }
    func execute(source: String, library: URL, repl: Bool = false, reset: Bool = false) async -> String {
        let result = await executeResult(source:source,library:library,repl:repl,reset:reset)
        return result.status == 0 ? result.output : result.output + "\n[exit \(result.status)]"
    }
    func executeResult(source: String, library: URL, repl: Bool = false, reset: Bool = false) async -> Result {
        await submit(unavailable: Result(output: "Python worker unavailable or busy.", status: -1)) {
            var status: Int32 = 0
            let output = PDRunPython(source, library, repl, reset, &status)
            return Result(output: output, status: status)
        }
    }

    func syntaxDiagnostic(source: String, library: URL) async -> String? {
        await submit(unavailable: "Python worker unavailable or busy." as String?) {
            PDCheckPythonSyntax(source, library)
        }
    }

    private func submit<T: Sendable>(unavailable: T, operation: @escaping () -> T) async -> T {
        await withCheckedContinuation { continuation in
            state.condition.lock()
            guard !state.stopped, state.pending.count < 8 else {
                state.condition.unlock()
                continuation.resume(returning: unavailable)
                return
            }
            state.pending.append { continuation.resume(returning: operation()) }
            state.condition.signal()
            state.condition.unlock()
        }
    }
    // Keep one worker for the app lifetime.
}
