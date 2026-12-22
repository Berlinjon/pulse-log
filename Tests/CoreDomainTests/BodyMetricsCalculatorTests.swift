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
}
