// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "HTTP1Smoke",
    dependencies: [
        .package(name: "WebPortingKit", path: "../..")
    ],
    targets: [
        .executableTarget(
            name: "HTTP1Smoke",
            dependencies: [.product(name: "WebPortingKit", package: "WebPortingKit")]
        )
    ]
)
