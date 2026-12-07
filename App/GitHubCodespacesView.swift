import SwiftUI

struct GitHubCodespacesView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var repositoryText = ""
    @State private var token = ""
    @State private var loadedRepository: GitHubActionsProtocol.Repository?
    @State private var sessions: [GitHubActionsProtocol.Codespace] = []
    @State private var status = ""
    @State private var busy = false
    @State private var launchURL: URL?
    @State private var confirmOpening = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Form {
                connection
                if let loadedRepository { sessionList(loadedRepository) }
                if busy { ProgressView("Loading existing Codespaces…") }
                if !status.isEmpty { Text(status).font(.caption).textSelection(.enabled) }
            }
            .navigationTitle("GitHub Codespaces")
            .toolbar { Button("Done") { dismiss() }.disabled(busy) }
        }
        .interactiveDismissDisabled(busy)
        .onChange(of: repositoryText) { _, _ in clear() }
        .onChange(of: token) { _, _ in clear() }
        .confirmationDialog("Open Codespace in browser?", isPresented: $confirmOpening, titleVisibility: .visible) {
            Button("Open in browser") {
                if let launchURL { openURL(launchURL) }
                launchURL = nil
            }
            Button("Cancel", role: .cancel) { launchURL = nil }
        } message: {
            Text("Opening a stopped Codespace can resume paid compute. The browser uses its own GitHub sign-in.")
        }
    }

    private var connection: some View {
        Section("Repository") {
            TextField("owner/repository", text: $repositoryText)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            SecureField("GitHub token", text: $token)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Load Codespaces") { load() }.disabled(token.isEmpty || busy)
            Text("Use a repository-scoped token with Codespaces read permission. PocketDev keeps it for this session.")
                .font(.caption)
            if let dashboard = URL(string: "https://github.com/codespaces") {
                Link("Manage Codespaces on GitHub", destination: dashboard)
            }
        }.disabled(busy)
    }

    private func sessionList(_ repository: GitHubActionsProtocol.Repository) -> some View {
        Section(repository.name + " · up to 30 sessions") {
            if sessions.isEmpty { Text("No existing Codespaces for this repository.") }
            ForEach(sessions) { session in
                VStack(alignment: .leading) {
                    Text(session.displayName ?? session.name).font(.headline)
                    Text(session.state).font(.caption).foregroundStyle(.secondary)
                    if let url = session.browserURL {
                        Button("Review browser handoff") {
                            launchURL = url
                            confirmOpening = true
                        }
                    } else {
                        Text("This session did not provide a supported browser address.").font(.caption)
                    }
                }
            }
        }.disabled(busy)
    }

    private func clear() {
        loadedRepository = nil
        sessions = []
        status = ""
    }

    private func load() {
        guard !busy, !token.isEmpty else { return }
        do {
            let repository = try GitHubActionsProtocol.Repository(repositoryText.trimmingCharacters(in: .whitespacesAndNewlines))
            let credential = token
            busy = true
            status = ""
            Task { @MainActor in
                defer { busy = false }
                do {
                    let response = try await GitHubActionsClient().metadata(GitHubActionsProtocol.Codespaces.self,
                                                                           operation: .codespaces, repository: repository,
                                                                           token: credential)
                    sessions = response.codespaces
                    loadedRepository = repository
                } catch { status = GitHubRunView.message(for: error) }
            }
        } catch { status = GitHubRunView.message(for: error) }
    }
}
