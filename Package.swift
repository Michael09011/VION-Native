// swift-tools-version: 6.0
// SPDX-License-Identifier: GPL-3.0-or-later
import PackageDescription
var products: [Product] = [
    .library(name: "VIONCore", targets: ["VIONCore"]),
    .library(name: "VIONEPGKit", targets: ["VIONEPGKit"]),
    .library(name: "VIONCaptionKit", targets: ["VIONCaptionKit"]),
    .library(name: "VIONPlayerKit", targets: ["VIONPlayerKit"])
]
var targets: [Target] = [
    .systemLibrary(name: "CZlib", path: "Packages/CZlib", pkgConfig: "zlib", providers: [.apt(["zlib1g-dev"])]),
    .target(name: "VIONLegacySQLite", path: "Packages/VIONLegacySQLite", publicHeadersPath: "include", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
    .target(name: "VIONCore", dependencies: ["CZlib", "VIONLegacySQLite"], path: "Packages/VIONCore/Sources"),
    .target(name: "VIONEPGKit", dependencies: ["VIONCore"], path: "Packages/VIONEPGKit/Sources"),
    .target(name: "VIONCaptionKit", path: "Packages/VIONCaptionKit/Sources"),
    .target(name: "VIONPlayerKit", dependencies: ["VIONCore"], path: "Packages/VIONPlayerKit/Sources"),
    .testTarget(name: "VIONCoreTests", dependencies: ["VIONCore"], path: "Tests/VIONCoreTests"),
    .testTarget(name: "VIONEPGKitTests", dependencies: ["VIONEPGKit", "VIONCore"], path: "Tests/VIONEPGKitTests"),
    .testTarget(name: "VIONCaptionKitTests", dependencies: ["VIONCaptionKit"], path: "Tests/VIONCaptionKitTests"),
    .testTarget(name: "VIONPlayerKitTests", dependencies: ["VIONPlayerKit"], path: "Tests/VIONPlayerKitTests")
]
#if os(macOS)
products.append(.executable(name: "VIONNative", targets: ["VIONNative"]))
targets.append(.systemLibrary(name: "CMPV", path: "Packages/CMPV", pkgConfig: "mpv", providers: [.brew(["mpv"])]))
targets.append(.target(name: "VIONDesignSystem", path: "Packages/VIONDesignSystem/Sources"))
targets.append(.target(name: "VIONMPVBridge", dependencies: ["CMPV"], path: "Packages/VIONMPVBridge", publicHeadersPath: "include"))
targets.append(.target(name: "VIONMacPlayback", dependencies: ["VIONMPVBridge", "VIONCore", "VIONPlayerKit"], path: "Packages/VIONMacPlayback/Sources"))
targets.append(.executableTarget(name: "VIONNative", dependencies: ["VIONCore","VIONEPGKit","VIONCaptionKit","VIONPlayerKit","VIONDesignSystem","VIONMacPlayback"], path: "Apps/macOS", exclude: ["Info.plist", "Resources"]))
#endif
let package = Package(name: "VION", platforms: [.macOS("26.0")], products: products, targets: targets)
