// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore

/// Where the cache key is kept: the Keychain in the app, memory in tests.
public protocol CacheKeyItem: Sendable {
    func read() throws -> Data?
    func write(_ data: Data) throws
    func delete() throws
}

extension KeychainItem: CacheKeyItem {}

/// Opens and removes the cache file with its key, which is kept in the Keychain (spec 7.1).
public enum LocalCache {
    public static func keyItem(for file: URL) -> KeychainItem {
        KeychainItem(service: "dev.komado.app.cache-key", account: file.path)
    }

    /// Opens the cache for `server` and `userID`. A cache the key cannot open (a lost key, a damaged
    /// file) is replaced, since everything in it comes from the server again.
    public static func open(
        file: URL,
        server: URL,
        userID: String,
        keyItem: any CacheKeyItem
    ) throws -> SQLCipherLocalStore {
        let key: Data
        if let stored = try keyItem.read() {
            key = stored
        } else {
            key = Data((0..<32).map { _ in UInt8.random(in: .min ... .max) })
            removeFiles(file)
            try keyItem.write(key)
        }
        do {
            return try SQLCipherLocalStore(file: file, key: key, server: server, userID: userID)
        } catch {
            removeFiles(file)
            return try SQLCipherLocalStore(file: file, key: key, server: server, userID: userID)
        }
    }

    /// Deletes the cache and its key, as at sign-out.
    public static func remove(file: URL, keyItem: any CacheKeyItem) throws {
        removeFiles(file)
        try keyItem.delete()
    }

    private static func removeFiles(_ file: URL) {
        for suffix in ["", "-journal", "-wal", "-shm"] {
            try? FileManager.default.removeItem(atPath: file.path + suffix)
        }
    }
}
