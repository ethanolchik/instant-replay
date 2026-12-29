import Foundation
import Testing
@testable import ReplayCore

@Suite struct LocalServerTests {
    @Test func onlyFollowsPagesOnThisMac() {
        #expect(LocalServer("http://localhost:3000/a?b=c")?.port == 3000)
        #expect(LocalServer("http://shop.localhost:3000")?.port == 3000)
        #expect(LocalServer("http://127.0.0.1")?.port == 80)
        #expect(LocalServer("https://[::1]/")?.port == 443)
        #expect(LocalServer("https://example.com") == nil)
        #expect(LocalServer("http://127.example.com") == nil)
        #expect(LocalServer("chrome-error://chromewebdata/") == nil)
        #expect(LocalServer(nil) == nil)
    }

    @Test(arguments: [AF_INET, AF_INET6]) func noticesWhenTheServerStops(family: Int32) async throws {
        let fd = socket(family, SOCK_STREAM, 0)
        var storage = sockaddr_storage()
        var size = socklen_t(family == AF_INET ? MemoryLayout<sockaddr_in>.size : MemoryLayout<sockaddr_in6>.size)
        let port: UInt16 = withUnsafeMutablePointer(to: &storage) { pointer in
            if family == AF_INET {
                pointer.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                    $0.pointee.sin_family = sa_family_t(AF_INET)
                    $0.pointee.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
                }
            } else {
                pointer.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                    $0.pointee.sin6_family = sa_family_t(AF_INET6)
                    $0.pointee.sin6_addr = in6addr_loopback
                }
            }
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                #expect(bind(fd, $0, size) == 0)
                #expect(listen(fd, 4) == 0)
                #expect(getsockname(fd, $0, &size) == 0)
            }
            // The port is in the same place in both kinds of address.
            return pointer.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt16(bigEndian: $0.pointee.sin_port) }
        }
        // The other case can be given the same port, so once this server stops, ask only about its own address.
        let server = try #require(LocalServer("http://\(family == AF_INET ? "127.0.0.1" : "[::1]"):\(port)/"))
        #expect(server.isRunning())
        #expect(LocalServer("http://localhost:\(port)/")?.isRunning() == true)
        close(fd)
        // Other tests start git, and a program that is just starting briefly holds a copy of every open socket.
        let deadline = Date.now.addingTimeInterval(5)
        while server.isRunning(), Date.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!server.isRunning())
    }
}
