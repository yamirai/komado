// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore

/// komado-mcp's line to the app. If the app is not running it starts it and connects once its
/// socket is up (spec 8.1).
public final class AppConnection: @unchecked Sendable {
    public struct NotRunning: Error {
        public init() {}
    }

    let connect: () throws -> BridgeClient
    let launch: () throws -> Void
    let pause: (Duration) -> Void
    let attempts: Int
    private let lock = NSLock()
    private var client: BridgeClient?

    public init(
        connect: @escaping () throws -> BridgeClient,
        launch: @escaping () throws -> Void,
        pause: @escaping (Duration) -> Void = { Thread.sleep(forTimeInterval: Double($0.components.seconds) + Double($0.components.attoseconds) / 1e18) },
        attempts: Int = 40
    ) {
        self.connect = connect
        self.launch = launch
        self.pause = pause
        self.attempts = attempts
    }

    /// The installed connection: the app's socket in ~/.komado, and the app bundle this executable
    /// lives in (Komado.app/Contents/MacOS/komado-mcp).
    public static func installed() -> AppConnection {
        let socket = KomadoHome().socket
        let executable = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let app = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return AppConnection(
            connect: { try BridgeClient(socket: socket) },
            launch: {
                // In the background, so starting Claude Code does not bring the app to the front.
                let open = Process()
                open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                open.arguments = ["-g", app.path]
                try open.run()
                open.waitUntilExit()
            }
        )
    }

    /// Sends one call, connecting (and starting the app) first if needed; a dropped connection is
    /// opened again once.
    public func call(_ method: String, params: JSONValue? = nil) throws -> JSONValue {
        try lock.withLock {
            let wasConnected = client != nil
            do {
                return try current().call(method, params: params)
            } catch let error as BridgeError {
                // The app answered; only a broken connection is worth reopening.
                throw error
            } catch {
                // A connection that worked before may be to an app that has since restarted.
                guard wasConnected else { throw error }
                client = nil
                return try current().call(method, params: params)
            }
        }
    }

    private func current() throws -> BridgeClient {
        if let client { return client }
        if let client = try? connect() {
            self.client = client
            return client
        }
        try launch()
        // The app opens its socket shortly after launch; wait up to attempts × 250 ms.
        for _ in 0..<attempts {
            pause(.milliseconds(250))
            if let client = try? connect() {
                self.client = client
                return client
            }
        }
        throw NotRunning()
    }
}
