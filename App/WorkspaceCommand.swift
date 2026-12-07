import Foundation

enum WorkspaceCommand: String, CaseIterable, Identifiable, Codable, Sendable {
    enum Category: String, CaseIterable {
        case workspace = "Workspace", editor = "Editor", run = "Run and test"
        case sourceControl = "Source control", assistant = "AI assistant", settings = "Layout and settings"
    }

    struct Details {
        let title: String
        let category: Category
        let icon: String
        var shortcut: String = ""
        var keywords: String = ""
    }

    case quickOpen, save, newFile, newFolder, projects, importFile, trash, backends, actions, codespaces
    case tasks, search, replace, symbols, terminal, chat, agent, verify, diagnostics, refresh, settings, overview
    case git, runFile, snippets, format, split, find, line, outline, completion, inspect, explorer, focus

    case zoomIn, zoomOut, zoomReset, editorFontLarger, editorFontSmaller, editorFontReset

    var id: String { rawValue }

    var details: Details {
        switch self {
        case .quickOpen: return .init(title: "Quick Open", category: .workspace, icon: "doc.text.magnifyingglass", shortcut: "⌘P", keywords: "file recent")
        case .save: return .init(title: "Save active file", category: .editor, icon: "square.and.arrow.down", shortcut: "⌘S")
        case .newFile: return .init(title: "New file", category: .workspace, icon: "doc.badge.plus", keywords: "create")
        case .newFolder: return .init(title: "New folder", category: .workspace, icon: "folder.badge.plus", keywords: "create directory")
        case .projects: return .init(title: "Switch project", category: .workspace, icon: "folder", keywords: "open clone import")
        case .importFile: return .init(title: "Import file from Files", category: .workspace, icon: "square.and.arrow.down")
        case .trash: return .init(title: "Project Trash", category: .workspace, icon: "trash", keywords: "restore recover delete")
        case .backends: return .init(title: "Execution backends", category: .run, icon: "point.3.connected.trianglepath.dotted", keywords: "local remote run debug")
        case .actions: return .init(title: "GitHub Actions", category: .sourceControl, icon: "hammer", keywords: "build workflow artifact logs")
        case .codespaces: return .init(title: "GitHub Codespaces", category: .sourceControl, icon: "cloud", keywords: "remote browser")
        case .tasks: return .init(title: "Project Tasks", category: .run, icon: "checklist", keywords: "tests problems output")
        case .search: return .init(title: "Search workspace", category: .workspace, icon: "magnifyingglass", keywords: "global search all files")
        case .replace: return .init(title: "Replace in workspace", category: .workspace, icon: "arrow.left.arrow.right")
        case .symbols: return .init(title: "Workspace symbols", category: .editor, icon: "list.bullet")
        case .terminal: return .init(title: "Toggle terminal", category: .run, icon: "terminal", keywords: "console shell output")
        case .chat: return .init(title: "Toggle AI chat", category: .assistant, icon: "sparkles", shortcut: "⇧⌘I", keywords: "assistant ask edit")
        case .agent: return .init(title: "Project Agent", category: .assistant, icon: "wand.and.stars", keywords: "create edit multi file")
        case .verify: return .init(title: "AI verification tasks", category: .assistant, icon: "checklist")
        case .diagnostics: return .init(title: "Run diagnostics", category: .run, icon: "stethoscope", keywords: "problems regression tests")
        case .refresh: return .init(title: "Refresh explorer", category: .workspace, icon: "arrow.clockwise")
        case .settings: return .init(title: "Editor settings", category: .settings, icon: "gearshape", keywords: "preferences")
        case .overview: return .init(title: "Toggle code overview", category: .editor, icon: "rectangle.righthalf.inset.filled", keywords: "minimap")
        case .git: return .init(title: "Source Control", category: .sourceControl, icon: "arrow.triangle.branch", keywords: "git status commit push pull")
        case .runFile: return .init(title: "Run file locally", category: .run, icon: "play.fill", shortcut: "⌘↩", keywords: "execute python javascript")
        case .snippets: return .init(title: "Insert snippet", category: .editor, icon: "text.badge.plus")
        case .format: return .init(title: "Format JSON", category: .editor, icon: "curlybraces")
        case .split: return .init(title: "Open second editor", category: .settings, icon: "rectangle.split.2x1", keywords: "split view")
        case .find: return .init(title: "Find and Replace", category: .editor, icon: "magnifyingglass", shortcut: "⌘F")
        case .line: return .init(title: "Go to line", category: .editor, icon: "number")
        case .outline: return .init(title: "Code outline", category: .editor, icon: "list.bullet.indent")
        case .completion: return .init(title: "AI code completion", category: .assistant, icon: "sparkles", shortcut: "⇧⌘Space")
        case .inspect: return .init(title: "Inspect symbol", category: .editor, icon: "scope")
        case .explorer: return .init(title: "Toggle Explorer", category: .workspace, icon: "sidebar.leading")
        case .focus: return .init(title: "Toggle Focus mode", category: .settings, icon: "viewfinder")
        case .zoomIn: return .init(title: "Zoom In", category: .settings, icon: "plus.magnifyingglass", shortcut: "⌘+", keywords: "interface scale")
        case .zoomOut: return .init(title: "Zoom Out", category: .settings, icon: "minus.magnifyingglass", shortcut: "⌘−", keywords: "interface scale")
        case .zoomReset: return .init(title: "Reset Zoom", category: .settings, icon: "arrow.counterclockwise", shortcut: "⌘0")
        case .editorFontLarger: return .init(title: "Increase Editor Font Size", category: .editor, icon: "textformat.size.larger")
        case .editorFontSmaller: return .init(title: "Decrease Editor Font Size", category: .editor, icon: "textformat.size.smaller")
        case .editorFontReset: return .init(title: "Reset Editor Font Size", category: .editor, icon: "arrow.counterclockwise")
        }
    }
}

