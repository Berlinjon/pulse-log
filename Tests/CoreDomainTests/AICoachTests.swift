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
}
