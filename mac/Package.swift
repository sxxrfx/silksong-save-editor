// swift-tools-version: 6.0
import PackageDescription

let small: [SwiftSetting] = [.unsafeFlags(["-Osize"], .when(configuration: .release))]
let tests: [SwiftSetting] = [
    // The Command Line Tools ship this plugin but don't tell the compiler where it is.
    .unsafeFlags(["-plugin-path", "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"]),
]

let package = Package(
    name: "Silksong",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "Core", swiftSettings: small),
        .target(name: "Files", dependencies: ["Core"], swiftSettings: small),
        .target(name: "Editor", dependencies: ["Core", "Files"], swiftSettings: small),
        .executableTarget(name: "silksong", dependencies: ["Core", "Files", "Editor"], path: "Sources/App",
                          swiftSettings: small,
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-dead_strip"], .when(configuration: .release))]),
        // Made-up saves for the tests and for trying the app, and a small program that saves until it is killed.
        .target(name: "MadeUp", dependencies: ["Core", "Files"], path: "Tests/MadeUp"),
        .executableTarget(name: "saver", dependencies: ["Core", "Files", "MadeUp"], path: "Tests/Saver"),
        .testTarget(name: "CoreTests", dependencies: ["Core", "Files", "MadeUp"], swiftSettings: tests),
        .testTarget(name: "EditorTests", dependencies: ["Core", "Files", "Editor", "MadeUp"], swiftSettings: tests),
        .testTarget(name: "FilesTests", dependencies: ["Core", "Files", "MadeUp", "saver"], swiftSettings: tests),
    ],
    swiftLanguageModes: [.v5]
)
