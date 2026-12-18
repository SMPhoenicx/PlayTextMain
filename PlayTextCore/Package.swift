// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PlayTextCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "PlayTextCore", targets: ["PlayTextCore"])],
    targets: [
        .target(name: "PlayTextCore", resources: [
            .copy("Resources/wordlist.txt"), .copy("Resources/gridwords.txt"), .copy("Resources/wordlist-LICENSE.txt"),
        ]),
        .testTarget(name: "PlayTextCoreTests", dependencies: ["PlayTextCore"]),
    ]
)
