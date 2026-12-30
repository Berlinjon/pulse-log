import Foundation
import Testing
import CoreDomain

@Suite("Statistics Time Zone Tests")
struct StatsTimeZoneTests {
    private let newYork = TimeZone(identifier: "America/New_York")!
    private let shanghai = StatsTimeZone.chinaStandard

    /// 2026-12-21 16:30 UTC = 11:30 EST in New York, 00:30 CST on 2026-12-22 in Shanghai.
    private var crossDayInstant: Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        return utc.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 16, minute: 30))!
    }

    @Test("DateKey differs across America/New_York and Asia/Shanghai at the UTC+8 midnight boundary")
    func testDateKeyCrossesDayBetweenNewYorkAndShanghai() {
        let instant = crossDayInstant
        #expect(DateKey.from(instant, timeZone: newYork) == "2026-12-21")
        #expect(DateKey.from(instant, timeZone: shanghai) == "2026-12-22")
    }

    @Test("Natural day start uses the selected statistics timezone")
    func testStartOfDayUsesSelectedTimeZone() {
        let instant = crossDayInstant
        let nyStart = StatsTimeZone.startOfDay(for: instant, timeZone: newYork)
        let shStart = StatsTimeZone.startOfDay(for: instant, timeZone: shanghai)

        #expect(DateKey.from(nyStart, timeZone: newYork) == "2026-12-21")
        #expect(DateKey.from(shStart, timeZone: shanghai) == "2026-12-22")
        #expect(shStart > nyStart)

        let nyWindow = StatsTimeZone.todayQueryWindow(now: instant, timeZone: newYork)
        let shWindow = StatsTimeZone.todayQueryWindow(now: instant, timeZone: shanghai)
        #expect(nyWindow.dateKey == "2026-12-21")
        #expect(shWindow.dateKey == "2026-12-22")
        #expect(nyWindow.start == nyStart)
        #expect(shWindow.start == shStart)
        #expect(nyWindow.end == instant)
        #expect(shWindow.end == instant)
    }

    @Test("China standard option resolves to Asia/Shanghai while follow-system keeps TimeZone.current")
    func testResolvedTimeZoneOptions() {
        #expect(StatsTimeZone.resolvedTimeZone(option: .chinaStandard).identifier == "Asia/Shanghai")
        #expect(StatsTimeZone.resolvedTimeZone(option: .followSystem).identifier == TimeZone.current.identifier)
        #expect(StatsTimeZoneOption.followSystem.zhDisplayName == "跟随系统")
        #expect(StatsTimeZoneOption.chinaStandard.zhDisplayName == "中国标准时间（UTC+8）")
    }

    @Test("StatsTimeZoneStore persists the selected option in isolated UserDefaults")
    func testStatsTimeZoneStorePersistsSelection() {
        let suiteName = "pulselog.tests.statsTZ.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = StatsTimeZoneStore(defaults: defaults)
        #expect(store.load() == .followSystem)

        store.save(.chinaStandard)
        #expect(store.load() == .chinaStandard)
        #expect(defaults.string(forKey: StatsTimeZone.userDefaultsKey) == StatsTimeZoneOption.chinaStandard.rawValue)

        store.save(.followSystem)
        #expect(store.load() == .followSystem)
    }
}
