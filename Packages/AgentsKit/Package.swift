// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AgentsKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "AgentsKit", targets: ["AgentsKit"])
    ],
    targets: [
        .target(name: "AgentsKit"),
        .testTarget(name: "AgentsKitTests", dependencies: ["AgentsKit"])
    ]
)
