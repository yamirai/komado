// SPDX-License-Identifier: Apache-2.0
import Foundation

extension URL {
    /// Paths compared through symbolic links, since Claude Code may report either form.
    static func samePath(_ a: String, _ b: String) -> Bool {
        URL(fileURLWithPath: a).resolvingSymlinksInPath().path == URL(fileURLWithPath: b).resolvingSymlinksInPath().path
    }
}
