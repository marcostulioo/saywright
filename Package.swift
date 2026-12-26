// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Saywright",
    platforms: [.macOS(.v26)],
    products: [.library(name: "SaywrightCore", targets: ["SaywrightCore"])],
    targets: [
        // Every rule of the app, with no macOS UI. This is what the tests drive.
        .target(name: "SaywrightCore"),
        // Thin macOS adapters and the menu bar shell.
        .executableTarget(name: "Saywright", dependencies: ["SaywrightCore"]),
        // Runs the real LLM on fixed dictations: scripts/eval-rewrite.sh
        .executableTarget(name: "SaywrightEval", dependencies: ["SaywrightCore"]),
        .testTarget(name: "SaywrightCoreTests", dependencies: ["SaywrightCore"]),
        .testTarget(name: "SaywrightTests", dependencies: ["Saywright"]),
    ]
)
