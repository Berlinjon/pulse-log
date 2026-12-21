import Foundation
import CoreDomain

public enum BodySide: String, Codable, Sendable, CaseIterable {
    case front
    case back
}

public struct BodySilhouettePaths: Sendable, Equatable {
    public let head: [SVGPathCommand]
    public let body: [SVGPathCommand]
    public let ears: [[SVGPathCommand]]
    public let accents: [[SVGPathCommand]]

    public init(
        head: [SVGPathCommand],
        body: [SVGPathCommand],
        ears: [[SVGPathCommand]],
        accents: [[SVGPathCommand]]
    ) {
        self.head = head
        self.body = body
        self.ears = ears
        self.accents = accents
    }
}

public struct MuscleMapGeometry: Sendable {
    public static let viewBoxSize: (width: Double, height: Double) = (240.0, 520.0)

    private let silhouettes: [BodySide: BodySilhouettePaths]
    private let frontMuscles: [MuscleGroup: [[SVGPathCommand]]]
    private let backMuscles: [MuscleGroup: [[SVGPathCommand]]]

    public static func loadBundled(bundle: Bundle? = nil) throws -> MuscleMapGeometry {
        let resolvedBundle = bundle ?? .module
        guard let url = resolvedBundle.url(forResource: "muscle_map_paths", withExtension: "json") else {
            throw MoveKitCatalogError.missingResource("muscle_map_paths.json")
        }
        let data = try Data(contentsOf: url)
        let dto = try JSONDecoder().decode(MuscleMapResourceDTO.self, from: data)

        func parseSilhouette(_ raw: RawSilhouetteDTO) throws -> BodySilhouettePaths {
            BodySilhouettePaths(
                head: try SVGPathParser.parse(raw.head),
                body: try SVGPathParser.parse(raw.body),
                ears: try raw.ears.map { try SVGPathParser.parse($0) },
                accents: try raw.accents.map { try SVGPathParser.parse($0) }
            )
        }

        func parseMuscles(_ raw: [String: [String]]) throws -> [MuscleGroup: [[SVGPathCommand]]] {
            var map: [MuscleGroup: [[SVGPathCommand]]] = [:]
            for (name, pathStrings) in raw {
                guard let muscle = MuscleGroup(canonicalOrSlug: name) else {
                    throw MoveKitCatalogError.invalidData("Unknown muscle in muscle_map_paths.json: \(name)")
                }
                map[muscle] = try pathStrings.map { try SVGPathParser.parse($0) }
            }
            return map
        }

        return MuscleMapGeometry(
            silhouettes: [
                .front: try parseSilhouette(dto.silhouettes.front),
                .back: try parseSilhouette(dto.silhouettes.back),
            ],
            frontMuscles: try parseMuscles(dto.front),
            backMuscles: try parseMuscles(dto.back)
        )
    }

    public func silhouette(for side: BodySide) -> BodySilhouettePaths {
        silhouettes[side]!
    }

    public func paths(for muscle: MuscleGroup, side: BodySide) -> [[SVGPathCommand]] {
        switch side {
        case .front: return frontMuscles[muscle] ?? []
        case .back: return backMuscles[muscle] ?? []
        }
    }

    public var coveredMuscles: Set<MuscleGroup> {
        Set(frontMuscles.keys).union(backMuscles.keys)
    }
}

private struct MuscleMapResourceDTO: Decodable {
    let silhouettes: RawSilhouettesDTO
    let front: [String: [String]]
    let back: [String: [String]]
}

private struct RawSilhouettesDTO: Decodable {
    let front: RawSilhouetteDTO
    let back: RawSilhouetteDTO
}

private struct RawSilhouetteDTO: Decodable {
    let head: String
    let body: String
    let ears: [String]
    let accents: [String]
}
