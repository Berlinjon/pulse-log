import Foundation
import Testing
@testable import CoreDomain
@testable import LocalDatabase

@Suite("ExerciseRepository & WorkoutRepository Tests")
struct ExerciseAndWorkoutRepositoryTests {
    private func sampleExercises() -> [Exercise] {
        [
            Exercise(
                id: "ex-goblet",
                slug: "dumbbell-goblet-squat",
                nameZh: "哑铃高脚杯深蹲",
                nameEn: "Dumbbell Goblet Squat",
                aliases: ["高脚杯深蹲", "Goblet Squat"],
                descriptionZh: "双手托举哑铃深蹲",
                primaryMuscles: [.quadriceps, .glutes],
                secondaryMuscles: [.core],
                equipment: ["Dumbbell"],
                movementPatterns: ["Squat"],
                difficulty: "beginner",
                trackingType: .weightedReps,
                met: 5.5,
                isCustom: false,
                createdAt: 1_000,
                updatedAt: 1_000,
                deletedAt: nil,
                syncStatus: .synced
            ),
            Exercise(
                id: "ex-hip",
                slug: "90-90-hip-switches",
                nameZh: "90/90髋转换",
                nameEn: "90/90 Hip Switches",
                aliases: ["90/90髋旋转", "90 90 Switches"],
                descriptionZh: "坐姿髋部内外旋转换",
                primaryMuscles: [.glutes],
                secondaryMuscles: [.adductors, .core],
                equipment: ["Bodyweight"],
                movementPatterns: ["Mobility"],
                difficulty: "beginner",
                trackingType: .duration,
                met: 2.5,
                isCustom: false,
                createdAt: 1_000,
                updatedAt: 1_000,
                deletedAt: nil,
                syncStatus: .synced
            ),
            Exercise(
                id: "ex-pullup",
                slug: "pull-up",
                nameZh: "引体向上",
                nameEn: "Pull-Up",
                aliases: ["正手引体", "Pull-up"],
                descriptionZh: "单杠宽距引体向上",
                primaryMuscles: [.back],
                secondaryMuscles: [.biceps, .forearms],
                equipment: ["Pull-up Bar", "Bodyweight"],
                movementPatterns: ["Pull"],
                difficulty: "intermediate",
                trackingType: .bodyweightReps,
                met: 8.0,
                isCustom: false,
                createdAt: 1_000,
                updatedAt: 1_000,
                deletedAt: nil,
                syncStatus: .synced
            ),
            Exercise(
                id: "ex-db-bench",
                slug: "dumbbell-bench-press",
                nameZh: "哑铃平板卧推",
                nameEn: "Dumbbell Bench Press",
                aliases: ["哑铃卧推"],
                descriptionZh: "仰卧哑铃推胸",
                primaryMuscles: [.chest],
                secondaryMuscles: [.triceps, .shoulders],
                equipment: ["Dumbbell", "Bench"],
                movementPatterns: ["Push"],
                difficulty: "beginner",
                trackingType: .weightedReps,
                met: 6.0,
                isCustom: false,
                createdAt: 1_000,
                updatedAt: 1_000,
                deletedAt: nil,
                syncStatus: .synced
            ),
        ]
    }

    @Test("FTS & CJK search handles Chinese, English, aliases, and FTS special characters safely")
    func testFTSSearchHandlesChineseEnglishAliasesAndSpecialCharacters() throws {
        let db = try AppDatabase.makeInMemory()
        let repo = ExerciseRepository(db: db)
        try repo.upsertCatalogExercises(sampleExercises())

        let zhHits = try repo.search(query: "高脚杯", muscle: nil, equipment: nil, difficulty: nil)
        #expect(zhHits.map(\.slug) == ["dumbbell-goblet-squat"])

        let enHits = try repo.search(query: "Goblet", muscle: nil, equipment: nil, difficulty: nil)
        #expect(enHits.map(\.slug) == ["dumbbell-goblet-squat"])

        let slashHits = try repo.search(query: "90/90", muscle: nil, equipment: nil, difficulty: nil)
        #expect(slashHits.map(\.slug) == ["90-90-hip-switches"])

        let hyphenHits = try repo.search(query: "pull-up", muscle: nil, equipment: nil, difficulty: nil)
        #expect(hyphenHits.map(\.slug) == ["pull-up"])

        // Special characters & quotes must never throw SQLite FTS syntax error
        let quoteHits = try repo.search(query: "foo\"bar * (OR)", muscle: nil, equipment: nil, difficulty: nil)
        #expect(quoteHits.isEmpty)

        let whitespaceHits = try repo.search(query: "   ", muscle: nil, equipment: nil, difficulty: nil)
        #expect(whitespaceHits.count == 4)
    }

