// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "mStat",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "mStat", targets: ["MStatApp"]),
        .executable(name: "mstat-dump", targets: ["mstat-dump"]),
    ],
    targets: [
        // Declarations for private IOKit HID sensor APIs.
        .target(name: "CPrivate", linkerSettings: [.linkedFramework("IOKit")]),
        .target(
            name: "MStatCore",
            dependencies: ["CPrivate"],
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .executableTarget(name: "MStatApp", dependencies: ["MStatCore"]),
        .executableTarget(name: "mstat-dump", dependencies: ["MStatCore"]),
        .testTarget(name: "MStatCoreTests", dependencies: ["MStatCore"]),
    ],
    swiftLanguageModes: [.v5]
)
