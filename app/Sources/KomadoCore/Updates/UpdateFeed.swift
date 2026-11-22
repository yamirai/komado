// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Where official builds look for updates (spec 7.9, D-098).
public enum UpdateFeed {
    /// Whether this build checks for updates: only an official build, which carries the public half
    /// of komado-ops' signing key. A build from source has none, so it is never replaced by the
    /// official app.
    public static func isConfigured(_ info: [String: Any]) -> Bool {
        guard let key = info["SUPublicEDKey"] as? String, let feed = info["SUFeedURL"] as? String else { return false }
        return !key.trimmingCharacters(in: .whitespaces).isEmpty && URL(string: feed)?.scheme == "https"
    }
}
