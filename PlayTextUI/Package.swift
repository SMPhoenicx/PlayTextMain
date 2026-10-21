// swift-tools-version: 6.0
import PackageDescription

// iOS only: UIKit, Core Graphics and SpriteKit live here. A separate package
// (not a second PlayTextCore target) so `swift test` on macOS never builds UIKit.
let package = Package(
    name: "PlayTextUI",
    platforms: [.iOS(.v18)],
    products: [.library(name: "PlayTextUI", targets: ["PlayTextUI"])],
    dependencies: [.package(path: "../PlayTextCore")],
    targets: [
        .target(
            name: "PlayTextUI",
            dependencies: ["PlayTextCore"],
            resources: [.process("Theme/Fonts")]
        ),
        .testTarget(name: "PlayTextUITests", dependencies: ["PlayTextUI", "PlayTextCore"]),
    ]
)
