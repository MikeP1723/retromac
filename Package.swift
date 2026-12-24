// swift-tools-version:6.0
// SPDX-License-Identifier: GPL-3.0-or-later
import PackageDescription

// The Mac app (SwiftUI) and its console agent only build on macOS. Linux and Windows build the core
// and the command-line tool, with swift-crypto standing in for CryptoKit.
#if os(macOS)
let coreDependencies: [Target.Dependency] = []
let packageDependencies: [Package.Dependency] = []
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
let coreDependencies: [Target.Dependency] = [.product(name: "Crypto", package: "swift-crypto")]
let packageDependencies: [Package.Dependency] = [
    .package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0"),
]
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
    ] + macProducts,
    dependencies: packageDependencies,
    targets: [
        .target(name: "RetromacCore", dependencies: coreDependencies, resources: [.process("Resources")],
                linkerSettings: coreLinkerSettings),
        .executableTarget(name: "retromac-tool", dependencies: ["RetromacCore"]),
        .testTarget(name: "RetromacCoreTests", dependencies: ["RetromacCore"] + coreDependencies),
    ] + macTargets
)
