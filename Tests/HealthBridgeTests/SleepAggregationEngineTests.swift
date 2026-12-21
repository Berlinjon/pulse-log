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
}
