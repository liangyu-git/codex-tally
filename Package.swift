// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CodexTally",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "CodexTally", targets: ["CodexTally"])],
    targets: [
        .target(name: "UsageCore", resources: [.process("Resources")]),
        .executableTarget(name: "CodexTally", dependencies: ["UsageCore"], resources: [.copy("Resources/Brand"), .copy("Resources/Icons")]),
        .testTarget(name: "UsageCoreTests", dependencies: ["UsageCore"])
    ]
)
