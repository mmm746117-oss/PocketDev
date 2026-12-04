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
    func execute(source: String, library: URL, repl: Bool = false, reset: Bool = false) async -> String {
        await withCheckedContinuation { continuation in
            state.condition.lock()
            guard !state.stopped, state.pending.count < 8 else {
                state.condition.unlock()
                continuation.resume(returning: "Python worker unavailable or busy.")
                return
            }
            state.pending.append {
                var status: Int32 = 0
                let output = PDRunPython(source, library, repl, reset, &status)
                continuation.resume(returning: status == 0 ? output : output + "\n[exit \(status)]")
            }
            state.condition.signal()
            state.condition.unlock()
        }
    }
    // Keep one worker for the app lifetime; do not recreate after interpreter initialization.
}
