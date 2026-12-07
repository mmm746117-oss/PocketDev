import Foundation
#if canImport(JavaScriptCore)
import JavaScriptCore
#endif

enum AgentEditSyntax {
    enum Language: Equatable {
        case json, python, commonJS

        init?(path: String) {
            switch (path as NSString).pathExtension.lowercased() {
            case "json": self = .json
            case "py": self = .python
            case "cjs": self = .commonJS
            default: return nil
            }
        }
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Validate only. Do not normalize escape sequences or repair model output implicitly.
    static func validateJSON(_ source: String) throws {
        do {
            _ = try JSONSerialization.jsonObject(with: Data(source.utf8), options: .fragmentsAllowed)
        } catch {
            throw Failure(message: "JSON syntax rejected.")
        }
    }

    @MainActor
    static func validate(path: String, replacement: String) async throws {
        try Task.checkCancellation()
        // Empty proposals can be intentional (Python/JS accept them, JSON rejects them).
        guard let language = Language(path: path) else { return }
        do {
            switch language {
            case .json:
                try validateJSON(replacement)
            case .commonJS:
                #if canImport(JavaScriptCore)
                try validateCommonJS(replacement)
                #endif
            case .python:
                #if NATIVE_PYTHON
                guard WorkspaceTaskRunner.pythonAvailable,
                      let library = Bundle.main.resourceURL?.appendingPathComponent("python3.13") else { return }
                guard let lease = RuntimeGate.shared.acquire() else {
                    throw Failure(message: "Stop running programs before checking Python syntax.")
                }
                defer { RuntimeGate.shared.release(lease) }
                if let diagnostic = await CommandPanel.python.syntaxDiagnostic(source: replacement, library: library) {
                    throw Failure(message: diagnostic)
                }
                #endif
            }
        } catch {
            throw Failure(message: "\(path): \(error.localizedDescription)")
        }
        try Task.checkCancellation()
    }

    #if canImport(JavaScriptCore)
    private static func validateCommonJS(_ source: String) throws {
        guard let context = JSGlobalContextCreate(nil) else {
            throw Failure(message: "JavaScript syntax checker unavailable.")
        }
        defer { JSGlobalContextRelease(context) }
        guard let body = JSStringCreateWithUTF8CString(source) else {
            throw Failure(message: "JavaScript syntax checker unavailable.")
        }
        defer { JSStringRelease(body) }
        guard JSObjectMakeFunction(context, nil, 0, nil, body, nil, 1, nil) != nil else {
            throw Failure(message: "CommonJS syntax rejected.")
        }
    }
    #endif
}
