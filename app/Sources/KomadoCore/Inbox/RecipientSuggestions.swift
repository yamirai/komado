// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import TOMLKit

/// Who to ask, computed on the Mac from what it already knows (spec 8.2): the previous recipient in
/// the thread, the project's audience, frequent recipients, then favorites; connected users only.
public enum RecipientSuggestions {
    /// Older questions count half as much every this many days.
    static let halfLife: TimeInterval = 30 * 24 * 60 * 60

    public static func rank(
        threadID: String?,
        topic: String?,
        audience: [String: String],
        sent: [Question],
        favorites: Set<String>,
        connections: [Components.Schemas.UserSummary],
        now: Date
    ) -> [Components.Schemas.UserSummary] {
        let byID = Dictionary(connections.map { ($0.userId, $0) }, uniquingKeysWith: { first, _ in first })
        let byHandle = Dictionary(connections.map { (normalized($0.handle), $0) }, uniquingKeysWith: { first, _ in first })
        var ranked: [Components.Schemas.UserSummary] = []
        var seen = Set<String>()
        func add(_ person: Components.Schemas.UserSummary?) {
            guard let person, seen.insert(person.userId).inserted else { return }
            ranked.append(person)
        }

        let newestFirst = sent.sorted { $0.createdAt > $1.createdAt }
        if let threadID, let previous = newestFirst.first(where: { $0.threadId == threadID })?.recipient {
            add(byID[previous.userId])
        }
        if let topic, let handle = audience[topic] { add(byHandle[normalized(handle)]) }
        if let handle = audience["default"] { add(byHandle[normalized(handle)]) }

        var weight: [String: Double] = [:]
        // A cancelled question is one the user moved away from, so it does not count.
        for question in sent where question.state.known != .cancelled {
            guard let recipient = question.recipient?.userId else { continue }
            let age = max(0, now.timeIntervalSince(question.createdAt))
            weight[recipient, default: 0] += pow(0.5, age / halfLife)
        }
        for id in weight.sorted(by: { $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key) }).map(\.key) {
            add(byID[id])
        }
        for id in favorites.sorted() { add(byID[id]) }
        return ranked
    }

    /// An ID as written in .komado.toml, with or without "@", in any case.
    static func normalized(_ handle: String) -> String {
        let lower = handle.trimmingCharacters(in: .whitespaces).lowercased()
        return lower.hasPrefix("@") ? lower : "@" + lower
    }
}

/// The `[audience]` table of a repository's `.komado.toml` (spec 8.2): topic → the recipient's ID
/// as people write it, such as "@sato".
public enum ProjectAudience {
    public static func parse(_ text: String) -> [String: String] {
        guard let audience = (try? TOMLTable(string: text))?["audience"]?.table else { return [:] }
        var result: [String: String] = [:]
        for (topic, value) in audience {
            if let handle = value.string { result[topic] = handle }
        }
        return result
    }

    /// The nearest `.komado.toml` from `directory` up to the repository root (the folder with .git).
    public static func load(from directory: URL) -> [String: String] {
        var folder = directory.standardizedFileURL
        while true {
            let file = folder.appending(path: ".komado.toml")
            if let text = try? String(contentsOf: file, encoding: .utf8) { return parse(text) }
            let isRoot = FileManager.default.fileExists(atPath: folder.appending(path: ".git").path)
            let parent = folder.deletingLastPathComponent()
            if isRoot || parent.path == folder.path { return [:] }
            folder = parent
        }
    }
}