struct WorkspaceFuzzyQuery: Sendable {
    private let normalized: String
    private let terms: [String]

    init(_ query: String) {
        normalized = Self.normalize(String(query.prefix(128))).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        terms = Array(normalized.split(separator: " ").prefix(12)).map(String.init)
    }

    var isEmpty: Bool { terms.isEmpty }

    func score(primary: String, detail: String = "") -> Int? {
        guard !terms.isEmpty else { return 0 }
        let name = Self.normalize(primary)
        if name == normalized { return 1000 }
        if name.hasPrefix(normalized) { return 800 }
        if name.contains(normalized) { return 650 }
        let supporting = Self.normalize(detail)
        if terms.allSatisfy({ name.contains($0) || supporting.contains($0) }) { return 500 }
        let initials = name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).compactMap(\.first)
        if terms.count == 1, !initials.isEmpty, String(initials).hasPrefix(normalized) { return 400 }
        let compact = normalized.filter { !$0.isWhitespace }
        guard compact.count > 1 else { return nil }
        var cursor = compact.startIndex
        var gaps = 0
        for char in name {
            if char == compact[cursor] {
                cursor = compact.index(after: cursor)
                if cursor == compact.endIndex { return 300 - min(gaps, 100) }
            } else if cursor != compact.startIndex { gaps += 1 }
        }
        return nil
    }

    func rankPaths(_ paths: [String]) -> [String] {
        var matches: [(path: String, score: Int)] = []
        for path in paths {
            if Task.isCancelled { return [] }
            let name = path.split(separator: "/").last.map(String.init) ?? path
            let filename = score(primary: name, detail: path).map { $0 + 40 } ?? 0
            let fullPath = score(primary: path) ?? 0
            let rank = max(filename, fullPath)
            if rank > 0 { matches.append((path, rank)) }
        }
        matches.sort { $0.score == $1.score ? $0.path < $1.path : $0.score > $1.score }
        return matches.prefix(200).map(\.path)
    }

    private static func normalize(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}

struct WorkspaceCommandHistory: Codable {
    struct Entry: Codable {
        let id: WorkspaceCommand
        var count: Int
    }

    private(set) var entries: [Entry] = []

    init(_ encoded: String = "") {
        guard encoded.utf8.count <= 4096,
              let decoded = try? JSONDecoder().decode([Entry].self, from: Data(encoded.utf8)),
              decoded.count <= 24 else { return }
        var seen = Set<WorkspaceCommand>()
        entries = decoded.filter { (1...999).contains($0.count) && seen.insert($0.id).inserted }
    }

    mutating func record(_ command: WorkspaceCommand) {
        let previous = entries.first { $0.id == command }?.count ?? 0
        entries.removeAll { $0.id == command }
        entries.insert(Entry(id: command, count: min(previous + 1, 999)), at: 0)
        if entries.count > 24 { entries.removeLast() }
    }

    var encoded: String {
        guard let data = try? JSONEncoder().encode(entries) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}
