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
    let pause: (TimeInterval) -> Void
    /// How long to wait for the app's socket after starting it.
    let patience: TimeInterval
    private let lock = NSLock()
    private var client: BridgeClient?

    public init(
        connect: @escaping () throws -> BridgeClient,
        launch: @escaping () throws -> Void,
        pause: @escaping (TimeInterval) -> Void = Thread.sleep(forTimeInterval:),
        patience: TimeInterval = 10
    ) {
        self.connect = connect
        self.launch = launch
        self.pause = pause
        self.patience = patience
    }

    /// The installed connection: the app's socket in ~/.komado, and the app bundle this executable
    /// lives in (Komado.app/Contents/MacOS/komado-mcp).
    public static func installed() -> AppConnection {
        let socket = KomadoHome().socket
        let executable = (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).resolvingSymlinksInPath()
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
        var launched = false
        var waited: TimeInterval = 0
        // Checks soon after starting the app, then less often: 25 ms doubling up to 250 ms.
        var delay: TimeInterval = 0.025
        while true {
            if let client = try? connect() {
                self.client = client
                return client
            }
            if !launched {
                try launch()
                launched = true
            }
            guard waited < patience else { throw NotRunning() }
            pause(delay)
            waited += delay
            delay = min(delay * 2, 0.25)
        }
    }
}
