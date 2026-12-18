// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PlayTextCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "PlayTextCore", targets: ["PlayTextCore"])],
    targets: [
        .target(name: "PlayTextCore", resources: [
            .copy("Resources/wordlist.txt"), .copy("Resources/gridwords.txt"), .copy("Resources/wordlist-LICENSE.txt"),
            .copy("Resources/clashanswers.txt"), .copy("Resources/clashanswers-LICENSE.txt"),
        ]),
        // A macOS tool that plays generated Mini Golf holes (Phase 15.5 Part A). No product, so it never links into the app.
        .executableTarget(name: "MiniGolfLab", dependencies: ["PlayTextCore"]),
        .testTarget(name: "PlayTextCoreTests", dependencies: ["PlayTextCore", "MiniGolfLab"]),
    ]
)
