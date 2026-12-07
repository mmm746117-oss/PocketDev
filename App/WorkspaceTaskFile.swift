import Foundation
import CoreFoundation

enum WorkspaceTaskFile {
    static let path = "pocketdev.tasks.json"

    struct Definition: Equatable, Identifiable, Sendable {
        let id: String
        let name: String
        let step: AgentTasks.Step
    }

    struct Catalog: Sendable {
        let source: String
        let tasks: [Definition]
    }

    struct Reviewed: Sendable {
        let definition: Definition
        let manifest: String
        let source: String
    }

    enum Failure: LocalizedError {
        case invalid, stale, unavailable, busy, missing

        var errorDescription: String? {
            switch self {
            case .invalid: return "Invalid task file. Use version 1 with up to 24 uniquely named task IDs and supported operations."
            case .stale: return "The task file or entry file changed after review. Reload tasks and review again."
            case .unavailable: return "This build does not have the runtime required for this task."
            case .busy: return "Another runtime is busy. The task did not run."
            case .missing: return "This project does not have a task file yet."
            }
        }
    }

    static func parse(_ source: String) throws -> [Definition] {
        guard source.utf8.count <= 16_384,
              let object = (try? JSONSerialization.jsonObject(with: Data(source.utf8))) as? [String: Any],
              Set(object.keys) == ["version", "tasks"],
              let version = object["version"] as? NSNumber,
              CFGetTypeID(version) != CFBooleanGetTypeID(), version.doubleValue == 1,
              let rows = object["tasks"] as? [[String: Any]], rows.count <= 24 else { throw Failure.invalid }
        var ids = Set<String>()
        return try rows.map { row in
            guard Set(row.keys) == ["id", "name", "kind", "path"],
                  let id = row["id"] as? String, (1...40).contains(id.utf8.count),
                  id.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95 }),
                  ids.insert(id.lowercased()).inserted,
                  let name = row["name"] as? String, (1...100).contains(name.utf8.count),
                  !name.trimmingCharacters(in: .whitespaces).isEmpty,
                  !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
                  let operation = row["kind"] as? String, let kind = AgentTasks.Kind(rawValue: operation),
                  let path = row["path"] as? String, AgentContext.validPath(path),
                  AgentTasks.supports(kind, path: path, pythonAvailable: true) else { throw Failure.invalid }
            return Definition(id: id, name: name, step: .init(kind: kind, path: path))
        }
    }

    static func load(root: URL) throws -> Catalog {
        let file = root.appendingPathComponent(path)
        if !FileManager.default.fileExists(atPath: file.path),
           (try? file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true {
            throw Failure.missing
        }
        let source = try AgentContext.read(root: root, path: path).text
        return Catalog(source: source, tasks: try parse(source))
    }

    static func createStarter(root: URL) throws -> URL {
        let file = root.appendingPathComponent(path)
        let source = """
        {
          "version": 1,
          "tasks": [
            {
              "id": "check-task-file",
              "name": "Check task file syntax",
              "kind": "validate_json",
              "path": "\(path)"
            }
          ]
        }

        """
        try Data(source.utf8).write(to: file, options: .withoutOverwriting)
        return file
    }

    static func review(_ task: Definition, catalog: Catalog, root: URL) throws -> Reviewed {
        guard let review = try review([task], catalog: catalog, root: root).first else { throw Failure.invalid }
        return review
    }

    static func review(_ tasks: [Definition], catalog: Catalog, root: URL) throws -> [Reviewed] {
        let manifest = try load(root: root)
        guard Data(manifest.source.utf8) == Data(catalog.source.utf8) else { throw Failure.stale }
        guard !tasks.isEmpty, tasks.count <= manifest.tasks.count,
              Set(tasks.map(\.id)).count == tasks.count,
              tasks.allSatisfy({ manifest.tasks.contains($0) }) else { throw Failure.invalid }
        return try tasks.map { task in
            let source = try AgentContext.read(root: root, path: task.step.path).text
            return Reviewed(definition: task, manifest: manifest.source, source: source)
        }
    }

    static func verify(_ review: Reviewed, root: URL) throws {
        let manifest = try AgentContext.read(root: root, path: path).text
        let source = try AgentContext.read(root: root, path: review.definition.step.path).text
        guard Data(manifest.utf8) == Data(review.manifest.utf8),
              Data(source.utf8) == Data(review.source.utf8) else { throw Failure.stale }
    }
}
