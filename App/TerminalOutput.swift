import SwiftUI
import SwiftTerm

// Line-oriented keyboard input; not a PTY.
struct TerminalOutput: UIViewRepresentable {
    let transcript: String
    let fontSize: Double
    let onInput: (ArraySlice<UInt8>) -> Void
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> TerminalView {
        let view = TerminalView(frame: .zero)
        view.terminalDelegate = context.coordinator
        return view
    }
    func updateUIView(_ view: TerminalView, context: Context) {
        context.coordinator.onInput = onInput
        if view.font.pointSize != CGFloat(fontSize) {
            view.font = UIFont.monospacedSystemFont(ofSize: CGFloat(fontSize), weight: .regular)
        }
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
    final class Coordinator: NSObject, TerminalViewDelegate {
        var previous = ""
        var onInput: ((ArraySlice<UInt8>) -> Void)?
        func send(source: TerminalView, data: ArraySlice<UInt8>) { onInput?(data) }
        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {}
        func setTerminalTitle(source: TerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        func scrolled(source: TerminalView, position: Double) {}
        func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {}
        func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {}
        func bell(source: TerminalView) {}
        func clipboardCopy(source: TerminalView, content: Data) {}
        func clipboardRead(source: TerminalView) -> Data? { nil }
        func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    }
}
