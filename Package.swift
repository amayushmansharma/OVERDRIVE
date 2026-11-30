// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OVERDRIVE",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "OverdriveCore", targets: ["OverdriveCore"]),
        .library(name: "OverdriveTelemetry", targets: ["OverdriveTelemetry"]),
        .library(name: "OverdriveGames", targets: ["OverdriveGames"]),
        .library(name: "OverdriveBenchmark", targets: ["OverdriveBenchmark"]),
        .library(name: "OverdrivePower", targets: ["OverdrivePower"]),
        .library(name: "OverdrivePersistence", targets: ["OverdrivePersistence"]),
        .library(name: "OverdriveIntelligence", targets: ["OverdriveIntelligence"]),
        .executable(name: "overdrive", targets: ["OverdriveCLI"])
    ],
    targets: [
        .target(
            name: "OverdriveNativeBridge",
            dependencies: [],
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("CoreFoundation"),
                .linkedFramework("IOKit")
            ]
        ),
        .target(
            name: "OverdriveCore",
            dependencies: ["OverdriveNativeBridge"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .target(
            name: "OverdriveTelemetry",
            dependencies: ["OverdriveCore", "OverdriveNativeBridge"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .target(
            name: "OverdriveGames",
            dependencies: ["OverdriveCore", "OverdriveNativeBridge"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .target(
            name: "OverdriveBenchmark",
            dependencies: ["OverdriveCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .target(
            name: "OverdrivePower",
            dependencies: ["OverdriveCore", "OverdriveNativeBridge"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .target(
            name: "OverdrivePersistence",
            dependencies: ["OverdriveCore"],
            swiftSettings: [.swiftLanguageMode(.v6)],
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .target(
            name: "OverdriveIntelligence",
            dependencies: [
                "OverdriveCore",
                "OverdriveTelemetry",
                "OverdriveGames",
                "OverdriveBenchmark",
                "OverdrivePower",
                "OverdrivePersistence",
                "OverdriveNativeBridge"
            ],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .executableTarget(
            name: "OverdriveCLI",
            dependencies: [
                "OverdriveCore",
                "OverdriveTelemetry",
                "OverdriveGames",
                "OverdriveBenchmark",
                "OverdrivePower",
                "OverdrivePersistence",
                "OverdriveIntelligence"
            ],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "OverdriveCoreTests",
            dependencies: ["OverdriveCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "OverdriveTelemetryTests",
            dependencies: ["OverdriveTelemetry", "OverdriveCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "OverdriveGamesTests",
            dependencies: ["OverdriveGames", "OverdriveCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "OverdriveBenchmarkTests",
            dependencies: ["OverdriveBenchmark", "OverdriveCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "OverdrivePowerTests",
            dependencies: ["OverdrivePower", "OverdriveCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "OverdrivePersistenceTests",
            dependencies: ["OverdrivePersistence", "OverdriveCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "OverdriveIntelligenceTests",
            dependencies: [
                "OverdriveIntelligence",
                "OverdrivePersistence",
                "OverdriveGames",
                "OverdriveTelemetry",
                "OverdriveBenchmark",
                "OverdrivePower",
                "OverdriveCore"
            ],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "OverdriveCLITests",
            dependencies: ["OverdriveCLI", "OverdriveCore", "OverdriveBenchmark"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        )
    ]
)
