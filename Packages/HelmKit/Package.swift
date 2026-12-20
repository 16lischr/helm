// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HelmKit",
    platforms: [
        .iOS(.v18),
        .macOS(.v15)
    ],
    products: [
        .library(name: "HelmKit", targets: ["HelmKit"])
    ],
    targets: [
        .target(
            name: "HelmKit",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "HelmKitTests",
            dependencies: ["HelmKit"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
