// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// What komado_inbox tells Claude about questions waiting for the user (spec 8.1): every question
/// is written by someone else, so each is wrapped as data (spec 5).
public enum InboxReport {
    /// One line per question, blocking first, as the inbox orders them.
    public static func list(_ waiting: [Question]) -> String {
        guard !waiting.isEmpty else { return "No questions are waiting for you." }
        return waiting.map { question in
            let summary = "\(question.card.urgency.rawValue) · \(question.card.title)\n\(question.card.summary)"
            return "\(ServerText.id(question.id))\n" + KomadoMessage.wrap(summary, kind: .question, from: asker(question))
        }
        .joined(separator: "\n\n")
    }

    /// The whole card of one question, as text.
    public static func detail(_ question: Question) -> String {
        let card = question.card
        var lines = ["Thread: \(card.thread.title)" + (card.thread.step.map { " (\($0))" } ?? ""), "Urgency: \(card.urgency.rawValue)"]
        lines += ["", card.title, card.summary]
        if let prior = card.priorDecisions, !prior.isEmpty { lines += ["", "Decided so far:"] + prior.map { "- \($0)" } }
        if let constraints = card.constraints, !constraints.isEmpty { lines += ["", "Constraints:"] + constraints.map { "- \($0)" } }
        if let options = card.options, !options.isEmpty {
            lines += ["", "Options:"]
            for (index, option) in options.enumerated() {
                var line = "\(OptionKeys.letter(at: index)) [\(option.id)] \(option.label): \(option.tradeoff)"
                if option.recommended == true { line += " (recommended\(option.recommendReason.map { ": \($0)" } ?? ""))" }
                lines.append(line)
            }
        }
        if let evidence = card.evidence, !evidence.isEmpty {
            lines += ["", "Evidence:"] + evidence.enumerated().map { "\($0.offset + 1). \($0.element.title): \($0.element.body)" }
        }
        if let links = card.links, !links.isEmpty {
            lines += ["", "Links:"] + links.map { "- \($0.title): \($0.url)" }
        }
        let header = "\(ServerText.id(question.id)) [\(card.kind.rawValue)] from \(asker(question))"
        return header + "\n" + KomadoMessage.wrap(lines.joined(separator: "\n"), kind: .question, from: asker(question))
    }

    static func asker(_ question: Question) -> String {
        ServerText.handle(question.asker.handle)
    }
}
