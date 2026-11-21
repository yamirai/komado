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

    public func contains(_ userID: String) -> Bool { userIDs.contains(userID) }

    public func set(_ userID: String, favorite: Bool) {
        var ids = userIDs
        if favorite { ids.insert(userID) } else { ids.remove(userID) }
        defaults.set(ids.sorted(), forKey: Self.key)
    }
}
