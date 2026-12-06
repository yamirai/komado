// SPDX-License-Identifier: Apache-2.0

/// Claude acts as the asker of a question (cancelling it, adding a supplement) only from the Claude
/// Code session that asked it (D-124). komado-mcp sends the session ID from its own environment, so
/// the model cannot choose it. A question sent from the app has no session, so no session may act
/// on it; the user does that in the app.
public enum AskerSession {
    public static let otherSession = BridgeError(
        code: "other_session",
        message: "This Claude Code session did not ask this question. Only the session that asked it can cancel it or add to it; the user can do that in the komado app."
    )

    public static func check(questionSession: String?, caller: String?) throws {
        guard let questionSession, let caller, questionSession == caller else { throw otherSession }
    }
}
