// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "CostEstimatorKit",
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
        .tvOS(.v16),
        .watchOS(.v9)
    ],
    products: [
        .library(name: "CostEstimatorKit", targets: ["CostEstimatorKit"]),
        .executable(name: "CostDemo", targets: ["CostDemo"])
    ],
    targets: [
        .target(
            name: "CostEstimatorKit",
            swiftSettings: [.enableUpcomingFeature("StrictConcurrency")]
        ),
        .executableTarget(
            name: "CostDemo",
            dependencies: ["CostEstimatorKit"],
            swiftSettings: [.enableUpcomingFeature("StrictConcurrency")]
        ),
        .testTarget(
            name: "CostEstimatorKitTests",
            dependencies: ["CostEstimatorKit"]
        )
    ]
)
