// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "PulseLogCore",
    defaultLocalization: "zh-Hans",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "CoreDomain", targets: ["CoreDomain"]),
        .library(name: "LocalDatabase", targets: ["LocalDatabase"]),
        .library(name: "MoveKitCatalog", targets: ["MoveKitCatalog"]),
        .library(name: "HealthBridge", targets: ["HealthBridge"]),
        .library(name: "AppUI", targets: ["AppUI"]),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "CoreDomain",
            dependencies: []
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
            ]
        ),
        .target(
            name: "AppUI",
            dependencies: [
                "CoreDomain",
                "LocalDatabase",
                "MoveKitCatalog",
                "HealthBridge",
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
