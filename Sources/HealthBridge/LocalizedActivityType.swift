import Foundation
import CoreDomain

/// Maps canonical stored external activity type strings (e.g. "慢跑", "游泳") to localized display labels.
public enum LocalizedActivityType: Sendable {
    private static let canonicalToKey: [String: String] = [
        "游泳": "activity.swimming",
        "慢跑": "activity.running",
        "跑步": "activity.running",
        "骑行": "activity.cycling",
        "步行": "activity.walking",
        "瑜伽": "activity.yoga",
        "徒步": "activity.hiking",
        "HIIT": "activity.hiit",
        "力量训练": "activity.strength",
        "羽毛球": "activity.badminton",
        "篮球": "activity.basketball",
        "静止": "activity.stationary",
        "乘车": "activity.automotive",
        "运动": "activity.other",
    ]

    public static func displayName(
        _ rawType: String,
        language: AppLanguage = .current
    ) -> String {
        if let key = canonicalToKey[rawType] {
            return localizedString(key, bundle: .module, language: language)
        }
        return rawType
    }
}
