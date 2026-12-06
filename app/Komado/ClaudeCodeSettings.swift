// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import SwiftUI

/// The Claude Code tab of the Settings window: connecting Claude Code, which shows exactly what is
/// run and written before doing it (D-092), and the consult session (spec 8.5).
struct ClaudeCodeSettings: View {
    let integration: IntegrationModel
    let consultSession: ConsultSessionModel
    /// The change waiting for the user to confirm it after seeing what is written.
    @State private var pending: (item: IntegrationItem, on: Bool)?
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Form {
            connection
            consult
        }
        .formStyle(.grouped)
        .sheet(isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            if let pending { confirmation(pending) }
        }
        .onAppear {
            integration.refresh()
            integration.markOffered()
            consultSession.refreshFiles()
        }
    }

    private var connection: some View {
        Section {
            if integration.isInstalled {
                Label("Claude Code is connected.", systemImage: "checkmark.circle")
            } else {
                Text("komado will make these changes. Your other settings keep their values.")
                if integration.partsAreManaged {
                    Text("Your organization chose these parts.").foregroundStyle(.secondary)
                }
                if integration.connectParts.contains(.plugin) {
                    Text("Install the komado plugin, which holds the komado skill, the MCP server and the hooks, with Claude Code's commands:")
                        .fixedSize(horizontal: false, vertical: true)
                    Text(integration.command).font(.caption.monospaced()).textSelection(.enabled)
                }
                if !integration.extraParts.isEmpty {
                    Text("Also turn on: \(integration.extraParts.map(\.title).formatted(.list(type: .and)))")
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Spacer()
                    Button("Connect") { Task { await integration.install() } }
                        .keyboardShortcut(.defaultAction)
                        .disabled(integration.isInstalling)
                }
            }
            ForEach(IntegrationItem.allCases, id: \.self) { item in
                Toggle(isOn: Binding(get: { integration.states[item] == true }, set: { pending = (item, $0) })) {
                    Text(item.title)
                    Text(Self.detail(item))
                }
                .disabled(integration.isChanging)
            }
            ForEach(integration.problems, id: \.self) { problem in
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            if let message = integration.message {
                Text(message).foregroundStyle(.secondary).textSelection(.enabled)
            }
        } header: {
            Text("Connect Claude Code")
        }
    }

    private var consult: some View {
        Section {
            Text("A Claude Code session in ~/.komado checks the questions sent to you every ten minutes and sums each up in one line. It can only read; it answers only when you tell it to, and Claude Code asks you first.")
                .fixedSize(horizontal: false, vertical: true)
            switch consultSession.state {
            case .notOpened:
                EmptyView()
            case .running(let expires):
                Label("Watching until about \(expires.formatted(date: .abbreviated, time: .shortened)).", systemImage: "eye")
            case .stopped:
                Label("The consult session has stopped.", systemImage: "eye.slash").foregroundStyle(.orange)
            }
            HStack {
                if case .running = consultSession.state {
                    Button("Show the session") { openWindow(id: "session", value: ConsultSessionLauncher.sessionName) }
                }
                Spacer()
                Button(
                    consultSession.state == .notOpened
                        ? String(localized: "Open the consult session")
                        : String(localized: "Reopen the consult session")
                ) {
                    Task { await consultSession.open() }
                }
                .disabled(consultSession.isOpening)
            }
            ForEach(consultSession.updates, id: \.path) { update in
                Text("You edited ~/.komado/\(update.path), and komado's version has changed:")
                    .fixedSize(horizontal: false, vertical: true)
                ScrollView { Text(update.difference).font(.caption.monospaced()).textSelection(.enabled) }
                    .frame(maxHeight: 160)
                HStack {
                    Spacer()
                    Button("Keep mine") { consultSession.resolve(update, accept: false) }
                    Button("Use komado's version") { consultSession.resolve(update, accept: true) }
                }
            }
            if let message = consultSession.message {
                Text(message).foregroundStyle(.secondary).textSelection(.enabled)
            }
        } header: {
            Text("Consult session")
        }
    }

    private func confirmation(_ pending: (item: IntegrationItem, on: Bool)) -> some View {
        let preview = integration.preview(pending.item, turningOn: pending.on)
        return VStack(alignment: .leading, spacing: 10) {
            Text(
                pending.on
                    ? String(localized: "Turn on \(pending.item.title)?")
                    : String(localized: "Turn off \(pending.item.title)?")
            )
            .font(.headline)
            Text(preview.place).font(.caption).textSelection(.enabled)
            ScrollView { Text(preview.content).font(.caption.monospaced()).textSelection(.enabled) }
                .frame(maxHeight: 240)
            HStack {
                Spacer()
                Button("Cancel") { self.pending = nil }.keyboardShortcut(.cancelAction)
                Button(pending.on ? String(localized: "Turn on") : String(localized: "Turn off")) {
                    let change = pending
                    self.pending = nil
                    Task { await integration.set(change.item, on: change.on) }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    static func detail(_ item: IntegrationItem) -> LocalizedStringKey {
        switch item {
        case .plugin: "Tells Claude when and how to ask a person, lets it ask and check questions, and hands answers to the session that asked."
        case .guidance: "Reminds Claude to use the komado skill for decisions."
        }
    }
}
