import SwiftUI
import WebKit

@main struct PocketDevApp: App {
    var body: some Scene { WindowGroup { WorkspaceView() } }
}

struct WorkspaceView: View {
    @State private var files: [URL] = []
    @State private var selected: URL?
    @State private var source = ""
    @State private var name = ""
    @State private var error: String?
    @State private var preview = false
    private var root: URL { URL.documentsDirectory.appendingPathComponent("Workspace", isDirectory: true) }
    var body: some View {
        NavigationSplitView {
            List(selection: $selected) {
                ForEach(files, id: \.self) { file in
                    Text(file.lastPathComponent).tag(file)
                }
            }
            .navigationTitle("PocketDev")
            .safeAreaInset(edge: .bottom) {
                HStack {
                    TextField("New filename", text: $name).textFieldStyle(.roundedBorder)
                    Button("Add", action: create)
                }.padding()
            }
        } detail: {
            if let selected {
                VStack(spacing: 0) {
                    HStack {
                        Text(selected.lastPathComponent).font(.headline)
                        Spacer()
                        Button("Save") { save() }
                        if selected.pathExtension.lowercased() == "html" {
                            Button(preview ? "Editor" : "Preview") { save(); preview.toggle() }
                        }
                    }.padding()
                    if preview { WebPreview(file: selected, root: root) }
                    else { TextEditor(text: $source).font(.system(.body, design: .monospaced)).autocorrectionDisabled().textInputAutocapitalization(.never) }
                }
            } else { ContentUnavailableView("Select a file", systemImage: "doc.text") }
        }
        .task { refresh() }
        .onChange(of: selected) { old, new in
            if let old { write(source, to: old) }
            preview = false
            if let new {
                do { source = try String(contentsOf: new, encoding: .utf8) }
                catch { source = ""; selectedReadError(error) }
            } else { source = "" }
        }
        .alert("Workspace error", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }
    private func selectedReadError(_ failure: Error) { error = failure.localizedDescription }
    private func refresh() {
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]).filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        } catch { self.error = error.localizedDescription }
    }
    private func create() {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !clean.hasPrefix("."), !clean.contains("/"), !clean.contains("\\") else { error = "Enter a simple filename."; return }
        let url = root.appendingPathComponent(clean)
        guard !FileManager.default.fileExists(atPath: url.path) else { error = "File already exists."; return }
        do { try Data().write(to: url, options: .withoutOverwriting); name = ""; refresh(); selected = url }
        catch { self.error = error.localizedDescription }
    }
    private func write(_ text: String, to url: URL) {
        do { try text.write(to: url, atomically: true, encoding: .utf8) }
        catch { self.error = error.localizedDescription }
    }
    private func save() { if let selected { write(source, to: selected) } }
}

struct WebPreview: UIViewRepresentable {
    let file: URL
    let root: URL
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: config)
        view.loadFileURL(file, allowingReadAccessTo: root)
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {
        if view.url != file { view.loadFileURL(file, allowingReadAccessTo: root) }
    }
}
