import Testing
import CoreDomain
@testable import HealthBridge

@Suite("HealthBridge Localization")
struct HealthBridgeLocalizationTests {
    @Test("LocalizedActivityType maps canonical stored types to zh-Hans and en")
    func activityTypeDisplayNames() {
        #expect(LocalizedActivityType.displayName("游泳", language: .zhHans) == "游泳")
        #expect(LocalizedActivityType.displayName("游泳", language: .en) == "Swimming")
        #expect(LocalizedActivityType.displayName("慢跑", language: .en) == "Running")
        #expect(LocalizedActivityType.displayName("骑行", language: .en) == "Cycling")
        #expect(LocalizedActivityType.displayName("力量训练", language: .en) == "Strength Training")
        #expect(LocalizedActivityType.displayName("Custom Sport", language: .en) == "Custom Sport")
    }

    @Test("ShortcutsSyncResult produces bilingual summaries")
    func shortcutsSyncSummary() {
        let result = ShortcutsSyncResult(sleepCount: 1, bodyMetricCount: 2, workoutCount: 3)
        #expect(result.localizedSummary(for: .zhHans) == "已从快捷指令导入：睡眠 1 条、运动 3 条、体征 2 条")
        #expect(result.localizedSummary(for: .en) == "Imported from Shortcuts: 1 sleep, 3 workout(s), 2 body metric(s)")

        let empty = ShortcutsSyncResult(sleepCount: 0, bodyMetricCount: 0, workoutCount: 0)
        #expect(empty.localizedSummary(for: .zhHans) == "未发现可导入的数据")
        #expect(empty.localizedSummary(for: .en) == "No importable data found")
    }
}
