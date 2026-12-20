import Foundation
import PackagePlugin

#if os(Linux)
func configureEmbeddedLinux(context: PluginContext, parameters: inout PackageManager.BuildParameters) throws {
    let swift = try findTool("swift", context: context)
    let targetInfo = try run(swift, ["-print-target-info"], directory: context.pluginWorkDirectoryURL, capture: true)
    guard let info = try JSONSerialization.jsonObject(with: Data(targetInfo.utf8)) as? [String: Any],
          let target = info["target"] as? [String: Any], let triple = target["triple"] as? String,
          let paths = info["paths"] as? [String: Any], let resource = paths["runtimeResourcePath"] as? String else {
        throw BuildFailure("Unable to resolve Embedded Swift runtime from swift -print-target-info")
    }
    parameters.otherSwiftcFlags += ["-enable-experimental-feature", "Embedded", "-whole-module-optimization"]
    parameters.otherLinkerFlags += ["--gc-sections", "--no-export-dynamic"]
    let runtime = URL(fileURLWithPath: resource).appending(path: "embedded").appending(path: triple)
    for name in ["swift_Concurrency", "swift_ConcurrencyDefaultExecutor", "swiftEmbeddedPlatformPOSIX",
                 "swiftExclusivityC11ThreadLocal", "swiftUnicodeDataTables"] {
        let archive = runtime.appending(path: "lib\(name).a")
        guard FileManager.default.fileExists(atPath: archive.path) else {
            throw BuildFailure("Missing Embedded Swift runtime archive: \(archive.path)")
        }
        parameters.otherLinkerFlags.append(archive.path)
    }
    parameters.otherLinkerFlags += ["-lstdc++", "-lm"]
}
#endif

#if os(Windows)
func runWindowsHelper(context: PluginContext, package: Package, options: BuildOptions, arguments: [String]) throws {
    let root = context.package.directoryURL
    let powershell = try findTool("powershell.exe", context: context)
    let script = package.directoryURL.appending(path: "Scripts/build-embedded-windows.ps1")
    var args = ["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", script.path] + arguments
    for (flag, value) in [("-SwiftSource", options.swiftSource), ("-ResourceDirectory", options.resourceDirectory),
                          ("-WindowsSDK", options.windowsSDK)] {
        if let value { args += [flag, absoluteURL(value, in: root).path] }
    }
    try run(powershell, args, directory: root)
}

func buildEmbeddedWindows(context: PluginContext, package: Package, archive: URL, options: BuildOptions) throws {
    let product = options.product
    let root = context.package.directoryURL
    let work = context.pluginWorkDirectoryURL
    var files = options.sources.map { absoluteURL($0, in: root).path }
    if files.isEmpty {
        let executables = context.package.products.compactMap { $0 as? ExecutableProduct }
            .filter { product == nil || product == $0.name }
        guard executables.count == 1, let target = executables[0].mainTarget as? SwiftSourceModuleTarget else {
            throw BuildFailure("Select one executable using --product, or pass explicit --source files")
        }
        files = target.sourceFiles.filter { $0.url.pathExtension == "swift" }.map { $0.url.path }
    }
    guard !files.isEmpty else { throw BuildFailure("No Swift consumer sources") }
    let name = options.output ?? ((product ?? "App") + ".exe")
    let forbidden = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: #"/\:*?"<>|"#))
    guard name.count > 4, name.lowercased().hasSuffix(".exe"),
          name.rangeOfCharacter(from: forbidden) == nil else {
        throw BuildFailure("--output must be a file name inside the plugin work directory")
    }
    let invocation = work.appending(path: "embedded").appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: invocation, withIntermediateDirectories: true)
    var succeeded = false
    defer {
        if !succeeded { try? FileManager.default.removeItem(at: invocation) }
    }
    let binary = invocation.appending(path: name)
    let list = invocation.appending(path: "consumer-sources.txt")
    try files.joined(separator: "\n").write(to: list, atomically: true, encoding: .utf8)
    try runWindowsHelper(context: context, package: package, options: options, arguments: [
        "-SourceList", list.path, "-Output", binary.path, "-NativeArchive", archive.path,
        "-Configuration", options.configuration == .debug ? "debug" : "release"
    ])
    guard FileManager.default.fileExists(atPath: binary.path) else { throw BuildFailure("Embedded build produced no executable") }
    succeeded = true
    print("WPK_BUILD_ARTIFACT=\(binary.path)")
}
#endif
