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
    ]
)
