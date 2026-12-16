// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "ApplicationSmoke",
    platforms: [.macOS(.v14)],
    dependencies: [.package(name: "WebPortingKit", path: "../..")],
    targets: [
        .executableTarget(
            name: "ApplicationSmoke",
            dependencies: [.product(name: "WebPortingKit", package: "WebPortingKit")]
        )
    ]
)
