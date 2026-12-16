#if !hasFeature(Embedded)
//
//  HTTPMimeTypeRegistry.swift
//  WebPortingKit
//
//  Created by Dot iTeam on 2026-06-13.
//

import Foundation
#endif

/// A known file extension with an associated HTTP `Content-Type`.
///
/// The raw value of each case is its lowercased file extension. Look up the
/// corresponding MIME type through ``contentType``, which resolves against
/// ``HTTPMimeTypeRegistry/default`` so the two stay in sync.
public enum HTTPMimeType: String, Sendable, CaseIterable {
    case aac, abw, apng, arc, avif, avi, azw, bin, bmp, bz, bz2, cda
    case css, csv, doc, docx, eot, epub, gz, gif, htm, html, ico, ics
    case jar, jpeg, jpg, js, json, jsonld, map, md, mid, midi, mjs
    case mp3, mp4, mpeg, mpkg, odp, ods, odt, oga, ogv, ogx, opus, otf
    case pdf, php, png, ppt, pptx, rar, rtf, sh, svg, tar, text, tif, tiff
    case ts, ttf, txt, vsd, wasm, weba, webm, webmanifest, webp, woff, woff2
    case xhtml, xls, xlsx, xml, xul, zip
    case threeGP = "3gp"
    case threeG2 = "3g2"
    case sevenZ = "7z"

    /// The HTTP `Content-Type` value for this extension.
    ///
    /// Resolves against ``HTTPMimeTypeRegistry/default``. Use
    /// ``HTTPMimeType/contentType(registry:default:)`` to resolve against a custom registry.
    public var contentType: String {
        HTTPMimeTypeRegistry.default.mimeType(for: rawValue)
    }

    /// Returns the HTTP `Content-Type` value for this extension using a custom registry.
    ///
    /// Use this when an app extends or overrides the built-in mappings. If `registry`
    /// has no entry for this extension, `defaultMimeType` is returned.
    ///
    /// - Parameters:
    ///   - registry: The registry to resolve the extension against.
    ///     Defaults to `.default`.
    ///   - defaultMimeType: The value returned when `registry` has no matching entry.
    ///     Defaults to `"application/octet-stream"`.
    /// - Returns: The resolved MIME type, or `defaultMimeType` when unknown.
    public func contentType(registry: HTTPMimeTypeRegistry = .default, default defaultMimeType: String = "application/octet-stream") -> String {
        registry.mimeType(for: rawValue, default: defaultMimeType)
    }
}
/// A registry that maps file extensions to HTTP `Content-Type` values.
///
/// Extensions are normalized by removing leading/trailing dots and lowercasing, so
/// `"HTML"`, `".html"`, and `"html"` address the same entry.
public struct HTTPMimeTypeRegistry: Sendable, Equatable {
    private var mimeTypes: [String: String]

    /// Creates a registry from an extension-to-MIME dictionary.
    public init(_ mimeTypes: [String: String] = [:]) {
        self.mimeTypes = mimeTypes.reduce(into: [:]) { result, entry in
            result[Self.normalizedExtension(entry.key)] = entry.value
        }
    }

    /// Reads or writes a MIME type by file extension.
    public subscript(fileExtension: String) -> String? {
        get { mimeTypes[Self.normalizedExtension(fileExtension)] }
        set { mimeTypes[Self.normalizedExtension(fileExtension)] = newValue }
    }

    /// Registers `mimeType` for `fileExtension`.
    public mutating func register(_ mimeType: String, for fileExtension: String) {
        self[fileExtension] = mimeType
    }

    /// Registers all extension mappings in `mimeTypes`.
    public mutating func register(contentsOf mimeTypes: [String: String]) {
        for (fileExtension, mimeType) in mimeTypes {
            register(mimeType, for: fileExtension)
        }
    }

    /// Returns the MIME type for `fileExtension`, or `defaultMimeType` when unknown.
    public func mimeType(for fileExtension: String, default defaultMimeType: String = "application/octet-stream") -> String {
        mimeTypes[Self.normalizedExtension(fileExtension)] ?? defaultMimeType
    }

