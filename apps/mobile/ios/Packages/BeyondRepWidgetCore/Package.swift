// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BeyondRepWidgetCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "BeyondRepWidgetCore", targets: ["BeyondRepWidgetCore"]),
    ],
    targets: [
        .target(name: "BeyondRepWidgetCore"),
        .testTarget(
            name: "BeyondRepWidgetCoreTests",
            dependencies: ["BeyondRepWidgetCore"]
        ),
    ]
)
