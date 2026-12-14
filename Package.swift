// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "XNotch",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "XNotch", targets: ["XNotchApp"]),
        .library(name: "XNotchCore", targets: ["XNotchCore"])
    ],
    targets: [
        .target(name: "XNotchCore"),
        .executableTarget(
            name: "XNotchApp",
            dependencies: ["XNotchCore"]
        ),
        .testTarget(
            name: "XNotchCoreTests",
            dependencies: ["XNotchCore"]
        )
    ]
)
