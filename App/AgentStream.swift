import Foundation

/// Bounded text-only SSE for the supported provider wire formats.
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
    private(set) var textBytes = 0
    private var sawCR = false
    private var stopped = false
    private var reasoning = false
    private(set) var text = ""
    private(set) var done = false
    private var usage: Usage?
    private let provider: AgentProtocol.Provider
    private var claudeStarted = false
    private var claudeBlock: String?
    private var claudeIndex = 0
    private var claudeInputTokens: Int?

    init(provider: AgentProtocol.Provider = .compatible) {
        self.provider = provider
    }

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
        if provider == .compatible && data == Data("[DONE]".utf8) {
            guard stopped else { throw Failure.incomplete }
            done = true
            return
        }
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw Failure.malformed
        }
        guard object["error"] == nil else { throw Failure.unsupported }
        switch provider {
        case .compatible: try consumeCompatible(object)
        case .anthropic: try consumeClaude(object)
        case .gemini: try consumeGemini(object)
        }
    }

    private mutating func consumeCompatible(_ object: [String: Any]) throws {
        guard let choices = object["choices"] as? [[String: Any]], choices.count <= 1 else { throw Failure.malformed }
        if let u = object["usage"] as? [String:Any], let i = u["prompt_tokens"] as? Int, let o = u["completion_tokens"] as? Int,
           (0...1_000_000_000).contains(i), (0...1_000_000_000).contains(o) { usage = .init(input:i,output:o) }
        guard let choice = choices.first else { return }
        guard !stopped, (choice["index"] as? Int ?? 0) == 0, let delta = choice["delta"] as? [String:Any] else { throw Failure.malformed }
        for key in ["tool_calls","function_call","refusal"] {
            if let value = delta[key], !(value is NSNull) { throw Failure.unsupported }
        }
        if let thought = delta["reasoning_content"] as? String, !thought.isEmpty { reasoning = true }
        if let content = delta["content"], !(content is NSNull) {
            try appendText(content)
        }
        if let finish = choice["finish_reason"], !(finish is NSNull) {
            try stop(finish, complete: "stop", truncated: "length")
        }
    }
    private mutating func consumeClaude(_ object: [String: Any]) throws {
        guard let type = object["type"] as? String else { throw Failure.malformed }
        if type == "ping" { return }
        let index = object["index"] as? Int
        switch type {
        case "message_start":
            guard !claudeStarted, let message = object["message"] as? [String: Any],
                  message["role"] as? String == "assistant",
                  let content = message["content"] as? [[String: Any]], content.isEmpty else { throw Failure.malformed }
            claudeStarted = true
            claudeInputTokens = Self.tokenCount((message["usage"] as? [String: Any])?["input_tokens"])
        case "content_block_start":
            guard claudeStarted, !stopped, claudeBlock == nil, index == claudeIndex,
                  let block = object["content_block"] as? [String: Any],
                  let blockType = block["type"] as? String else { throw Failure.malformed }
            switch blockType {
            case "text": try appendText(block["text"])
            case "thinking", "redacted_thinking": reasoning = true
            default: throw Failure.unsupported
            }
            claudeBlock = blockType
        case "content_block_delta":
            guard !stopped, index == claudeIndex, let block = claudeBlock,
                  let delta = object["delta"] as? [String: Any] else { throw Failure.malformed }
            switch (block, delta["type"] as? String) {
            case ("text", "text_delta"): try appendText(delta["text"])
            case ("thinking", "thinking_delta"), ("thinking", "signature_delta"): break
            default: throw Failure.unsupported
            }
        case "content_block_stop":
            guard !stopped, index == claudeIndex, claudeBlock != nil else { throw Failure.malformed }
            claudeBlock = nil
            claudeIndex += 1
        case "message_delta":
            guard claudeStarted, claudeBlock == nil,
                  let delta = object["delta"] as? [String: Any] else { throw Failure.malformed }
            if let reason = delta["stop_reason"], !(reason is NSNull) {
                guard !stopped else { throw Failure.malformed }
                try stop(reason, complete: "end_turn", truncated: "max_tokens")
            }
            if let input = claudeInputTokens,
               let output = Self.tokenCount((object["usage"] as? [String: Any])?["output_tokens"]) {
                usage = .init(input: input, output: output)
            }
        case "message_stop":
            guard stopped else { throw Failure.incomplete }
            done = true
        default: throw Failure.unsupported
        }
    }

    private mutating func consumeGemini(_ object: [String: Any]) throws {
        if let feedback = object["promptFeedback"] as? [String: Any], feedback["blockReason"] != nil {
            throw Failure.unsupported
        }
        if let metadata = object["usageMetadata"] as? [String: Any],
           let input = Self.tokenCount(metadata["promptTokenCount"]),
           let candidates = Self.tokenCount(metadata["candidatesTokenCount"]) {
            usage = .init(input: input, output: candidates + (Self.tokenCount(metadata["thoughtsTokenCount"]) ?? 0))
        }
        if object["candidates"] == nil, object["usageMetadata"] != nil || object["promptFeedback"] != nil { return }
        guard let candidates = object["candidates"] as? [[String: Any]], candidates.count <= 1 else { throw Failure.malformed }
        guard let candidate = candidates.first else { return }
        guard !stopped, (candidate["index"] as? Int ?? 0) == 0 else { throw Failure.malformed }
        if let contentValue = candidate["content"] {
            guard let content = contentValue as? [String: Any],
                  let parts = (content["parts"] ?? []) as? [[String: Any]] else { throw Failure.malformed }
            for part in parts {
                guard part.keys.allSatisfy({ ["text", "thought", "thoughtSignature"].contains($0) }) else { throw Failure.unsupported }
                if part["thought"] as? Bool == true {
                    reasoning = true
                } else {
                    try appendText(part["text"])
                }
            }
        }
        if let reason = candidate["finishReason"] {
            try stop(reason, complete: "STOP", truncated: "MAX_TOKENS")
        }
    }

    private mutating func appendText(_ content: Any?) throws {
        guard let value = content as? String, !value.contains("\0") else { throw Failure.unsupported }
        textBytes += value.utf8.count
        guard textBytes <= 131072 else { throw Failure.limit }
        text += value
    }

    private mutating func stop(_ value: Any, complete: String, truncated: String) throws {
        guard let reason = value as? String else { throw Failure.malformed }
        if reason == truncated { throw Failure.truncated }
        guard reason == complete else { throw Failure.unsupported }
        stopped = true
    }

    private static func tokenCount(_ value: Any?) -> Int? {
        guard let count = value as? Int, (0...1_000_000_000).contains(count) else { return nil }
        return count
    }

    func finish() throws -> Result {
        // Gemini ends at EOF and can send a usage-only event after its STOP candidate.
        let terminal = provider == .gemini ? line.isEmpty && event.isEmpty : done
        guard terminal && stopped else { throw Failure.incomplete }
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { throw reasoning ? Failure.reasoningOnly : Failure.incomplete }
        return Result(text:text,usage:usage)
    }
}
