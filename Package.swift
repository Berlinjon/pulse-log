// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "PulseLogCore",
    defaultLocalization: "zh-Hans",
    platforms: [
        .iOS(.v18),
        .macOS(.v14),
        .watchOS(.v11),
    ],
    products: [
        .library(name: "CoreDomain", targets: ["CoreDomain"]),
        .library(name: "LocalDatabase", targets: ["LocalDatabase"]),
        .library(name: "MoveKitCatalog", targets: ["MoveKitCatalog"]),
        .library(name: "HealthBridge", targets: ["HealthBridge"]),
        .library(name: "AppUI", targets: ["AppUI"]),
    ],
    dependencies: [
        .package(path: "Packages/ExercisePlayer"),
    ],
    targets: [
        .target(
            name: "CoreDomain",
            dependencies: [],
            resources: [
                .process("Resources"),
            ]
        ),
        .target(
            name: "LocalDatabase",
            dependencies: ["CoreDomain"],
            linkerSettings: [
                .linkedLibrary("sqlite3"),
            ]
        ),
        .target(
            name: "MoveKitCatalog",
            dependencies: [
                "CoreDomain",
                "LocalDatabase",
            ],
            resources: [
                .process("Resources"),
            ]
        ),
        .target(
            name: "HealthBridge",
            dependencies: [
                "CoreDomain",
                "LocalDatabase",
            ],
            resources: [
                .process("Resources"),
            ]
        ),
        .target(
            name: "AppUI",
            dependencies: [
                "CoreDomain",
                "LocalDatabase",
                "MoveKitCatalog",
                "HealthBridge",
                .product(
                    name: "ExercisePlayer",
                    package: "ExercisePlayer",
                    condition: .when(platforms: [.iOS])
                ),
            ],
            resources: [
                .process("Resources"),
            ]
        ),
        .testTarget(
            name: "CoreDomainTests",
            dependencies: ["CoreDomain"]
        ),
        .testTarget(
            name: "LocalDatabaseTests",
            dependencies: [
                "CoreDomain",
                "LocalDatabase",
            ]
        ),
        .testTarget(
            name: "MoveKitCatalogTests",
            dependencies: [
                "CoreDomain",
                "LocalDatabase",
                "MoveKitCatalog",
            ]
        ),
        .testTarget(
            name: "HealthBridgeTests",
            dependencies: [
                "CoreDomain",
                "LocalDatabase",
                "HealthBridge",
            ]
        ),
        .testTarget(
            name: "AppUITests",
            dependencies: [
                "CoreDomain",
                "LocalDatabase",
                "MoveKitCatalog",
                "HealthBridge",
                "AppUI",
            ]
        ),
    ]
)
