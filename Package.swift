// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RAIW",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "RAIW", targets: ["RAIW"])
    ],
    targets: [
        .target(name: "RAIWCore"),
        .executableTarget(
            name: "RAIW",
            dependencies: ["RAIWCore"]
        ),
        .testTarget(
            name: "RAIWTests",
            dependencies: ["RAIWCore"]
        )
    ]
)