    #if !hasFeature(Embedded)
    /// Returns the MIME type for `url` by inspecting its path extension.
    public func mimeType(for url: URL, default defaultMimeType: String = "application/octet-stream") -> String {
        mimeType(for: url.pathExtension, default: defaultMimeType)
    }
    #endif

    /// A default registry containing common web, document, media, and font types.
    public static let `default` = HTTPMimeTypeRegistry([
        "aac": "audio/aac",
        "abw": "application/x-abiword",
        "apng": "image/apng",
        "arc": "application/x-freearc",
        "avif": "image/avif",
        "avi": "video/x-msvideo",
        "azw": "application/vnd.amazon.ebook",
        "bin": "application/octet-stream",
        "bmp": "image/bmp",
        "bz": "application/x-bzip",
        "bz2": "application/x-bzip2",
        "cda": "application/x-cdf",
        "css": "text/css; charset=utf-8",
        "csv": "text/csv; charset=utf-8",
        "doc": "application/msword",
        "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "eot": "application/vnd.ms-fontobject",
        "epub": "application/epub+zip",
        "gz": "application/gzip",
        "gif": "image/gif",
        "htm": "text/html; charset=utf-8",
        "html": "text/html; charset=utf-8",
        "ico": "image/x-icon",
        "ics": "text/calendar; charset=utf-8",
        "jar": "application/java-archive",
        "jpeg": "image/jpeg",
        "jpg": "image/jpeg",
        "js": "application/javascript; charset=utf-8",
        "json": "application/json; charset=utf-8",
        "jsonld": "application/ld+json; charset=utf-8",
        "map": "application/json; charset=utf-8",
        "md": "text/markdown; charset=utf-8",
        "mid": "audio/midi",
        "midi": "audio/midi",
        "mjs": "application/javascript; charset=utf-8",
        "mp3": "audio/mpeg",
        "mp4": "video/mp4",
        "mpeg": "video/mpeg",
        "mpkg": "application/vnd.apple.installer+xml",
        "odp": "application/vnd.oasis.opendocument.presentation",
        "ods": "application/vnd.oasis.opendocument.spreadsheet",
        "odt": "application/vnd.oasis.opendocument.text",
        "oga": "audio/ogg",
        "ogv": "video/ogg",
        "ogx": "application/ogg",
        "opus": "audio/opus",
        "otf": "font/otf",
        "pdf": "application/pdf",
        "php": "application/x-httpd-php",
        "png": "image/png",
        "ppt": "application/vnd.ms-powerpoint",
        "pptx": "application/vnd.openxmlformats-officedocument.presentationml.presentation",
        "rar": "application/vnd.rar",
        "rtf": "application/rtf",
        "sh": "application/x-sh",
        "svg": "image/svg+xml",
        "tar": "application/x-tar",
        "text": "text/plain; charset=utf-8",
        "tif": "image/tiff",
        "tiff": "image/tiff",
        "ts": "video/mp2t",
        "ttf": "font/ttf",
        "txt": "text/plain; charset=utf-8",
        "vsd": "application/vnd.visio",
        "wasm": "application/wasm",
        "weba": "audio/webm",
        "webm": "video/webm",
        "webmanifest": "application/manifest+json; charset=utf-8",
        "webp": "image/webp",
        "woff": "font/woff",
        "woff2": "font/woff2",
        "xhtml": "application/xhtml+xml",
        "xls": "application/vnd.ms-excel",
        "xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "xml": "application/xml; charset=utf-8",
        "xul": "application/vnd.mozilla.xul+xml",
        "zip": "application/zip",
        "3gp": "video/3gpp",
        "3g2": "video/3gpp2",
        "7z": "application/x-7z-compressed"
    ])

    private static func normalizedExtension(_ fileExtension: String) -> String {
        var bytes = fileExtension.utf8.drop(while: { $0 == 46 })
        while bytes.last == 46 { bytes = bytes.dropLast() }
        return String(decoding: bytes, as: UTF8.self).lowercased()
    }
}
