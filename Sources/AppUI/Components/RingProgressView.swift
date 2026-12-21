import SwiftUI

public struct RingProgressView: View {
    public let progress: Double
    public let lineWidth: CGFloat
    public let color: Color

    public init(progress: Double, lineWidth: CGFloat = 12, color: Color = AppTheme.coralAccent) {
        self.progress = min(max(progress, 0), 1.0)
        self.lineWidth = lineWidth
        self.color = color
    }

    public var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    color,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.35), value: progress)
        }
    }
}

public struct MacroProgressBar: View {
    public let label: String
    public let current: Int
    public let target: Int
    public let color: Color

    public init(label: String, current: Int, target: Int, color: Color) {
        self.label = label
        self.current = current
        self.target = max(1, target)
        self.color = color
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(current)/\(target)g")
                    .font(.caption.monospacedDigit())
                    .fontWeight(.medium)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.18))
                    Capsule()
                        .fill(color)
                        .frame(width: geo.size.width * min(1.0, Double(current) / Double(target)))
                }
            }
            .frame(height: 6)
        }
    }
}
