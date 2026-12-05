// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "ScriptRunnerBar",
    platforms: [.macOS(.v26)],
    products: [
        .executable(
            name: "ScriptRunnerBar",
            targets: ["ScriptRunnerBar"]
        ),
        .executable(
            name: "srb",
            targets: ["ScriptRunnerBarCLI"]
        ),
        .library(
            name: "ScriptRunnerBarCore",
            targets: ["ScriptRunnerBarCore"]
        ),
    ],
    targets: [
        .target(name: "ScriptRunnerBarCore"),
        .executableTarget(
            name: "ScriptRunnerBarCLI",
            dependencies: ["ScriptRunnerBarCore"]
        ),
        .executableTarget(
            name: "ScriptRunnerBar",
            dependencies: ["ScriptRunnerBarCore"]
        ),
        .testTarget(
            name: "ScriptRunnerBarCoreTests",
            dependencies: ["ScriptRunnerBarCore"]
        ),
        .testTarget(
            name: "ScriptRunnerBarCLITests",
            dependencies: ["ScriptRunnerBarCLI", "ScriptRunnerBarCore"]
        ),
    ]
)
