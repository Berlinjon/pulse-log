import Foundation

public enum ExerciseMediaAsset: Equatable, Sendable {
    case vectorAnatomyOnly
    case localVideo(url: URL, posterURL: URL?)
    case debugRemotePreview(url: URL, posterURL: URL?)
}

public protocol ExerciseMediaProvider: Sendable {
    func media(for exercise: Exercise) -> ExerciseMediaAsset
}

public protocol SyncEngineProtocol: Sendable {
    func pushPendingChanges() async throws -> Int
    func pullRemoteChanges(sinceMs: Int64) async throws -> Int
}

public enum HealthSampleKind: String, Sendable, Equatable {
    case workout
    case water
    case weight
}

public protocol HealthDataSourceProtocol: Sendable {
    var providerDisplayName: String { get }
    func requestAuthorization() async throws -> Bool
    func syncRecentBodyMetricsAndSleep(days: Int) async throws
    func fetchTodayPedometerSummary() async -> DailyPedometerSummary?
    func writeWorkoutSession(_ session: WorkoutSession) async throws -> String?
    func writeWaterLog(_ log: WaterLog) async throws -> String?
    func writeBodyMetric(_ metric: BodyMetric) async throws -> String?
    func deleteHealthSample(kind: HealthSampleKind, externalId: String) async
}

public extension HealthDataSourceProtocol {
    var providerDisplayName: String { "Apple Health" }
    func fetchTodayPedometerSummary() async -> DailyPedometerSummary? { nil }
    func deleteHealthSample(kind: HealthSampleKind, externalId: String) async {}
}

public protocol EntitlementProvider: Sendable {
    func isProUnlocked() async -> Bool
}

public protocol FoodLookupProvider: Sendable {
    func lookup(query: String) async throws -> [FoodItem]
}
