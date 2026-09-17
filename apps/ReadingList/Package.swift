// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "ReadingList", platforms: [.macOS(.v14), .iOS(.v17)], products: [.library(name: "ReadingCore", targets: ["ReadingCore"])], targets: [
    .systemLibrary(name: "CSQLite", path: "CSQLite"),
    .target(name: "ArchiveDecoder", path: "Ingestion/ArchiveDecoder", publicHeadersPath: "include"),
    .target(name: "ReadingCore", dependencies: ["CSQLite", "ArchiveDecoder"], path: ".", exclude: ["Ingestion/ArchiveDecoder", "Ingestion/README.md", "Ingestion/TypedStream/LICENSE.md", "Ingestion/TypedStream/PROVENANCE.md", "Sync/README.md", "Runtime", "UI", "Mac", "Phone", "Collector", "UITests", "Tests", "CSQLite", "Config", "docs", "scripts", "prototype", "ReadingList.xcodeproj", "generate-project.py", "README.md", "Assets.xcassets"], sources: ["Core", "Ingestion", "Sync"]),
    .testTarget(name: "ReadingCoreTests", dependencies: ["ReadingCore", "CSQLite"], path: "Tests")
])
