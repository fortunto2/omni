// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Omni",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "omni", targets: ["omni"]),
        .executable(name: "OmniApp", targets: ["OmniApp"]),
    ],
    targets: [
        .target(name: "OmniCore"),
        .executableTarget(name: "omni", dependencies: ["OmniCore"]),
        .executableTarget(name: "OmniApp", dependencies: ["OmniCore"]),
        .testTarget(name: "OmniCoreTests", dependencies: ["OmniCore"]),
    ]
)
