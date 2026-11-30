// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "GitShellKit",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "GitShellKit", targets: ["GitShellKit"])
    ],
    targets: [
        .target(name: "GitShellKit"),
        .testTarget(
            name: "GitShellKitTests",
            dependencies: ["GitShellKit"],
            resources: [.copy("Fixtures")]
        )
    ],
    swiftLanguageModes: [.v6]
)
