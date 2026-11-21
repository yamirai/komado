// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import MCP

/// The stdio MCP server Claude Code runs as `komado-mcp` (spec 8.1). Each tool forwards to the app
/// over the socket.
public enum KomadoMCPServer {
    public static let name = "komado"

    /// What the tools need from where komado-mcp runs.
    public struct Context: Sendable {
        /// The Claude Code session, recorded on questions so answers find their way back.
        public var sessionID: String?
        public var workingDirectory: URL

        public init(sessionID: String?, workingDirectory: URL) {
            self.sessionID = sessionID
            self.workingDirectory = workingDirectory
        }

        public static var current: Context {
            Context(
                sessionID: ProcessInfo.processInfo.environment["CLAUDE_CODE_SESSION_ID"],
                workingDirectory: URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
            )
        }
    }

    public static func make(connection: AppConnection, version: String, context: Context = .current) async -> Server {
        let server = Server(name: name, version: version, capabilities: .init(tools: .init(listChanged: false)))
        await server.withMethodHandler(ListTools.self) { _ in
            .init(tools: tools)
        }
        await server.withMethodHandler(CallTool.self) { params in
            call(params.name, arguments: params.arguments ?? [:], connection: connection, context: context)
        }
        return server
    }

    /// The tools offered to Claude Code.
    static let tools: [Tool] = [ask]

    static let ask = Tool(
        name: "komado_ask",
        description: """
            Send a decision you need from a person to their komado inbox and return the question ID at once; \
            the answer arrives later (check with komado_status). The card is a komado question card: kind \
            (choice, task or open), thread {title, step?}, title, summary, to (the recipient's @ID), urgency \
            (blocking, soon or whenever), and optionally priorDecisions, constraints, options (2 to 4 for choice: \
            id, label, tradeoff, recommended, recommendReason, image, html), explainer, evidence and links. Where \
            an image or HTML goes, give {"path": "<file>"} and komado uploads the file.
            """,
        inputSchema: .object([
            "type": .string("object"),
            "properties": .object([
                "card": .object(["type": .string("object"), "description": .string("The question card")]),
            ]),
            "required": .array([.string("card")]),
        ])
    )

    static func call(_ name: String, arguments: [String: Value], connection: AppConnection, context: Context) -> CallTool.Result {
        do {
            switch name {
            case ask.name:
                guard let card = arguments["card"] else { return failure("The card is missing.") }
                var params: [String: JSONValue] = ["card": JSONValue(card).resolvingPaths(against: context.workingDirectory)]
                if let session = context.sessionID { params["sessionId"] = .string(session) }
                params["directory"] = .string(context.workingDirectory.standardizedFileURL.path)
                let result = try connection.call("ask", params: .object(params))
                guard case .object(let fields) = result, case .string(let id)? = fields["questionId"] else {
                    return failure("komado did not return a question ID.")
                }
                return .init(content: [text("Sent. Question ID: \(id). It waits for an answer; check it with komado_status.")], isError: false)
            default:
                return failure("Unknown tool: \(name)")
            }
        } catch let error as BridgeError {
            return failure(error.message)
        } catch is AppConnection.NotRunning {
            return failure("The komado app is not running and could not be started.")
        } catch {
            return failure("komado could not be reached: \(error)")
        }
    }

    static func failure(_ message: String) -> CallTool.Result {
        .init(content: [text(message)], isError: true)
    }

    static func text(_ string: String) -> Tool.Content {
        .text(text: string, annotations: nil, _meta: nil)
    }
}
