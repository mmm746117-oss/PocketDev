import Foundation

/// OpenAI-compatible data-only SSE. No tool calls, no reasoning text in the answer.
struct AgentStream {
    enum Failure: LocalizedError {
        case malformed, limit, incomplete, truncated, reasoningOnly, unsupported
        var errorDescription: String? {
            switch self {
            case .malformed: return "Invalid provider stream. Disable streaming if your model does not support it."
            case .limit: return "Provider stream exceeded its size limit."
            case .incomplete: return "Stream ended without a complete final answer. No edit applied."
            case .truncated: return "Output token limit reached. Increase the budget or request a smaller change."
            case .reasoningOnly: return "Provider returned reasoning but no final answer."
            case .unsupported: return "Provider returned an unsupported response or tool call. No edit applied."
            }
        }
    }
    struct Usage: Equatable, Sendable {
        let input: Int
        let output: Int
    }
    struct Result: Sendable {
        let text: String
        let usage: Usage?
    }
    private var line = Data()
    private var event = Data()
    private var total = 0
    private var textBytes = 0
    private var sawCR = false
    private var stopped = false
    private var reasoning = false
    private(set) var text = ""
    private(set) var done = false
    private var usage: Usage?
    static let wireLimit = 2 * 1024 * 1024
    mutating func feed(_ byte: UInt8) throws {
        guard !done else { return }
        total += 1
        guard total <= Self.wireLimit else { throw Failure.limit }
        if byte == 10 && sawCR { sawCR = false; return }
        sawCR = byte == 13
        if byte == 10 || byte == 13 {
            try consumeLine()
            line.removeAll(keepingCapacity:true)
        } else {
            guard line.count < 262144 else { throw Failure.limit }
            line.append(byte)
        }
    }
    private mutating func consumeLine() throws {
        if line.isEmpty {
            if !event.isEmpty {
                let data = event
                event.removeAll(keepingCapacity:true)
                try consume(data)
            }
            return
        }
        guard let value = String(data:line,encoding:.utf8) else { throw Failure.malformed }
        if value.hasPrefix(":") { return }
        if value == "event: error" || value == "event:error" { throw Failure.unsupported }
        guard value == "data" || value.hasPrefix("data:") else { return }
        var part = value == "data" ? Substring() : value.dropFirst(5)
        if part.hasPrefix(" ") { part = part.dropFirst() }
        guard event.count + part.utf8.count + 1 <= 262144 else { throw Failure.limit }
        if !event.isEmpty { event.append(10) }
        event.append(contentsOf:part.utf8)
    }
    private mutating func consume(_ data: Data) throws {
        if data == Data("[DONE]".utf8) {
            guard stopped else { throw Failure.incomplete }
            done = true; return
        }
        guard let object = (try? JSONSerialization.jsonObject(with:data)) as? [String:Any], object["error"] == nil,
              let choices = object["choices"] as? [[String:Any]], choices.count <= 1 else { throw Failure.malformed }
        if let u = object["usage"] as? [String:Any], let i = u["prompt_tokens"] as? Int, let o = u["completion_tokens"] as? Int,
           (0...1_000_000_000).contains(i), (0...1_000_000_000).contains(o) { usage = .init(input:i,output:o) }
        guard let choice = choices.first else { return }
        guard !stopped, (choice["index"] as? Int ?? 0) == 0, let delta = choice["delta"] as? [String:Any] else { throw Failure.malformed }
        for key in ["tool_calls","function_call","refusal"] {
            if let value = delta[key], !(value is NSNull) { throw Failure.unsupported }
        }
        if let thought = delta["reasoning_content"] as? String, !thought.isEmpty { reasoning = true }
        if let content = delta["content"], !(content is NSNull) {
            guard let value = content as? String, !value.contains("\0") else { throw Failure.unsupported }
            textBytes += value.utf8.count
            guard textBytes <= 131072 else { throw Failure.limit }
            text += value
        }
        if let finish = choice["finish_reason"], !(finish is NSNull) {
            guard let reason = finish as? String else { throw Failure.malformed }
            if reason == "length" { throw Failure.truncated }
            guard reason == "stop" else { throw Failure.unsupported }
            stopped = true
        }
    }
    func finish() throws -> Result {
        guard done && stopped else { throw Failure.incomplete }
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { throw reasoning ? Failure.reasoningOnly : Failure.incomplete }
        return Result(text:text,usage:usage)
    }
}
