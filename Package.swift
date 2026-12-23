// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "SessionHistoryExporter",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SessionHistoryExporter", targets: ["SessionHistoryExporter"]),
    ],
    targets: [
        // Data sources, transcript model and exporters. No UI code here, so it can be unit tested.
        .target(
            name: "SessionHistoryCore",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        // SwiftUI views and view models.
        .target(
            name: "SessionHistoryUI",
            dependencies: ["SessionHistoryCore"]
        ),
        // Thin executable that only hosts the SwiftUI App entry point.
        .executableTarget(
            name: "SessionHistoryExporter",
            dependencies: ["SessionHistoryUI"]
        ),
        .testTarget(
            name: "SessionHistoryCoreTests",
            dependencies: ["SessionHistoryCore"]
        ),
        .testTarget(
            name: "SessionHistoryUITests",
            dependencies: ["SessionHistoryUI", "SessionHistoryCore"]
        ),
    ]
)
