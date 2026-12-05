import SwiftUI

struct CodeOutlineView: View {
    let source: String
    let file: URL
    let onJump: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var symbols: [CodeIntelligence.Symbol] = []
    @State private var query = ""
    @State private var loading = true
    var body: some View {
        NavigationStack {
            List {
                Section("Declarations") {
                    if loading { ProgressView() }
                    else if symbols.isEmpty { Text("No supported declarations found.") }
                    ForEach(Array(symbols.enumerated()).filter { query.isEmpty || $0.element.name.localizedCaseInsensitiveContains(query) }, id: \.offset) { entry in
                        Button {
                            onJump(entry.element.line)
                            dismiss()
                        } label: {
                        HStack {
                            Text(entry.element.name).font(.body.monospaced())
                            Spacer()
                            Text("Line " + String(entry.element.line)).foregroundStyle(.secondary)
                        }
                        }.buttonStyle(.plain)
                    }
                }
                Section("Completion candidates") {
                    if query.isEmpty { Text("Enter a prefix to find suggestions.") }
                    else {
                        ForEach(CodeIntelligence.completions(prefix: query, symbols: symbols, language: .detect(file)), id: \.self) { candidate in
                            Text(candidate).font(.body.monospaced()).textSelection(.enabled)
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Symbol or prefix")
            .navigationTitle("Code outline")
            .toolbar { Button("Done") { dismiss() } }
            .task {
                let snapshot = source
                let language = CodeIntelligence.Language.detect(file)
                let result = await Task.detached(priority: .userInitiated) {
                    CodeIntelligence.symbols(in: snapshot, language: language)
                }.value
                guard !Task.isCancelled else { return }
                symbols = result
                loading = false
            }
        }
    }
}
