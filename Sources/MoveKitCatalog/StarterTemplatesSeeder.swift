import Foundation
import CoreDomain
import LocalDatabase

public struct StarterTemplatesSeeder: Sendable {
    public static let seedVersion = "starter-templates-v1"
    private static let metaKey = "starter_templates_version"

    public init() {}

    public func seedStarterTemplatesIfNeeded(
        into db: AppDatabase,
        nowMs: Int64 = DateKey.nowUnixMs(),
        force: Bool = false
    ) throws {
        if !force {
            let existing: String? = try db.read { conn in
                try conn.queryScalarString(
                    "SELECT value FROM catalog_meta WHERE key = ? LIMIT 1;",
                    arguments: [.text(Self.metaKey)]
                )
            }
            if existing == Self.seedVersion {
                return
            }
        }

        let exRepo = ExerciseRepository(db: db)
        let workoutRepo = WorkoutRepository(db: db)

        let definitions: [(id: String, name: String, notes: String, slugs: [(String, Int, Int)])] = [
            (
                id: "starter-full-body",
                name: "全身入门",
                notes: "适合每周 3 练的新手复合动作全身计划",
                slugs: [
                    ("barbell-squat", 3, 8),
                    ("barbell-bench-press", 3, 8),
                    ("band-seated-pulldown", 3, 12),
                    ("barbell-overhead-press", 3, 10),
                    ("barbell-romanian-deadlift", 3, 10),
                ]
            ),
            (
                id: "starter-upper-lower",
                name: "上下肢分化",
                notes: "经典上肢综合训练模板（可搭配下肢日交替）",
                slugs: [
                    ("barbell-bench-press", 4, 8),
                    ("barbell-bent-over-row-overhand", 4, 8),
                    ("barbell-overhead-press", 3, 10),
                    ("band-lateral-raise", 3, 15),
                    ("barbell-curl", 3, 12),
                ]
            ),
            (
                id: "starter-ppl",
                name: "推拉腿",
                notes: "推拉腿经典分化精选动作组合",
                slugs: [
                    ("barbell-incline-bench-press", 4, 8),
                    ("barbell-close-grip-bench-press", 3, 10),
                    ("band-assisted-pull-up", 4, 8),
                    ("barbell-bulgarian-split-squat", 3, 10),
                    ("barbell-deadlift", 3, 5),
                ]
            ),
        ]

        for def in definitions {
            // Never overwrite or un-delete a starter template that already exists (user may have edited/deleted it)
            let alreadyExists = try db.read { conn in
                (try conn.queryScalarInt(
                    "SELECT COUNT(*) FROM workout_templates WHERE id = ?;",
                    arguments: [.text(def.id)]
                ) ?? 0) > 0
            }
            if alreadyExists { continue }

            let template = WorkoutTemplate(
                id: def.id,
                name: def.name,
                notes: def.notes,
                isStarter: true,
                createdAt: nowMs,
                updatedAt: nowMs,
                deletedAt: nil,
                syncStatus: .synced
            )
            var items: [WorkoutTemplateItem] = []
            for (idx, spec) in def.slugs.enumerated() {
                guard let exercise = try exRepo.fetchBySlug(spec.0) else {
                    throw MoveKitCatalogError.invalidData("Missing MoveKit slug for starter template: \(spec.0)")
                }
                items.append(WorkoutTemplateItem(
                    id: "\(def.id)-item-\(idx)",
                    templateId: def.id,
                    exerciseId: exercise.id,
                    orderIndex: idx,
                    defaultSets: spec.1,
                    defaultReps: spec.2,
                    defaultRestSec: 90,
                    createdAt: nowMs,
                    updatedAt: nowMs,
                    deletedAt: nil,
                    syncStatus: .synced
                ))
            }
            try workoutRepo.saveTemplate(template, items: items)
        }

        try db.write { conn in
            try conn.execute(
                """
                INSERT INTO catalog_meta (key, value) VALUES (?, ?)
                ON CONFLICT(key) DO UPDATE SET value = excluded.value;
                """,
                arguments: [.text(Self.metaKey), .text(Self.seedVersion)]
            )
        }
    }
}
