// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Omni",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "omni", targets: ["omni"]),
        .executable(name: "OmniApp", targets: ["OmniApp"]),
    ],
    dependencies: [
        // Parakeet TDT v3 on the Neural Engine; the same library and model shelf as Voxlog and SuperVox's diarizer
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.17.5"),
    ],
    targets: [
        .target(name: "OmniCore", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")]),
        .executableTarget(name: "omni", dependencies: ["OmniCore"]),
        .executableTarget(name: "OmniApp", dependencies: ["OmniCore"]),
        .testTarget(name: "OmniCoreTests", dependencies: ["OmniCore"]),
    ]
)
