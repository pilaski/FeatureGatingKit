// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    // Matches the repository name so the package identity SPM derives from the
    // clone URL (FeatureGatingKit) and the manifest name agree. The library and
    // module names stay FeatureGate / FeatureGateUI, so `import FeatureGate`
    // is unaffected.
    name: "FeatureGatingKit",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
    ],
    products: [
        // Core: model, storage and the gate itself. Foundation + Combine only.
        .library(name: "FeatureGate",   targets: ["FeatureGate"]),
        // SwiftUI management UI and Binding helpers.
        .library(name: "FeatureGateUI", targets: ["FeatureGateUI"]),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "FeatureGate",
            dependencies: [],
            path: "Sources/FeatureGate"
        ),
        .target(
            name: "FeatureGateUI",
            dependencies: ["FeatureGate"],
            path: "Sources/FeatureGateUI"
        ),
        .testTarget(
            name: "FeatureGateTests",
            dependencies: ["FeatureGate"],
            path: "Tests/FeatureGateTests"
        ),
    ]
)
