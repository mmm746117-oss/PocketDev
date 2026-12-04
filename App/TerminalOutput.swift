import SwiftUI
import SwiftTerm

// Output renderer only. Input remains in the command field until a shell backend exists.
struct TerminalOutput: UIViewRepresentable {
    let transcript: String
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> TerminalView {
        let view = TerminalView(frame: .zero)
        view.configureNativeColors()
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: TerminalView, context: Context) {
        let previous = context.coordinator.previous
        let next: String
        if transcript.hasPrefix(previous) {
            next = String(transcript.dropFirst(previous.count))
        } else {
            view.feed(text: "\u{1b}[2J\u{1b}[H")
            next = transcript
        }
        // Treat file contents as plain text, not executable terminal control sequences.
        let safe = String(next.unicodeScalars.filter { $0.value >= 32 && $0.value != 127 && !($0.value >= 128 && $0.value <= 159) || $0.value == 10 || $0.value == 9 })
        view.feed(text: safe.replacingOccurrences(of: "\n", with: "\r\n"))
        context.coordinator.previous = transcript
    }
    final class Coordinator {
        var previous = ""
    }
}
