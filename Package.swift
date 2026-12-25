// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FlagCheckKit",
    platforms: [.iOS(.v16)],
    products: [
        .library(name: "FlagCheckKit", targets: ["FlagCheckKit"]),
    ],
    targets: [
        // No third-party dependencies: Foundation, SwiftUI, UIKit and Vision only.
        .target(name: "FlagCheckKit"),
        .testTarget(name: "FlagCheckKitTests", dependencies: ["FlagCheckKit"]),
    ]
)
