// swift-tools-version: 6.2

import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
]

let package = Package(
    name: "TillTape",
    platforms: [
        .iOS("27.0"),
        .macOS("27.0"),
    ],
    products: [
        .library(name: "TillTape", targets: ["TillTape"]),
        .library(name: "TillTapeUI", targets: ["TillTapeUI"]),
        .executable(name: "tilltape-eval", targets: ["tilltape-eval"]),
    ],
    targets: [
        .target(
            name: "TillTape",
            resources: [.copy("Resources/Rules")],
            swiftSettings: swiftSettings
        ),
        .target(name: "TillTapeUI", dependencies: ["TillTape"], swiftSettings: swiftSettings),
        .target(
            name: "TillTapeEvaluation",
            dependencies: ["TillTape"],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "tilltape-eval",
            dependencies: ["TillTape", "TillTapeEvaluation"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "TillTapeTests",
            dependencies: ["TillTape", "TillTapeUI"],
            resources: [.process("Resources")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "TillTapeEvaluationTests",
            dependencies: ["TillTapeEvaluation"],
            swiftSettings: swiftSettings
        ),
    ]
)
