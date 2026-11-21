// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// IDs remembered on this Mac, such as replies already handed to a session.
public protocol IDSet: Sendable {
    func ids() -> Set<String>
    func insert(_ ids: [String])
}

/// IDs per name, server and user in the user's defaults, newest kept.
public struct DefaultsIDSet: IDSet, @unchecked Sendable {
    static let limit = 500
    let defaults: UserDefaults
    let key: String

    public init(_ name: String, server: URL, userID: String, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        key = "\(name) \(server.absoluteString) \(userID)"
    }

    public func ids() -> Set<String> {
        Set(defaults.stringArray(forKey: key) ?? [])
    }

    public func insert(_ ids: [String]) {
        let all = (defaults.stringArray(forKey: key) ?? []) + ids
        defaults.set(Array(all.suffix(Self.limit)), forKey: key)
    }
}

/// What a hook takes for its session: the text, and what to record once the hook has it.
public struct HandOff: Codable, Equatable, Sendable {
    public var text: String
    public var questionIDs: [String]
    public var replyIDs: [String]

    public init(text: String = "", questionIDs: [String] = [], replyIDs: [String] = []) {
        self.text = text
        self.questionIDs = questionIDs
        self.replyIDs = replyIDs
    }
}

/// Handing answers and clarification requests to the asking session (spec 8.4). A hook first
/// takes them and then confirms it has them; only then are they recorded as handed off, on the
/// server for answers and here for replies, so a hook that gives up loses nothing.
public actor Deliveries {
    /// How long items taken but not yet confirmed are kept from a second, overlapping hook.
    static let lending: TimeInterval = 30

    let client: Client
    let delivered: any IDSet
    private var lent: [String: Date] = [:]

    public init(client: Client, delivered: any IDSet) {
        self.client = client
        self.delivered = delivered
    }

    /// `sessionQuestions` are the user's own questions from the session, as synced.
    public func take(
        from sessionQuestions: [Question],
        decision: @Sendable (String) async -> Decision?,
        now: Date = Date()
    ) async -> HandOff {
        lent = lent.filter { now.timeIntervalSince($0.value) < Self.lending }
        let handedOver = delivered.ids()
        var handOff = HandOff()
        var parts: [String] = []
        for question in sessionQuestions where lent[question.id] == nil {
            switch question.state {
            case .decided:
                guard let answer = await decision(question.id) else { continue }
                parts.append(StatusReport.render(question, decision: answer, replies: []))
                handOff.questionIDs.append(question.id)
            case .clarifying:
                guard case .ok(let ok) = try? await client.questionsGet(path: .init(id: question.id)),
                    let detail = try? ok.body.json
                else { continue }
                let new = detail.replies.filter {
                    $0.kind == .clarification && !handedOver.contains($0.id) && lent[$0.id] == nil
                }
                guard !new.isEmpty else { continue }
                parts.append(
                    StatusReport.render(detail.question, decision: nil, replies: new)
                        + "\nThe question waits for a supplement. Agree with the engineer on what to add, then write it"
                        + " with komado_reply on \(question.id)."
                )
                handOff.replyIDs += new.map(\.id)
            default:
                continue
            }
        }
        for id in handOff.questionIDs + handOff.replyIDs { lent[id] = now }
        handOff.text = parts.joined(separator: "\n\n")
        return handOff
    }

    /// Records what a hook confirmed it has. An answer another Mac already recorded stays recorded.
    public func confirm(_ handOff: HandOff) async {
        for id in handOff.questionIDs {
            _ = try? await client.questionsDelivered(path: .init(id: id))
            lent[id] = nil
        }
        delivered.insert(handOff.replyIDs)
        for id in handOff.replyIDs { lent[id] = nil }
    }
}
