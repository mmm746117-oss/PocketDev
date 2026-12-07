import Foundation

enum WorkspaceScale: Int, CaseIterable, Identifiable, Sendable {
    case extraCompact = 75
    case compact = 85
    case standard = 100
    case comfortable = 115
    case large = 125
    case extraLarge = 150

    var id: Int { rawValue }
    var factor: Double { Double(rawValue) / 100 }
    var label: String {
        switch self {
            case .extraCompact: return "Extra compact"
            case .compact: return "Compact"
            case .standard: return "Default"
            case .comfortable: return "Comfortable"
            case .large: return "Large"
            case .extraLarge: return "Extra large"
        }
    }

    func step(_ direction: Int) -> Self {
        let presets = Self.allCases
        let index = presets.firstIndex(of: self) ?? 2
        return presets[min(presets.count - 1, max(0, index + min(1, max(-1, direction))))]
    }

    func points(_ value: Double) -> Double { value * factor }
    func target(_ value: Double) -> Double { max(44, points(value)) }
}
