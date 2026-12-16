import Foundation
import Testing
@testable import WebPortingKit

@Suite("Static file descriptor containment")
struct StaticFileSecurityTests {
    #if os(Windows)
    @Test func rejectsAlternateDataStreamsAtTheNativeOpenBoundary() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("page")
        try Data("public".utf8).write(to: file)
        #expect(throws: StaticFileOpenFailure.self) {
            try openStaticFile(baseURL: root, fileURL: root.appendingPathComponent("page:hidden"))
        }
    }
    #endif

    @Test func replacementAfterProbeCannotChangeServedFile() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let publicRoot = root.appendingPathComponent("public")
        try FileManager.default.createDirectory(at: publicRoot, withIntermediateDirectories: true)
        let file = publicRoot.appendingPathComponent("file")
        let secret = root.appendingPathComponent("secret")
        try Data("public".utf8).write(to: file)
        try Data("secret".utf8).write(to: secret)
        guard case let .file(_, _, source) = probeStaticFile(baseURL: publicRoot, relativeComponents: ["file"]) else {
            Issue.record("Expected an opened regular file")
            return
        }
        #if os(Windows)
        try FileManager.default.moveItem(at: file, to: publicRoot.appendingPathComponent("old-file"))
        #else
        try FileManager.default.removeItem(at: file)
        #endif
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: secret)
        let stream = try HTTPBodyStream.file(source: source)
        let body = try await stream.collect(upTo: 100)
        #expect(String(decoding: body.data, as: UTF8.self) == "public")
    }

    @Test(arguments: [false, true])
    func rejectsSymlinkReplacementAtEveryPathComponent(_ parent: Bool) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let base = root.appendingPathComponent("public")
        let directory = base.appendingPathComponent("nested")
        let outside = root.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("file")
        try Data("public".utf8).write(to: file)
        try Data("secret".utf8).write(to: outside.appendingPathComponent("file"))
        let resolvedBase = base.resolvingSymlinksInPath()
        let resolvedFile = file.resolvingSymlinksInPath()
        let replaced = parent ? directory : file
        try FileManager.default.removeItem(at: replaced)
        try FileManager.default.createSymbolicLink(at: replaced, withDestinationURL: parent ? outside : outside.appendingPathComponent("file"))
        #expect(throws: StaticFileOpenFailure.self) {
            try openStaticFile(baseURL: resolvedBase, fileURL: resolvedFile)
        }
    }

    @Test func containedSymlinkStillServesItsTarget() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("public".utf8).write(to: root.appendingPathComponent("file"))
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: root.appendingPathComponent("file"))
        guard case let .file(_, _, source) = probeStaticFile(baseURL: root, relativeComponents: ["link"]) else {
            Issue.record("Contained symlink was rejected")
            return
        }
        let body = try await HTTPBodyStream.file(source: source).collect(upTo: 100)
        #expect(String(decoding: body.data, as: UTF8.self) == "public")
    }
}
