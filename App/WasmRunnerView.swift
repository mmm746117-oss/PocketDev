#if NATIVE_WASM
import SwiftUI

struct WasmRunnerView: View {
    struct Export: Identifiable {
        let name: String
        let parameters: String
        let results: String
        var id: String { name }
        var signature: String { "\(name)(\(parameters)) → \(results.isEmpty ? "void" : results)" }
    }
    let file: URL
    let root: URL
    @Environment(\.dismiss) private var dismiss
    @State private var exports: [Export] = []
    @State private var name = ""
    @State private var arguments = ""
    @State private var output = ""
    @State private var busy = false
    var body: some View {
        NavigationStack {
            Form {
                Section("Standalone WebAssembly") {
                    Text(file.lastPathComponent).font(.headline)
                    Button("Inspect exported functions") { inspect() }.disabled(busy)
                    if !exports.isEmpty {
                        Picker("Function",selection:$name) {
                            ForEach(exports) { e in Text(e.signature).tag(e.name) }
                        }.onChange(of:name) { _,_ in arguments = ""; output = "" }
                        if let e = exports.first(where:{$0.name == name}) {
                            Text("Arguments: " + (e.parameters.isEmpty ? "none" : e.parameters)).font(.caption.monospaced())
                            TextField("Space-separated numeric values",text:$arguments).autocorrectionDisabled()
                            Button("Run export") { run() }.disabled(busy)
                        }
                    }
                    if busy { ProgressView() }
                    Text("Wasmi interpreter · i32/i64/f32/f64 · up to 8 inputs and 4 results · 1 MiB module · 16 MiB linear memory · 5M fuel. No JIT, WASI or host imports. Inspection does not execute start functions. Each run creates a fresh instance.").font(.caption).foregroundStyle(.secondary)
                }.disabled(busy)
                if !output.isEmpty { Section("Output") { Text(output).font(.body.monospaced()).textSelection(.enabled) } }
            }
            .navigationTitle("Run WebAssembly")
            .toolbar { Button("Done") { dismiss() }.disabled(busy) }
            .interactiveDismissDisabled(busy)
            .task { if exports.isEmpty && !busy { inspect() } }
        }
    }
    private func inspect() {
        busy = true; output = ""; exports = []; name = ""
        Task { @MainActor in
            let result = await WasmRuntime.numeric(file:file,root:root,export:nil)
            if result.succeeded {
                exports = result.output.split(separator:"\n").compactMap { row in
                    let parts = row.split(separator:"\t",omittingEmptySubsequences:false)
                    guard parts.count == 3 else { return nil }
                    return Export(name:String(parts[0]),parameters:String(parts[1]),results:String(parts[2]))
                }
                name = exports.first?.name ?? ""
                if exports.isEmpty { output = "No supported numeric function exports." }
            } else { output = result.output }
            busy = false
        }
    }
    private func run() {
        let selected = name, values = arguments
        busy = true; output = ""
        Task { @MainActor in
            let result = await WasmRuntime.numeric(file:file,root:root,export:selected,arguments:values)
            output = result.succeeded ? result.output : "Failed: " + result.output
            busy = false
        }
    }
}
#endif
