// swift-tools-version:6.0
// SPDX-License-Identifier: GPL-3.0-or-later
import PackageDescription

// The Mac app (SwiftUI) and its console agent only build on macOS. Linux and Windows build the core
// and the command-line tools.
#if os(macOS)
let macProducts: [Product] = [
    .executable(name: "retromac", targets: ["retromac"]),
    .executable(name: "retromac-console", targets: ["retromac-console"]),
]
let macTargets: [Target] = [
    .executableTarget(name: "retromac", dependencies: ["RetromacCore"]),
    .executableTarget(name: "retromac-console", dependencies: ["RetromacCore"]),
    .testTarget(name: "RetromacAppTests", dependencies: ["retromac"]),
]
let coreLinkerSettings: [LinkerSetting] = [.linkedFramework("NetFS")]
#else
let macProducts: [Product] = []
let macTargets: [Target] = []
let coreLinkerSettings: [LinkerSetting] = []
#endif

let package = Package(
    name: "retromac",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "RetromacCore", targets: ["RetromacCore"]),
        .executable(name: "retromac-tool", targets: ["retromac-tool"]),
        .executable(name: "retropc-core", targets: ["retropc-core"]),
        // RetroTV's Android app (tv/) loads the core as this library.
        .library(name: "RetroTVCore", type: .dynamic, targets: ["RetroTVCore"]),
    ] + macProducts,
    targets: [
        .target(name: "RetromacCore", resources: [.process("Resources")],
                linkerSettings: coreLinkerSettings),
        .executableTarget(name: "retromac-tool", dependencies: ["RetromacCore"]),
        // RetroPC's window (pc/) runs this and talks to it over stdin and stdout.
        .executableTarget(name: "retropc-core", dependencies: ["RetromacCore"]),
        .target(name: "RetroTVCore", dependencies: ["RetromacCore"]),
        .testTarget(name: "RetromacCoreTests", dependencies: ["RetromacCore", "RetroTVCore"]),
    ] + macTargets
)
