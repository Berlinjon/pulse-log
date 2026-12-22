import Foundation
import CoreDomain

public struct UserProfileRepository: Sendable {
    private let db: AppDatabase

    public init(db: AppDatabase) {
        self.db = db
    }

    public func fetchOrCreateDefault() throws -> UserProfile {
        try db.write { conn in
            let nowMs = DateKey.nowUnixMs()
            let defaults = UserProfile.defaultProfile(nowMs: nowMs)
            try conn.execute(
                """
                INSERT OR IGNORE INTO user_profile (
                    id, biological_sex, birth_year, birth_month, height_cm, activity_level, goal_type, target_weight_kg,
                    daily_kcal_target, protein_target_g, carbs_target_g, fat_target_g,
                    daily_water_ml_target, daily_sleep_min_target, default_rest_sec,
                    unit_system, onboarding_dismissed, created_at, updated_at, deleted_at, sync_status
                ) VALUES (?, NULL, NULL, NULL, NULL, NULL, NULL, NULL, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, NULL, 'pending');
                """,
                arguments: [
                    .text(defaults.id),
                    .int(defaults.dailyKcalTarget),
                    .int(defaults.proteinTargetG),
                    .int(defaults.carbsTargetG),
                    .int(defaults.fatTargetG),
                    .int(defaults.dailyWaterMlTarget),
                    .int(defaults.dailySleepMinTarget),
                    .int(defaults.defaultRestSec),
                    .text(defaults.unitSystem),
                    .int64(defaults.createdAt),
                    .int64(defaults.updatedAt),
                ]
            )
            guard let row = try conn.queryOne(
                "SELECT * FROM user_profile WHERE id = ? LIMIT 1;",
                arguments: [.text(UserProfile.singletonId)]
            ) else {
                throw SQLiteError.invalidRow(column: "id")
            }
            return try UserProfile.from(row: row)
        }
    }

    public func update(_ profile: UserProfile) throws {
        var saved = profile
        saved.syncStatus = .pending
        try db.write { conn in
            try conn.execute(
                """
                INSERT INTO user_profile (
                    id, biological_sex, birth_year, birth_month, height_cm, activity_level, goal_type, target_weight_kg,
                    daily_kcal_target, protein_target_g, carbs_target_g, fat_target_g,
                    daily_water_ml_target, daily_sleep_min_target, default_rest_sec,
                    unit_system, onboarding_dismissed, created_at, updated_at, deleted_at, sync_status
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, 'pending')
                ON CONFLICT(id) DO UPDATE SET
                    biological_sex = excluded.biological_sex,
                    birth_year = excluded.birth_year,
                    birth_month = excluded.birth_month,
                    height_cm = excluded.height_cm,
                    activity_level = excluded.activity_level,
                    goal_type = excluded.goal_type,
                    target_weight_kg = excluded.target_weight_kg,
                    daily_kcal_target = excluded.daily_kcal_target,
                    protein_target_g = excluded.protein_target_g,
                    carbs_target_g = excluded.carbs_target_g,
                    fat_target_g = excluded.fat_target_g,
                    daily_water_ml_target = excluded.daily_water_ml_target,
                    daily_sleep_min_target = excluded.daily_sleep_min_target,
                    default_rest_sec = excluded.default_rest_sec,
                    unit_system = excluded.unit_system,
                    onboarding_dismissed = excluded.onboarding_dismissed,
                    updated_at = excluded.updated_at,
                    deleted_at = NULL,
                    sync_status = 'pending';
                """,
                arguments: [
                    .text(saved.id),
                    .optionalText(saved.biologicalSex?.rawValue),
                    .optionalInt(saved.birthYear),
                    .optionalInt(saved.birthMonth),
                    .optionalDouble(saved.heightCm),
                    .optionalText(saved.activityLevel?.rawValue),
                    .optionalText(saved.goalType?.rawValue),
                    .optionalDouble(saved.targetWeightKg),
                    .int(saved.dailyKcalTarget),
                    .int(saved.proteinTargetG),
                    .int(saved.carbsTargetG),
                    .int(saved.fatTargetG),
                    .int(saved.dailyWaterMlTarget),
                    .int(saved.dailySleepMinTarget),
                    .int(saved.defaultRestSec),
                    .text(saved.unitSystem),
                    .bool(saved.onboardingDismissed),
                    .int64(saved.createdAt),
                    .int64(saved.updatedAt),
                ]
            )
        }
    }
}
