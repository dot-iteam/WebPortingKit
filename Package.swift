// swift-tools-version: 6.4
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "WebPortingKit",
    platforms: [.iOS(.v17), .macOS(.v14), .watchOS(.v6), .tvOS(.v17), .visionOS(.v1)],
    products: [
        // Products define the executables and libraries a package produces, making them visible to other packages.
        .library(
            name: "WebPortingKit",
            targets: ["WebPortingKit"]
        ),
    ],
    dependencies: [],
    targets: [
        .target(name: "CWPKOpenSSL"),
        .systemLibrary(name: "CWPKWindows"),
        .systemLibrary(name: "CWPKPOSIX"),
        // Targets are the basic building blocks of a package, defining a module or a test suite.
        // Targets can depend on other targets in this package and products from dependencies.
        // Sources are grouped by HTTP, application, resources, and OS transport functionality.
        .target(
            name: "WebPortingKit",
            dependencies: [
                .target(name: "CWPKPOSIX", condition: .when(platforms: [.linux])),
                .target(name: "CWPKOpenSSL", condition: .when(platforms: [.linux])),
                .target(name: "CWPKWindows", condition: .when(platforms: [.windows]))
            ]
        ),
        .testTarget(name: "WebPortingKitAPITests", dependencies: ["WebPortingKit"]),
        .testTarget(
            name: "WebPortingKitTest",
            dependencies: ["WebPortingKit"],
            resources: [
                .process("Fixtures")
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
