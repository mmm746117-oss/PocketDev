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
