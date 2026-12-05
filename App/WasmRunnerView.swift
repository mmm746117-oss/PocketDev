#if NATIVE_WASM
import SwiftUI

struct WasmRunnerView: View {
    let file: URL
    let root: URL
    @Environment(\.dismiss) private var dismiss
    @State private var name = "add"
    @State private var arguments = "19 23"
    @State private var output = ""
    @State private var busy = false
    var body: some View {
        NavigationStack {
            Form {
                Section("Standalone WebAssembly") {
                    Text(file.lastPathComponent).font(.headline)
                    TextField("Export name",text:$name).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("0–2 signed i32 arguments",text:$arguments).autocorrectionDisabled()
                    Button("Run export") {
                        let values = arguments.split(whereSeparator:\.isWhitespace)
                        let args = values.compactMap { Int32($0) }
                        guard args.count == values.count, args.count <= 2 else { output = "Enter zero, one or two signed 32-bit integers."; return }
                        let export = name
                        busy = true; output = ""
                        Task { @MainActor in
                            let result = await WasmRuntime.execute(file:file,root:root,export:export,args:args)
                            output = (result.succeeded ? "Result: " : "Failed: ") + result.output
                            busy = false
                        }
                    }.disabled(busy)
                    if busy { ProgressView() }
                    Text("Native Wasmi interpreter · no JIT · 1 MiB module, 16 MiB linear memory, 5 million fuel units. Only import-free core Wasm functions returning i32. No WASI, filesystem or network imports. Fuel bounds execution, not module decoding wall time.").font(.caption).foregroundStyle(.secondary)
                }
                if !output.isEmpty { Section("Output") { Text(output).font(.body.monospaced()).textSelection(.enabled) } }
            }
            .navigationTitle("Run WebAssembly")
            .toolbar { Button("Done") { dismiss() }.disabled(busy) }
            .interactiveDismissDisabled(busy)
        }
    }
}
#endif
