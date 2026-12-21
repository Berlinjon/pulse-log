import SwiftUI

public enum AppTheme {
    /// Vibrant Coral Red — unified with MoveKit's anatomical active-muscle highlight language.
    public static let coralAccent = Color(red: 1.0, green: 0.30, blue: 0.31)
    public static let coralSoft = Color(red: 1.0, green: 0.56, blue: 0.36)
    public static let waterBlue = Color(red: 0.14, green: 0.62, blue: 0.96)
    public static let nutritionGreen = Color(red: 0.18, green: 0.76, blue: 0.45)
    public static let nutritionAmber = Color(red: 0.98, green: 0.64, blue: 0.16)
    public static let sleepIndigo = Color(red: 0.38, green: 0.40, blue: 0.94)

    public static var pageBackground: Color {
        #if os(iOS)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    public static var cardBackground: Color {
        #if os(iOS)
        Color(uiColor: .secondarySystemGroupedBackground)
        #else
        Color(nsColor: .controlBackgroundColor)
        #endif
    }

    public static var subtleFill: Color {
        #if os(iOS)
        Color(uiColor: .tertiarySystemFill)
        #else
        Color.gray.opacity(0.14)
        #endif
    }

    public static func heatColor(level: Int) -> Color {
        switch level {
        case ...0: return Color.gray.opacity(0.22)
        case 1: return coralAccent.opacity(0.32)
        case 2: return coralAccent.opacity(0.55)
        case 3: return coralAccent.opacity(0.78)
        default: return coralAccent
        }
    }
}

public struct PulseCardModifier: ViewModifier {
    public func body(content: Content) -> some View {
        content
            .padding(16)
            .background(AppTheme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

public extension View {
    func pulseCard() -> some View {
        modifier(PulseCardModifier())
    }
}

public enum Haptics {
    @MainActor
    public static func light() {
        #if os(iOS)
        let gen = UIImpactFeedbackGenerator(style: .light)
        gen.impactOccurred()
        #endif
    }

    @MainActor
    public static func success() {
        #if os(iOS)
        let gen = UINotificationFeedbackGenerator()
        gen.notificationOccurred(.success)
        #endif
    }
}
