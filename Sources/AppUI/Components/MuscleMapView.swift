import SwiftUI
import CoreDomain
import MoveKitCatalog

/// Pure SwiftUI `Shape` rendering a parsed `[SVGPathCommand]` scaled uniformly from the 240×520 MoveKit viewBox.
public struct MusclePathShape: Shape {
    public let commands: [SVGPathCommand]

    public init(commands: [SVGPathCommand]) {
        self.commands = commands
    }

    public func path(in rect: CGRect) -> Path {
        let vbW = MuscleMapGeometry.viewBoxSize.width
        let vbH = MuscleMapGeometry.viewBoxSize.height
        let scale = min(rect.width / vbW, rect.height / vbH)
        let offsetX = rect.minX + (rect.width - vbW * scale) / 2.0
        let offsetY = rect.minY + (rect.height - vbH * scale) / 2.0

        func pt(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: offsetX + x * scale, y: offsetY + y * scale)
        }

        var path = Path()
        for cmd in commands {
            switch cmd {
            case let .moveTo(x, y):
                path.move(to: pt(x, y))
            case let .lineTo(x, y):
                path.addLine(to: pt(x, y))
            case let .quadCurveTo(cx, cy, x, y):
                path.addQuadCurve(to: pt(x, y), control: pt(cx, cy))
            case let .cubicCurveTo(c1x, c1y, c2x, c2y, x, y):
                path.addCurve(to: pt(x, y), control1: pt(c1x, c1y), control2: pt(c2x, c2y))
            case .close:
                path.closeSubpath()
            }
        }
        return path
    }
}

public enum MuscleMapMode {
    case highlight(primary: Set<MuscleGroup>, secondary: Set<MuscleGroup>)
    case heatmap([MuscleGroup: MuscleHeatScore])
    case filter(selected: MuscleGroup?, onTap: (MuscleGroup) -> Void)
}

/// Interactive anatomical muscle map rendering MIT-licensed MoveKit 16-muscle front/back silhouettes natively.
public struct MuscleMapView: View {
    public let geometry: MuscleMapGeometry
    public let mode: MuscleMapMode
    public let showBothSides: Bool
    @State private var activeSide: BodySide = .front

    public init(
        geometry: MuscleMapGeometry,
        mode: MuscleMapMode,
        showBothSides: Bool = true
    ) {
        self.geometry = geometry
        self.mode = mode
        self.showBothSides = showBothSides
    }

    public var body: some View {
        VStack(spacing: 10) {
            if showBothSides {
                HStack(spacing: 12) {
                    singleFigure(side: .front, label: L10n.t("muscle_map.front"))
                    singleFigure(side: .back, label: L10n.t("muscle_map.back"))
                }
            } else {
                Picker(L10n.t("muscle_map.view"), selection: $activeSide) {
                    Text(L10n.t("muscle_map.front")).tag(BodySide.front)
                    Text(L10n.t("muscle_map.back")).tag(BodySide.back)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 180)

                singleFigure(side: activeSide, label: nil)
            }
        }
    }

    @ViewBuilder
    private func singleFigure(side: BodySide, label: String?) -> some View {
        VStack(spacing: 4) {
            ZStack {
                let sil = geometry.silhouette(for: side)
                // Base anatomical silhouette
                MusclePathShape(commands: sil.body)
                    .fill(Color.gray.opacity(0.16))
                MusclePathShape(commands: sil.head)
                    .fill(Color.gray.opacity(0.16))
                ForEach(Array(sil.ears.enumerated()), id: \.offset) { _, ear in
                    MusclePathShape(commands: ear)
                        .fill(Color.gray.opacity(0.16))
                }
                ForEach(Array(sil.accents.enumerated()), id: \.offset) { _, accent in
                    MusclePathShape(commands: accent)
                        .stroke(Color.gray.opacity(0.25), lineWidth: 1)
                }

                // 16 Muscle Regions
                ForEach(MuscleGroup.allCases, id: \.self) { muscle in
                    let paths = geometry.paths(for: muscle, side: side)
                    if !paths.isEmpty {
                        muscleLayer(muscle: muscle, paths: paths)
                    }
                }
            }
            .aspectRatio(240.0 / 520.0, contentMode: .fit)

            if let label {
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func muscleLayer(muscle: MuscleGroup, paths: [[SVGPathCommand]]) -> some View {
        let fillColor = colorForMuscle(muscle)
        let strokeColor = strokeColorForMuscle(muscle)

        ZStack {
            ForEach(Array(paths.enumerated()), id: \.offset) { _, cmds in
                MusclePathShape(commands: cmds)
                    .fill(fillColor)
                    .overlay {
                        MusclePathShape(commands: cmds)
                            .stroke(strokeColor, lineWidth: 0.7)
                    }
            }
        }
        .contentShape(
            MuscleRegionHitShape(paths: paths)
        )
        .onTapGesture {
            if case let .filter(_, onTap) = mode {
                Haptics.light()
                onTap(muscle)
            }
        }
    }

    private func colorForMuscle(_ muscle: MuscleGroup) -> Color {
        switch mode {
        case let .highlight(primary, secondary):
            if primary.contains(muscle) { return AppTheme.coralAccent }
            if secondary.contains(muscle) { return AppTheme.coralSoft.opacity(0.75) }
            return Color.gray.opacity(0.24)
        case let .heatmap(scores):
            let level = scores[muscle]?.heatLevel ?? 0
            return AppTheme.heatColor(level: level)
        case let .filter(selected, _):
            if selected == muscle { return AppTheme.coralAccent }
            return Color.gray.opacity(0.28)
        }
    }

    private func strokeColorForMuscle(_ muscle: MuscleGroup) -> Color {
        switch mode {
        case let .filter(selected, _) where selected == muscle:
            return AppTheme.coralAccent
        default:
            return Color.primary.opacity(0.08)
        }
    }
}

private struct MuscleRegionHitShape: Shape {
    let paths: [[SVGPathCommand]]

    func path(in rect: CGRect) -> Path {
        var combined = Path()
        for cmds in paths {
            combined.addPath(MusclePathShape(commands: cmds).path(in: rect))
        }
        return combined
    }
}
