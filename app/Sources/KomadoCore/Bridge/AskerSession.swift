// SPDX-License-Identifier: Apache-2.0

/// Claude acts as the asker of a question (cancelling it, adding a supplement) only from the Claude
/// Code session that asked it (D-124). komado-mcp sends the session ID from its own environment, so
/// the model cannot choose it. A question sent from the app has no session, so no session may act
/// on it; the user does that in the app.
public enum AskerSession {
    public enum Action: Sendable {
        /// Cancelling: only the asker's own questions, and only from their session.
        case cancel
        /// Writing to the other party: a supplement when the user asked, bound to the session; a
        /// clarification request when the question was sent to the user, open to every session.
        case reply
    }

    public static let otherSession = BridgeError(
        code: "other_session",
        message: "komado acts on a question the user asked only from the Claude Code session that asked it, and this session is a different one or has no session ID. The user can do this in the komado app."
    )

    /// Throws when this session may not take the action on the question: `BridgeError.notYours`
    /// for cancelling someone else's question, `otherSession` for an asker action from another
    /// session or from a caller or question without one.
    public static func check(_ action: Action, asker: String, questionSession: String?, me: String, caller: String?) throws {
        guard asker == me else {
            if action == .cancel { throw BridgeError.notYours }
            return
        }
        guard let questionSession, let caller, questionSession == caller else { throw otherSession }
    }
}
