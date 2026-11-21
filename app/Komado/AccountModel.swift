// SPDX-License-Identifier: Apache-2.0
import AuthenticationServices
import Foundation
import KomadoAPI
import KomadoCore
import OpenAPIURLSession
import SwiftUI

/// The signed-in state that the welcome window shows and changes.
@MainActor
@Observable
final class AccountModel {
    enum Step { case terms, signIn, setUp, done }

    let serverURL: URL
    private(set) var step: Step = .terms
    var errorMessage: String?
    let session: KomadoSession
    /// What the app knows from the server; kept in memory until the encrypted cache is settled (D-069).
    let store = MemoryLocalStore()
    private(set) var sync: SyncEngine?
    private let consent = TermsConsent()

    /// The Google client ID comes from the build (KOMADO_GOOGLE_CLIENT_ID), set by komado-ops.
    let googleClientID = Bundle.main.object(forInfoDictionaryKey: "KomadoGoogleClientID") as? String ?? ""

    init(serverURL: URL) {
        self.serverURL = serverURL
        session = KomadoSession(
            serverURL: serverURL,
            transport: URLSessionTransport(),
            store: KeychainTokenStore(server: serverURL)
        )
        Task { await refreshStep() }
    }

    func refreshStep() async {
        if !consent.isAccepted { step = .terms; return }
        guard await session.isSignedIn else { step = .signIn; return }
        do {
            let me = try await session.client.meOpsGet().ok.body.json
            step = me.handle == nil ? .setUp : .done
            if step == .done { await startSync() }
        } catch {
            step = KomadoSession.requiresSignIn(error) ? .signIn : .setUp
        }
    }

    func acceptTerms() async {
        consent.accept()
        await refreshStep()
    }

    func signIn(with webAuthentication: WebAuthenticationSession) async {
        errorMessage = nil
        guard !googleClientID.isEmpty else {
            errorMessage = String(localized: "This build has no Google sign-in configured.")
            return
        }
        // A Google native-app client redirects to its reversed client ID.
        let scheme = googleClientID.split(separator: ".").reversed().joined(separator: ".")
        let authorization = OIDCAuthorization(
            configuration: .google(clientID: googleClientID, redirectURI: URL(string: "\(scheme):/oauth2redirect")!)
        )
        do {
            let callback = try await webAuthentication.authenticate(
                using: authorization.authorizationURL,
                callbackURLScheme: scheme
            )
            let code = try authorization.code(fromCallback: callback)
            let (data, _) = try await URLSession.shared.data(for: authorization.tokenRequest(code: code))
            try await session.signIn(idToken: OIDCAuthorization.idToken(fromTokenResponse: data))
            await refreshStep()
        } catch {
            errorMessage = String(localized: "Sign-in did not complete. Try again.")
        }
    }

    func setUp(handle: String, displayName: String) async {
        errorMessage = nil
        do {
            _ = try await ProfileSetup.setUp(client: session.client, handle: handle, displayName: displayName)
            await refreshStep()
        } catch ProfileSetup.Failure.handleTaken {
            errorMessage = String(localized: "This ID is already in use.")
        } catch ProfileSetup.Failure.invalidHandle {
            errorMessage = String(localized: "Use @ and 3 to 30 lowercase letters, digits or _.")
        } catch ProfileSetup.Failure.invalidDisplayName {
            errorMessage = String(localized: "Enter a display name of up to 50 characters.")
        } catch {
            errorMessage = String(localized: "The ID could not be saved. Try again.")
        }
    }

    private func startSync() async {
        guard sync == nil else { return }
        let engine = SyncEngine(
            session: session,
            store: store,
            isForeground: { await MainActor.run { NSApplication.shared.isActive } }
        )
        sync = engine
        await engine.start()
    }
}
