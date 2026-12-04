import Foundation

// Process-wide exclusive lease. Acquire before resetting any native console state.
final class RuntimeGate: @unchecked Sendable {
    static let shared = RuntimeGate()
    private let lock = NSLock()
    private var owner: UUID?
    private init() {}
    func acquire() -> UUID? {
        lock.lock(); defer { lock.unlock() }
        guard owner == nil else { return nil }
        let token = UUID()
        owner = token
        return token
    }
    func release(_ token: UUID) {
        lock.lock(); defer { lock.unlock() }
        if owner == token { owner = nil }
    }
}
