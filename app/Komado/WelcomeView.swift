// SPDX-License-Identifier: Apache-2.0
import AuthenticationServices
import KomadoCore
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
                Text("You are signed in.").font(.title2)
                if let me = account.me, let handle = me.handle {
                    Text([me.displayName, handle].compactMap { $0 }.joined(separator: " "))
                    Button("Sign out") { Task { await account.signOut() } }
                    DeleteAccountSection(account: account, handle: handle)
                }
            case .unreachable:
                Text("The komado server cannot be reached").font(.title2)
                Button("Try again") { Task { await account.refreshStep() } }
                    .keyboardShortcut(.defaultAction)
            }
            ServerNotice(server: account.serverURL)
            if let problem = account.configProblem {
                Text(problem).foregroundStyle(.orange)
            }
            if account.step != .done, let message = account.errorMessage {
                Text(message).foregroundStyle(.red)
            }
        }
        .padding(24)
        .frame(width: 420)
    }
}

/// Deleting the account, behind typing the ID: it cannot be undone and the ID is never reissued.
private struct DeleteAccountSection: View {
    let account: AccountModel
    let handle: String
    @State private var confirming = false
    @State private var typed = ""

    var body: some View {
        Divider()
        if confirming {
            Text("Deleting your account removes your connections and the questions you sent. Questions sent to you stay with their askers. \(handle) can never be used again.")
                .fixedSize(horizontal: false, vertical: true)
            TextField("Type \(handle) to confirm", text: $typed)
            HStack {
                Button("Cancel") { confirming = false; typed = "" }
                Button("Delete account", role: .destructive) {
                    Task { await account.deleteAccount() }
                }
                .disabled(!AccountDeletion.confirms(typed, handle: handle) || account.isDeletingAccount)
                if account.isDeletingAccount { ProgressView().controlSize(.small) }
            }
            .disabled(account.isDeletingAccount)
            if let message = account.errorMessage {
                Text(message).foregroundStyle(.red)
            }
        } else {
            Button("Delete account…", role: .destructive) { confirming = true }
        }
    }
}

/// Which server the app talks to, and for komado.dev that it is a sample (spec 7.8). Another
/// server can be chosen here; komado connects to it when it is opened again (D-082).
private struct ServerNotice: View {
    let server: URL
    @State private var changing = false
    @State private var address = "https://"
    @State private var checking = false
    @State private var message: String?

    var body: some View {
        Divider()
        HStack {
            Text("Server: \(server.host() ?? server.absoluteString)").font(.caption)
            // A server set by the organization's profile is not the user's to change (D-093).
            if ManagedSettings.current.server == nil {
                Button("Change…") { changing = true }.buttonStyle(.link).font(.caption)
            }
        }
        .sheet(isPresented: $changing) { changeSheet }
        if KomadoConfig.isSampleServer(server) {
            Text("komado.dev is a free sample service. Posts are deleted within 90 days, with no guarantee of availability. For your team, run your own server and connect to it with Change….")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let message {
            Text(message).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var changeSheet: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Change server").font(.headline)
            Text("Your organization's komado server. Data from each server is kept apart.").font(.caption)
            TextField("https://komado.example.com", text: $address)
            if let message {
                Text(message).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Use komado.dev") { Task { await save(KomadoConfig.defaultServer, check: false) } }
                    .disabled(checking)
                Spacer()
                Button("Cancel") { changing = false }.keyboardShortcut(.cancelAction)
                Button("Check and save") {
                    guard let url = URL(string: address.trimmingCharacters(in: .whitespaces)) else {
                        message = ServerDiscovery.describe(.notHTTPS)
                        return
                    }
                    Task { await save(url, check: true) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(checking)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    /// Checks the server is a komado server this app can use, then writes it to config.toml.
    private func save(_ url: URL, check: Bool) async {
        checking = true
        defer { checking = false }
        message = nil
        if check {
            do {
                _ = try await ServerDiscovery.fetch(server: url)
            } catch let failure as ServerDiscovery.Failure {
                message = ServerDiscovery.describe(failure)
                return
            } catch {
                message = ServerDiscovery.describe(.unreachable)
                return
            }
        }
        do {
            try KomadoHome().setServer(url)
            changing = false
            message = String(localized: "Saved. Quit and reopen komado to connect to \(url.host() ?? url.absoluteString).")
        } catch {
            message = String(localized: "~/.komado/config.toml could not be written.")
        }
    }
}
