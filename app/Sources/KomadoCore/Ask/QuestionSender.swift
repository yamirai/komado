// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// Sends a question card from Claude Code (spec 8.1 `komado_ask`): uploads the files it names,
/// checks the card's shape, and returns the new question's ID without waiting for an answer.
public struct QuestionSender: Sendable {
    /// Why the question was not sent, worded for Claude to fix the card and try again.
    public struct Failure: Error, Equatable {
        public let message: String

        public init(message: String) {
            self.message = message
        }
    }

    let client: Client
    let upload: @Sendable (URL, Data, String) async throws -> Void

    public init(client: Client, upload: @escaping @Sendable (URL, Data, String) async throws -> Void = QuestionSender.put) {
        self.client = client
        self.upload = upload
    }

    /// Files named in the card must be inside `directory`, the session's working directory (D-074).
    public func send(card: JSONValue, sessionID: String?, directory: URL) async throws -> Question {
        // The card's shape is checked before anything is uploaded, so a card to fix leaves no files behind.
        _ = try Self.parse(Self.placeholdingFiles(in: card, key: nil))
        let parsed = try Self.parse(try await replacingFiles(in: card, key: nil, directory: directory))
        let output = try await client.questionsCreate(body: .json(.init(card: parsed, sessionId: sessionID)))
        switch output {
        case .created(let created): return try created.body.json
        case .badRequest(let r): throw Self.refusal(try? r.body.applicationProblemJson, otherwise: "The card was not accepted.")
        case .forbidden(let r): throw Self.refusal(try? r.body.applicationProblemJson, otherwise: "The recipient cannot be asked.")
        case .unprocessableContent(let r): throw Self.refusal(try? r.body.applicationProblemJson, otherwise: "The card was not accepted.")
        case .tooManyRequests(let r): throw Self.refusal(try? r.body.applicationProblemJson, otherwise: "Too many questions; try again later.")
        case .unauthorized: throw KomadoSession.Failure.signedOut
        default: throw Failure(message: "The komado server did not take the question. Try again later.")
        }
    }

    /// Where a card holds a file: explainer, options[].image, options[].html, evidence[].image.
    static let assetKeys: Set<String> = ["explainer", "image", "html"]

    static func parse(_ card: JSONValue) throws -> Components.Schemas.QuestionCard {
        do {
            return try JSONDecoder().decode(Components.Schemas.QuestionCard.self, from: JSONEncoder().encode(card))
        } catch {
            throw Failure(message: "The card does not match the question card format: \(error)")
        }
    }

    /// The card with each named file replaced by a well-formed stand-in reference.
    static func placeholdingFiles(in value: JSONValue, key: String?) -> JSONValue {
        switch value {
        case .object(let fields):
            if let key, assetKeys.contains(key), fields.count == 1, fields["path"]?.stringValue != nil {
                return .object([
                    "id": .string("ast_00000000000000000000000000"), "kind": .string("image"), "mediaType": .string("image/png"),
                    "size": .int(1), "sha256": .string(String(repeating: "0", count: 64)),
                ])
            }
            return .object(Dictionary(uniqueKeysWithValues: fields.map { ($0.key, placeholdingFiles(in: $0.value, key: $0.key)) }))
        case .array(let items):
            return .array(items.map { placeholdingFiles(in: $0, key: key) })
        default:
            return value
        }
    }

    private func replacingFiles(in value: JSONValue, key: String?, directory: URL) async throws -> JSONValue {
        switch value {
        case .object(let fields):
            if let key, Self.assetKeys.contains(key), fields.count == 1, case .string(let path)? = fields["path"] {
                return try await uploadFile(at: path, within: directory)
            }
            var replaced: [String: JSONValue] = [:]
            for (name, field) in fields { replaced[name] = try await replacingFiles(in: field, key: name, directory: directory) }
            return .object(replaced)
        case .array(let items):
            var replaced: [JSONValue] = []
            for item in items { replaced.append(try await replacingFiles(in: item, key: key, directory: directory)) }
            return .array(replaced)
        default:
            return value
        }
    }

    private func uploadFile(at path: String, within directory: URL) async throws -> JSONValue {
        let file: AttachmentFile
        do {
            file = try AttachmentFile(path: path, within: directory)
        } catch let error as AttachmentFile.Failure {
            throw Failure(message: error.message)
        }
        let request: Components.Schemas.CreateAssetRequest
        switch file.kind {
        case .image:
            guard let mediaType = Components.Schemas.ImageAssetFields.MediaTypePayload.Value1Payload(rawValue: file.mediaType)
            else {
                throw Failure(message: "\(path) has an unsupported image format")
            }
            request = .init(value1: .init(kind: .image, mediaType: .init(mediaType), size: Int32(file.data.count), sha256: file.sha256))
        case .html:
            request = .init(value2: .init(kind: .html, mediaType: .textHtml, size: Int32(file.data.count), sha256: file.sha256))
        }
        guard case .created(let created) = try await client.assetsCreate(body: .json(request)),
            let issued = try? created.body.json, let url = URL(string: issued.uploadUrl),
            url.isSecureTransport
        else { throw Failure(message: "The komado server did not accept \(path)") }
        try await upload(url, file.data, file.mediaType)
        return try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(issued.asset))
    }

    static func refusal(_ problem: Components.Schemas.Problem?, otherwise fallback: String) -> Failure {
        let reason = [problem?.title, problem?.detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ": ")
        guard !reason.isEmpty else { return Failure(message: fallback) }
        // Wrapped like text from others: a server the user does not run could put instructions here.
        return Failure(message: fallback + "\n" + KomadoMessage.wrap(ServerText.line(reason), kind: .server, from: "server"))
    }

    /// Uploads through the signed URL, which carries its own authorization.
    @Sendable
    public static func put(_ url: URL, _ data: Data, _ mediaType: String) async throws {
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue(mediaType, forHTTPHeaderField: "Content-Type")
        let (_, response) = try await URLSession.shared.upload(for: request, from: data)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw Failure(message: "The upload was not accepted")
        }
    }
}
