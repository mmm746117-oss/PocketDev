import SwiftUI
import Runestone
import TreeSitterPythonRunestone
import TreeSitterJavaScriptRunestone
import TreeSitterSwiftRunestone
import TreeSitterRustRunestone
import TreeSitterCRunestone
import TreeSitterCPPRunestone
import TreeSitterHTMLRunestone
import TreeSitterCSSRunestone
import TreeSitterJSONRunestone

struct CodeEditor: UIViewRepresentable {
    @Binding var text: String
    var language: CodeIntelligence.Language = .plain
    private var grammar: TreeSitterLanguage? {
        switch language {
        case .python: return .python
        case .javascript: return .javaScript
        case .swift: return .swift
        case .rust: return .rust
        case .c: return .c
        case .cpp: return .cpp
        case .html: return .html
        case .css: return .css
        case .json: return .json
        case .plain: return nil
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> Runestone.TextView {
        let view = Runestone.TextView()
        if let grammar {
            view.setState(TextViewState(text: text, theme: DefaultTheme(), language: grammar))
        } else { view.text = text }
        // DefaultTheme uses appearance-sensitive foreground colors. Keep the canvas in the same appearance.
        view.backgroundColor = .systemBackground
        view.showLineNumbers = true
        view.autocorrectionType = .no
        view.autocapitalizationType = .none
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.editorDelegate = context.coordinator
        return view
    }
    func updateUIView(_ view: Runestone.TextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text { view.text = text }
    }
    final class Coordinator: NSObject, TextViewDelegate {
        var parent: CodeEditor
        init(_ parent: CodeEditor) { self.parent = parent }
        func textViewDidChange(_ textView: Runestone.TextView) {
            parent.text = textView.text
        }
    }
}

struct BasicCodeEditor: UIViewRepresentable {
    @Binding var text: String
    var jump: EditorJump? = nil
    var smartIndent = true
    var pairBrackets = true
    var language: CodeIntelligence.Language = .plain
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.font = .monospacedSystemFont(ofSize: 15, weight: .regular)
        view.backgroundColor = .systemBackground
        view.textColor = .label
        view.tintColor = .systemBlue
        view.isEditable = true
        view.isSelectable = true
        view.autocorrectionType = .no
        view.autocapitalizationType = .none
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.text = text
        view.delegate = context.coordinator
        view.inputAccessoryView = context.coordinator.accessory
        return view
    }
    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text { view.text = text }
        if let jump, context.coordinator.lastJump != jump.id {
            context.coordinator.lastJump = jump.id
            if let range = EditorJump.range(in: text, line: jump.line) {
                view.selectedRange = range
                view.scrollRangeToVisible(range)
            }
        }
    }
    final class Coordinator: NSObject, UITextViewDelegate {
        weak var activeView: UITextView?
        lazy var accessory: UIToolbar = {
            let bar = UIToolbar()
            bar.items = [UIBarButtonItem(title: "Complete", style: .plain, target: self, action: #selector(complete)), UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)]
            bar.sizeToFit()
            return bar
        }()
        @objc private func complete() {
            guard let view = activeView, view.markedTextRange == nil, view.selectedRange.length == 0 else { return }
            let source = view.text ?? ""
            let ns = source as NSString
            let end = view.selectedRange.location
            guard end <= ns.length else { return }
            let start = max(0, end - 128)
            let prefix = String(ns.substring(with: NSRange(location: start, length: end - start)).reversed().prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "$" }.reversed())
            let language = parent.language
            guard !prefix.isEmpty else { return }
            Task { @MainActor in
                let candidates = await Task.detached { CodeIntelligence.completions(prefix: prefix, symbols: CodeIntelligence.symbols(in: source, language: language), language: language) }.value
                guard view.text == source, view.selectedRange == NSRange(location: end, length: 0), view.markedTextRange == nil else { return }
                guard let controller = view.window?.rootViewController else { return }
                var presenter = controller
                while let next = presenter.presentedViewController { presenter = next }
                let alert = UIAlertController(title: "Completions", message: candidates.isEmpty ? "No matching suggestions" : nil, preferredStyle: .actionSheet)
                for candidate in candidates.prefix(12) {
                    alert.addAction(UIAlertAction(title: candidate, style: .default) { _ in
                        guard view.text == source, view.selectedRange == NSRange(location: end, length: 0) else { return }
                        view.insertText(String(candidate.dropFirst(prefix.count)))
                    })
                }
                alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                alert.popoverPresentationController?.sourceView = view
                alert.popoverPresentationController?.sourceRect = view.bounds
                presenter.present(alert, animated: true)
            }
        }
        func textViewDidBeginEditing(_ textView: UITextView) { activeView = textView }
        var lastJump: UUID?
        var parent: BasicCodeEditor
        init(_ parent: BasicCodeEditor) { self.parent = parent }
        func textViewDidChange(_ textView: UITextView) { parent.text = textView.text }
        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText replacement: String) -> Bool {
            if parent.pairBrackets, parent.language != .plain, view.markedTextRange == nil, range.length == 0,
               let closing = ["(": ")", "[": "]", "{": "}"][replacement] {
                view.insertText(replacement + closing)
                view.selectedRange = NSRange(location: range.location + 1, length: 0)
                return false
            }
            guard parent.smartIndent, replacement == "\n", view.markedTextRange == nil, range.length == 0 else { return true }
            let source = view.text as NSString
            guard range.location <= source.length else { return true }
            let before = source.substring(to: range.location)
            let line = before.components(separatedBy: .newlines).last ?? ""
            let indent = String(line.prefix { $0 == " " || $0 == "\t" })
            guard !indent.isEmpty else { return true }
            view.insertText("\n" + indent)
            return false
        }
    }
}

struct EditorJump {
    let id = UUID()
    let line: Int
    static func range(in text: String, line: Int) -> NSRange? {
        guard line > 0 else { return nil }
        let source = text as NSString
        var offset = 0
        for _ in 1..<line {
            guard offset < source.length else { return nil }
            let next = NSMaxRange(source.lineRange(for: NSRange(location: offset, length: 0)))
            guard next > offset else { return nil }
            offset = next
        }
        return NSRange(location: offset, length: 0)
    }
}
