import Foundation

/// Compiled alongside the parser sources, without expanding the public framework API.
@_cdecl("LLVMFuzzerTestOneInput")
public func fuzzProtocol(_ start: UnsafeRawPointer, _ count: Int) -> CInt {
    guard count <= 65536 else { return 0 }
    let input = Data(bytes: start, count: count)
    var hpack = HPACKDecoder(maximumHeaderBytes: 8192, maximumHeaderCount: 100)
    do {
        let fields = try hpack.decode(input)
        precondition(fields.count <= 100)
        _ = try? HTTP2RequestFields.head(fields)
        _ = try? HTTP2RequestFields.trailers(fields)
        // Exercise dynamic-table reuse with the same block in one compression context.
        _ = try? hpack.decode(input)
    } catch is HPACKError {} catch { preconditionFailure("Unexpected HPACK error: \(error)") }
    do {
        var parser = try HTTP1RequestDecoder()
        var cursor = 0
        var events = 0
        while try parser.next(in: input, cursor: &cursor) != nil {
            events += 1
            precondition(cursor <= count && events <= count + 2)
        }
        try parser.finish()
    } catch is HTTP1RequestDecoder.Failure {} catch { preconditionFailure("Unexpected HTTP error: \(error)") }
    return 0
}
