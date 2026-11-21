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

    /// The file without komado's block, and without the line break and blank line `adding` gave it.
    public static func removing(from text: String) -> String {
        guard var range = markedRange(in: text) else { return text }
        if range.upperBound < text.endIndex, text[range.upperBound] == "\n" {
            range = range.lowerBound..<text.index(after: range.upperBound)
        }
        let before = text[..<range.lowerBound]
        let after = text[range.upperBound...]
        if before.hasSuffix("\n\n"), after.isEmpty || after.hasPrefix("\n") {
            range = text.index(before: range.lowerBound)..<range.upperBound
        }
        return text.replacingCharacters(in: range, with: "")
    }

    /// Whether a komado block is there, current or from an earlier komado.
    public static func isPresent(in text: String) -> Bool { markedRange(in: text) != nil }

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

    /// Adds or takes out the block in the CLAUDE.md under `claudeDirectory`, creating the file if
    /// needed; a symbolic link is followed so a CLAUDE.md kept in a dotfiles repository stays one.
    public static func write(adding: Bool, in claudeDirectory: URL) throws {
        let file = claudeDirectory.appending(path: "CLAUDE.md")
        let target = file.resolvingSymlinksInPath()
        let current = try ClaudeIntegration.readExisting(target, shownAs: file).map { data in
            guard let text = String(data: data, encoding: .utf8) else {
                throw ClaudeIntegration.Failure(message: String(localized: "\(file.path) is not UTF-8 text, so it was left as it is."))
            }
            return text
        } ?? ""
        let updated = adding ? self.adding(to: current) : removing(from: current)
        guard updated != current else { return }
        try ClaudeIntegration.replace(target, with: Data(updated.utf8), newMode: 0o644)
    }
}
