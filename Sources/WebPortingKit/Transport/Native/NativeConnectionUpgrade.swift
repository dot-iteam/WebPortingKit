#if !hasFeature(Embedded)
enum NativeConnectionUpgrade {
    static func run(_ upgrade: HTTPConnectionUpgrade, connection: any NativeConnection,
                    buffered: NativeReceive, limits: HTTPServerLimits,
                    control: NativeConnectionControl) async throws {
        let stream = HTTPConnectionStream(connection: connection, buffered: buffered, limits: limits)
        control.setShutdownHandler { Task { await stream.close() } }
        await stream.start()
        do {
            try await withTaskCancellationHandler {
                try Task.checkCancellation()
                try await upgrade.handle(stream)
            } onCancel: { connection.close() }
        } catch {
            await stream.close()
            control.setShutdownHandler(nil)
            throw error
        }
        await stream.close()
        control.setShutdownHandler(nil)
    }
}
#endif
