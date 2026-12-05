import Darwin
import XCTest

/// Real local sockets and an HTTP server, so network built-ins are tested against something that answers.
extension XCTestCase {
    /// A TCP socket bound to a free local port, and that port.
    private func boundSocket() throws -> (descriptor: Int32, port: UInt16) {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw XCTSkip("no socket") }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = 0
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let isBound = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { pointer in
                Darwin.bind(descriptor, pointer, length) == 0 && getsockname(descriptor, pointer, &length) == 0
            }
        }
        guard isBound else {
            close(descriptor)
            throw XCTSkip("couldn't bind a local port")
        }
        return (descriptor, UInt16(bigEndian: address.sin_port))
    }

    /// A port something listens on, for as long as the test runs.
    func listeningPort() throws -> UInt16 {
        let (descriptor, port) = try boundSocket()
        addTeardownBlock { close(descriptor) }
        guard Darwin.listen(descriptor, 8) == 0 else { throw XCTSkip("couldn't listen") }
        return port
    }

    /// A port nothing listens on: one that was just free and has been closed again.
    func closedPort() throws -> UInt16 {
        let (descriptor, port) = try boundSocket()
        close(descriptor)
        return port
    }

    /// Python's built-in HTTP server serving `folder` on a free local port, stopped when the test ends.
    func startHTTPServer(serving folder: URL) throws -> UInt16 {
        let port = try closedPort()
        let server = Process()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        server.arguments = ["-m", "http.server", "\(port)", "--bind", "127.0.0.1", "--directory", folder.path]
        server.standardOutput = FileHandle.nullDevice
        server.standardError = FileHandle.nullDevice
        try server.run()
        addTeardownBlock { server.terminate() }
        for _ in 0 ..< 50 {
            let probe = socket(AF_INET, SOCK_STREAM, 0)
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            address.sin_port = port.bigEndian
            let connected = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(probe, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 }
            }
            close(probe)
            if connected { return port }
            Thread.sleep(forTimeInterval: 0.1)
        }
        throw XCTSkip("the local HTTP server didn't start")
    }
}
