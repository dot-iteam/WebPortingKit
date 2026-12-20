import Foundation
import PackagePlugin

@main
struct WPKNativeBuild: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) throws -> [Command] {
        let platform: String
        switch target.name {
        case "CWPKOpenSSL": platform = "Linux"
        case "CWPKWindows": platform = "Windows"
        default: throw BuildFailure("Unexpected native target \(target.name)")
        }

        let zig = findZig()
        let root = context.package.directoryURL.appending(path: "Native/\(platform)")
        let inputs = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "zig" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let work = context.pluginWorkDirectoryURL
        let output = work.appending(path: "WebPortingKit.S")
        let displayName = "Compile WebPortingKit \(platform) Zig bindings"

        #if os(Windows)
        // Windows uses the architecture selected by the Visual Studio developer
        // shell. Invoke Zig directly so no interpreter is needed during builds.
        guard let zig else {
            throw BuildFailure("WebPortingKit requires Zig 0.17.0 or newer on PATH")
        }
        try validateZigVersion(zig)
        let architecture = try windowsArchitecture()
        let targetSuffix = platform == "Windows" ? "windows-msvc" : "linux-gnu"
        let entry = platform == "Windows" ? "root.zig" : "openssl.zig"
        var arguments = ["build-obj", "-target", "\(architecture)-\(targetSuffix)", "-OReleaseSafe",
                         "-fllvm", "-fstrip", "-fno-emit-bin", "-femit-asm=" + output.path,
                         "--cache-dir", work.appending(path: "zig-cache").path,
                         "--global-cache-dir", work.appending(path: "zig-global-cache").path]
        if platform == "Linux" { arguments.append("-fPIC") }
        arguments.append(root.appending(path: entry).path)
        return [.buildCommand(
            displayName: displayName,
            executable: zig,
            arguments: arguments,
            inputFiles: inputs + [zig],
            outputFiles: [output]
        )]
        #else
        // SwiftPM can plan inactive native targets when building for Apple.
        // Defer the missing-Zig diagnostic until a native build command runs.
        let script = context.package.directoryURL.appending(path: "Scripts/generate-native-assembly.sh")
        return [.buildCommand(
            displayName: displayName,
            executable: URL(fileURLWithPath: "/bin/bash"),
            arguments: [script.path, zig?.path ?? "zig", platform, root.path, output.path],
            inputFiles: inputs + [script] + (zig.map { [$0] } ?? []),
            outputFiles: [output]
        )]
        #endif
    }
}

private struct BuildFailure: Error, CustomStringConvertible {
    let message: String
    init(_ message: String) { self.message = message }
    var description: String { message }
}

private func findZig() -> URL? {
    let environment = ProcessInfo.processInfo.environment
    #if os(Windows)
    let name = "zig.exe"
    let separator: Character = ";"
    #else
    let name = "zig"
    let separator: Character = ":"
    #endif
    let path = environment.first(where: { $0.key.lowercased() == "path" })?.value ?? ""
    for directory in path.split(separator: separator) {
        let candidate = URL(fileURLWithPath: String(directory)).appending(path: name)
        #if os(Windows)
        if FileManager.default.fileExists(atPath: candidate.path) { return candidate.resolvingSymlinksInPath() }
        #else
        if FileManager.default.isExecutableFile(atPath: candidate.path) { return candidate.resolvingSymlinksInPath() }
        #endif
    }
    return nil
}

#if os(Windows)
private func windowsArchitecture() throws -> String {
    switch ProcessInfo.processInfo.environment["VSCMD_ARG_TGT_ARCH"] {
    case "arm64": return "aarch64"
    case "x64": return "x86_64"
    default:
        #if arch(arm64)
        return "aarch64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        throw BuildFailure("Unsupported Windows architecture")
        #endif
    }
}

private func validateZigVersion(_ zig: URL) throws {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = zig
    process.arguments = ["version"]
    process.standardOutput = pipe
    try process.run()
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let version = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    let components = version.split(separator: "-", maxSplits: 1).first?.split(separator: ".", omittingEmptySubsequences: false) ?? []
    guard process.terminationStatus == 0, components.count == 3,
          let major = UInt(components[0]), let minor = UInt(components[1]),
          UInt(components[2]) != nil, major > 0 || minor >= 17 else {
        throw BuildFailure("Zig 0.17.0 or newer is required (found \(version))")
    }
}
#endif
