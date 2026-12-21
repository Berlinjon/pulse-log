import Foundation
import CoreDomain

enum RecordJSONCoding {
    static func encodeStrings(_ items: [String]) -> String {
        guard let data = try? JSONEncoder().encode(items),
              let str = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return str
    }

    static func decodeStrings(_ json: String?) -> [String] {
        guard let json, let data = json.data(using: .utf8),
              let arr = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return arr
    }

    static func encodeMuscles(_ items: [MuscleGroup]) -> String {
        encodeStrings(items.map(\.rawValue))
    }

    static func decodeMuscles(_ json: String?) -> [MuscleGroup] {
        decodeStrings(json).compactMap { MuscleGroup(canonicalOrSlug: $0) }
    }
}

extension Exercise {
    static func from(row: SQLiteRow) throws -> Exercise {
        let aliasesRaw = row.string("aliases_text") ?? ""
        let aliases = aliasesRaw.isEmpty
            ? []
            : aliasesRaw.components(separatedBy: " | ").filter { !$0.isEmpty }
        return Exercise(
            id: try row.requiredString("id"),
            slug: try row.requiredString("slug"),
            nameZh: try row.requiredString("name_zh"),
            nameEn: try row.requiredString("name_en"),
            aliases: aliases,
            descriptionZh: row.string("description_zh") ?? "",
            primaryMuscles: RecordJSONCoding.decodeMuscles(row.string("primary_muscles_json")),
            secondaryMuscles: RecordJSONCoding.decodeMuscles(row.string("secondary_muscles_json")),
            equipment: RecordJSONCoding.decodeStrings(row.string("equipment_json")),
            movementPatterns: RecordJSONCoding.decodeStrings(row.string("movement_pattern_json")),
            difficulty: row.string("difficulty") ?? "intermediate",
            trackingType: ExerciseTrackingType(rawValue: row.string("tracking_type") ?? "") ?? .weightedReps,
            met: row.double("met") ?? 5.0,
            isCustom: row.bool("is_custom"),
            createdAt: try row.requiredInt64("created_at"),
            updatedAt: try row.requiredInt64("updated_at"),
            deletedAt: row.int64("deleted_at"),
            syncStatus: SyncStatus(rawValue: row.string("sync_status") ?? "") ?? .pending
        )
    }

    var aliasesText: String {
        aliases.joined(separator: " | ")
    }
}

extension WorkoutTemplate {
    static func from(row: SQLiteRow) throws -> WorkoutTemplate {
        WorkoutTemplate(
            id: try row.requiredString("id"),
            name: try row.requiredString("name"),
            notes: row.string("notes"),
            isStarter: row.bool("is_starter"),
            createdAt: try row.requiredInt64("created_at"),
            updatedAt: try row.requiredInt64("updated_at"),
            deletedAt: row.int64("deleted_at"),
            syncStatus: SyncStatus(rawValue: row.string("sync_status") ?? "") ?? .pending
        )
    }
}

extension WorkoutTemplateItem {
    static func from(row: SQLiteRow) throws -> WorkoutTemplateItem {
        WorkoutTemplateItem(
            id: try row.requiredString("id"),
            templateId: try row.requiredString("template_id"),
            exerciseId: try row.requiredString("exercise_id"),
            orderIndex: try row.requiredInt("order_index"),
            defaultSets: row.int("default_sets") ?? 3,
            defaultReps: row.int("default_reps"),
            defaultRestSec: row.int("default_rest_sec"),
            createdAt: try row.requiredInt64("created_at"),
            updatedAt: try row.requiredInt64("updated_at"),
            deletedAt: row.int64("deleted_at"),
            syncStatus: SyncStatus(rawValue: row.string("sync_status") ?? "") ?? .pending
        )
    }
}

extension WorkoutSession {
    static func from(row: SQLiteRow) throws -> WorkoutSession {
        WorkoutSession(
            id: try row.requiredString("id"),
            templateId: row.string("template_id"),
            title: try row.requiredString("title"),
            startedAt: try row.requiredInt64("started_at"),
            endedAt: row.int64("ended_at"),
            totalVolumeKg: row.double("total_volume_kg") ?? 0,
            estimatedKcal: row.int("estimated_kcal"),
            notes: row.string("notes"),
            externalId: row.string("external_id"),
            createdAt: try row.requiredInt64("created_at"),
            updatedAt: try row.requiredInt64("updated_at"),
            deletedAt: row.int64("deleted_at"),
            syncStatus: SyncStatus(rawValue: row.string("sync_status") ?? "") ?? .pending
        )
    }
}

extension WorkoutSet {
    static func from(row: SQLiteRow) throws -> WorkoutSet {
        WorkoutSet(
            id: try row.requiredString("id"),
            sessionId: try row.requiredString("session_id"),
            exerciseId: try row.requiredString("exercise_id"),
            orderIndex: try row.requiredInt("order_index"),
            setNumber: try row.requiredInt("set_number"),
            setType: SetType(rawValue: row.string("set_type") ?? "") ?? .working,
            weightKg: row.double("weight_kg"),
            reps: row.int("reps"),
            durationSec: row.int("duration_sec"),
            distanceM: row.double("distance_m"),
            rpe: row.double("rpe"),
            isCompleted: row.bool("is_completed"),
            createdAt: try row.requiredInt64("created_at"),
            updatedAt: try row.requiredInt64("updated_at"),
            deletedAt: row.int64("deleted_at"),
            syncStatus: SyncStatus(rawValue: row.string("sync_status") ?? "") ?? .pending
        )
    }
}
