// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// Why the server did not take an answer, in the words shown to the user (spec 4). Two people can
/// decide the same question at once; the later one is told who was first.
public enum AnswerRefusal: Equatable, Sendable {
    case alreadyDecided(by: String?)
    case cancelled
    case forwarded
    /// The question changed while the user was deciding; they look again and decide.
    case changed
    case other

    init(_ problem: Components.Schemas.Problem?) {
        self.init(code: problem?.code, detail: problem?.detail)
    }

    public init(code: String?, detail: String?) {
        switch code {
        case "already_decided":
            // The server's detail is "@handle has already decided".
            let handle = detail?.split(separator: " ").first.map(String.init).flatMap { $0.hasPrefix("@") ? $0 : nil }
            self = .alreadyDecided(by: handle)
        case "cancelled": self = .cancelled
        case "forwarded": self = .forwarded
        case "version_conflict": self = .changed
        default: self = .other
        }
    }

    public var message: String {
        switch self {
        case .alreadyDecided(let handle?): String(localized: "\(handle) has already decided this question.")
        case .alreadyDecided(nil): String(localized: "This question has already been decided.")
        case .cancelled: String(localized: "The asker cancelled this question.")
        case .forwarded: String(localized: "This question was forwarded to someone else.")
        case .changed: String(localized: "The question changed while you were deciding. Check it and decide again.")
        case .other: String(localized: "Your answer was not accepted.")
        }
    }
}
