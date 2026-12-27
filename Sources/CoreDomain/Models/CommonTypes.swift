import Foundation

public enum SyncStatus: String, Codable, Sendable, Equatable, CaseIterable {
    case pending
    case synced
    case conflict
}

public enum ExerciseTrackingType: String, Codable, Sendable, Equatable, CaseIterable {
    case weightedReps = "weighted_reps"
    case bodyweightReps = "bodyweight_reps"
    case duration = "duration"
    case cardio = "cardio"
}

public enum SetType: String, Codable, Sendable, Equatable, CaseIterable {
    case warmup
    case working
    case drop
    case failure
}

public enum MealType: String, Codable, Sendable, Equatable, CaseIterable {
    case breakfast
    case lunch
    case dinner
    case snack
}

public enum BodyMetricType: String, Codable, Sendable, Equatable, CaseIterable {
    case weightKg = "weight_kg"
    case bodyFatPercent = "body_fat_percent"
}

/// Exact 16 canonical MoveKit muscle groups aligned 1:1 with `movekit-dev/exercise-database` and `movekit-dev/muscle-map`.
public enum MuscleGroup: String, CaseIterable, Codable, Sendable, Equatable, Hashable {
    case chest = "Chest"
    case back = "Back"
    case lowerBack = "Lower Back"
    case trapezius = "Trapezius"
    case shoulders = "Shoulders"
    case biceps = "Biceps"
    case triceps = "Triceps"
    case forearms = "Forearms"
    case core = "Core"
    case glutes = "Glutes"
    case quadriceps = "Quadriceps"
    case hamstrings = "Hamstrings"
    case adductors = "Adductors"
    case calves = "Calves"
    case tibialis = "Tibialis"
    case neck = "Neck"

    public var canonicalName: String { rawValue }

    public var zhName: String {
        switch self {
        case .chest: return "胸部"
        case .back: return "背部"
        case .lowerBack: return "下背部"
        case .trapezius: return "斜方肌"
        case .shoulders: return "肩部"
        case .biceps: return "肱二头肌"
        case .triceps: return "肱三头肌"
        case .forearms: return "前臂"
        case .core: return "核心"
        case .glutes: return "臀部"
        case .quadriceps: return "股四头肌"
        case .hamstrings: return "腘绳肌"
        case .adductors: return "内收肌"
        case .calves: return "小腿"
        case .tibialis: return "胫骨前肌"
        case .neck: return "颈部"
        }
    }

    public func localizedName(for language: AppLanguage = .current) -> String {
        switch language {
        case .zhHans: return zhName
        case .en: return canonicalName
        }
    }

    public init?(canonicalOrSlug value: String) {
        if let exact = MuscleGroup(rawValue: value) {
            self = exact
            return
        }
        let normalized = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
        switch normalized {
        case "chest": self = .chest
        case "back": self = .back
        case "lower back", "lowerback": self = .lowerBack
        case "trapezius", "traps": self = .trapezius
        case "shoulders", "deltoids": self = .shoulders
        case "biceps": self = .biceps
        case "triceps": self = .triceps
        case "forearms": self = .forearms
        case "core", "abs", "abdominals": self = .core
        case "glutes": self = .glutes
        case "quadriceps", "quads": self = .quadriceps
        case "hamstrings": self = .hamstrings
        case "adductors": self = .adductors
        case "calves": self = .calves
        case "tibialis": self = .tibialis
        case "neck": self = .neck
        default: return nil
        }
    }
}

public enum DateKey {
    public static func from(_ date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let year = comps.year ?? 1970
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func nowUnixMs() -> Int64 {
        Int64((Date().timeIntervalSince1970 * 1000.0).rounded())
    }
}
