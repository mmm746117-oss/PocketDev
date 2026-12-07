import SwiftUI

struct CommandPaletteView: View {
    struct Action: Identifiable {
        let command: WorkspaceCommand
        let perform: () -> Void
        var id: WorkspaceCommand { command }
        init(_ command: WorkspaceCommand, perform: @escaping () -> Void) {
            self.command = command
            self.perform = perform
        }
    }

    private struct GroupedActions: Identifiable {
        let id: String
        let items: [Action]
    }

    let actions: [Action]
    let select: (Action) -> Void
    @Environment(\.workspaceScale) private var scale
    @ScaledMetric(relativeTo: .body) private var labelSize = 17.0
    @Environment(\.dismiss) private var dismiss
    @SceneStorage("workspaceCommandHistoryV1") private var historyJSON = ""
    @State private var query = ""
    @State private var highlighted: WorkspaceCommand?
    @FocusState private var searchFocused: Bool

    private var groups: [GroupedActions] {
        let finder = WorkspaceFuzzyQuery(query)
        let history = WorkspaceCommandHistory(historyJSON)
        let byID = Dictionary(actions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        if !finder.isEmpty {
            let matches = actions.compactMap { action -> (Action, Int)? in
                let details = action.command.details
                guard let score = finder.score(primary: details.title, detail: details.category.rawValue + " " + details.keywords) else { return nil }
                return (action, score)
            }.sorted {
                if $0.1 != $1.1 { return $0.1 > $1.1 }
                return $0.0.command.details.title < $1.0.command.details.title
            }.map(\.0)
            return matches.isEmpty ? [] : [GroupedActions(id: "Results", items: matches)]
        }

        let recent = Array(history.entries.compactMap { byID[$0.id] }.prefix(3))
        let recentIDs = Set(recent.map(\.id))
        let frequent = history.entries.filter { $0.count >= 2 && !recentIDs.contains($0.id) }
            .sorted { $0.count > $1.count }.compactMap { byID[$0.id] }.prefix(3)
        let surfaced = recentIDs.union(frequent.map(\.id))
        var result: [GroupedActions] = []
        if !recent.isEmpty { result.append(.init(id: "Recent", items: recent)) }
        if !frequent.isEmpty { result.append(.init(id: "Frequent", items: Array(frequent))) }
        for category in WorkspaceCommand.Category.allCases {
            let candidates = actions.filter { $0.command.details.category == category && !surfaced.contains($0.id) }
            if !candidates.isEmpty { result.append(.init(id: category.rawValue, items: candidates)) }
        }
        return result
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchField
                Divider()
                resultList
            }
            .onAppear { searchFocused = true }
            .navigationTitle("Command Palette")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private var searchField: some View {
        TextField("Type a command", text: $query)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .textFieldStyle(.roundedBorder)
            .focused($searchFocused)
            .onSubmit { if let selectedAction { perform(selectedAction) } }
            .onKeyPress(.downArrow) { move(1); return .handled }
            .onKeyPress(.upArrow) { move(-1); return .handled }
            .onKeyPress(.escape) { dismiss(); return .handled }
            .onChange(of: query) { _, _ in highlighted = nil }
            .accessibilityIdentifier("command-palette.search")
            .padding(scale.points(16))
    }

    private var resultList: some View {
        ScrollViewReader { proxy in
            List {
                if groups.isEmpty { ContentUnavailableView("No matching commands", systemImage: "magnifyingglass") }
                ForEach(groups) { group in
                    Section(group.id) {
                        ForEach(group.items, content: row)
                    }
                }
            }
            .onChange(of: highlighted) { _, value in if let value { proxy.scrollTo(value, anchor: .center) } }
        }
    }

    private func row(_ action: Action) -> some View {
        let details = action.command.details
        return Button {
            perform(action)
        } label: {
            HStack {
                Label(details.title, systemImage: details.icon).font(.system(size: scale.points(labelSize)))
                Spacer()
                Text(details.shortcut).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
        }
        .id(action.id)
        .listRowBackground(action.id == highlighted ? Color.accentColor.opacity(0.16) : Color.clear)
    }

    private var selectedAction: Action? {
        let items = groups.flatMap(\.items)
        return items.first { $0.id == highlighted } ?? items.first
    }

    private func move(_ offset: Int) {
        let items = groups.flatMap(\.items)
        guard !items.isEmpty else { return }
        let index = items.firstIndex { $0.id == highlighted } ?? (offset > 0 ? -1 : items.count)
        highlighted = items[min(max(0, index + offset), items.count - 1)].id
    }

    private func perform(_ action: Action) {
        var history = WorkspaceCommandHistory(historyJSON)
        history.record(action.id)
        historyJSON = history.encoded
        select(action)
    }
}
