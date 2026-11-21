// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Users pinned in the app, kept only on this Mac (glossary: Favorite).
public struct Favorites {
    static let key = "favoriteUserIDs"
    let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var userIDs: Set<String> {
        Set(defaults.stringArray(forKey: Self.key) ?? [])
    }

    public func toggle(_ userID: String) {
        var ids = userIDs
        if ids.remove(userID) == nil { ids.insert(userID) }
        defaults.set(ids.sorted(), forKey: Self.key)
    }
}
