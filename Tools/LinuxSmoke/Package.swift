// swift-tools-version: 6.3
import PackageDescription

let package = Package(
    name: "LinuxSmoke",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../..")],
    targets: [.executableTarget(name: "LinuxSmoke", dependencies: [
        .product(name: "WebPortingKit", package: "WebPortingKit")
    ])]
)
