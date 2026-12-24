// swift-tools-version: 6.0
// Vendored untouched from https://github.com/cihataykas/talktofit-3d-exercises
// Locked commit: f28f0b3bc43bdb826dd366a48aceba1b00261d20 (MIT License)
import PackageDescription

let package = Package(
    name: "ExercisePlayer",
    platforms: [.iOS(.v18), .macCatalyst(.v18)],
    products: [
        .library(name: "ExercisePlayer", targets: ["ExercisePlayer"]),
    ],
    targets: [
        .target(
            name: "ExercisePlayer",
            path: "Sources/ExercisePlayer",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
