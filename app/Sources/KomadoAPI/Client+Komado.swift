// SPDX-License-Identifier: Apache-2.0
import Foundation
import OpenAPIRuntime
import OpenAPIURLSession

extension Client {
    /// A client for the komado server at `serverURL`, over URLSession.
    public static func komado(serverURL: URL, middlewares: [any ClientMiddleware] = []) -> Client {
        Client(serverURL: serverURL, configuration: .komado, transport: URLSessionTransport(), middlewares: middlewares)
    }
}
