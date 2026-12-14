// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "mStat",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "mStat", targets: ["MStatApp"]),
        .executable(name: "mstat-dump", targets: ["mstat-dump"]),
        .executable(name: "mstat-fan-helper", targets: ["mstat-fan-helper"]),
    ],
    targets: [
        // Declarations for private IOKit HID sensor APIs.
        .target(name: "CPrivate", linkerSettings: [.linkedFramework("IOKit")]),
        .target(
            name: "MStatCore",
            dependencies: ["CPrivate"],
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        // Pure Swift model of the user layout (menu bar elements, panel sections), testable.
        .target(name: "MStatLayout"),
        .executableTarget(name: "MStatApp", dependencies: ["MStatCore", "MStatLayout"]),
        .executableTarget(name: "mstat-dump", dependencies: ["MStatCore"]),
        // Root LaunchDaemon that writes fan speeds to the SMC on behalf of the app.
        .executableTarget(name: "mstat-fan-helper", dependencies: ["MStatCore"]),
        .testTarget(name: "MStatCoreTests", dependencies: ["MStatCore", "MStatLayout"]),
    ],
    swiftLanguageModes: [.v5]
)
