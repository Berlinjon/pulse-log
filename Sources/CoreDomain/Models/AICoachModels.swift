import Foundation

public enum AICoachPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case deepseek
    case openai
    case gemini
    case qwen
    case ollama
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        localizedDisplayName()
    }

    public func localizedDisplayName(for language: AppLanguage = .current) -> String {
        switch self {
        case .deepseek: return localizedString("ai.preset.deepseek", bundle: .module, language: language)
        case .openai: return localizedString("ai.preset.openai", bundle: .module, language: language)
        case .gemini: return localizedString("ai.preset.gemini", bundle: .module, language: language)
        case .qwen: return localizedString("ai.preset.qwen", bundle: .module, language: language)
        case .ollama: return localizedString("ai.preset.ollama", bundle: .module, language: language)
        case .custom: return localizedString("ai.preset.custom", bundle: .module, language: language)
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .deepseek: return "https://api.deepseek.com/v1"
        case .openai: return "https://api.openai.com/v1"
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta/openai"
        case .qwen: return "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .ollama: return "http://127.0.0.1:11434/v1"
        case .custom: return ""
        }
    }

    public var defaultModel: String {
        switch self {
        case .deepseek: return "deepseek-chat"
        case .openai: return "gpt-4o-mini"
        case .gemini: return "gemini-2.5-flash"
        case .qwen: return "qwen-plus"
        case .ollama: return "qwen2.5:7b"
        case .custom: return ""
        }
    }

    public var requiresAPIKey: Bool {
        self != .ollama
    }
}

public struct AICoachConfiguration: Equatable, Codable, Sendable {
    public var isEnabled: Bool
    public var preset: AICoachPreset
    public var baseURL: String
    public var model: String

    public init(
        isEnabled: Bool = false,
        preset: AICoachPreset = .deepseek,
        baseURL: String = AICoachPreset.deepseek.defaultBaseURL,
        model: String = AICoachPreset.deepseek.defaultModel
    ) {
        self.isEnabled = isEnabled
        self.preset = preset
        self.baseURL = baseURL
        self.model = model
    }

    public var chatCompletionsURL: URL? {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasSuffix("/chat/completions") {
            return URL(string: trimmed)
        }
        return URL(string: trimmed + "/chat/completions")
    }
}

public struct AICoachWorkoutRequest: Equatable, Sendable {
    public var goal: String
    public var focusArea: String
    public var equipment: String
    public var durationMinutes: Int
    public var recentTrainedMusclesSummary: String

    public init(
        goal: String,
        focusArea: String,
        equipment: String,
        durationMinutes: Int,
        recentTrainedMusclesSummary: String
    ) {
        self.goal = goal
        self.focusArea = focusArea
        self.equipment = equipment
        self.durationMinutes = durationMinutes
        self.recentTrainedMusclesSummary = recentTrainedMusclesSummary
    }
}

public struct AICoachDraftItem: Equatable, Codable, Sendable {
    public let slug: String
    public let sets: Int
    public let reps: Int
    public let restSec: Int
    public let note: String?

    public init(slug: String, sets: Int, reps: Int, restSec: Int, note: String? = nil) {
        self.slug = slug
        self.sets = sets
        self.reps = reps
        self.restSec = restSec
        self.note = note
    }
}

public struct AICoachWorkoutDraft: Equatable, Codable, Sendable {
    public let title: String
    public let notes: String
    public let exercises: [AICoachDraftItem]

    public init(title: String, notes: String, exercises: [AICoachDraftItem]) {
        self.title = title
        self.notes = notes
        self.exercises = exercises
    }
}

public struct AICoachWeeklyDigestInput: Equatable, Sendable {
    public var rangeDays: Int
    public var workoutSessionCount: Int
    public var totalVolumeKg: Double
    public var averageSleepMinutes: Int?
    public var deepSleepPercent: Int?
    public var latestWeightKg: Double?
    public var weightDeltaKg: Double?
    public var bmiSummary: String?
    public var dailyKcalTarget: Int
    public var activeMusclesSummary: String

    public init(
        rangeDays: Int,
        workoutSessionCount: Int,
        totalVolumeKg: Double,
        averageSleepMinutes: Int?,
        deepSleepPercent: Int?,
        latestWeightKg: Double?,
        weightDeltaKg: Double?,
        bmiSummary: String?,
        dailyKcalTarget: Int,
        activeMusclesSummary: String
    ) {
        self.rangeDays = rangeDays
        self.workoutSessionCount = workoutSessionCount
        self.totalVolumeKg = totalVolumeKg
        self.averageSleepMinutes = averageSleepMinutes
        self.deepSleepPercent = deepSleepPercent
        self.latestWeightKg = latestWeightKg
        self.weightDeltaKg = weightDeltaKg
        self.bmiSummary = bmiSummary
        self.dailyKcalTarget = dailyKcalTarget
        self.activeMusclesSummary = activeMusclesSummary
    }
}

public struct AICoachWeeklyDigest: Equatable, Codable, Sendable {
    public let headline: String
    public let highlights: [String]
    public let suggestions: [String]

    public init(headline: String, highlights: [String], suggestions: [String]) {
        self.headline = headline
        self.highlights = highlights
        self.suggestions = suggestions
    }
}

