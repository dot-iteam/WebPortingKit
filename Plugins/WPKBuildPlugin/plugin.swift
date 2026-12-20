import Foundation
import PackagePlugin

@main
struct WPKBuildPlugin: CommandPlugin {
    func performCommand(context: PluginContext, arguments: [String]) throws {
        if arguments.contains("--help") {
            print("""
            swift package wpk-build [--product NAME] [--configuration debug|release]
              [--embedded] [--openssl-prefix PATH (Linux standard builds only)]
            swift package wpk-build --prepare-native [--zig PATH] [--target-arch aarch64|x86_64]
              Linux archives: [--libc glibc|musl]
              Windows archives: [--embedded] [--native-tests]
            swift package wpk-build --prepare-embedded --swift-source PATH
              Windows Embedded: [--resource-directory PATH] [--windows-sdk PATH]
              Windows executable: --embedded [--product NAME | --source PATH ...] [--output NAME.exe]
              --swift-source PATH can also prepare the Unicode library during an Embedded build.
            Standard consumers can use swift build directly with Zig on PATH.
            SwiftPM global flags (e.g. --scratch-path, --swift-sdk and --build-system) go before wpk-build.
            """)
            return
        }

        let options = try BuildOptions(arguments)
        let package = try libraryPackage(in: context.package)
        let work = context.pluginWorkDirectoryURL
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let embedded = options.embedded
        let prepare = options.prepare
        var parameters = PackageManager.BuildParameters(configuration: options.configuration, echoLogs: true)
        var archive: URL?
        #if os(Linux)
        if embedded {
            try configureEmbeddedLinux(context: context, parameters: &parameters)
        } else if prepare {
            let zig = try findTool("zig", explicit: options.zigPath, context: context)
            archive = try makeArchive(zig: zig, source: package.directoryURL.appending(path: "Native/Linux"),
                                      target: "\(options.arch)-linux-\(options.libc == "glibc" ? "gnu" : "musl")",
                                      entry: "openssl.zig", name: "libWPKOpenSSL.a", work: work)
        } else if let opensslPrefix = options.opensslPrefix {
            parameters.otherLinkerFlags.append("-L" + absoluteURL(opensslPrefix, in: context.package.directoryURL).appending(path: "lib").path)
        }
        #elseif os(Windows)
        if options.prepareEmbedded {
            try runWindowsHelper(context: context, package: package, options: options, arguments: ["-PrepareOnly"])
            return
        }
        if prepare || embedded || options.nativeTests {
            let zig = try findTool("zig.exe", explicit: options.zigPath, context: context)
            let target = "\(options.arch)-windows-msvc"
            let native = package.directoryURL.appending(path: "Native/Windows")
            if options.nativeTests {
                for module in ["sockets", "files", "tls"] {
                    try run(zig, ["test", "-target", target, "-lc", "-OReleaseSafe", "-fllvm",
                                  native.appending(path: module + ".zig").path,
                                  "-lkernel32", "-lntdll", "-lws2_32", "-lsecur32", "-lcrypt32", "-lncrypt", "-lbcrypt"]
                            + cacheFlags(work), directory: work)
                }
            }
            if prepare || embedded {
                let nativeArchive = try makeArchive(zig: zig, source: native, target: target,
                                      entry: embedded ? "sockets.zig" : "root.zig",
                                      name: embedded ? "WPKWindowsEmbedded.lib" : "WPKWindows.lib", work: work)
                archive = nativeArchive
                if embedded && !prepare {
                    try buildEmbeddedWindows(context: context, package: package, archive: nativeArchive, options: options)
                    return
                }
            }
        }
        if !prepare { try configureWindowsToolchain(parameters: &parameters) }
        #endif

        if let archive { print("WPK_NATIVE_ARCHIVE=\(archive.path)") }
        if prepare { return }

        let subset: PackageManager.BuildSubset = options.product.map { .product($0) } ?? .all(includingTests: false)
        let result = try packageManager.build(subset, parameters: parameters)
        guard result.succeeded else { throw BuildFailure("Swift build failed") }
        for artifact in result.builtArtifacts {
            print("WPK_BUILD_ARTIFACT=\(artifact.url.path)")
        }
    }
}

private func libraryPackage(in package: Package) throws -> Package {
    if package.displayName == "WebPortingKit",
       package.targets.contains(where: { $0.name == "WebPortingKit" }) {
        return package
    }
    for dependency in package.dependencies {
        if let match = try? libraryPackage(in: dependency.package) { return match }
    }
    throw BuildFailure("Could not locate WebPortingKit in the resolved dependency graph")
}
