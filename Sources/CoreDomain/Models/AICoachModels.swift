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
        switch self {
        case .deepseek: return "DeepSeek"
        case .openai: return "OpenAI"
        case .gemini: return "Google Gemini"
        case .qwen: return "通义千问 (Qwen)"
        case .ollama: return "Ollama（本地）"
        case .custom: return "自定义兼容接口"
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

    public func isReady(hasAPIKey: Bool) -> Bool {
        guard isEnabled else { return false }
        guard chatCompletionsURL != nil else { return false }
        guard !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if preset.requiresAPIKey && !hasAPIKey {
            return false
        }
        return true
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
            return "请先在「设置 → AI 教练」中启用并配置接口。"
        case .missingEndpoint:
            return "请填写有效的 Base URL（例如 https://api.deepseek.com/v1）。"
        case .missingModel:
            return "请填写模型名称（例如 deepseek-chat）。"
        case .missingAPIKey:
            return "当前接口需要填写 API Key（密钥仅保存在系统 Keychain）。"
        case let .invalidResponse(reason):
            return "接口返回异常：\(reason)"
        case let .httpError(code, body):
            let snippet = String(body.prefix(140))
            return "请求失败 (HTTP \(code))：\(snippet)"
        case let .decodingError(reason):
            return "无法解析 AI 返回的结构化结果：\(reason)"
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
        candidateSlugs: [(slug: String, nameZh: String)]
    ) -> [(role: String, content: String)] {
        let catalogLines = candidateSlugs
            .map { "\($0.slug): \($0.nameZh)" }
            .joined(separator: "\n")

        let system = """
        你是 Pulse Log 极简健身的智能训练计划助手。
        规则：
        1. 你只能从候选动作列表中选择 `slug`，严禁编造列表之外的 slug。
        2. 严格只返回 JSON 对象，不要包含多余解释文字。
        3. JSON 格式：
        {"title":"中文计划名","notes":"简短训练提示（不超过40字）","exercises":[{"slug":"列表中的slug","sets":3,"reps":10,"restSec":90,"note":"可选简短提示"}]}
        4. 根据目标、器械与时长选择 4 到 7 个不重复、结构合理的动作。
        """

        let user = """
        训练目标：\(request.goal)
        偏好部位：\(request.focusArea)
        可用器械：\(request.equipment)
        计划时长：约 \(request.durationMinutes) 分钟
        近期肌群训练情况：\(request.recentTrainedMusclesSummary)

        候选动作列表（slug: 中文名）：
        \(catalogLines)
        """

        return [
            (role: "system", content: system),
            (role: "user", content: user),
        ]
    }

    public static func workoutDraftFromConversationMessages(
        history: [AICoachChatMessage],
        healthContextSummary: String,
        candidateSlugs: [(slug: String, nameZh: String)]
    ) -> [(role: String, content: String)] {
        let catalogLines = candidateSlugs
            .map { "\($0.slug): \($0.nameZh)" }
            .joined(separator: "\n")

        let transcript = history.suffix(12)
            .map { ($0.isUser ? "用户：" : "教练：") + $0.content }
            .joined(separator: "\n")

        let system = """
        你是 Pulse Log 极简健身的智能训练计划整理助手。
        请把用户与 AI 教练刚才讨论的训练方案整理为可直接保存的结构化训练计划 JSON。
        规则：
        1. 你只能从候选动作列表中选择 `slug`，严禁编造列表之外的 slug；如果对话中提到的动作名称与候选略有差异，请选择最贴近的内置候选动作。
        2. 严格只返回 JSON 对象，不要包含多余解释文字，也不要调用任何工具。
        3. JSON 格式：
        {"title":"中文计划名","notes":"简短训练提示（不超过40字）","exercises":[{"slug":"列表中的slug","sets":3,"reps":10,"restSec":90,"note":"可选简短提示"}]}
        4. 忠实保留对话中提到的器械限制、时长、部位重点与动作数量（通常 4 到 7 个不重复动作）。
        """

        let user = """
        用户本地脱敏摘要：
        \(healthContextSummary)

        最近对话记录：
        \(transcript)

        候选动作列表（slug: 中文名）：
        \(catalogLines)
        """

        return [
            (role: "system", content: system),
            (role: "user", content: user),
        ]
    }

    public static func weeklyDigestMessages(input: AICoachWeeklyDigestInput) -> [(role: String, content: String)] {
        let sleepText: String
        if let avg = input.averageSleepMinutes {
            let hrs = Double(avg) / 60.0
            let deep = input.deepSleepPercent.map { "，深睡占比约 \($0)%" } ?? ""
            sleepText = String(format: "%.1f 小时/晚%@", hrs, deep)
        } else {
            sleepText = "暂无记录"
        }

        let weightText: String
        if let w = input.latestWeightKg {
            let delta = input.weightDeltaKg.map { String(format: "（较期初 %+.1f kg）", $0) } ?? ""
            let bmi = input.bmiSummary.map { "，BMI \($0)" } ?? ""
            weightText = String(format: "%.1f kg%@%@", w, delta, bmi)
        } else {
            weightText = "暂无记录"
        }

        let system = """
        你是 Pulse Log 极简健身的健康趋势分析师。
        请基于用户本地脱敏汇总数据，给出简洁、克制、可执行的中文反馈（禁止夸大承诺或医疗诊断）。
        严格只返回 JSON 对象：
        {"headline":"一句话总结（不超过22字）","highlights":["亮点1","亮点2"],"suggestions":["建议1","建议2","建议3"]}
        """

        let user = """
        统计周期：近 \(input.rangeDays) 天
        完成训练次数：\(input.workoutSessionCount) 次
        力量总容量：\(String(format: "%.0f", input.totalVolumeKg)) kg
        平均睡眠：\(sleepText)
        最新体重：\(weightText)
        每日固定热量目标：\(input.dailyKcalTarget) kcal
        近期活跃肌群：\(input.activeMusclesSummary)
        """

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
            throw AICoachError.decodingError("未找到 JSON 对象")
        }
        do {
            return try JSONDecoder().decode(AICoachWorkoutDraft.self, from: data)
        } catch {
            throw AICoachError.decodingError(error.localizedDescription)
        }
    }

    public static func parseWeeklyDigest(from raw: String) throws -> AICoachWeeklyDigest {
        guard let data = extractJSONObject(from: raw) else {
            throw AICoachError.decodingError("未找到 JSON 对象")
        }
        do {
            return try JSONDecoder().decode(AICoachWeeklyDigest.self, from: data)
        } catch {
            throw AICoachError.decodingError(error.localizedDescription)
        }
    }
}