public enum AICoachError: LocalizedError, Sendable {
    case disabled
    case missingEndpoint
    case missingModel
    case missingAPIKey
    case invalidResponse(String)
    case httpError(Int, String)
    case decodingError(String)

    public var errorDescription: String? {
        switch self {
        case .disabled:
            return localizedString("ai.error.disabled", bundle: .module)
        case .missingEndpoint:
            return localizedString("ai.error.missing_endpoint", bundle: .module)
        case .missingModel:
            return localizedString("ai.error.missing_model", bundle: .module)
        case .missingAPIKey:
            return localizedString("ai.error.missing_api_key", bundle: .module)
        case let .invalidResponse(reason):
            return localizedFormat("ai.error.invalid_response", bundle: .module, reason)
        case let .httpError(code, body):
            let snippet = String(body.prefix(140))
            return localizedFormat("ai.error.http_error", bundle: .module, code, snippet)
        case let .decodingError(reason):
            return localizedFormat("ai.error.decoding_error", bundle: .module, reason)
        }
    }
}

public struct AICoachChatMessage: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let isUser: Bool
    public let content: String

    public init(id: String = UUID().uuidString, isUser: Bool, content: String) {
        self.id = id
        self.isUser = isUser
        self.content = content
    }
}

public enum AICoachPromptBuilder {
    public static func workoutDraftMessages(
        request: AICoachWorkoutRequest,
        candidateSlugs: [(slug: String, nameZh: String)],
        language: AppLanguage = .current
    ) -> [(role: String, content: String)] {
        let catalogLines = candidateSlugs
            .map { "\($0.slug): \($0.nameZh)" }
            .joined(separator: "\n")

        let system = localizedString("ai.prompt.workout.system", bundle: .module, language: language)
        let user = localizedFormat(
            "ai.prompt.workout.user",
            bundle: .module,
            language: language,
            request.goal,
            request.focusArea,
            request.equipment,
            request.durationMinutes,
            request.recentTrainedMusclesSummary,
            catalogLines
        )

        return [
            (role: "system", content: system),
            (role: "user", content: user),
        ]
    }

    public static func weeklyDigestMessages(
        input: AICoachWeeklyDigestInput,
        language: AppLanguage = .current
    ) -> [(role: String, content: String)] {
        let noData = localizedString("ai.prompt.digest.no_data", bundle: .module, language: language)
        let sleepText: String
        if let avg = input.averageSleepMinutes {
            let hrs = Double(avg) / 60.0
            let deep = input.deepSleepPercent.map {
                localizedFormat("ai.prompt.digest.sleep_deep_suffix", bundle: .module, language: language, $0)
            } ?? ""
            sleepText = localizedFormat("ai.prompt.digest.sleep_value", bundle: .module, language: language, hrs, deep)
        } else {
            sleepText = noData
        }

        let weightText: String
        if let w = input.latestWeightKg {
            let delta = input.weightDeltaKg.map {
                localizedFormat("ai.prompt.digest.weight_delta_suffix", bundle: .module, language: language, $0)
            } ?? ""
            let bmi = input.bmiSummary.map {
                localizedFormat("ai.prompt.digest.bmi_suffix", bundle: .module, language: language, $0)
            } ?? ""
            weightText = localizedFormat("ai.prompt.digest.weight_value", bundle: .module, language: language, w, delta, bmi)
        } else {
            weightText = noData
        }

        let system = localizedString("ai.prompt.digest.system", bundle: .module, language: language)
        let user = localizedFormat(
            "ai.prompt.digest.user",
            bundle: .module,
            language: language,
            input.rangeDays,
            input.workoutSessionCount,
            String(format: "%.0f", input.totalVolumeKg),
            sleepText,
            weightText,
            input.dailyKcalTarget,
            input.activeMusclesSummary
        )

        return [
            (role: "system", content: system),
            (role: "user", content: user),
        ]
    }
}

public enum AICoachJSONParser {
    /// Extracts the first JSON object from a raw LLM response (handles ```json fences and stray prose).
    public static func extractJSONObject(from raw: String) -> Data? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let fenceStart = text.range(of: "```") {
            let afterFence = text[fenceStart.upperBound...]
            if let lineEnd = afterFence.firstIndex(of: "\n") {
                let bodyStart = afterFence.index(after: lineEnd)
                let body = afterFence[bodyStart...]
                if let fenceEnd = body.range(of: "```") {
                    text = String(body[..<fenceEnd.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }
        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}"),
              start < end else {
            return nil
        }
        return String(text[start...end]).data(using: .utf8)
    }

    public static func parseWorkoutDraft(from raw: String) throws -> AICoachWorkoutDraft {
        guard let data = extractJSONObject(from: raw) else {
            throw AICoachError.decodingError(localizedString("ai.error.json_not_found", bundle: .module))
        }
        do {
            return try JSONDecoder().decode(AICoachWorkoutDraft.self, from: data)
        } catch {
            throw AICoachError.decodingError(error.localizedDescription)
        }
    }

    public static func parseWeeklyDigest(from raw: String) throws -> AICoachWeeklyDigest {
        guard let data = extractJSONObject(from: raw) else {
            throw AICoachError.decodingError(localizedString("ai.error.json_not_found", bundle: .module))
        }
        do {
            return try JSONDecoder().decode(AICoachWeeklyDigest.self, from: data)
        } catch {
            throw AICoachError.decodingError(error.localizedDescription)
        }
    }
}