    @Test("Filter by muscle and equipment combinations returns exact intersection")
    func testFilterByMuscleAndEquipmentCombinations() throws {
        let db = try AppDatabase.makeInMemory()
        let repo = ExerciseRepository(db: db)
        try repo.upsertCatalogExercises(sampleExercises())

        let hits = try repo.search(query: nil, muscle: .chest, equipment: "Dumbbell", difficulty: nil)
        #expect(hits.map(\.slug) == ["dumbbell-bench-press"])

        let none = try repo.search(query: nil, muscle: .chest, equipment: "Barbell", difficulty: nil)
        #expect(none.isEmpty)
    }

    @Test("Start session, log sets, recompute volume, and prefill last performed working sets")
    func testStartSessionLogSetsRecomputeVolumeAndPrefillLastSets() throws {
        let db = try AppDatabase.makeInMemory()
        let exRepo = ExerciseRepository(db: db)
        let workoutRepo = WorkoutRepository(db: db)
        try exRepo.upsertCatalogExercises(sampleExercises())

        let template = WorkoutTemplate(id: "tpl-1", name: "推日", createdAt: 1_000, updatedAt: 1_000)
        let item = WorkoutTemplateItem(id: "ti-1", templateId: "tpl-1", exerciseId: "ex-db-bench", orderIndex: 0, defaultSets: 3, defaultReps: 10, createdAt: 1_000, updatedAt: 1_000)
        try workoutRepo.saveTemplate(template, items: [item])

        let templates = try workoutRepo.fetchTemplates()
        #expect(templates.count == 1)
        #expect(templates[0].1.count == 1)

        let session1 = try workoutRepo.startSession(title: "推日训练", templateId: "tpl-1", startedAt: 10_000)
        _ = try workoutRepo.addOrUpdateSet(WorkoutSet(
            id: "s1-w", sessionId: session1.id, exerciseId: "ex-db-bench",
            orderIndex: 0, setNumber: 1, setType: .warmup, weightKg: 20, reps: 12,
            isCompleted: true, createdAt: 11_000, updatedAt: 11_000
        ))
        _ = try workoutRepo.addOrUpdateSet(WorkoutSet(
            id: "s1-1", sessionId: session1.id, exerciseId: "ex-db-bench",
            orderIndex: 0, setNumber: 2, setType: .working, weightKg: 80, reps: 8,
            isCompleted: true, createdAt: 12_000, updatedAt: 12_000
        ))
        _ = try workoutRepo.addOrUpdateSet(WorkoutSet(
            id: "s1-2", sessionId: session1.id, exerciseId: "ex-db-bench",
            orderIndex: 0, setNumber: 3, setType: .working, weightKg: 80, reps: 10,
            isCompleted: true, createdAt: 13_000, updatedAt: 13_000
        ))

        let completed = try workoutRepo.completeSession(id: session1.id, endedAt: 50_000, notes: "状态很好")
        #expect(completed.totalVolumeKg == 1440.0)
        #expect(completed.syncStatus == .pending)
        #expect(completed.endedAt == 50_000)

        let session2 = try workoutRepo.startSession(title: "推日训练 #2", templateId: "tpl-1", startedAt: 100_000)
        let lastSets = try workoutRepo.fetchLastPerformedSets(forExerciseId: "ex-db-bench", excludingSessionId: session2.id)
        #expect(lastSets.map(\.id) == ["s1-1", "s1-2"])

        let recentCompleted = try workoutRepo.fetchCompletedSets(sinceMs: 5_000)
        #expect(recentCompleted.count == 3)
    }

