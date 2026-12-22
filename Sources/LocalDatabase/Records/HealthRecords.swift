import Foundation
import CoreDomain

extension BodyMetric {
    static func from(row: SQLiteRow) throws -> BodyMetric {
        BodyMetric(
            id: try row.requiredString("id"),
            dateKey: try row.requiredString("date_key"),
            metricType: BodyMetricType(rawValue: try row.requiredString("metric_type")) ?? .weightKg,
            value: try row.requiredDouble("value"),
            unit: row.string("unit") ?? "kg",
            source: row.string("source") ?? "manual",
            externalId: row.string("external_id"),
            createdAt: try row.requiredInt64("created_at"),
            updatedAt: try row.requiredInt64("updated_at"),
            deletedAt: row.int64("deleted_at"),
            syncStatus: SyncStatus(rawValue: row.string("sync_status") ?? "") ?? .pending
        )
    }
}

extension SleepLog {
    static func from(row: SQLiteRow) throws -> SleepLog {
        SleepLog(
            id: try row.requiredString("id"),
            dateKey: try row.requiredString("date_key"),
            startAt: try row.requiredInt64("start_at"),
            endAt: try row.requiredInt64("end_at"),
            totalMinutes: try row.requiredInt("total_minutes"),
            deepMinutes: row.int("deep_minutes"),
            remMinutes: row.int("rem_minutes"),
            coreMinutes: row.int("core_minutes"),
            source: row.string("source") ?? "manual",
            externalId: row.string("external_id"),
            createdAt: try row.requiredInt64("created_at"),
            updatedAt: try row.requiredInt64("updated_at"),
            deletedAt: row.int64("deleted_at"),
            syncStatus: SyncStatus(rawValue: row.string("sync_status") ?? "") ?? .pending
        )
    }
}

extension ExternalActivity {
    static func from(row: SQLiteRow) throws -> ExternalActivity {
        ExternalActivity(
            id: try row.requiredString("id"),
            dateKey: try row.requiredString("date_key"),
            activityType: try row.requiredString("activity_type"),
            durationSec: try row.requiredInt("duration_sec"),
            activeKcal: row.int("active_kcal"),
            distanceM: row.double("distance_m"),
            source: row.string("source") ?? "healthkit",
            externalId: row.string("external_id"),
            startedAt: try row.requiredInt64("started_at"),
            createdAt: try row.requiredInt64("created_at"),
            updatedAt: try row.requiredInt64("updated_at"),
            deletedAt: row.int64("deleted_at"),
            syncStatus: SyncStatus(rawValue: row.string("sync_status") ?? "") ?? .pending
        )
    }
}

extension UserProfile {
    static func from(row: SQLiteRow) throws -> UserProfile {
        UserProfile(
            id: try row.requiredString("id"),
            biologicalSex: row.string("biological_sex").flatMap(BiologicalSex.init(rawValue:)),
            birthYear: row.int("birth_year"),
            birthMonth: row.int("birth_month"),
            heightCm: row.double("height_cm"),
            activityLevel: row.string("activity_level").flatMap(ActivityLevel.init(rawValue:)),
            goalType: row.string("goal_type").flatMap(GoalType.init(rawValue:)),
            targetWeightKg: row.double("target_weight_kg"),
            dailyKcalTarget: row.int("daily_kcal_target") ?? 2000,
            proteinTargetG: row.int("protein_target_g") ?? 150,
            carbsTargetG: row.int("carbs_target_g") ?? 200,
            fatTargetG: row.int("fat_target_g") ?? 65,
            dailyWaterMlTarget: row.int("daily_water_ml_target") ?? 2000,
            dailySleepMinTarget: row.int("daily_sleep_min_target") ?? 450,
            defaultRestSec: row.int("default_rest_sec") ?? 90,
            unitSystem: row.string("unit_system") ?? "metric",
            onboardingDismissed: row.bool("onboarding_dismissed"),
            createdAt: try row.requiredInt64("created_at"),
            updatedAt: try row.requiredInt64("updated_at"),
            deletedAt: row.int64("deleted_at"),
            syncStatus: SyncStatus(rawValue: row.string("sync_status") ?? "") ?? .pending
        )
    }
}
