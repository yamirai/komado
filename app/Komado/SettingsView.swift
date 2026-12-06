// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import SwiftUI

/// The tabs of the Settings window (D-111).
enum SettingsTab: Hashable {
    case general, account, connections, claudeCode, advanced
}

/// Which tab the Settings window shows, so an invite link or a notice can open the right one.
@MainActor
@Observable
final class SettingsNavigator {
    var tab: SettingsTab = .general
    /// Changes when something asks for the Settings window to come forward.
    private(set) var openRequest = 0

    func open(_ tab: SettingsTab) {
        self.tab = tab
        openRequest += 1
    }
}

/// The Settings window, opened with ⌘, (D-111).
struct SettingsView: View {
    let account: AccountModel
    let connections: ConnectionsModel
    let integration: IntegrationModel
    let consultSession: ConsultSessionModel
    @Bindable var navigator: SettingsNavigator
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        TabView(selection: $navigator.tab) {
            GeneralSettings(account: account)
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(SettingsTab.general)
            AccountSettings(account: account) { openWindow(id: "welcome") }
                .tabItem { Label("Account", systemImage: "person.crop.circle") }
                .tag(SettingsTab.account)
            ConnectionsSettings(model: connections)
                .tabItem { Label("Connections", systemImage: "person.2") }
                .tag(SettingsTab.connections)
            ClaudeCodeSettings(integration: integration, consultSession: consultSession)
                .tabItem { Label("Claude Code", systemImage: "terminal") }
                .tag(SettingsTab.claudeCode)
            AdvancedSettings(account: account)
                .tabItem { Label("Advanced", systemImage: "slider.horizontal.3") }
                .tag(SettingsTab.advanced)
        }
        .frame(width: 560)
        .frame(minHeight: 420)
    }
}

private struct GeneralSettings: View {
    let account: AccountModel
    @State private var opensAtLogin = LaunchAtLogin().isEnabled
    @State private var loginItemProblem: String?

