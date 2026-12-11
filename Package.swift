// swift-tools-version:5.7
import PackageDescription

let package = Package(
    name: "CalMirror",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "CalMirror", targets: ["CalMirror"]),
        .library(name: "SyncCore", targets: ["SyncCore"])
    ],
    targets: [
        // Pure sync logic, no EventKit and no UI, fully unit-tested.
        .target(name: "SyncCore"),
        // Menu bar app: EventKit adapter + SwiftUI.
        .executableTarget(name: "CalMirror", dependencies: ["SyncCore"]),
        .testTarget(name: "SyncCoreTests", dependencies: ["SyncCore"])
    ]
)
