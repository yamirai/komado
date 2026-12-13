// SPDX-License-Identifier: Apache-2.0
import AppKit

/// Quits komado and opens it again, so a changed server or HTML setting takes effect: both are read
/// once at launch (D-082, spec 7.8).
enum Relaunch {
    /// The new komado opens only after this one has exited, because only one komado can hold the
    /// socket Claude Code reaches it on.
    static func now() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c", #"while /bin/kill -0 "$1" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open "$2""#,
            "relaunch", String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundleURL.path,
        ]
        try process.run()
        NSApplication.shared.terminate(nil)
    }
}
