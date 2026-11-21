// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore

/// The Stop and UserPromptSubmit hooks (spec 8.4): they take what the app holds for this session,
/// answers and clarification requests already wrapped as data, and pass it to Claude.
public enum Hook {
    /// What Claude Code sends a hook on standard input.
    struct Input: Decodable {
        let session_id: String
        let hook_event_name: String
        let stop_hook_active: Bool?
    }

    /// The text for standard output; nil means print nothing and let Claude carry on.
    public static func run(input: Data, takeUndelivered: (_ sessionID: String) throws -> String?) -> String? {
        guard let input = try? JSONDecoder().decode(Input.self, from: input) else { return nil }
        switch input.hook_event_name {
        case "Stop":
            // Stopping again while Claude handles the last delivery would never let it finish.
            guard input.stop_hook_active != true else { return nil }
            guard let text = deliveries(for: input.session_id, takeUndelivered) else { return nil }
            return encode(["decision": "block", "reason": text])
        case "UserPromptSubmit":
            guard let text = deliveries(for: input.session_id, takeUndelivered) else { return nil }
            return encode(["hookSpecificOutput": ["hookEventName": "UserPromptSubmit", "additionalContext": text]])
        default:
            return nil
        }
    }

    /// Any failure, including the app not running, means there is nothing to deliver now.
    static func deliveries(for sessionID: String, _ take: (String) throws -> String?) -> String? {
        guard let text = (try? take(sessionID)) ?? nil, !text.isEmpty else { return nil }
        return text
    }

    static func encode(_ object: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// The installed hook: asks the running app and never starts it. With no app the connection
    /// fails at once; a running app gets time to read from the server.
    public static func takeFromApp(sessionID: String) throws -> String? {
        let client = try BridgeClient(socket: KomadoHome().socket, timeout: 15)
        let taken = try client.call("undelivered", params: .object(["sessionId": .string(sessionID)]))
        let handOff = try JSONDecoder().decode(HandOff.self, from: JSONEncoder().encode(taken))
        guard !handOff.text.isEmpty else { return nil }
        // Confirmed before printing: if the confirmation is lost the app hands it over again,
        // which is better than an answer the session never sees.
        _ = try? client.call("delivered", params: taken)
        return handOff.text
    }
}
