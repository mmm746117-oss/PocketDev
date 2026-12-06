import SwiftUI

struct WorkspaceTrashView: View {
    let storage: URL
    let restore: (WorkspaceTrash.Entry) throws -> Void
    let purge: (WorkspaceTrash.Entry) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var listing: WorkspaceTrash.Listing?
    @State private var revision = UUID()
    @State private var pendingPurge: WorkspaceTrash.Entry?
    @State private var confirmPurge = false
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            List {
                if let listing {
                    if listing.unreadable > 0 {
                        Text("\(listing.unreadable) damaged Trash entries were kept for recovery.")
                            .foregroundStyle(.secondary)
                    }
                    if listing.entries.isEmpty {
                        ContentUnavailableView("Trash is empty", systemImage: "trash")
                    }
                    ForEach(listing.entries) { entry in
                        HStack {
                            VStack(alignment: .leading) {
                                Label(entry.path, systemImage: entry.directory ? "folder" : "doc")
                                Text(entry.removedAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Menu {
                                Button("Restore", systemImage: "arrow.uturn.backward") {
                                    perform { try restore(entry) }
                                }
                                Button("Delete permanently", systemImage: "trash", role: .destructive) {
                                    pendingPurge = entry
                                    confirmPurge = true
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                                    .accessibilityLabel("Trash actions for " + entry.path)
                            }
                        }
                    }
                } else if failure == nil {
                    ProgressView("Loading Trash…")
                }
            }
            .navigationTitle("Project Trash")
            .toolbar {
                Button("Refresh", systemImage: "arrow.clockwise") { revision = UUID() }
                Button("Done") { dismiss() }
            }
            .task(id: revision) {
                let folder = storage
                do {
                    let result = try await Task.detached(priority: .utility) {
                        try WorkspaceTrash.list(storage: folder)
                    }.value
                    if !Task.isCancelled { listing = result }
                } catch {
                    if !Task.isCancelled { failure = error.localizedDescription }
                }
            }
            .confirmationDialog("Delete permanently?", isPresented: $confirmPurge, titleVisibility: .visible) {
                Button("Delete permanently", role: .destructive) {
                    if let entry = pendingPurge { perform { try purge(entry) } }
                    pendingPurge = nil
                }
                Button("Cancel", role: .cancel) { pendingPurge = nil }
            } message: {
                Text(pendingPurge?.path ?? "")
            }
            .alert("Trash operation failed", isPresented: Binding(
                get: { failure != nil },
                set: { if !$0 { failure = nil } }
            )) {
                Button("OK") { failure = nil }
            } message: {
                Text(failure ?? "")
            }
        }
    }

    private func perform(_ operation: () throws -> Void) {
        do {
            try operation()
            revision = UUID()
        } catch {
            failure = error.localizedDescription
        }
    }
}
