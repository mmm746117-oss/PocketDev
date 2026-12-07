import Foundation

struct LocalFileRun: Equatable {
    enum Runtime: Equatable {
        case javaScript, python

        static func resolve(_ file: URL, pythonAvailable: Bool) -> Self? {
            switch file.pathExtension.lowercased() {
            case "js", "cjs": return .javaScript
            case "py" where pythonAvailable: return .python
            default: return nil
            }
        }
    }

    let id = UUID()
    let file: URL

    func runtime(selected: URL?, pythonAvailable: Bool) -> Runtime? {
        guard file == selected else { return nil }
        return Runtime.resolve(file, pythonAvailable: pythonAvailable)
    }
}
