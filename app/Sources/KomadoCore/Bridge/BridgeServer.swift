// SPDX-License-Identifier: Apache-2.0
import Darwin
import Foundation

/// The app's end of the socket that komado-mcp and komado-hook call (spec 8.1, D-071, D-072).
/// Each connection is served on its own thread; requests on it are answered in order.
public final class BridgeServer: @unchecked Sendable {
    public typealias Handler = @Sendable (BridgeRequest) async -> BridgeResponse

    let path: String
    let verifier: any BridgePeerVerifier
    let handler: Handler
    private let lock = NSLock()
    private var listener: Int32 = -1

    public init(socket: URL, verifier: any BridgePeerVerifier, handler: @escaping Handler) {
        self.path = socket.path
        self.verifier = verifier
        self.handler = handler
    }

    /// Another app process already serves the socket.
    public struct AlreadyServed: Error {}

    public func start() throws {
        // A socket another running app answers on is left alone; only a stale one is replaced.
        if let probe = try? UnixSocket.connect(to: path) {
            close(probe)
            throw AlreadyServed()
        }
        let fd = try UnixSocket.listen(at: path)
        lock.withLock { listener = fd }
        Thread.detachNewThread { [self] in acceptLoop(fd) }
    }

    public func stop() {
        let fd = lock.withLock { () -> Int32 in
            defer { listener = -1 }
            return listener
        }
        guard fd >= 0 else { return }
        // A connection wakes the thread in accept, which then sees it was stopped and closes the
        // descriptor itself: closed here, the number could go to another socket before the thread
        // reaches accept, and the thread would take that socket's connections.
        if let wake = try? UnixSocket.connect(to: path) { close(wake) }
        unlink(path)
    }

    private func acceptLoop(_ fd: Int32) {
        while true {
            let connection = accept(fd, nil, nil)
            let stopped = lock.withLock { listener != fd }
            if stopped {
                if connection >= 0 { close(connection) }
                close(fd)
                return
            }
            if connection < 0 {
                // Interrupted, aborted or out of descriptors for a moment: keep listening.
                if errno != EINTR { Thread.sleep(forTimeInterval: 0.1) }
                continue
            }
            UnixSocket.ignoreBrokenPipe(connection)
            Thread.detachNewThread { [self] in serve(connection) }
        }
    }

    private func serve(_ fd: Int32) {
        defer { close(fd) }
        let (encoder, decoder) = (JSONEncoder(), JSONDecoder())
        guard let peer = BridgePeer.of(socket: fd), verifier.allows(peer) else {
            // Says why before closing, so a rejected komado-mcp or hook can report it.
            if var data = try? encoder.encode(BridgeResponse(id: 0, error: .notAllowed)) {
                data.append(UInt8(ascii: "\n"))
                try? UnixSocket.write(data, to: fd)
            }
            return
        }
        var reader = LineReader(fd: fd)
        while let line = try? reader.next() {
            let response: BridgeResponse
            if let request = try? decoder.decode(BridgeRequest.self, from: line) {
                response = Self.wait { await self.handler(request) }
            } else {
                response = BridgeResponse(id: 0, error: .badRequest)
            }
            guard var data = try? encoder.encode(response) else { return }
            data.append(UInt8(ascii: "\n"))
            guard (try? UnixSocket.write(data, to: fd)) != nil else { return }
        }
    }

    /// Runs async work from this connection's own thread, which has nothing else to do meanwhile;
    /// reads block, so connections are served on threads rather than in the task pool.
    private static func wait(_ work: @escaping @Sendable () async -> BridgeResponse) -> BridgeResponse {
        let done = DispatchSemaphore(value: 0)
        let result = Box()
        Task {
            result.value = await work()
            done.signal()
        }
        done.wait()
        return result.value!
    }

    private final class Box: @unchecked Sendable {
        var value: BridgeResponse?
    }
}

/// The caller's end: komado-mcp and komado-hook send requests and read responses in order.
public final class BridgeClient {
    private let fd: Int32
    private var reader: LineReader
    private var nextID = 1
    /// After a failed call the stream may hold a late reply, so the connection is not used again.
    private var broken = false

    /// With a timeout, a call fails instead of waiting longer than that for the app.
    public init(socket: URL, timeout: TimeInterval? = nil) throws {
        fd = try UnixSocket.connect(to: socket.path, timeout: timeout)
        reader = LineReader(fd: fd)
    }

    deinit {
        close(fd)
    }

    /// The app closed the connection without an answer, as when it quits or restarts.
    public struct Closed: Error {}

    public func call(_ method: String, params: JSONValue? = nil) throws -> JSONValue {
        guard !broken else { throw Closed() }
        do {
            return try exchange(method, params)
        } catch let error as BridgeError where error != .mismatch {
            throw error
        } catch {
            broken = true
            throw error
        }
    }

    private func exchange(_ method: String, _ params: JSONValue?) throws -> JSONValue {
        let request = BridgeRequest(id: nextID, method: method, params: params)
        nextID += 1
        var data = try JSONEncoder().encode(request)
        data.append(UInt8(ascii: "\n"))
        try UnixSocket.write(data, to: fd)
        guard let line = try reader.next() else { throw Closed() }
        let response = try JSONDecoder().decode(BridgeResponse.self, from: line)
        if let error = response.error { throw error }
        guard response.id == request.id else { throw BridgeError.mismatch }
        return response.result ?? .null
    }
}
