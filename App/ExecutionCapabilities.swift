import Foundation

/// Capabilities of the backends PocketDev can actually invoke. A detected project
/// format is a hint, not permission to interpret its scripts or install packages.
enum ExecutionCapabilities {
    enum ProjectTool: String, CaseIterable, Sendable {
        case node = "Node.js"
        case python = "Python"
        case cargo = "Cargo"
        case go = "Go modules"
        case cmake = "CMake"
        case make = "Make"
        case dotnet = ".NET"
        case gradle = "Gradle"
        case maven = "Maven"
        case swift = "Swift Package Manager"

        func matches(_ name: String) -> Bool {
            switch self {
                case .node: return name == "package.json"
                case .python: return name == "pyproject.toml"
                case .cargo: return name == "Cargo.toml"
                case .go: return name == "go.mod"
                case .cmake: return name == "CMakeLists.txt"
                case .make: return ["Makefile", "GNUmakefile", "makefile"].contains(name)
                case .dotnet: return name.hasSuffix(".csproj") || name.hasSuffix(".sln") || name.hasSuffix(".fsproj")
                case .gradle: return ["build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"].contains(name)
                case .maven: return name == "pom.xml"
                case .swift: return name == "Package.swift"
            }
        }
    }

    struct FileSupport {
        let local: LocalFileRun.Runtime?
        let worker: RemoteRunProtocol.Language?

        var workerOperations: [RemoteRunProtocol.Operation] {
            guard let worker else { return [] }
            return worker.canCompile ? [.compile, .run] : [.run]
        }
    }

    static func forFile(_ file: URL?, pythonAvailable: Bool) -> FileSupport {
        FileSupport(local: file.flatMap { LocalFileRun.Runtime.resolve($0, pythonAvailable: pythonAvailable) },
                    worker: file.flatMap { RemoteRunProtocol.Language.detect($0.lastPathComponent) })
    }

    static func projectTools(paths: [String]) -> [ProjectTool] {
        let files = paths.lazy.filter { !$0.contains("/") && !$0.hasPrefix(".") }
        return ProjectTool.allCases.filter { tool in files.contains(where: tool.matches) }
    }
}
