// SPDX-License-Identifier: Apache-2.0
import Darwin
import Foundation

/// Thin wrappers over the BSD socket calls for a Unix stream socket at a path.
enum UnixSocket {
    struct Failure: Error {
        let call: String
        let code: Int32
    }

    /// A write to a peer that has gone returns EPIPE instead of killing the process with SIGPIPE.
    static func ignoreBrokenPipe(_ fd: Int32) {
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    static func address(_ path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { throw Failure(call: "path", code: ENAMETOOLONG) }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: bytes)
            buffer[bytes.count] = 0
        }
        return address
    }

    static func listen(at path: String) throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Failure(call: "socket", code: errno) }
        // Accepted connections inherit it, including one whose peer has already gone, which can no
        // longer have the option set on it.
        ignoreBrokenPipe(fd)
        // A socket left by an earlier run would make bind fail.
        unlink(path)
        var address = try address(path)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0 else {
            let code = errno
            close(fd)
            throw Failure(call: "bind", code: code)
        }
        // Only the user's own processes may connect (spec 8.1).
        guard chmod(path, 0o600) == 0, Darwin.listen(fd, 16) == 0 else {
            let code = errno
            close(fd)
            throw Failure(call: "listen", code: code)
        }
        return fd
    }

    static func connect(to path: String, timeout: TimeInterval? = nil) throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Failure(call: "socket", code: errno) }
        ignoreBrokenPipe(fd)
        if let timeout {
            // Reads and writes give up after this long instead of waiting for a stuck app.
            var limit = timeval(tv_sec: Int(timeout), tv_usec: Int32((timeout - timeout.rounded(.down)) * 1_000_000))
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        }
        var address = try address(path)
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else {
            let code = errno
            close(fd)
            throw Failure(call: "connect", code: code)
        }
        return fd
    }

    static func write(_ data: Data, to fd: Int32) throws {
        try data.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let sent = Darwin.write(fd, buffer.baseAddress! + offset, buffer.count - offset)
                if sent < 0, errno == EINTR { continue }
                guard sent > 0 else { throw Failure(call: "write", code: errno) }
                offset += sent
            }
        }
    }
}

/// Reads newline-terminated lines from a file descriptor.
struct LineReader {
    let fd: Int32
    private var buffer = Data()
    /// Bytes at the start of `buffer` already searched for a newline.
    private var scanned = 0
    private var chunk = [UInt8](repeating: 0, count: 64 << 10)
    /// A line longer than this ends the connection rather than growing without bound.
    static let maxLine = 4 << 20

    init(fd: Int32) {
        self.fd = fd
    }

    /// The next line, or nil at the end of the stream.
    mutating func next() throws -> Data? {
        while true {
            if let newline = buffer[(buffer.startIndex + scanned)...].firstIndex(of: UInt8(ascii: "\n")) {
                let line = Data(buffer[buffer.startIndex..<newline])
                buffer = Data(buffer[(newline + 1)...])
                scanned = 0
                return line
            }
            scanned = buffer.count
            guard buffer.count <= Self.maxLine else { throw UnixSocket.Failure(call: "read", code: EMSGSIZE) }
            let count = read(fd, &chunk, chunk.count)
            if count < 0, errno == EINTR { continue }
            if count == 0 { return nil }
            guard count > 0 else { throw UnixSocket.Failure(call: "read", code: errno) }
            buffer.append(contentsOf: chunk[0..<count])
        }
    }
}
