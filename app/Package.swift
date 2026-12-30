// swift-tools-version: 6.0
import PackageDescription

// LucyCore reads the reports and has no windows, so its tests run anywhere.
// LucyUI and Lucy are the app. LucyShots draws screenshots from made-up reports and is never shipped.
var targets: [Target] = [
    .target(name: "LucyCore"),
    .testTarget(name: "LucyCoreTests", dependencies: ["LucyCore"]),
]
#if os(macOS)
targets += [
    .target(name: "LucyUI", dependencies: ["LucyCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
    .executableTarget(name: "Lucy", dependencies: ["LucyUI"], swiftSettings: [.swiftLanguageMode(.v5)]),
    .executableTarget(name: "LucyShots", dependencies: ["LucyUI"], swiftSettings: [.swiftLanguageMode(.v5)]),
]
#endif

let package = Package(name: "Lucy", platforms: [.macOS(.v14)], targets: targets)
