// swift-tools-version:5.7
import PackageDescription

let package = Package(
    name: "AntygravityTouchBar",
    platforms: [.macOS(.v10_15)],
    products: [
        .executable(name: "AntygravityTouchBar", targets: ["AntygravityTouchBar"]),
        .executable(name: "agytb", targets: ["agytb"]),
    ],
    targets: [
        .target(name: "AgyBarCore"),
        .executableTarget(name: "agytb", dependencies: ["AgyBarCore"]),
        .executableTarget(name: "AntygravityTouchBar", dependencies: ["AgyBarCore"]),
        .testTarget(name: "AgyBarCoreTests", dependencies: ["AgyBarCore"]),
    ]
)
