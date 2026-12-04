// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Snappier",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "SnappierCore", targets: ["SnappierCore"]),
        .executable(name: "Snappier", targets: ["Snappier"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", exact: "1.10.0"),
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .target(name: "SnappierCore"),
        .executableTarget(name: "Snappier", dependencies: [
            "SnappierCore",
            .product(name: "KeyboardShortcuts", package: "KeyboardShortcuts"),
            .product(name: "Sparkle", package: "Sparkle"),
        ]),
        .testTarget(name: "SnappierCoreTests", dependencies: ["SnappierCore"]),
    ],
    swiftLanguageModes: [.v6]
)
