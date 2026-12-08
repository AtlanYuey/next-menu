// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "MenuCore",
    platforms: [.iOS("27.2"), .macOS("27.0")],
    products: [
        .library(name: "MenuCore", targets: ["MenuCore"]),
    ],
    targets: [
        .target(name: "MenuCore", path: "Sources/MenuCore"),
        .testTarget(name: "MenuCoreTests", dependencies: ["MenuCore"], path: "Tests/MenuCoreTests"),
    ],
    swiftLanguageModes: [.v6]
)

for target in package.targets {
    target.swiftSettings = (target.swiftSettings ?? []) + [
        .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
        .enableUpcomingFeature("InferIsolatedConformances"),
        .enableUpcomingFeature("ExistentialAny"),
    ]
}
