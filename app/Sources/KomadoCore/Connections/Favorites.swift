// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Users pinned in the app, kept only on this Mac (glossary: Favorite), apart for each server and
/// user, so whoever signs in next on this Mac does not see them.
public struct Favorites {
    let key: String
    let defaults: UserDefaults

    public init(server: URL, userID: String, defaults: UserDefaults = .standard) {
        key = "favoriteUserIDs \(server.absoluteString) \(userID)"
        self.defaults = defaults
    }

    public var userIDs: Set<String> {
        Set(defaults.stringArray(forKey: key) ?? [])
    }

    public func toggle(_ userID: String) {
        var ids = userIDs
        if ids.remove(userID) == nil { ids.insert(userID) }
        defaults.set(ids.sorted(), forKey: key)
    }
}
