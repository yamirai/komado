// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import SwiftUI

/// The komado app: it stays in the menu bar, shows in the Dock only while one of its windows is
/// open (D-109), and opens at login (spec 7.1).
@main
struct KomadoApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuPopover(account: delegate.account, inbox: delegate.inbox, settings: delegate.settings)
        } label: {
            MenuLabel(
                account: delegate.account,
                connections: delegate.connections,
                inbox: delegate.inbox,
                integration: delegate.integration,
                settings: delegate.settings
            )
        }
        .menuBarExtraStyle(.window)

        Window("komado", id: "inbox") {
            InboxView(model: delegate.inbox, account: delegate.account)
        }
        .defaultSize(width: 1100, height: 700)
        .keyboardShortcut("0")
        .commands { KomadoCommands(account: delegate.account, updates: delegate.updates) }

        Window("Welcome to komado", id: "welcome") {
            WelcomeView(account: delegate.account, integration: delegate.integration, settings: delegate.settings)
        }
        .windowResizability(.contentSize)

        Settings {
            SettingsView(
                account: delegate.account,
                connections: delegate.connections,
                integration: delegate.integration,
                navigator: delegate.settings
            )
        }
    }
}

/// The menu bar icon with the number of questions waiting (spec 7.1). It lives as long as the app,
/// so it also opens the window an invite link or a notification asks for.
private struct MenuLabel: View {
    let account: AccountModel
    let connections: ConnectionsModel
    let inbox: InboxModel
    let integration: IntegrationModel
    let settings: SettingsNavigator
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State private var shownRevealRequest = 0

    var body: some View {
        HStack(spacing: 2) {
            // Template images: macOS colors them for the menu bar's appearance.
            Image(account.unansweredCount > 0 ? "MenubarPending" : "MenubarIdle")
            if account.unansweredCount > 0 {
                Text("\(account.unansweredCount)")
            }
        }
        .accessibilityLabel(String(localized: "komado, \(account.unansweredCount) questions waiting"))
        .onChange(of: account.unansweredCount, initial: true) { _, count in DockPresence.setBadge(count) }
        .onChange(of: connections.pendingInvite) { _, invite in
            guard invite != nil else { return }
            settings.open(.connections)
        }
        // `initial`, as the request made at launch can come before this label first appears.
        .onChange(of: inbox.revealRequest, initial: true) { _, request in
            guard request != shownRevealRequest else { return }
            shownRevealRequest = request
            openWindow.inFront(id: "inbox")
        }
        .onChange(of: account.onboardingRequest) { openWindow.inFront(id: "welcome") }
        // The first sign-in on this Mac ends on the first-run window's optional steps.
        .onChange(of: integration.offerRequest) { openWindow.inFront(id: "welcome") }
        // While komado is in the menu bar only it is not a regular, active app, and SwiftUI then
        // opens the Settings window behind other apps or not at all. Becoming one first lets it open
        // in front; DockPresence returns to the menu bar when the window closes.
        .onChange(of: settings.openRequest) {
            NSApplication.shared.setActivationPolicy(.regular)
            NSApplication.shared.activate()
            // On the next turn, once the activation has taken effect.
            Task { @MainActor in openSettings() }
        }
    }
}
