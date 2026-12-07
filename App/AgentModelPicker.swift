import SwiftUI

struct AgentModelPicker: View {
    @Binding var provider: AgentProtocol.Provider
    @Binding var endpoint: String
    @Binding var key: String
    @Binding var model: String
    var title: String = "Browse provider models"
    @State private var showing = false
    @State private var loading = false
    @State private var requestID: UUID?
    @State private var result: AgentModelCatalog.Result?
    @State private var status = ""
    @State private var query = ""

    var body: some View {
        Button(title, systemImage: "list.bullet") {
            result = nil
            status = ""
            query = ""
            requestID = nil
            showing = true
        }
        .disabled(!AgentProtocol.validKey(key))
        .onChange(of: provider) { _, _ in showing = false }
        .onChange(of: endpoint) { _, _ in showing = false }
        .onChange(of: key) { _, _ in showing = false }
        .sheet(isPresented: $showing, onDismiss: clearRequest) {
            NavigationStack {
                List {
                    Section {
                        if let url = try? AgentModelCatalog.url(provider: provider, endpoint: endpoint) {
                            Text(url.absoluteString).font(.caption.monospaced())
                            Button("Fetch model list") { requestID = UUID() }.disabled(loading)
                            Text("Sends your API key and requests model metadata. No prompts, project files or inference requests are sent.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Enter a valid HTTPS Chat Completions endpoint or choose a provider preset.")
                        }
                        if loading { ProgressView("Fetching models…") }
                        if !status.isEmpty { Text(status).font(.caption) }
                    }
                    if let result {
                        Section("Available models") {
                            if result.limited {
                                Text("The catalog exceeded the fetch limit. You can enter an unlisted model ID manually.")
                                    .font(.caption)
                            }
                            let matches = result.models.filter { query.isEmpty || $0.localizedStandardContains(query) }
                            if matches.isEmpty {
                                Text(query.isEmpty ? "No eligible models returned." : "No matching models.")
                            }
                            ForEach(matches, id: \.self) { id in
                                Button {
                                    model = id
                                    showing = false
                                } label: {
                                    HStack {
                                        Text(id).font(.body.monospaced())
                                        Spacer()
                                        if id == model { Image(systemName: "checkmark").accessibilityLabel("Selected model") }
                                    }
                                }
                                .disabled(loading)
                            }
                            Text("A listed model may require a different API or may lack chat support.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .searchable(text: $query, prompt: "Filter model IDs")
                .navigationTitle("Provider models")
                .toolbar { Button("Done") { showing = false } }
                .task(id: requestID) {
                    guard let id = requestID, !Task.isCancelled else { return }
                    await fetch(id: id)
                }
            }
        }
    }

    private func fetch(id: UUID) async {
        let selectedProvider = provider
        let selectedEndpoint = endpoint
        let selectedKey = key
        loading = true
        result = nil
        status = ""
        defer { if requestID == id { loading = false } }
        do {
            let received = try await AgentHTTPClient().modelCatalog(provider: selectedProvider, endpoint: selectedEndpoint, key: selectedKey)
            guard requestID == id, showing, !Task.isCancelled, provider == selectedProvider,
                  endpoint == selectedEndpoint, key == selectedKey else { return }
            result = received
        } catch {
            guard requestID == id, showing, !Task.isCancelled else { return }
            if let failure = error as? AgentHTTPClient.HTTPFailure {
                status = "Model catalog returned HTTP \(failure.status). Check your key, permissions and endpoint."
            } else if let failure = error as? AgentProtocol.Failure {
                status = failure.localizedDescription
            } else if let failure = error as? AgentModelCatalog.Failure {
                status = failure.localizedDescription
            } else {
                status = "Could not reach the model catalog. You can enter a model ID manually."
            }
        }
    }

    private func clearRequest() {
        requestID = nil
        loading = false
        result = nil
        status = ""
        query = ""
    }
}
