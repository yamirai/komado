// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore

/// What komado-mcp and komado-hook can ask the app (D-071). Each tool adds its method here.
enum BridgeMethods {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    @MainActor
    static func handle(_ request: BridgeRequest) async -> BridgeResponse {
        switch request.method {
        case "ping":
            // Lets komado-mcp check that the app is running and which version it talks to.
            return BridgeResponse(id: request.id, result: .object(["version": .string(version)]))
        default:
            return BridgeResponse(id: request.id, error: .unknownMethod)
        }
    }
}
