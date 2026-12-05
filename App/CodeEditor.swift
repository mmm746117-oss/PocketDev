import SwiftUI
import Runestone

struct CodeEditor: UIViewRepresentable {
    @Binding var text: String
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> Runestone.TextView {
        let view = Runestone.TextView()
        view.text = text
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
        var lastJump: UUID?
        var parent: BasicCodeEditor
        init(_ parent: BasicCodeEditor) { self.parent = parent }
        func textViewDidChange(_ textView: UITextView) { parent.text = textView.text }
        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText replacement: String) -> Bool {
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
