// SPDX-License-Identifier: Apache-2.0
import AuthenticationServices
import SwiftUI

/// First run: agree to the terms, sign in with Google, then choose an ID and display name.
struct WelcomeView: View {
    @Bindable var account: AccountModel
    @Environment(\.webAuthenticationSession) private var webAuthentication
    @State private var handle = "@"
    @State private var displayName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch account.step {
            case .terms:
                Text("Welcome to komado").font(.title2)
                Text("komado.dev is a free sample service. Posts are deleted within 90 days.")
                Link("Read the terms of use", destination: URL(string: "https://komado.dev/terms")!)
                Button("Agree and continue") { Task { await account.acceptTerms() } }
                    .keyboardShortcut(.defaultAction)
            case .signIn:
                Text("Sign in").font(.title2)
                Button("Sign in with Google") {
                    Task { await account.signIn(with: webAuthentication) }
                }
                .keyboardShortcut(.defaultAction)
            case .setUp:
                Text("Choose your ID").font(.title2)
                Text("Others find you and send you questions by this ID. It cannot be changed later.")
                TextField("ID", text: $handle)
                TextField("Display name", text: $displayName)
                Button("Save") { Task { await account.setUp(handle: handle, displayName: displayName) } }
                    .keyboardShortcut(.defaultAction)
            case .done:
                Text("You are signed in.").font(.title2)
            case .unreachable:
                Text("The komado server cannot be reached").font(.title2)
                Text(account.serverURL.absoluteString)
                Button("Try again") { Task { await account.refreshStep() } }
                    .keyboardShortcut(.defaultAction)
            }
            if let problem = account.configProblem {
                Text(problem).foregroundStyle(.orange)
            }
            if let message = account.errorMessage {
                Text(message).foregroundStyle(.red)
            }
        }
        .padding(24)
        .frame(width: 420)
    }
}
