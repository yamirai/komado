// SPDX-License-Identifier: Apache-2.0
import AuthenticationServices
import KomadoCore
import SwiftUI

/// The first-run window (D-111): agree to the terms, sign in, choose an ID and display name, then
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
            case .terms:
                Text("Welcome to komado").font(.title2)
                Text("komado brings the decisions your teammates' Claude Code needs from you to one place, and hands your answers back to their sessions.")
                    .fixedSize(horizontal: false, vertical: true)
                Link("Read the terms of use", destination: URL(string: "https://komado.dev/terms")!)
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
                Text("Others find you and send you questions by this ID. It cannot be changed later.")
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
                Text(problem).foregroundStyle(.orange)
            }
            if account.step != .done, let message = account.errorMessage {
                Text(message).foregroundStyle(.red)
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
                action: "Set Up…"
            ) { settings.open(.claudeCode) }
            step(
                done: false,
                title: "Connect with someone",
                detail: "Questions go only between people who are connected. Send an invite or a request by ID.",
                action: "Add…"
            ) { settings.open(.connections) }
            step(
                done: false,
                title: "Open the consult session",
                detail: "A Claude Code session that watches the questions for you and helps you decide.",
                action: "Open…"
            ) { settings.open(.claudeCode) }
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
