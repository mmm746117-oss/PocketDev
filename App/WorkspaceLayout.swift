import Foundation

struct WorkspaceLayout: Codable, Equatable, Sendable {
    enum Mode: String, CaseIterable, Codable, Sendable {
        case developer = "Developer"
        case focus = "Focus"
        case assistant = "AI"
        case split = "Split"
        case custom = "Custom"
    }

    var mode: Mode = .developer
    var explorerWidth: Double = 245
    var assistantWidth: Double = 290
    var terminalHeight: Double = 245
    var explorerVisible = true
    var assistantVisible = false
    var terminalVisible = false

    var sanitized: Self {
        var layout = self
        layout.explorerWidth = Self.clamp(explorerWidth, 180...380, fallback: 245)
        layout.assistantWidth = Self.clamp(assistantWidth, 240...460, fallback: 290)
        layout.terminalHeight = Self.clamp(terminalHeight, 130...580, fallback: 245)
        return layout
    }

    static func assistantWidth(preferred: Double, detailWidth: Double, compact: Bool) -> Double? {
        guard !compact, detailWidth.isFinite, detailWidth >= 566 else { return nil }
        return min(clamp(preferred, 240...460, fallback: 290), detailWidth - 326)
    }

    static func terminalHeight(preferred: Double, editorColumnHeight: Double, compact: Bool) -> Double {
        guard editorColumnHeight.isFinite, editorColumnHeight > 0 else { return 0 }
        let available = max(0, editorColumnHeight - 128)
        let fraction = editorColumnHeight * (compact ? 0.48 : 0.63)
        return min(clamp(preferred, 130...580, fallback: 245), available, fraction)
    }

    private static func clamp(_ value: Double, _ bounds: ClosedRange<Double>, fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return min(max(value, bounds.lowerBound), bounds.upperBound)
    }
}

struct WorkspaceReadingPosition: Codable, Equatable, Sendable {
    var cursor: Int
    var scrollX: Double? = nil
    var scrollY: Double? = nil

    var sanitized: Self {
        func scroll(_ value: Double?) -> Double? {
            guard let value, value.isFinite else { return nil }
            return min(max(0, value), 100_000_000)
        }
        return Self(cursor: min(max(0, cursor), 2_000_000), scrollX: scroll(scrollX), scrollY: scroll(scrollY))
    }

    func cursorRange(in text: String) -> NSRange {
        var offset = min(sanitized.cursor, text.utf16.count)
        while offset > 0 && Range(NSRange(location: offset, length: 0), in: text) == nil {
            offset -= 1
        }
        return NSRange(location: offset, length: 0)
    }
}