    @Test("Soft-deleting a set preserves tombstone and recalculates session volume")
    func testSoftDeleteSetPreservesTombstoneAndRecalculatesVolume() throws {
        let db = try AppDatabase.makeInMemory()
        let exRepo = ExerciseRepository(db: db)
        let workoutRepo = WorkoutRepository(db: db)
        try exRepo.upsertCatalogExercises(sampleExercises())

        let session = try workoutRepo.startSession(title: "胸背", templateId: nil, startedAt: 10_000)
        _ = try workoutRepo.addOrUpdateSet(WorkoutSet(
            id: "set-a", sessionId: session.id, exerciseId: "ex-db-bench",
            orderIndex: 0, setNumber: 1, setType: .working, weightKg: 60, reps: 10,
            isCompleted: true, createdAt: 11_000, updatedAt: 11_000
        ))
        _ = try workoutRepo.addOrUpdateSet(WorkoutSet(
            id: "set-b", sessionId: session.id, exerciseId: "ex-db-bench",
            orderIndex: 0, setNumber: 2, setType: .working, weightKg: 70, reps: 10,
            isCompleted: true, createdAt: 12_000, updatedAt: 12_000
        ))

        try workoutRepo.softDeleteSet(id: "set-b", at: 20_000)

        let tombstone = try db.read { conn in
            try conn.queryOne("SELECT deleted_at, sync_status FROM workout_sets WHERE id = 'set-b';")
        }
        #expect(tombstone?.int64("deleted_at") == 20_000)
        #expect(tombstone?.string("sync_status") == "pending")

        let sessions = try workoutRepo.fetchSessions(fromMs: 0, toMs: 100_000)
        #expect(sessions.first?.totalVolumeKg == 600.0)
    }

    @Test("saveTemplate rejects mismatched item templateId and respects caller syncStatus")
    func testSaveTemplateValidatesItemOwnershipAndRespectsSyncStatus() throws {
        let db = try AppDatabase.makeInMemory()
        let exRepo = ExerciseRepository(db: db)
        let workoutRepo = WorkoutRepository(db: db)
        try exRepo.upsertCatalogExercises(sampleExercises())

        let tpl = WorkoutTemplate(id: "tpl-a", name: "模板A", isStarter: true, createdAt: 1_000, updatedAt: 1_000, syncStatus: .synced)
        let badItem = WorkoutTemplateItem(id: "i-bad", templateId: "tpl-other", exerciseId: "ex-db-bench", orderIndex: 0, createdAt: 1_000, updatedAt: 1_000, syncStatus: .synced)

        #expect(throws: SQLiteError.self) {
            try workoutRepo.saveTemplate(tpl, items: [badItem])
        }

        let goodItem = WorkoutTemplateItem(id: "i-good", templateId: "tpl-a", exerciseId: "ex-db-bench", orderIndex: 0, createdAt: 1_000, updatedAt: 1_000, syncStatus: .synced)
        try workoutRepo.saveTemplate(tpl, items: [goodItem])

        let fetched = try workoutRepo.fetchTemplates()
        #expect(fetched.count == 1)
        #expect(fetched[0].0.syncStatus == .synced)
        #expect(fetched[0].1[0].syncStatus == .synced)
    }

    @Test("observeAll subscribes before initial snapshot so concurrent writes are never missed")
    func testObserveAllReceivesSubsequentWrites() async throws {
        let db = try AppDatabase.makeInMemory()
        let repo = ExerciseRepository(db: db)
        let stream = repo.observeAll()
        var iterator = stream.makeAsyncIterator()

        let first = await iterator.next()
        #expect(first?.isEmpty == true)

        try repo.upsertCatalogExercises(Array(sampleExercises().prefix(1)))
        let second = await iterator.next()
        #expect(second?.count == 1)
    }
}
