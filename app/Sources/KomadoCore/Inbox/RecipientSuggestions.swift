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
        let byHandle = Dictionary(connections.map { ($0.handle, $0) }, uniquingKeysWith: { first, _ in first })
        var ranked: [Components.Schemas.UserSummary] = []
        func add(_ person: Components.Schemas.UserSummary?) {
            guard let person, !ranked.contains(where: { $0.userId == person.userId }) else { return }
            ranked.append(person)
        }

        let newestFirst = sent.sorted { $0.createdAt > $1.createdAt }
        if let threadID, let previous = newestFirst.first(where: { $0.threadId == threadID })?.recipient {
            add(byID[previous.userId])
        }
        if let topic, let handle = audience[topic] { add(byHandle[handle]) }
        if let handle = audience["default"] { add(byHandle[handle]) }

        var weight: [String: Double] = [:]
        for question in sent {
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
}

/// The `[audience]` table of a repository's `.komado.toml` (spec 8.2): topic → recipient ID.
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
