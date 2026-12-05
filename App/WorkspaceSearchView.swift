import SwiftUI

struct WorkspaceSearchView: View {
    let root: URL
    let onOpen: (WorkspaceSearch.Match) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var caseSensitive = false
    @State private var matches: [WorkspaceSearch.Match] = []
    @State private var limited = false
    @State private var busy = false
    @State private var error: String?
    private struct Request: Equatable { let query: String; let caseSensitive: Bool }
    private func relativePath(_ file: URL) -> String {
        let base = root.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        let path = file.resolvingSymlinksInPath().standardizedFileURL.path
        return path.hasPrefix(base) ? String(path.dropFirst(base.count)) : file.lastPathComponent
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search source files", text: $query).autocorrectionDisabled().textInputAutocapitalization(.never)
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.accessibilityLabel("Clear search") }
                }.padding(12).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12)).padding(.horizontal).padding(.vertical, 8)
                List {
                Toggle("Match case", isOn: $caseSensitive)
                if busy { ProgressView("Searching…") }
                if let error { Text(error).foregroundStyle(.red) }
                if limited { Text("Search limit reached. Refine your query.").font(.caption) }
                if !busy && !query.isEmpty { Text("\(matches.count) matching lines").font(.caption) }
                ForEach(matches) { match in
                    Button {
                        onOpen(match)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading) {
                            Text(relativePath(match.file) + ":\(match.line)").font(.caption)
                            Text(match.preview).font(.system(.body, design: .monospaced)).lineLimit(2)
                        }
                    }
                }
            }
            }
            .navigationTitle("Workspace search")

            .toolbar { Button("Done") { dismiss() } }
            .task(id: Request(query: query, caseSensitive: caseSensitive)) {
                matches = []; limited = false; error = nil; busy = false
                let request = Request(query: query, caseSensitive: caseSensitive)
                guard !request.query.isEmpty else { return }
                busy = true
                do {
                    try await Task.sleep(nanoseconds: 200_000_000)
                    let directory = root
                    let worker = Task.detached(priority: .userInitiated) {
                        try WorkspaceSearch.find(root: directory, query: request.query, caseSensitive: request.caseSensitive)
                    }
                    let result = try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
                    try Task.checkCancellation()
                    matches = result.matches; limited = result.limited; busy = false
                } catch {
                    if !Task.isCancelled { self.error = error.localizedDescription; busy = false }
                }
            }
        }
    }
}
