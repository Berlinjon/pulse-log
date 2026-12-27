import Foundation

/// Chinese adult BMI status classification (WS/T 428-2013).
public enum BMICategory: String, Codable, Sendable, Equatable, CaseIterable {
    case underweight
    case normal
    case overweight
    case obese

    public var zhLabel: String {
        switch self {
        case .underweight: return "偏瘦"
        case .normal: return "正常"
        case .overweight: return "超重"
        case .obese: return "肥胖"
        }
    }

    public func localizedLabel(for language: AppLanguage = .current) -> String {
        switch self {
        case .underweight: return localizedString("bmi.underweight", bundle: .module, language: language)
        case .normal: return localizedString("bmi.normal", bundle: .module, language: language)
        case .overweight: return localizedString("bmi.overweight", bundle: .module, language: language)
        case .obese: return localizedString("bmi.obese", bundle: .module, language: language)
        }
    }
}

public struct BMIResult: Sendable, Equatable {
    public let value: Double
    public let category: BMICategory

    public var formattedValue: String {
        String(format: "%.1f", value)
    }

    public init(value: Double, category: BMICategory) {
        self.value = value
        self.category = category
    }
}

public enum BodyMetricsCalculator {
    /// Computes BMI using Chinese adult thresholds (`<18.5` 偏瘦, `18.5–23.9` 正常, `24.0–27.9` 超重, `>=28.0` 肥胖).
    /// Classifies on the 1-decimal rounded value so the displayed number always matches its status badge.
    public static func bmi(weightKg: Double, heightCm: Double) -> BMIResult? {
        guard weightKg > 0, heightCm > 0 else { return nil }
        let heightM = heightCm / 100.0
        let raw = weightKg / (heightM * heightM)
        guard raw.isFinite, raw > 0 else { return nil }
        let rounded = (raw * 10.0).rounded() / 10.0

        let category: BMICategory
        switch rounded {
        case ..<18.5:
            category = .underweight
        case 18.5..<24.0:
            category = .normal
        case 24.0..<28.0:
            category = .overweight
        default:
            category = .obese
        }
        return BMIResult(value: rounded, category: category)
    }

    /// Calculates completed age in years using birth year and optional birth month (1...12).
    public static func exactAge(
        birthYear: Int,
        birthMonth: Int?,
        asOf date: Date = Date(),
        timeZone: TimeZone = .current
    ) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let comps = calendar.dateComponents([.year, .month], from: date)
        let currentYear = comps.year ?? 2026
        let currentMonth = comps.month ?? 1

        var age = currentYear - birthYear
        if let birthMonth, (1...12).contains(birthMonth), currentMonth < birthMonth {
            age -= 1
        }
        return max(0, age)
    }

    /// Splits a `SleepLog` into non-overlapping stacked bar segments whose minutes sum to `totalMinutes`.
    /// Ordered bottom-to-top for visual comparison: deep -> core -> rem -> other.
    public static func sleepStageSegments(for log: SleepLog) -> [SleepStageSegment] {
        let total = max(0, log.totalMinutes)
        guard total > 0 else { return [] }

        let hasAnyStage = log.deepMinutes != nil || log.coreMinutes != nil || log.remMinutes != nil
        guard hasAnyStage else {
            return [SleepStageSegment(stage: .other, minutes: total)]
        }

        var remaining = total
        var result: [SleepStageSegment] = []

        func appendStage(_ stage: SleepChartStage, rawMinutes: Int?) {
            let clamped = min(remaining, max(0, rawMinutes ?? 0))
            guard clamped > 0 else { return }
            result.append(SleepStageSegment(stage: stage, minutes: clamped))
            remaining -= clamped
        }

        appendStage(.deep, rawMinutes: log.deepMinutes)
        appendStage(.core, rawMinutes: log.coreMinutes)
        appendStage(.rem, rawMinutes: log.remMinutes)

        if remaining > 0 {
            result.append(SleepStageSegment(stage: .other, minutes: remaining))
        }
        return result
    }
}

public enum SleepChartStage: String, CaseIterable, Sendable, Equatable, Hashable {
    case deep
    case core
    case rem
    case other

    public var zhLabel: String {
        switch self {
        case .deep: return "深睡"
        case .core: return "核心"
        case .rem: return "REM"
        case .other: return "浅睡/未分期"
        }
    }

    public func localizedLabel(for language: AppLanguage = .current) -> String {
        switch self {
        case .deep: return localizedString("sleep.stage.deep", bundle: .module, language: language)
        case .core: return localizedString("sleep.stage.core", bundle: .module, language: language)
        case .rem: return localizedString("sleep.stage.rem", bundle: .module, language: language)
        case .other: return localizedString("sleep.stage.other", bundle: .module, language: language)
        }
    }
}

public struct SleepStageSegment: Identifiable, Sendable, Equatable {
    public let stage: SleepChartStage
    public let minutes: Int

    public var id: SleepChartStage { stage }
    public var hours: Double { Double(minutes) / 60.0 }

    public init(stage: SleepChartStage, minutes: Int) {
        self.stage = stage
        self.minutes = minutes
    }
}
