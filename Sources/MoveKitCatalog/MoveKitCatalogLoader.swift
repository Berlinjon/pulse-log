import Foundation
import CoreDomain
import LocalDatabase

public enum MoveKitCatalogError: Error, Sendable {
    case missingResource(String)
    case invalidData(String)
}

public struct MoveKitCatalogLoader: Sendable {
    public static let catalogVersion = "movekit-2026-12-v1"
    private static let metaKey = "movekit_catalog_version"

    private let bundle: Bundle

    public init(bundle: Bundle? = nil) {
        self.bundle = bundle ?? .module
    }

    public static func bundledExercisesResourceURL(bundle: Bundle? = nil) -> URL? {
        (bundle ?? .module).url(forResource: "exercises", withExtension: "json")
    }

    public func loadBundledExercises(nowMs: Int64 = DateKey.nowUnixMs()) throws -> [Exercise] {
        guard let exURL = bundle.url(forResource: "exercises", withExtension: "json") else {
            throw MoveKitCatalogError.missingResource("exercises.json")
        }
        guard let zhURL = bundle.url(forResource: "zh-CN", withExtension: "json") else {
            throw MoveKitCatalogError.missingResource("zh-CN.json")
        }

        let exData = try Data(contentsOf: exURL)
        let zhData = try Data(contentsOf: zhURL)

        let catalog = try JSONDecoder().decode(RawCatalogDTO.self, from: exData)
        let zhPack = try JSONDecoder().decode(RawZhPackDTO.self, from: zhData)

        var result: [Exercise] = []
        result.reserveCapacity(catalog.exercises.count)

        for raw in catalog.exercises {
            let zhEntry = zhPack.exercises[raw.slug]
            let nameZh = (zhEntry?.name.isEmpty == false) ? zhEntry!.name : raw.name
            let descZh = zhEntry?.description ?? ""

            var aliasSet: [String] = []
            var seen = Set<String>()
            for alias in (zhEntry?.aliases ?? []) + raw.aliases {
                let clean = alias.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty && seen.insert(clean.lowercased()).inserted {
                    aliasSet.append(clean)
                }
            }

            let primary = raw.primaryMuscles.compactMap { MuscleGroup(canonicalOrSlug: $0) }
            let secondary = raw.secondaryMuscles.compactMap { MuscleGroup(canonicalOrSlug: $0) }
            let tracking = Self.inferTrackingType(
                slug: raw.slug,
                name: raw.name,
                equipment: raw.equipment,
                movementPatterns: raw.movementPattern
            )

            result.append(Exercise(
                id: "movekit-\(raw.id)",
                slug: raw.slug,
                nameZh: nameZh,
                nameEn: raw.name,
                aliases: aliasSet,
                descriptionZh: descZh,
                primaryMuscles: primary.isEmpty ? [.core] : primary,
                secondaryMuscles: secondary,
                equipment: raw.equipment,
                movementPatterns: raw.movementPattern,
                difficulty: raw.difficulty ?? "intermediate",
                trackingType: tracking,
                met: raw.met ?? 5.0,
                isCustom: false,
                createdAt: nowMs,
                updatedAt: nowMs,
                deletedAt: nil,
                syncStatus: .synced
            ))
        }
        return result
    }

    /// Idempotently seeds bundled CC BY 4.0 exercises into SQLite.
    /// Returns number of exercises written (0 when already seeded at current `catalogVersion` and `force == false`).
    @discardableResult
    public func seedIfNeeded(into db: AppDatabase, force: Bool = false) throws -> Int {
        if !force {
            let installedVersion: String? = try db.read { conn in
                try conn.queryScalarString(
                    "SELECT value FROM catalog_meta WHERE key = ? LIMIT 1;",
                    arguments: [.text(Self.metaKey)]
                )
            }
            if installedVersion == Self.catalogVersion {
                return 0
            }
        }

        let exercises = try loadBundledExercises()
        let repo = ExerciseRepository(db: db)
        try repo.upsertCatalogExercises(exercises)

        try db.write { conn in
            try conn.execute(
                """
                INSERT INTO catalog_meta (key, value) VALUES (?, ?)
                ON CONFLICT(key) DO UPDATE SET value = excluded.value;
                """,
                arguments: [.text(Self.metaKey), .text(Self.catalogVersion)]
            )
        }
        return exercises.count
    }

    public static func inferTrackingType(
        slug: String = "",
        name: String = "",
        equipment: [String],
        movementPatterns: [String]
    ) -> ExerciseTrackingType {
        let lowerPatterns = Set(movementPatterns.map { $0.lowercased() })
        let lowerEquip = Set(equipment.map { $0.lowercased() })
        let lowerIdentity = (slug + " " + name).lowercased()

        if lowerPatterns.contains("cardio") || lowerEquip.contains("bicycle") || lowerEquip.contains("battle ropes") {
            return .cardio
        }
        if lowerPatterns.contains("stretch") || lowerPatterns.contains("mobility") {
            return .duration
        }

        // Static/isometric holds (planks, wall sits, hangs, hollow/L-sit/support holds)
        let isometricKeywords = [
            "plank", "wall-sit", "wall sit", "dead-hang", "dead hang",
            "towel-hang", "towel hang", "hollow-body-hold", "hollow body hold",
            "l-sit", "support-hold", "support hold", "isometric", "static-hold", "static hold",
        ]
        if isometricKeywords.contains(where: { lowerIdentity.contains($0) }) {
            return .duration
        }

        let weightedImplements: Set<String> = [
            "barbell", "dumbbell", "kettlebell", "cable machine", "machine",
            "weight plate", "landmine", "medicine ball", "sled", "backpack", "wrist roller",
        ]
        if !lowerEquip.isDisjoint(with: weightedImplements) {
            return .weightedReps
        }

        // Non-weighted & bodyweight accessories (band, suspension straps, pull-up bar, dip bars, slider, stability ball, etc.)
        return .bodyweightReps
    }
}

// MARK: - Private CC BY 4.0 Decoding DTOs (intentionally omit watermarked `poster` and `preview` fields)

private struct RawCatalogDTO: Decodable {
    let exercises: [RawExerciseDTO]
}

private struct RawExerciseDTO: Decodable {
    let id: String
    let slug: String
    let name: String
    let aliases: [String]
    let primaryMuscles: [String]
    let secondaryMuscles: [String]
    let equipment: [String]
    let movementPattern: [String]
    let difficulty: String?
    let met: Double?
}

private struct RawZhPackDTO: Decodable {
    let exercises: [String: RawZhExerciseDTO]
}

private struct RawZhExerciseDTO: Decodable {
    let name: String
    let aliases: [String]?
    let description: String?
}
