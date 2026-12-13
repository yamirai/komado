// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// Why the server did not take an answer, in the words shown to the user (spec 4). Two people can
/// decide the same question at once; the later one is told who was first.
public enum AnswerRefusal: Equatable, Sendable {
    case alreadyDecided(by: String?)
    case cancelled
    /// The question changed while the user was deciding; they look again and decide.
    case changed
    case other

    init(_ problem: Components.Schemas.Problem?) {
        self.init(code: problem?.code.known, detail: problem?.detail)
    }

    public init(code: Components.Schemas.ProblemCode.Known?, detail: String?) {
        switch code {
        case .alreadyDecided:
            // The server's detail is "@handle has already decided".
            let handle = detail?.split(separator: " ").first.map(String.init).flatMap { ProfileSetup.isValidHandle($0) ? $0 : nil }
            self = .alreadyDecided(by: handle)
        case .cancelled: self = .cancelled
        case .versionConflict: self = .changed
        default: self = .other
        }
    }

    public var message: String {
        switch self {
        case .alreadyDecided(let handle?): String(localized: "\(handle) has already decided this question.")
        case .alreadyDecided(nil): String(localized: "This question has already been decided.")
        case .cancelled: String(localized: "The asker cancelled this question.")
        case .changed: String(localized: "The question changed while you were deciding. Check it and decide again.")
        case .other: String(localized: "Your answer was not accepted.")
        }
    }

    /// The refusal as Claude is told it: fixed English, since Claude reads it as komado's own words.
    public var messageForClaude: String {
        switch self {
        case .alreadyDecided(let handle?): "\(handle) has already decided this question."
        case .alreadyDecided(nil): "This question has already been decided."
        case .cancelled: "The asker cancelled this question."
        case .changed: "The question changed while the user was deciding; they need to check it and decide again."
        case .other: "The server did not accept the answer."
        }
    }

    /// The same refusal, told to the asker whose cancel did not go through.
    public var cancelMessage: String {
        switch self {
        case .alreadyDecided(let handle?): String(localized: "\(handle) has already decided, so it can no longer be cancelled.")
        case .alreadyDecided(nil): String(localized: "It has already been decided, so it can no longer be cancelled.")
        case .cancelled: String(localized: "This question is already cancelled.")
        case .changed: String(localized: "The question changed. Check it and try again.")
        case .other: String(localized: "The question could not be cancelled.")
        }
    }

    /// The refusal of a cancel as Claude is told it, in fixed English.
    public var cancelMessageForClaude: String {
        switch self {
        case .alreadyDecided(let handle?): "\(handle) has already decided, so it can no longer be cancelled."
        case .alreadyDecided(nil): "It has already been decided, so it can no longer be cancelled."
        case .cancelled: "This question is already cancelled."
        case .changed: "The question changed; check it and try again."
        case .other: "The server did not cancel the question."
        }
    }
}
