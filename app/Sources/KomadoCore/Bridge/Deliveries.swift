// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// Replies already handed to a session. The server records delivery only for decisions, so the
/// clarification requests a hook has passed on are remembered here.
public protocol DeliveredReplies: Sendable {
    func ids() -> Set<String>
    func insert(_ replyIDs: [String])
}

/// The delivered reply IDs per server and user, newest kept.
public struct DefaultsDeliveredReplies: DeliveredReplies, @unchecked Sendable {
    static let limit = 500
    let defaults: UserDefaults
    let key: String

    public init(server: URL, userID: String, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        key = "deliveredReplies \(server.absoluteString) \(userID)"
    }

    public func ids() -> Set<String> {
        Set(defaults.stringArray(forKey: key) ?? [])
    }

    public func insert(_ replyIDs: [String]) {
        let ids = (defaults.stringArray(forKey: key) ?? []) + replyIDs
        defaults.set(Array(ids.suffix(Self.limit)), forKey: key)
    }
}

/// What a hook hands to the asking session (spec 8.4): the answers and clarification requests for
/// the session's questions that it has not had yet, each marked as handed off as it is taken.
public struct Deliveries: Sendable {
    let client: Client
    let delivered: any DeliveredReplies

    public init(client: Client, delivered: any DeliveredReplies) {
        self.client = client
        self.delivered = delivered
    }

    /// `sessionQuestions` are the user's own questions from the session, as synced.
    public func take(from sessionQuestions: [Question], decision: @Sendable (String) async -> Decision?) async -> String {
        var parts: [String] = []
        var handedOver = delivered.ids()
        for question in sessionQuestions {
            switch question.state {
            case .decided:
                // Recorded on the server first: if another Mac or an earlier hook already handed it
                // over, or the record fails, it is not handed over now.
                guard let answer = await decision(question.id), await markDelivered(question) else { continue }
                parts.append(StatusReport.render(question, decision: answer, replies: []))
            case .clarifying:
                guard case .ok(let ok) = try? await client.questionsGet(path: .init(id: question.id)),
                    let detail = try? ok.body.json
                else { continue }
                let new = detail.replies.filter { $0.kind == .clarification && !handedOver.contains($0.id) }
                guard !new.isEmpty else { continue }
                delivered.insert(new.map(\.id))
                handedOver.formUnion(new.map(\.id))
                parts.append(StatusReport.render(detail.question, decision: nil, replies: new))
            default:
                continue
            }
        }
        return parts.joined(separator: "\n\n")
    }

    private func markDelivered(_ question: Question) async -> Bool {
        if case .ok = try? await client.questionsDelivered(path: .init(id: question.id)) { return true }
        return false
    }
}
