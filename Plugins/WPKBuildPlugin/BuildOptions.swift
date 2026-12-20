import Foundation
import PackagePlugin

/// Validate the entire invocation before starting any compiler or native test.
struct BuildOptions {
    let embedded: Bool
    let prepare: Bool
    let prepareEmbedded: Bool
    let nativeTests: Bool
    let product: String?
    let configuration: PackageManager.BuildConfiguration
    let zigPath: String?
    let arch: String
    let libc: String
    let opensslPrefix: String?
    let swiftSource: String?
    let sources: [String]
    let output: String?
    let resourceDirectory: String?
    let windowsSDK: String?

    init(_ arguments: [String]) throws {
        var options = ArgumentExtractor(arguments)
        func flag(_ name: String) throws -> Bool {
            let count = options.extractFlag(named: name)
            guard count <= 1 else { throw BuildFailure("--\(name) may only be specified once") }
            return count == 1
        }
        func values(_ name: String) throws -> [String] {
            let values = options.extractOption(named: name)
            guard values.allSatisfy({ !$0.isEmpty && !$0.hasPrefix("--") && $0.rangeOfCharacter(from: .newlines) == nil }),
                  !values.isEmpty || !arguments.contains("--" + name) else {
                throw BuildFailure("--\(name) requires a value")
            }
            return values
        }
        func single(_ name: String) throws -> String? {
            let entries = try values(name)
            guard entries.count <= 1 else { throw BuildFailure("--\(name) may only be specified once") }
            return entries.first
        }
        embedded = try flag("embedded")
        prepare = try flag("prepare-native")
        prepareEmbedded = try flag("prepare-embedded")
        nativeTests = try flag("native-tests")
        product = try single("product")
        let mode = try single("configuration")
        switch mode {
        case nil: configuration = .inherit
        case "debug": configuration = .debug
        case "release": configuration = .release
        default: throw BuildFailure("--configuration must be debug or release")
        }
        zigPath = try single("zig")
        let target = try single("target-arch")
        arch = target ?? hostArchitecture()
        let runtime = try single("libc")
        libc = runtime ?? "glibc"
        opensslPrefix = try single("openssl-prefix")
        swiftSource = try single("swift-source")
        sources = try values("source")
        output = try single("output")
        resourceDirectory = try single("resource-directory")
        windowsSDK = try single("windows-sdk")
        guard options.remainingArguments.isEmpty else {
            throw BuildFailure("Unknown arguments: \(options.remainingArguments.joined(separator: " "))")
        }

        if prepare && (product != nil || mode != nil) {
            throw BuildFailure("--prepare-native produces only an archive. Omit --product and --configuration.")
        }
        if !prepare && (target != nil || runtime != nil) {
            throw BuildFailure("--target-arch and --libc require --prepare-native")
        }
        guard !prepare || ["aarch64", "x86_64"].contains(arch) else {
            throw BuildFailure("Unsupported native architecture: \(arch)")
        }
        if product != nil && !sources.isEmpty { throw BuildFailure("Choose --product or --source") }
        let windowsOptions = swiftSource != nil || !sources.isEmpty || output != nil || resourceDirectory != nil || windowsSDK != nil
        #if os(Windows)
        if prepareEmbedded {
            guard swiftSource != nil else { throw BuildFailure("--prepare-embedded requires --swift-source PATH") }
            guard !embedded, !prepare, !nativeTests, product == nil, mode == nil, sources.isEmpty, output == nil else {
                throw BuildFailure("--prepare-embedded only prepares the Windows Unicode library")
            }
        } else if windowsOptions && (!embedded || prepare) {
            throw BuildFailure("Windows executable options require --embedded without --prepare-native")
        }
        if nativeTests && arch != hostArchitecture() {
            throw BuildFailure("Run --native-tests for the current developer shell architecture")
        }
        let invokesZig = prepare || embedded || nativeTests
        #else
        guard !windowsOptions && !nativeTests && !prepareEmbedded else { throw BuildFailure("Windows build options require Windows") }
        let invokesZig = prepare
        #endif
        if zigPath != nil && !invokesZig { throw BuildFailure("For automatic native builds, install Zig on PATH instead of using --zig") }
        #if os(Linux)
        guard ["glibc", "musl"].contains(libc) else { throw BuildFailure("--libc must be glibc or musl") }
        if embedded && prepare { throw BuildFailure("Embedded Linux has no standalone native archive") }
        if opensslPrefix != nil && (embedded || prepare) {
            throw BuildFailure("--openssl-prefix requires a standard Linux build")
        }
        #else
        if runtime != nil || opensslPrefix != nil { throw BuildFailure("--libc and --openssl-prefix require Linux") }
        #if !os(Windows)
        if prepare || embedded { throw BuildFailure("Native archives and Embedded Swift require Linux or Windows") }
        #endif
        #endif
    }
}

private func hostArchitecture() -> String {
    #if os(Windows)
    switch ProcessInfo.processInfo.environment["VSCMD_ARG_TGT_ARCH"] {
    case "arm64": return "aarch64"
    case "x64": return "x86_64"
    default: break
    }
    #endif
    #if arch(arm64)
    return "aarch64"
    #elseif arch(x86_64)
    return "x86_64"
    #else
    return "unsupported"
    #endif
}
