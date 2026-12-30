import Foundation
import Testing
@testable import CoreDomain
@testable import HealthBridge

@Suite("SleepAggregationEngine Tests")
struct SleepAggregationEngineTests {
    private let utc = TimeZone(secondsFromGMT: 0)!

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = utc
        let comps = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        return cal.date(from: comps)!
    }

    @Test("Cross-midnight sleep assigns to wake-up dateKey with synthetic externalId")
    func testCrossMidnightSleepAssignsToWakeUpDateKey() {
        let samples = [
            RawSleepSample(
                start: date(2026, 12, 20, 23, 30),
                end: date(2026, 12, 21, 7, 15),
                stage: .asleepCore,
                sourceTier: .appleWatch,
                bundleIdentifier: "com.apple.health.watch"
            )
        ]

        let logs = SleepAggregationEngine.aggregate(
            samples: samples,
            excludingBundleId: "com.pulselog.app",
            timeZone: utc,
            nowMs: 10_000
        )

        #expect(logs.count == 1)
        #expect(logs[0].dateKey == "2026-12-21")
        #expect(logs[0].externalId == "sleep-2026-12-21")
        #expect(logs[0].source == "healthkit")
        #expect(logs[0].totalMinutes == 465)
        #expect(logs[0].coreMinutes == 465)
    }

    @Test("Overlapping Apple Watch and iPhone samples prefer Watch without double-counting")
    func testOverlappingWatchAndIPhoneSamplesPreferAppleWatchWithoutDoubleCounting() {
        // Watch records 23:00-05:30 (60m deep + 240m core + 90m REM = 390m)
        // iPhone simultaneously records 23:00-06:00 (420m unspecified overlapping Watch + 30m tail)
        let samples = [
            RawSleepSample(
                start: date(2026, 12, 20, 23, 0),
                end: date(2026, 12, 21, 6, 0),
                stage: .asleepUnspecified,
                sourceTier: .iphone,
                bundleIdentifier: "com.apple.health"
            ),
            RawSleepSample(
                start: date(2026, 12, 20, 23, 0),
                end: date(2026, 12, 21, 0, 0),
                stage: .asleepDeep,
                sourceTier: .appleWatch,
                bundleIdentifier: "com.apple.health.watch"
            ),
            RawSleepSample(
                start: date(2026, 12, 21, 0, 0),
                end: date(2026, 12, 21, 4, 0),
                stage: .asleepCore,
                sourceTier: .appleWatch,
                bundleIdentifier: "com.apple.health.watch"
            ),
            RawSleepSample(
                start: date(2026, 12, 21, 4, 0),
                end: date(2026, 12, 21, 5, 30),
                stage: .asleepREM,
                sourceTier: .appleWatch,
                bundleIdentifier: "com.apple.health.watch"
            ),
        ]

        let logs = SleepAggregationEngine.aggregate(
            samples: samples,
            excludingBundleId: "com.pulselog.app",
            timeZone: utc,
            nowMs: 10_000
        )

        #expect(logs.count == 1)
        let night = logs[0]
        #expect(night.dateKey == "2026-12-21")
        #expect(night.totalMinutes == 420)
        #expect(night.deepMinutes == 60)
        #expect(night.coreMinutes == 240)
        #expect(night.remMinutes == 90)
    }

    @Test("Echo filter drops samples authored by own bundleIdentifier")
    func testEchoFilterDropsSamplesFromOwnBundleIdentifier() {
        let samples = [
            RawSleepSample(
                start: date(2026, 12, 20, 23, 0),
                end: date(2026, 12, 21, 7, 0),
                stage: .asleepUnspecified,
                sourceTier: .other,
                bundleIdentifier: "com.pulselog.app"
            )
        ]

        let logs = SleepAggregationEngine.aggregate(
            samples: samples,
            excludingBundleId: "com.pulselog.app",
            timeZone: utc,
            nowMs: 10_000
        )
        #expect(logs.isEmpty)
    }

    @Test("Awake and zero/negative-length samples are excluded from total sleep minutes")
    func testAwakeAndZeroLengthSamplesAreExcluded() {
        let samples = [
            RawSleepSample(
                start: date(2026, 12, 20, 23, 0),
                end: date(2026, 12, 21, 2, 0),
                stage: .asleepCore,
                sourceTier: .appleWatch,
                bundleIdentifier: "com.apple.watch"
            ),
            RawSleepSample(
                start: date(2026, 12, 21, 2, 0),
                end: date(2026, 12, 21, 2, 30),
                stage: .awake,
                sourceTier: .appleWatch,
                bundleIdentifier: "com.apple.watch"
            ),
            RawSleepSample(
                start: date(2026, 12, 21, 2, 30),
                end: date(2026, 12, 21, 6, 30),
                stage: .asleepDeep,
                sourceTier: .appleWatch,
                bundleIdentifier: "com.apple.watch"
            ),
            RawSleepSample(
                start: date(2026, 12, 21, 7, 0),
                end: date(2026, 12, 21, 7, 0),
                stage: .asleepCore,
                sourceTier: .appleWatch,
                bundleIdentifier: "com.apple.watch"
            ),
        ]

        let logs = SleepAggregationEngine.aggregate(
            samples: samples,
            excludingBundleId: "com.pulselog.app",
            timeZone: utc,
            nowMs: 10_000
        )
        #expect(logs.count == 1)
        #expect(logs[0].totalMinutes == 420)
        #expect(logs[0].coreMinutes == 180)
        #expect(logs[0].deepMinutes == 240)
    }

    @Test("Apple Watch awake overrides lower-tier iPhone asleepUnspecified during overlapping night")
    func testWatchAwakeOverridesLowerTierIPhoneAsleepUnspecified() {
        // iPhone reports continuous 23:00-06:00 (420m unspecified)
        // Apple Watch confirms 02:00-02:30 (30m awake) while sleeping 23:00-02:00 and 02:30-06:00
        let samples = [
            RawSleepSample(
                start: date(2026, 12, 20, 23, 0),
                end: date(2026, 12, 21, 6, 0),
                stage: .asleepUnspecified,
                sourceTier: .iphone,
                bundleIdentifier: "com.apple.health"
            ),
            RawSleepSample(
                start: date(2026, 12, 20, 23, 0),
                end: date(2026, 12, 21, 2, 0),
                stage: .asleepCore,
                sourceTier: .appleWatch,
                bundleIdentifier: "com.apple.health.watch"
            ),
            RawSleepSample(
                start: date(2026, 12, 21, 2, 0),
                end: date(2026, 12, 21, 2, 30),
                stage: .awake,
                sourceTier: .appleWatch,
                bundleIdentifier: "com.apple.health.watch"
            ),
            RawSleepSample(
                start: date(2026, 12, 21, 2, 30),
                end: date(2026, 12, 21, 6, 0),
                stage: .asleepDeep,
                sourceTier: .appleWatch,
                bundleIdentifier: "com.apple.health.watch"
            ),
        ]

        let logs = SleepAggregationEngine.aggregate(
            samples: samples,
            excludingBundleId: "com.pulselog.app",
            timeZone: utc,
            nowMs: 10_000
        )

        #expect(logs.count == 1)
        #expect(logs[0].totalMinutes == 390) // 420 - 30m Watch-confirmed awake gap
        #expect(logs[0].coreMinutes == 180)
        #expect(logs[0].deepMinutes == 210)
    }

    @Test("classifySourceTier ranks Apple Watch > 3rd-party iOS companion > iPhone")
    func testClassifySourceTierPrioritizesThirdPartyWearableOverIPhone() {
        #expect(SleepAggregationEngine.classifySourceTier(productType: "Watch7,5", bundleIdentifier: "com.apple.health.123") == .appleWatch)
        #expect(SleepAggregationEngine.classifySourceTier(productType: "iPhone16,2", bundleIdentifier: "com.ouraring.oura") == .thirdPartyWearable)
        #expect(SleepAggregationEngine.classifySourceTier(productType: "iPhone16,2", bundleIdentifier: "com.garmin.connect.mobile") == .thirdPartyWearable)
        #expect(SleepAggregationEngine.classifySourceTier(productType: "iPhone16,2", bundleIdentifier: "com.apple.health.999") == .iphone)
    }

    @Test("Wake-up night bucketing follows Asia/Shanghai even when America/New_York is still the previous evening")
    func testSleepBucketingUsesInjectedStatisticsTimeZone() {
        let newYork = TimeZone(identifier: "America/New_York")!
        let shanghai = StatsTimeZone.chinaStandard
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        // 2026-12-21 13:00 UTC = 08:00 EST (NY still Dec 21) and 21:00 CST (Shanghai).
        // +6h wake bucket: NY 14:00 Dec 21 vs Shanghai 03:00 Dec 22.
        let start = utc.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 5, minute: 0))!
        let end = utc.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 13, minute: 0))!
        let samples = [
            RawSleepSample(
                start: start,
                end: end,
                stage: .asleepCore,
                sourceTier: .appleWatch,
                bundleIdentifier: "com.apple.health.watch"
            )
        ]

        let nyLogs = SleepAggregationEngine.aggregate(
            samples: samples,
            excludingBundleId: "com.pulselog.app",
            timeZone: newYork,
            nowMs: 10_000
        )
        let shLogs = SleepAggregationEngine.aggregate(
            samples: samples,
            excludingBundleId: "com.pulselog.app",
            timeZone: shanghai,
            nowMs: 10_000
        )

        #expect(nyLogs.count == 1)
        #expect(shLogs.count == 1)
        #expect(nyLogs[0].dateKey == "2026-12-21")
        #expect(shLogs[0].dateKey == "2026-12-22")
        #expect(nyLogs[0].totalMinutes == 480)
        #expect(shLogs[0].totalMinutes == 480)
    }
}
