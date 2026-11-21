// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore

/// What komado-mcp and komado-hook can ask the app (D-071). Each tool adds its method here.
@MainActor
struct BridgeMethods {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    let account: AccountModel

    func handle(_ request: BridgeRequest) async -> BridgeResponse {
        do {
            return BridgeResponse(id: request.id, result: try await result(for: request))
        } catch let error as BridgeError {
            return BridgeResponse(id: request.id, error: error)
        } catch let error as QuestionSender.Failure {
            return BridgeResponse(id: request.id, error: BridgeError(code: "refused", message: error.message))
        } catch where KomadoSession.requiresSignIn(error) {
            await account.sessionExpired()
            return BridgeResponse(id: request.id, error: Self.signInFirst)
        } catch {
            return BridgeResponse(id: request.id, error: BridgeError(code: "failed", message: "The komado server could not be reached. Try again later."))
        }
    }

    static let signInFirst = BridgeError(code: "signed_out", message: "Sign in to the komado app first.")

    private func result(for request: BridgeRequest) async throws -> JSONValue {
        switch request.method {
        case "ping":
            // Lets komado-mcp check that the app is running and which version it talks to.
            return .object(["version": .string(Self.version)])
        case "ask":
            guard account.me?.handle != nil else { throw Self.signInFirst }
            guard case .object(let params)? = request.params, let card = params["card"] else { throw BridgeError.badRequest }
            guard case .string(let directory)? = params["directory"], directory.hasPrefix("/") else { throw BridgeError.badRequest }
            var sessionID: String?
            if case .string(let id)? = params["sessionId"] { sessionID = id }
            let id = try await QuestionSender(client: account.session.client).send(
                card: card,
                sessionID: sessionID,
                directory: URL(fileURLWithPath: directory, isDirectory: true)
            )
            // The new question shows under "From you" after the next sync.
            Task { try? await account.sync?.syncNow() }
            return .object(["questionId": .string(id)])
        default:
            throw BridgeError.unknownMethod
        }
    }
}
