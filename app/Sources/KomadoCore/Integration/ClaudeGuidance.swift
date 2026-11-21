// SPDX-License-Identifier: Apache-2.0
import Foundation

/// komado's guidance in ~/.claude/CLAUDE.md (spec 8.3), kept between markers so it can be updated
/// or taken out without touching anything the user wrote (spec 7.7).
public enum ClaudeGuidance {
    public static let begin = "<!-- komado:begin -->"
    public static let end = "<!-- komado:end -->"
    public static let block = """
        \(begin)
        When a design or spec decision is needed, do not decide on your own; use the komado skill to ask a PdM or a designer.
        \(end)
        """

    /// The file with komado's block added at the end, or replacing an earlier one in place.
    public static func adding(to text: String) -> String {
        if let range = markedRange(in: text) { return text.replacingCharacters(in: range, with: block) }
        let separator = text.isEmpty || text.hasSuffix("\n\n") ? "" : text.hasSuffix("\n") ? "\n" : "\n\n"
        return text + separator + block + "\n"
    }

    /// The file without komado's block, and without the blank line it was given.
    public static func removing(from text: String) -> String {
        guard var range = markedRange(in: text) else { return text }
        // The line break after the block goes with it.
        if range.upperBound < text.endIndex, text[range.upperBound] == "\n" {
            range = range.lowerBound..<text.index(after: range.upperBound)
        }
        var result = text.replacingCharacters(in: range, with: "")
        while result.contains("\n\n\n") { result = result.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        return result.hasSuffix("\n\n") ? String(result.dropLast()) : result
    }

    public static func isAdded(in text: String) -> Bool {
        guard let range = markedRange(in: text) else { return false }
        return text[range] == block
    }

    /// From the begin marker to the end marker, inclusive.
    static func markedRange(in text: String) -> Range<String.Index>? {
        guard let start = text.range(of: begin), let finish = text.range(of: end, range: start.upperBound..<text.endIndex) else {
            return nil
        }
        return start.lowerBound..<finish.upperBound
    }

    /// Adds or takes out the block in the CLAUDE.md under `claudeDirectory`, creating the file if needed.
    public static func write(adding: Bool, in claudeDirectory: URL) throws {
        let file = claudeDirectory.appending(path: "CLAUDE.md")
        let current = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        let updated = adding ? self.adding(to: current) : removing(from: current)
        guard updated != current else { return }
        try FileManager.default.createDirectory(at: claudeDirectory, withIntermediateDirectories: true)
        try Data(updated.utf8).write(to: file, options: .atomic)
    }
}
