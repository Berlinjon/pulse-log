import Foundation
import Testing
@testable import CoreDomain

@Suite("AICoach Models & Parser Tests")
struct AICoachTests {

    @Test("Presets provide valid OpenAI-compatible URLs and Ollama requires no API key")
    func presetDefaultsAndKeyRequirement() {
        #expect(AICoachPreset.deepseek.requiresAPIKey == true)
        #expect(AICoachPreset.openai.requiresAPIKey == true)
        #expect(AICoachPreset.gemini.requiresAPIKey == true)
        #expect(AICoachPreset.qwen.requiresAPIKey == true)
        #expect(AICoachPreset.ollama.requiresAPIKey == false)

        let cfg = AICoachConfiguration(
            isEnabled: true,
            preset: .deepseek,
            baseURL: "https://api.deepseek.com/v1/",
            model: "deepseek-chat"
        )
        #expect(cfg.chatCompletionsURL?.absoluteString == "https://api.deepseek.com/v1/chat/completions")

        let alreadyFull = AICoachConfiguration(
            isEnabled: true,
            preset: .custom,
            baseURL: "https://example.com/v1/chat/completions",
            model: "my-model"
        )
        #expect(alreadyFull.chatCompletionsURL?.absoluteString == "https://example.com/v1/chat/completions")
    }

    @Test("Parses fenced markdown JSON workout draft cleanly")
    func parsesFencedWorkoutDraft() throws {
        let raw = """
        好的，这是为你生成的计划：
        ```json
        {
          "title": "下肢力量精练",
          "notes": "重点保持核心收紧，组间充分呼吸",
          "exercises": [
            {"slug": "barbell-squat", "sets": 4, "reps": 8, "restSec": 120, "note": "控制下蹲"},
            {"slug": "barbell-romanian-deadlift", "sets": 3, "reps": 10, "restSec": 90}
          ]
        }
        ```
        祝训练顺利！
        """
        let draft = try AICoachJSONParser.parseWorkoutDraft(from: raw)
        #expect(draft.title == "下肢力量精练")
        #expect(draft.exercises.count == 2)
        #expect(draft.exercises[0].slug == "barbell-squat")
        #expect(draft.exercises[0].sets == 4)
        #expect(draft.exercises[1].note == nil)
    }

    @Test("Parses weekly digest JSON and throws decodingError on malformed output")
    func parsesWeeklyDigestAndRejectsBadJSON() throws {
        let raw = """
        {
          "headline": "训练节奏稳健，睡眠可再提升",
          "highlights": ["本周完成 3 次训练", "总容量稳步增长"],
          "suggestions": ["尽量保证 7.5 小时睡眠", "补一次背部拉类动作"]
        }
        """
        let digest = try AICoachJSONParser.parseWeeklyDigest(from: raw)
        #expect(digest.highlights.count == 2)
        #expect(digest.suggestions.count == 2)

        #expect(throws: AICoachError.self) {
            _ = try AICoachJSONParser.parseWorkoutDraft(from: "这不是有效的 JSON 回复")
        }
    }

    @Test("AICoachConfiguration.isReady checks enabled, URL, model, and preset API key requirements")
    func configurationReadinessChecks() {
        let disabled = AICoachConfiguration(isEnabled: false, preset: .deepseek)
        #expect(disabled.isReady(hasAPIKey: true) == false)

        let missingKey = AICoachConfiguration(isEnabled: true, preset: .deepseek)
        #expect(missingKey.isReady(hasAPIKey: false) == false)
        #expect(missingKey.isReady(hasAPIKey: true) == true)

        let ollamaNoKey = AICoachConfiguration(
            isEnabled: true,
            preset: .ollama,
            baseURL: AICoachPreset.ollama.defaultBaseURL,
            model: AICoachPreset.ollama.defaultModel
        )
        #expect(ollamaNoKey.isReady(hasAPIKey: false) == true)

        let blankModel = AICoachConfiguration(
            isEnabled: true,
            preset: .ollama,
            baseURL: AICoachPreset.ollama.defaultBaseURL,
            model: "   "
        )
        #expect(blankModel.isReady(hasAPIKey: false) == false)

        let blankURL = AICoachConfiguration(
            isEnabled: true,
            preset: .custom,
            baseURL: "",
            model: "custom-model"
        )
        #expect(blankURL.isReady(hasAPIKey: true) == false)
    }

    @Test("Builds conversation-to-workout-draft prompt including transcript and candidate slugs")
    func buildsConversationToDraftPrompt() {
        let history = [
            AICoachChatMessage(isUser: true, content: "我现在只有壶铃和自重，练30分钟"),
            AICoachChatMessage(isUser: false, content: "建议做壶铃摇摆、高脚杯深蹲和俯卧撑循环。"),
        ]
        let msgs = AICoachPromptBuilder.workoutDraftFromConversationMessages(
            history: history,
            healthContextSummary: "连续打卡：3 天",
            candidateSlugs: [
                (slug: "kettlebell-swing", nameZh: "壶铃摇摆"),
                (slug: "push-up", nameZh: "俯卧撑"),
            ]
        )
        #expect(msgs.count == 2)
        #expect(msgs[0].role == "system")
        #expect(msgs[1].role == "user")
        #expect(msgs[1].content.contains("壶铃和自重"))
        #expect(msgs[1].content.contains("kettlebell-swing: 壶铃摇摆"))
        #expect(msgs[1].content.contains("连续打卡：3 天"))
    }
}
