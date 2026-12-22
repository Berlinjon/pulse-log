import Foundation
import Testing
import CoreDomain

@Suite("BodyMetricsCalculator BMI Tests")
struct BodyMetricsCalculatorTests {
    @Test("BMI classifies all four Chinese adult thresholds accurately")
    func testChineseAdultBMIThresholds() {
        // 50kg / 1.75^2 = 16.3 -> underweight
        let under = BodyMetricsCalculator.bmi(weightKg: 50, heightCm: 175)
        #expect(under?.value == 16.3)
        #expect(under?.category == .underweight)
        #expect(under?.category.zhLabel == "偏瘦")

        // 70kg / 1.75^2 = 22.9 -> normal
        let normal = BodyMetricsCalculator.bmi(weightKg: 70, heightCm: 175)
        #expect(normal?.value == 22.9)
        #expect(normal?.category == .normal)
        #expect(normal?.category.zhLabel == "正常")

        // 78kg / 1.75^2 = 25.5 -> overweight
        let over = BodyMetricsCalculator.bmi(weightKg: 78, heightCm: 175)
        #expect(over?.value == 25.5)
        #expect(over?.category == .overweight)
        #expect(over?.category.zhLabel == "超重")

        // 90kg / 1.75^2 = 29.4 -> obese
        let obese = BodyMetricsCalculator.bmi(weightKg: 90, heightCm: 175)
        #expect(obese?.value == 29.4)
        #expect(obese?.category == .obese)
        #expect(obese?.category.zhLabel == "肥胖")
    }

    @Test("BMI classifies on 1-decimal rounded value and rejects non-positive inputs")
    func testRoundingBoundaryAndInvalidInputs() {
        // 73.38 / (1.75^2) = 23.9608... -> rounds to 24.0 -> must classify as overweight to match displayed "24.0"
        let edge = BodyMetricsCalculator.bmi(weightKg: 73.38, heightCm: 175)
        #expect(edge?.formattedValue == "24.0")
        #expect(edge?.category == .overweight)

        #expect(BodyMetricsCalculator.bmi(weightKg: 0, heightCm: 175) == nil)
        #expect(BodyMetricsCalculator.bmi(weightKg: 70, heightCm: 0) == nil)
        #expect(BodyMetricsCalculator.bmi(weightKg: -65, heightCm: 175) == nil)
    }

    @Test("exactAge accounts for birthMonth before and after current month")
    func testExactAgeWithBirthMonth() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let june2026 = cal.date(from: DateComponents(year: 2026, month: 6, day: 15))!

        // Born May 1996 -> already turned 30 by June 2026
        #expect(BodyMetricsCalculator.exactAge(birthYear: 1996, birthMonth: 5, asOf: june2026, timeZone: cal.timeZone) == 30)
        // Born June 1996 -> turned 30 in June 2026
        #expect(BodyMetricsCalculator.exactAge(birthYear: 1996, birthMonth: 6, asOf: june2026, timeZone: cal.timeZone) == 30)
        // Born December 1996 -> still 29 in June 2026
        #expect(BodyMetricsCalculator.exactAge(birthYear: 1996, birthMonth: 12, asOf: june2026, timeZone: cal.timeZone) == 29)
        // Nil month -> year difference
        #expect(BodyMetricsCalculator.exactAge(birthYear: 1996, birthMonth: nil, asOf: june2026, timeZone: cal.timeZone) == 30)
    }

    @Test("sleepStageSegments splits full stages, partial deep-only logs, manual logs, and clamps overflow")
    func testSleepStageSegments() {
        // 1. Full 3-stage sleep
        let full = SleepLog(
            dateKey: "2026-12-22", startAt: 0, endAt: 1000, totalMinutes: 450,
            deepMinutes: 95, remMinutes: 105, coreMinutes: 250,
            source: "shortcuts", createdAt: 0, updatedAt: 0
        )
        let fullSegs = BodyMetricsCalculator.sleepStageSegments(for: full)
        #expect(fullSegs.map(\.stage) == [.deep, .core, .rem])
        #expect(fullSegs.map(\.minutes) == [95, 250, 105])

        // 2. Partial deep-only sleep (e.g. total=465, deep=95) -> 95m deep + 370m other
        let partial = SleepLog(
            dateKey: "2026-12-22", startAt: 0, endAt: 1000, totalMinutes: 465,
            deepMinutes: 95, remMinutes: nil, coreMinutes: nil,
            source: "shortcuts", createdAt: 0, updatedAt: 0
        )
        let partialSegs = BodyMetricsCalculator.sleepStageSegments(for: partial)
        #expect(partialSegs.map(\.stage) == [.deep, .other])
        #expect(partialSegs.map(\.minutes) == [95, 370])

        // 3. Manual unstaged sleep -> single .other segment
        let manual = SleepLog(
            dateKey: "2026-12-22", startAt: 0, endAt: 1000, totalMinutes: 420,
            source: "manual", createdAt: 0, updatedAt: 0
        )
        let manualSegs = BodyMetricsCalculator.sleepStageSegments(for: manual)
        #expect(manualSegs.map(\.stage) == [.other])
        #expect(manualSegs.map(\.minutes) == [420])

        // 4. Overflowing stage sum clamps cleanly to totalMinutes
        let overflow = SleepLog(
            dateKey: "2026-12-22", startAt: 0, endAt: 1000, totalMinutes: 100,
            deepMinutes: 80, remMinutes: 50, coreMinutes: 50,
            source: "shortcuts", createdAt: 0, updatedAt: 0
        )
        let overflowSegs = BodyMetricsCalculator.sleepStageSegments(for: overflow)
        #expect(overflowSegs.reduce(0) { $0 + $1.minutes } == 100)
    }
}
