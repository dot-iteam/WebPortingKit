import Foundation
import PackagePlugin

struct BuildFailure: Error, CustomStringConvertible {
    let message: String
    init(_ message: String) { self.message = message }
    var description: String { message }
}

func absoluteURL(_ path: String, in directory: URL) -> URL {
    URL(fileURLWithPath: path, relativeTo: URL(fileURLWithPath: directory.path, isDirectory: true)).standardizedFileURL
}

func findTool(_ name: String, explicit: String? = nil, context: PluginContext) throws -> URL {
    if let explicit {
        let url = absoluteURL(explicit, in: context.package.directoryURL)
        guard FileManager.default.fileExists(atPath: url.path) else { throw BuildFailure("Tool not found: \(url.path)") }
        return url
    }
    if let tool = try? context.tool(named: name) { return tool.url }
    #if os(Windows)
    let separator: Character = ";"
    let environment = ProcessInfo.processInfo.environment
    if name == "powershell.exe", let systemRoot = environment.first(where: { $0.key.lowercased() == "systemroot" })?.value {
        let candidate = URL(fileURLWithPath: systemRoot).appending(path: "System32/WindowsPowerShell/v1.0/powershell.exe")
        if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
    }
    let path = environment.first(where: { $0.key.lowercased() == "path" })?.value ?? ""
    #else
    let separator: Character = ":"
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    #endif
    for directory in path.split(separator: separator) {
        let candidate = URL(fileURLWithPath: String(directory)).appending(path: name)
        #if os(Windows)
        if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        #else
        if FileManager.default.isExecutableFile(atPath: candidate.path) { return candidate }
        #endif
    }
    throw BuildFailure("Could not find \(name) on PATH. Install it or specify the tool path.")
}

@discardableResult
func run(_ executable: URL, _ arguments: [String], directory: URL, capture: Bool = false) throws -> String {
    let process = Process()
    process.executableURL = executable
    process.arguments = arguments
    process.currentDirectoryURL = directory
    let pipe = Pipe()
    process.standardOutput = pipe
    // A SwiftPM plugin's inherited Windows handles are not always writable by
    // child processes. Give non-capturing commands their own output pipe.
    process.standardError = capture ? FileHandle.standardError : pipe
    try process.run()
    let output = try pipe.fileHandleForReading.readToEnd() ?? Data()
    process.waitUntilExit()
    let message = String(decoding: output, as: UTF8.self)
    if !capture && !message.isEmpty {
        print(message, terminator: message.hasSuffix("\n") ? "" : "\n")
    }
    guard process.terminationReason == .exit, process.terminationStatus == 0 else {
        throw BuildFailure("\(executable.lastPathComponent) failed with status \(process.terminationStatus)")
    }
    return capture ? message : ""
}

#if os(Windows)
/// Swift Build can choose a newer VS product without C++ tools. Preserve the
/// developer shell's selection for both frontend imports and linker searches.
func configureWindowsToolchain(parameters: inout PackageManager.BuildParameters) throws {
    let env = ProcessInfo.processInfo.environment
    func value(_ name: String) -> String? {
        env.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
    guard let tools = value("VCToolsInstallDir"), let arch = value("VSCMD_ARG_TGT_ARCH") else { return }
    let root = URL(fileURLWithPath: tools, isDirectory: true)
    let libraries = root.appending(path: "lib/\(arch)")
    guard ["arm64", "x64"].contains(arch),
          FileManager.default.fileExists(atPath: root.appending(path: "include/setjmp.h").path),
          FileManager.default.fileExists(atPath: libraries.appending(path: "msvcrt.lib").path) else {
        throw BuildFailure("Select an ARM64 or x64 Visual Studio developer shell with the MSVC C++ tools installed.")
    }
    parameters.otherSwiftcFlags += ["-visualc-tools-root", root.path]
    parameters.otherLinkerFlags += ["/LIBPATH:" + libraries.path]
    if let sdk = value("WindowsSdkDir"), let version = value("WindowsSDKVersion") {
        parameters.otherSwiftcFlags += ["-windows-sdk-root", URL(fileURLWithPath: sdk, isDirectory: true).path,
                                        "-windows-sdk-version", version.trimmingCharacters(in: CharacterSet(charactersIn: "/\\"))]
    }
}
#endif
