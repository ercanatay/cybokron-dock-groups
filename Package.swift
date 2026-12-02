// swift-tools-version:6.0
//
// SwiftPM manifest for building and testing without Xcode (Command Line Tools only).
// The Xcode project (CybokronDockGroups.xcodeproj, generated from project.yml) builds the same
// sources; use scripts/build-app.sh to wrap the SwiftPM binary into an .app bundle. The widget
// extension (Sources/CybokronDockGroupsWidget) is an Xcode-only target; build-app.sh builds it
// with xcodebuild when Xcode is installed.
import PackageDescription

let package = Package(
    name: "CybokronDockGroups",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "CybokronDockGroups", targets: ["CybokronDockGroups"]),
        // Distinct even on case-insensitive volumes; packaging gives the tool its lowercase name.
        .executable(name: "CybokronDockGroupsCLI", targets: ["CybokronDockGroupsCLI"]),
        .library(name: "DockGroupsCore", targets: ["DockGroupsCore"]),
    ],
    targets: [
        // The widget snapshot model, Foundation only: the app writes the snapshot (through
        // DockGroupsCore) and the widget extension, built by Xcode, reads it with this alone.
        .target(
            name: "DockGroupsWidgetModel",
            path: "Sources/DockGroupsWidgetModel"
        ),
        .target(
            name: "DockGroupsCore",
            dependencies: ["DockGroupsWidgetModel"],
            path: "Sources/DockGroupsCore"
        ),
        .executableTarget(
            name: "CybokronDockGroups",
            dependencies: ["DockGroupsCore"],
            path: "Sources/CybokronDockGroups"
        ),
        .testTarget(
            name: "DockGroupsCoreTests",
            dependencies: ["DockGroupsCore", "DockGroupsWidgetModel"],
            path: "Tests/DockGroupsCoreTests"
        ),
        .testTarget(
            name: "CybokronDockGroupsAppTests",
            dependencies: ["CybokronDockGroups"],
            path: "Tests/CybokronDockGroupsAppTests"
        ),
        .executableTarget(
            name: "CybokronDockGroupsCLI",
            dependencies: ["DockGroupsCore"],
            path: "Sources/CybokronDockGroupsCLI"
        ),
    ],
    swiftLanguageModes: [.v5]
)
