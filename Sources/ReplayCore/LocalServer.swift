import Foundation

/// Tells whether the server behind a page on this Mac is still there.
public struct LocalServer: Equatable, Sendable {
    public var port: UInt16
    var ipv4 = true
    var ipv6 = true

    /// Nil for pages that aren't served from this Mac.
    public init?(_ address: String?) {
        guard let address, let url = URLComponents(string: address), let scheme = url.scheme, ["http", "https"].contains(scheme),
              let host = url.host?.lowercased(), let port = UInt16(exactly: url.port ?? (scheme == "https" ? 443 : 80)) else { return nil }
        self.port = port
        if host == "localhost" || host.hasSuffix(".localhost") { return }
        if host == "0.0.0.0" || (host.hasPrefix("127.") && host.allSatisfy { $0.isNumber || $0 == "." }) { ipv6 = false }
        else if host == "[::1]" || host == "::1" { ipv4 = false }
        else { return nil }
    }

    /// Connects and hangs up again without sending anything. Only a refused connection counts as stopped:
    /// a server that is busy, or paused in a debugger, is still running.
    public func isRunning() -> Bool {
        if ipv4 {
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = port.bigEndian
            address.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
            if !Self.isRefused(AF_INET, address) { return true }
        }
        if ipv6 {
            var address = sockaddr_in6()
            address.sin6_family = sa_family_t(AF_INET6)
            address.sin6_port = port.bigEndian
            address.sin6_addr = in6addr_loopback
            if !Self.isRefused(AF_INET6, address) { return true }
        }
        return false
    }

    private static func isRefused<Address>(_ family: Int32, _ address: Address) -> Bool {
        let fd = socket(family, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        let result = withUnsafePointer(to: address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<Address>.size)) }
        }
        if result == 0 { return false }
        guard errno == EINPROGRESS else { return errno == ECONNREFUSED }
        var waiting = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        guard poll(&waiting, 1, 500) > 0 else { return false }
        var error: Int32 = 0
        var size = socklen_t(MemoryLayout<Int32>.size)
        getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &size)
        return error == ECONNREFUSED
    }
}
