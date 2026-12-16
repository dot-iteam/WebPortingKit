#if os(Windows)
import Testing
@testable import WebPortingKit

@Suite("Winsock completion lifecycle")
struct WindowsTCPTests {
    @Test func closeCompletesPendingAccept() async throws {
        let listener = try WindowsTCPListener(host: "127.0.0.1", port: 0)
        #expect(listener.port != 0)
        let pending = Task { try await listener.accept() }
        await Task.yield()
        listener.close()
        await #expect(throws: WindowsTCPError(995)) { try await pending.value }
    }

    @Test func overlappingAcceptDoesNotReplaceThePendingOperation() async throws {
        let listener = try WindowsTCPListener(host: "127.0.0.1", port: 0)
        let errors = await withTaskGroup(of: UInt32?.self, returning: [UInt32].self) { group in
            for _ in 0..<2 {
                group.addTask {
                    do {
                        let connection = try await listener.accept()
                        connection.shutdown()
                        return nil
                    } catch let error as WindowsTCPError {
                        return error.code
                    } catch {
                        Issue.record("Unexpected accept error \(error)")
                        return nil
                    }
                }
            }
            let first = await group.next() ?? nil
            listener.close()
            let second = await group.next() ?? nil
            return [first, second].compactMap { $0 }
        }
        #expect(errors == [10036, 995])
    }
}
#endif
