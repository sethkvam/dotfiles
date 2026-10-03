// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "InboxCore", platforms: [.macOS(.v14), .iOS(.v17), .watchOS(.v10)],
    products: [.library(name: "InboxCore", targets: ["InboxCore"])],
    targets: [.target(name: "InboxCore", path: "Core"), .testTarget(name: "InboxCoreTests", dependencies: ["InboxCore"], path: "Tests")])
