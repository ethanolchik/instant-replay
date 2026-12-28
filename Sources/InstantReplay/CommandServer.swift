import Foundation
import ReplayCore

/// Receives messages from the `replay` command.
final class CommandServer: Sendable {
    typealias Handler = @Sendable (_ connection: Int32, _ message: WireMessage?) -> Void

    /// Calls `handler` for each message, then with nil when that connection closes.
    static func start(_ handler: @escaping Handler) -> Bool {
        guard let listener = UnixSocket.listen(Paths.socket) else { return false }
        Thread {
            while true {
                let client = accept(listener, nil, nil)
                if client < 0 {
                    if errno == EINTR || errno == ECONNABORTED { continue }
                    return
                }
                _ = fcntl(client, F_SETFD, FD_CLOEXEC)
                Thread { serve(client, handler) }.start()
            }
        }.start()
        return true
    }

    private static func serve(_ client: Int32, _ handler: Handler) {
        let decoder = JSONDecoder()
        var pending = Data()
        var chunk = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = read(client, &chunk, chunk.count)
            if count < 0 && errno == EINTR { continue }
            if count <= 0 || pending.count > 4_000_000 { break }
            pending.append(contentsOf: chunk[0..<count])
            while let newline = pending.firstIndex(of: 0x0A) {
                if let message = try? decoder.decode(WireMessage.self, from: pending[pending.startIndex..<newline]) {
                    handler(client, message)
                }
                pending = Data(pending[(newline + 1)...])
            }
        }
        // Report before closing, so the descriptor can't be reused while it still names this connection.
        handler(client, nil)
        close(client)
    }
}
