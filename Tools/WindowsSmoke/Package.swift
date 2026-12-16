// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "WindowsSmoke",
    platforms: [.macOS(.v14)],
    dependencies: [.package(name: "WebPortingKit", path: "../..")],
    targets: [
        .executableTarget(
            name: "WindowsSmoke",
            dependencies: [.product(name: "WebPortingKit", package: "WebPortingKit")]
        )
    ]
)
