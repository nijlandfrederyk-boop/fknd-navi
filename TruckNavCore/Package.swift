// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TruckNavCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v13)
    ],
    products: [
        .library(name: "TruckNavCore", targets: ["TruckNavCore"])
    ],
    targets: [
        .target(name: "TruckNavCore"),
        .testTarget(name: "TruckNavCoreTests", dependencies: ["TruckNavCore"])
    ]
)
