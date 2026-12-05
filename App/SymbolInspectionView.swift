import SwiftUI

struct SymbolInspectionView: View {
    let source: String
    let cursor: Int
    let file: URL
    let onJump: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var result: LocalIntelligence.Inspection?
    @State private var loading = true
    var body: some View {
        NavigationStack {
            List {
                Section("Python · local static analysis") {
                    if loading { ProgressView() }
                    else if let result {
                        Text(result.name).font(.headline.monospaced())
                        if let b = result.binding {
                            Text(b.kind + (b.type.map { " · " + $0 + " (annotation or inferred)" } ?? ""))
                            Button("Go to declaration · line \(b.location.line)") { onJump(b.location.line); dismiss() }
                        } else { Text("No unambiguous supported local binding found.") }
                        if result.limited { Text("Analysis limits reached; results may be incomplete.").font(.caption) }
                    } else { Text("Place the cursor on a Python identifier. Other languages currently use lexical workspace symbols.") }
                    Text("Candidate references only. Complex scopes, dynamic imports and expressions are not resolved. No code is executed.").font(.caption).foregroundStyle(.secondary)
                }
                if let result, !result.references.isEmpty {
                    Section("Local candidate references") {
                        ForEach(result.references) { ref in
                            Button("Line \(ref.line), column \(ref.column)") { onJump(ref.line); dismiss() }
                        }
                    }
                }
            }
            .navigationTitle("Inspect symbol")
            .toolbar { Button("Done") { dismiss() } }
            .task {
                let text = source, offset = cursor, language = CodeIntelligence.Language.detect(file)
                let inspection = await Task.detached(priority:.userInitiated) {
                    LocalIntelligence.inspect(source:text,cursor:offset,language:language)
                }.value
                guard !Task.isCancelled else { return }
                result = inspection; loading = false
            }
        }
    }
}
