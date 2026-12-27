import Testing
import Foundation
@testable import CoreDomain

@Suite("CoreDomain Localization")
struct CoreDomainLocalizationTests {
    @Test("MuscleGroup resolves zh-Hans and en display names")
    func muscleGroupLocalization() {
        #expect(MuscleGroup.chest.localizedName(for: .zhHans) == "胸部")
        #expect(MuscleGroup.chest.localizedName(for: .en) == "Chest")
        #expect(MuscleGroup.lowerBack.localizedName(for: .zhHans) == "下背部")
        #expect(MuscleGroup.lowerBack.localizedName(for: .en) == "Lower Back")
    }

    @Test("Exercise.localizedName picks active language and falls back safely")
    func exerciseLocalizedName() {
        let ex = Exercise(
            id: "ex-1",
            slug: "barbell-bench-press",
            nameZh: "杠铃卧推",
            nameEn: "Barbell Bench Press",
            aliases: [],
            descriptionZh: "",
            primaryMuscles: [.chest],
            secondaryMuscles: [.triceps],
            equipment: ["barbell"],
            movementPatterns: ["push"],
            difficulty: "intermediate",
            trackingType: .weightedReps,
            met: 6.0,
            isCustom: false,
            createdAt: 0,
            updatedAt: 0
        )
        #expect(ex.localizedName(for: .zhHans) == "杠铃卧推")
        #expect(ex.localizedName(for: .en) == "Barbell Bench Press")

        var custom = ex
        custom.nameEn = ""
        #expect(custom.localizedName(for: .en) == "杠铃卧推")
    }

    @Test("BMICategory and SleepChartStage localize in zh-Hans and en")
    func bodyMetricsLocalization() {
        #expect(BMICategory.underweight.localizedLabel(for: .zhHans) == "偏瘦")
        #expect(BMICategory.underweight.localizedLabel(for: .en) == "Underweight")
        #expect(BMICategory.normal.localizedLabel(for: .en) == "Normal")
        #expect(BMICategory.overweight.localizedLabel(for: .en) == "Overweight")
        #expect(BMICategory.obese.localizedLabel(for: .en) == "Obese")

        #expect(SleepChartStage.deep.localizedLabel(for: .zhHans) == "深睡")
        #expect(SleepChartStage.deep.localizedLabel(for: .en) == "Deep")
        #expect(SleepChartStage.other.localizedLabel(for: .en) == "Light / Unstaged")
    }

    @Test("AICoachPreset and AICoachPromptBuilder support both zh-Hans and en")
    func aiCoachBilingualPrompts() {
        #expect(AICoachPreset.ollama.localizedDisplayName(for: .zhHans) == "Ollama（本地）")
        #expect(AICoachPreset.ollama.localizedDisplayName(for: .en) == "Ollama (Local)")
        #expect(AICoachPreset.custom.localizedDisplayName(for: .en) == "Custom OpenAI-Compatible")

        let req = AICoachWorkoutRequest(
            goal: "Hypertrophy",
            focusArea: "Upper Body",
            equipment: "Barbell & Dumbbells",
            durationMinutes: 45,
            recentTrainedMusclesSummary: "Legs"
        )
        let enMessages = AICoachPromptBuilder.workoutDraftMessages(
            request: req,
            candidateSlugs: [("barbell-bench-press", "Barbell Bench Press")],
            language: .en
        )
        #expect(enMessages.count == 2)
        #expect(enMessages[0].content.contains("Pulse Log"))
        #expect(enMessages[0].content.contains("English"))
        #expect(enMessages[1].content.contains("Goal: Hypertrophy"))

        let zhMessages = AICoachPromptBuilder.workoutDraftMessages(
            request: req,
            candidateSlugs: [("barbell-bench-press", "杠铃卧推")],
            language: .zhHans
        )
        #expect(zhMessages[0].content.contains("极简健身"))
        #expect(zhMessages[1].content.contains("训练目标："))

        let digestInput = AICoachWeeklyDigestInput(
            rangeDays: 7,
            workoutSessionCount: 3,
            totalVolumeKg: 12000,
            averageSleepMinutes: 450,
            deepSleepPercent: 22,
            latestWeightKg: 72.5,
            weightDeltaKg: -0.4,
            bmiSummary: "22.4 (Normal)",
            dailyKcalTarget: 2200,
            activeMusclesSummary: "Chest, Back"
        )
        let enDigest = AICoachPromptBuilder.weeklyDigestMessages(input: digestInput, language: .en)
        #expect(enDigest[0].content.contains("English"))
        #expect(enDigest[1].content.contains("Period: Last 7 days"))
        #expect(enDigest[1].content.contains("7.5 h/night"))
    }
}
