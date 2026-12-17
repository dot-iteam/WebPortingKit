# Body Decoding

Decode JSON, form-url-encoded bodies, and multipart form data into Swift `Decodable` models.

`Codable` model decoding needs standard Swift. Raw forms and uploaded parts are available in both modes.

```swift
app.post("upload", maximumBodySize: 4096) { request in
    guard let parts = try await request.multipartParts(upTo: 4096, maximumParts: 8),
          let file = parts.first?.body else {
        return HTTPResponse(status: .badRequest)
    }
    return file.http()
}
```

Use `request.formFields(upTo:)` for URL-encoded fields. Use `request.decodeBody(upTo:using:)` when your own decoder needs an `HTTPBody` and the media type. Body limits and I/O errors propagate to your route.

## Overview

For most routes, use ``HTTPRequest/getForm(_:upTo:fallback:)-8blc6``. It inspects the request `Content-Type` and decodes with the matching decoder, returning `nil` when the body is missing, the content type is unsupported, or decoding fails:

- `application/json` → `JSONDecoder`
- `application/x-www-form-urlencoded` → ``FormDataDecoding``
- `multipart/form-data` → ``MultipartFormDecoding`` (so the model may include `Data`, ``MultipartFile``, `[Data]`, or `[MultipartFile]` properties for uploaded files)

## JSON

```swift
struct CreatePost: Codable {
    let title: String
    let published: Bool
}

app.post("posts") { request in
    guard let input = try await request.getForm(CreatePost.self, upTo: 1_048_576) else {
        return HTTPResponse(status: .badRequest)
    }
    return json(input, status: .created)
}
```

## Form URL Encoding

`getForm(_:upTo:fallback:)` decodes `application/x-www-form-urlencoded` bodies automatically. String fields are preserved while values are coerced according to the destination property type.

```swift
struct SearchForm: Decodable {
    let q: String
    let page: Int
}

app.get("search") { request in
    try await request.getForm(SearchForm.self, upTo: 1_048_576).map { json(["q": $0.q]) } ?? HTTPResponse(status: .badRequest)
}
```

To decode a form string directly, use ``decodeFormURL(_:_:)``. The `+` character is decoded as a space, and `%2B` remains a literal plus. Repeated field names decode into arrays when the target property requests an array.

```swift
struct TagsForm: Decodable {
    let tag: [String]
}

let tags = decodeFormURL(TagsForm.self, "tag=swift&tag=server")
```

## Multipart Forms

With `getForm(_:upTo:fallback:)`, a single `Decodable` model can mix typed fields and uploaded files. A property is filled according to its type:

| Property type | Value |
| --- | --- |
| scalar (`String`, `Int`, `Bool`, `Date`, …) | the field's UTF-8 text, coerced to the property type |
| `Data` | the part's raw bytes |
| ``MultipartFile`` | the whole part (headers, filename, content type, bytes) |
| `[Data]` / `[MultipartFile]` | every part sharing that field name |

```swift
struct Upload: Decodable {
    let title: String
    let publicFile: Bool
    let file: MultipartFile
    let gallery: [Data]
}

app.post("upload") { request in
    guard let upload = try await request.getForm(Upload.self, upTo: 1_048_576) else {
        return HTTPResponse(status: .badRequest)
    }
    struct Summary: Encodable {
        let title: String
        let publicFile: Bool
        let filename: String
        let images: Int
    }
    return json(Summary(title: upload.title, publicFile: upload.publicFile,
                        filename: upload.file.filename ?? "", images: upload.gallery.count))
}
```

To decode the parts yourself, ``MultipartFormDecoding`` accepts a list of parts or a ``MultipartFormStream``.

## Custom Content Types

For any content type the built-in decoders do not recognize (or a request with no `Content-Type`), pass a `fallback` closure. It receives the raw body bytes and the lowercased media type — `nil` when the request had no `Content-Type` — and returns the decoded model.

```swift
struct CSVPair: Decodable {
    let name: String
    let age: Int
}

app.post("import") { request in
    let pair = try await request.getForm(CSVPair.self, upTo: 1_048_576) { body, mediaType in
        guard mediaType == "text/csv" else { return nil }
        let fields = String(decoding: body, as: UTF8.self).split(separator: ",")
        guard fields.count == 2, let age = Int(fields[1]) else { return nil }
        return CSVPair(name: String(fields[0]), age: age)
    }
    return pair.map { json(["name": $0.name]) } ?? HTTPResponse(status: .unsupportedMediaType)
}
```

The `fallback` runs only for unrecognized content types; JSON, form-url-encoded, and multipart bodies always use the built-in decoders.

When mapping the body to the model needs asynchronous work — a database lookup, a configuration store, or any other async source — use the `async` overload with an `async` fallback:

```swift
app.post("import") { request in
    let pair = try await request.getForm(CSVPair.self, upTo: 1_048_576) { body, mediaType in
        guard mediaType == "text/csv" else { return nil }
        return try await store.parseCSVPair(body)
    }
    return pair.map { json(["name": $0.name]) } ?? HTTPResponse(status: .unsupportedMediaType)
}
```

## File-Only Multipart

When a route only needs uploaded files, decode into a model that contains just the file properties.

```swift
struct UploadedFiles: Decodable {
    let upload: [MultipartFile]
}

app.post("files") { request in
    let files = try await request.getForm(UploadedFiles.self, upTo: 1_048_576)?.upload ?? []
    return json(["files": files.count])
}
```

## Scalar Coercion

Typed decoding coerces a field only when the destination property asks for a scalar. A field declared as `String` keeps values such as `"01234"`, `"true"`, or `"123456"` intact, while `Int`, `Double`, `Bool`, and `Date` properties parse the text according to the destination type. `Date` fields must be ISO 8601 text; other formats fail to decode.

## Malformed Input

URL-encoded bodies must be valid UTF-8 with valid percent escapes. Multipart parsing validates complete delimiter lines, parameter syntax, duplicate headers and parameters, and the closing boundary. Boundary-like bytes within file content remain data. A truncated or malformed suffix causes ``MultipartFormDecoding`` to reject the whole form rather than accepting earlier fields.

When consuming ``MultipartFormStream`` manually, check ``MultipartFormStream/isMalformed`` after `next()` returns `nil`; a `nil` result can mean either normal completion or invalid input. Repeated form field names remain supported.
