import Foundation
import PackagePlugin

func cacheFlags(_ work: URL) -> [String] {
    ["--cache-dir", work.appending(path: "zig-cache").path,
     "--global-cache-dir", work.appending(path: "zig-global-cache").path]
}

func makeArchive(zig: URL, source: URL, target: String, entry: String, name: String, work: URL) throws -> URL {
    let version = try run(zig, ["version"], directory: work, capture: true).trimmingCharacters(in: .whitespacesAndNewlines)
    let components = version.split(separator: "-", maxSplits: 1).first?.split(separator: ".", omittingEmptySubsequences: false) ?? []
    guard components.count == 3, let major = UInt(components[0]), let minor = UInt(components[1]),
          UInt(components[2]) != nil, major > 0 || minor >= 17 else {
        throw BuildFailure("Zig 0.17.0 or newer is required (found \(version))")
    }
    var manifest = Data()
    func append(_ bytes: Data) {
        manifest.append(Data("\(bytes.count):".utf8))
        manifest.append(bytes)
    }
    func appendText(_ text: String) { append(Data(text.utf8)) }

    appendText("wpk-native-v1")
    appendText(version)
    appendText(zig.resolvingSymlinksInPath().path)
    appendText(target)
    appendText(entry)
    let attributes = try FileManager.default.attributesOfItem(atPath: zig.resolvingSymlinksInPath().path)
    appendText(String(describing: attributes[.size]))
    appendText(String(describing: attributes[.modificationDate]))

    let files = try FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "zig" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    for file in files {
        appendText(file.lastPathComponent)
        append(try Data(contentsOf: file))
    }
    // The hash locates a cache entry. Compare the complete manifest before reuse.
    let hash = manifest.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
    let cache = work.appending(path: "native")
    try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
    let destination = cache.appending(path: String(hash, radix: 16))
    let archive = destination.appending(path: name)
    if try validCache(destination, archive: archive, manifest: manifest) { return archive }

    let stage = cache.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: stage) }
    let output = stage.appending(path: name)
    var flags = ["build-lib", "-static", "-target", target, "-OReleaseSafe", "-fllvm", "-fstrip",
                 "-femit-bin=" + output.path]
    if target.contains("-linux-") { flags.append("-fPIC") }
    flags += cacheFlags(work) + [source.appending(path: entry).path]
    try run(zig, flags, directory: work)
    try manifest.write(to: stage.appending(path: "inputs"))
    guard FileManager.default.fileExists(atPath: output.path) else { throw BuildFailure("Zig did not produce \(name)") }
    do {
        try FileManager.default.moveItem(at: stage, to: destination)
    } catch {
        guard try validCache(destination, archive: archive, manifest: manifest) else { throw error }
    }
    return archive
}

private func validCache(_ directory: URL, archive: URL, manifest: Data) throws -> Bool {
    guard FileManager.default.fileExists(atPath: directory.path) else { return false }
    guard try Data(contentsOf: directory.appending(path: "inputs")) == manifest,
          FileManager.default.fileExists(atPath: archive.path) else {
        throw BuildFailure("Invalid or conflicting native cache entry: \(directory.path)")
    }
    return true
}
