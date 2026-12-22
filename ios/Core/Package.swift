// swift-tools-version:5.9
import PackageDescription

// Everything the app does that does not need a screen: the server, what is saved on the device, and
// keeping both in step. It also builds on Linux, so its tests run anywhere: `swift test`.
let package = Package(
    name: "LeerCore",
    platforms: [.iOS("16.4"), .macOS(.v13)],
    products: [.library(name: "LeerCore", targets: ["LeerCore"])],
    targets: [
        .target(name: "LeerCore"),
        .testTarget(name: "LeerCoreTests", dependencies: ["LeerCore"]),
    ]
)