    var body: some View {
        Form {
            Section {
                Toggle("Open komado at login", isOn: Binding(get: { opensAtLogin }, set: { setOpensAtLogin($0) }))
                if let loginItemProblem {
                    Text(loginItemProblem).font(.caption).foregroundStyle(.red)
                }
            }
            Section {
                if let me = account.me {
                    Toggle(isOn: Binding(get: { me.away }, set: { away in Task { await account.setAway(away) } })) {
                        Text("Away")
                        Text("Stops notifications on this Mac and tells askers that you are away.")
                    }
                    if let error = account.awayError {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                }
                LabeledContent("Notifications") {
                    Button("Open System Settings…") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func setOpensAtLogin(_ on: Bool) {
        do {
            try LaunchAtLogin().set(on)
            opensAtLogin = on
            loginItemProblem = nil
        } catch {
            loginItemProblem = String(localized: "This could not be changed. Change it in System Settings > General > Login Items.")
        }
    }
}

private struct AccountSettings: View {
    let account: AccountModel
    let signIn: () -> Void
    @State private var displayName = ""

    var body: some View {
        Form {
            if let me = account.me, let handle = me.handle {
                Section {
                    LabeledContent("ID") {
                        Text(handle).textSelection(.enabled)
                    }
                    HStack {
                        TextField("Display name", text: $displayName)
                            .onSubmit(saveDisplayName)
                        if displayName != (me.displayName ?? "") {
                            Button("Save", action: saveDisplayName)
                        }
                    }
                    Toggle(isOn: Binding(get: { me.discoverable }, set: { on in Task { await account.updateProfile(discoverable: on) } })) {
                        Text("Let people find you by your ID")
                        Text("When this is off, people can connect with you only through an invite you give them.")
                    }
                    if let error = account.profileError {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                }
                Section {
                    LabeledContent("Your data") {
                        Button("Export…") { Task { await DataExportPanel.run(account) } }
                    }
                    LabeledContent("This Mac") {
                        Button("Sign out") { Task { await account.signOut() } }
                    }
                }
                Section {
                    DeleteAccountSection(account: account, handle: handle)
                }
            } else {
                Section {
                    Text("You are not signed in.")
                    Button("Sign in…", action: signIn)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { displayName = account.me?.displayName ?? "" }
        .onChange(of: account.me?.displayName) { _, name in displayName = name ?? "" }
    }

    private func saveDisplayName() {
        let name = displayName.trimmingCharacters(in: .whitespaces)
        guard ProfileSetup.isValidDisplayName(name) else {
            displayName = account.me?.displayName ?? ""
            return
        }
        Task { await account.updateProfile(displayName: name) }
    }
}

/// Deleting the account, behind typing the ID: it cannot be undone and the ID is never reissued.
private struct DeleteAccountSection: View {
    let account: AccountModel
    let handle: String
    @State private var confirming = false
    @State private var typed = ""

    var body: some View {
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
            LabeledContent("Account") {
                Button("Delete account…", role: .destructive) { confirming = true }
            }
        }
    }
}

private struct AdvancedSettings: View {
    let account: AccountModel

    private enum Network: Hashable { case any, allowlist, none }

    @State private var network: Network = .any
    @State private var domains = ""
    @State private var saved: HTMLNetwork?
    @State private var message: String?

    var body: some View {
        Form {
            if let problem = account.configProblem {
                Section {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            }
            Section("Server") {
                ServerSetting(server: account.serverURL)
            }
            Section {
                Picker("Network for one-pager HTML", selection: $network) {
                    Text("Allowed").tag(Network.any)
                    Text("Only these domains").tag(Network.allowlist)
                    Text("Blocked").tag(Network.none)
                }
                .pickerStyle(.radioGroup)
                if network == .allowlist {
                    TextField("Domains, separated by commas", text: $domains)
                }
                if ManagedSettings.current.htmlNetwork != nil {
                    Text("Your organization also limits this; the stricter of the two applies.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    if let message {
                        Text(message).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button("Save", action: saveNetwork).disabled(chosen == nil || chosen == saved)
                }
            } header: {
                Text("One-pager HTML")
            } footer: {
                Text("What the pages and samples that askers' Claude makes may reach on the network.")
            }
            Section("Files") {
                LabeledContent("Settings file") {
                    Button("Open config.toml") { NSWorkspace.shared.open(KomadoHome().configFile) }
                }
                LabeledContent("komado's folder") {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([KomadoHome().root]) }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: load)
    }

    /// The choice on screen, or nil while the domains are not all valid.
    private var chosen: HTMLNetwork? {
        switch network {
        case .any: return .any
        case .none: return HTMLNetwork.none
        case .allowlist:
            let list = domains.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
            guard !list.isEmpty, list.allSatisfy(HTMLNetworkRules.isValidDomain) else { return nil }
            return .allowlist(list)
        }
    }

    /// Shows what config.toml says, not what the organization's profile makes of it.
    private func load() {
        let current = (try? KomadoHome().loadConfig().htmlNetwork) ?? account.htmlNetwork
        saved = current
        switch current {
        case .any: network = .any
        case .none: network = .none
        case .allowlist(let list):
            network = .allowlist
            domains = list.joined(separator: ", ")
        }
    }

    private func saveNetwork() {
        guard let chosen else { return }
        do {
            try KomadoHome().setHTMLNetwork(chosen)
            saved = chosen
            message = String(localized: "Saved. It applies when komado is opened again.")
        } catch {
            message = String(localized: "~/.komado/config.toml could not be written.")
        }
    }
}

/// Which server the app talks to, and for komado.dev that it is a sample (spec 7.8). Another
/// server can be chosen here; komado connects to it when it is opened again (D-082).
struct ServerSetting: View {
    let server: URL
    @State private var changing = false
    @State private var address = "https://"
    @State private var checking = false
    @State private var message: String?

    var body: some View {
        LabeledContent("Server") {
            HStack {
                Text(server.host() ?? server.absoluteString).textSelection(.enabled)
                // A server set by the organization's profile is not the user's to change (D-093).
                if ManagedSettings.current.server == nil {
                    Button("Change…") { changing = true }
                } else {
                    Image(systemName: "lock.fill").foregroundStyle(.secondary)
                        .help("Set by your organization")
                        .accessibilityLabel("Set by your organization")
                }
            }
        }
        .sheet(isPresented: $changing) { changeSheet }
        if KomadoConfig.isSampleServer(server) {
            Text("komado.dev is a free sample service. Posts are deleted within 90 days, with no guarantee of availability. For your team, run your own server and connect to it with Change….")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let message, !changing {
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
