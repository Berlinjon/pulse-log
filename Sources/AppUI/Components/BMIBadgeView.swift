import SwiftUI
import CoreDomain

public extension BMICategory {
    var themeColor: Color {
        switch self {
        case .underweight: return AppTheme.waterBlue
        case .normal: return AppTheme.nutritionGreen
        case .overweight: return AppTheme.nutritionAmber
        case .obese: return AppTheme.coralAccent
        }
    }
}

public struct BMIStatusPill: View {
    public let category: BMICategory

    public init(category: BMICategory) {
        self.category = category
    }

    public var body: some View {
        Text(category.localizedLabel())
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(category.themeColor.opacity(0.16))
            .foregroundStyle(category.themeColor)
            .clipShape(Capsule())
    }
}
