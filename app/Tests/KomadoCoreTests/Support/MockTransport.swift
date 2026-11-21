// SPDX-License-Identifier: Apache-2.0
import Foundation
import HTTPTypes
import OpenAPIRuntime

/// Answers requests from a closure and records them, so tests can check what the app sent.
final class MockTransport: ClientTransport, @unchecked Sendable {
    struct Sent {
        let operationID: String
        let request: HTTPRequest
        let body: Data?
    }

    private let lock = NSLock()
    private var log: [Sent] = []
    let respond: @Sendable (String, Data?) -> (Int, String)

    init(respond: @escaping @Sendable (_ operationID: String, _ body: Data?) -> (status: Int, json: String)) {
        self.respond = respond
    }

    var sent: [Sent] { lock.withLock { log } }

    func send(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let data: Data? = if let body { try await Data(collecting: body, upTo: 1 << 20) } else { nil }
        lock.withLock { log.append(Sent(operationID: operationID, request: request, body: data)) }
        let (status, json) = respond(operationID, data)
        var response = HTTPResponse(status: .init(code: status))
        response.headerFields[.contentType] = status >= 400 ? "application/problem+json" : "application/json"
        return (response, HTTPBody(json))
    }
}
