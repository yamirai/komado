// SPDX-License-Identifier: Apache-2.0
import AuthenticationServices
import KomadoCore
import SwiftUI

/// The first-run window (spec 7.1): agree to the terms, sign in, choose an ID and display name, then
/// the optional steps, each of which also stays in the Settings window.
struct WelcomeView: View {
    @Bindable var account: AccountModel
    let integration: IntegrationModel
    let settings: SettingsNavigator
    @Environment(\.webAuthenticationSession) private var webAuthentication
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var handle = "@"
    @State private var displayName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch account.step {
            case .checking:
                ProgressView()
            case .terms:
                Text("Welcome to komado").font(.title2)
                Text("komado brings the decisions your teammates' Claude Code needs from you to one place, and hands your answers back to their sessions.")
                    .fixedSize(horizontal: false, vertical: true)
                // The privacy policy of komado.dev (section 5) promises to ask for consent to the
                // provision to Cloudflare, Inc. in the United States the first time the user uses the
                // service (D-143). The Japanese translation carries the links to the Japanese pages.
                Text("By choosing “Agree and continue”, you agree to the [terms of use](https://komado.dev/terms/) and the [privacy policy](https://komado.dev/privacy/), and to providing your personal data to Cloudflare, Inc. in the United States when you use komado.dev, the default server.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Agree and continue") { Task { await account.acceptTerms() } }
                    .keyboardShortcut(.defaultAction)
            case .signIn:
                Text("Sign in").font(.title2)
                Button(KomadoConfig.isSampleServer(account.serverURL) ? String(localized: "Sign in with Google") : String(localized: "Sign in")) {
                    Task { await account.signIn(with: webAuthentication) }
                }
                .keyboardShortcut(.defaultAction)
            case .setUp:
                Text("Choose your ID").font(.title2)
                Text("Others see you by this ID and send you questions to it. It cannot be changed later.")
                TextField("ID", text: $handle)
                TextField("Display name", text: $displayName)
                Button("Save") { Task { await account.setUp(handle: handle, displayName: displayName) } }
                    .keyboardShortcut(.defaultAction)
            case .done:
                ready
            case .unreachable:
                Text("The komado server cannot be reached").font(.title2)
                Button("Try again") { Task { await account.refreshStep() } }
                    .keyboardShortcut(.defaultAction)
            }
            if account.step != .done {
                Divider()
                ServerSetting(server: account.serverURL)
            }
            if let problem = account.configProblem {
                Text(problem).foregroundStyle(Color.textWarning)
            }
            if account.step != .done, let message = account.errorMessage {
                Text(message).foregroundStyle(Color.textError)
            }
        }
        .padding(24)
        .frame(width: 440)
    }

    /// The optional steps; each opens the tab of the Settings window where it also lives.
    private var ready: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("komado is ready").font(.title2)
            if let me = account.me {
                Text("Signed in as \([me.displayName, me.handle].compactMap { $0 }.joined(separator: " ")).")
                    .foregroundStyle(.secondary)
            }
            step(
                done: integration.isInstalled,
                title: "Connect Claude Code",
                detail: "Lets Claude ask you and your teammates, and hands answers back to the session that asked.",
                action: "Set Up"
            ) { settings.open(.claudeCode) }
            step(
                done: false,
                title: "Connect with someone",
                detail: "Questions go only between people who are connected. Send them an invite link.",
                action: "Add"
            ) { settings.open(.connections) }
            HStack {
                Spacer()
                Button("Open komado") {
                    openWindow(id: "inbox")
                    dismissWindow(id: "welcome")
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .onAppear { integration.markOffered() }
    }

    private func step(done: Bool, title: LocalizedStringKey, detail: LocalizedStringKey, action: LocalizedStringKey, perform: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done ? Color.accentColor : .secondary)
                .accessibilityLabel(done ? "Done" : "Not done")
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if !done { Button(action, action: perform) }
        }
    }
}
