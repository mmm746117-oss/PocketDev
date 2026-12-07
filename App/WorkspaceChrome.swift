import SwiftUI

struct WorkspaceDivider: View {
    enum Axis { case horizontal, vertical }
    let axis: Axis
    let title: String
    let onDrag: (CGFloat) -> Void
    let onEnd: () -> Void
    let onAdjust: (CGFloat) -> Void

    var body: some View {
        ZStack {
            Rectangle().fill(.clear)
            Rectangle().fill(Color.secondary.opacity(0.35))
                .frame(width: axis == .horizontal ? 1 : nil, height: axis == .vertical ? 1 : nil)
        }
        .frame(width: axis == .horizontal ? 12 : nil, height: axis == .vertical ? 12 : nil)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { value in onDrag(axis == .horizontal ? value.translation.width : value.translation.height) }
            .onEnded { _ in onEnd() })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onAdjust(24)
            case .decrement: onAdjust(-24)
            @unknown default: break
            }
        }
    }
}

struct WorkspaceActivityBar: View {
    let actions: [WorkspaceActivity]
    @Environment(\.workspaceScale) private var scale
    @ScaledMetric(relativeTo: .body) private var iconSize = 17.0
    private var itemSize: Double { scale.target(44) }

    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: scale.points(2)) {
                ForEach(actions) { action in
                    Button(action: action.perform) {
                        Image(systemName: action.icon)
                            .font(.system(size: scale.points(iconSize)))
                            .frame(width: itemSize, height: itemSize)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(action.title)
                    .accessibilityIdentifier("activity." + action.id)
                    .help(action.title)
                }
            }.padding(.vertical, scale.points(4))
        }
        .frame(width: itemSize)
        .background(.bar)
    }
}

struct WorkspaceActivity: Identifiable {
    let id: String
    let title: String
    let icon: String
    let perform: () -> Void
}

final class WorkspaceViewportCache {
    var positions: [String: WorkspaceReadingPosition] = [:]
}

private struct WorkspaceScaleKey: EnvironmentKey {
    static let defaultValue = WorkspaceScale.standard
}

extension EnvironmentValues {
    var workspaceScale: WorkspaceScale {
        get { self[WorkspaceScaleKey.self] }
        set { self[WorkspaceScaleKey.self] = newValue }
    }
}
