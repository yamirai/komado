// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import SwiftUI

/// The Claude Code tab of the Settings window: connecting Claude Code, which shows exactly what is
/// run and written before doing it (D-092).
struct ClaudeCodeSettings: View {
    let integration: IntegrationModel
    /// The change waiting for the user to confirm it after seeing what is written.
    @State private var pending: Change?

    struct Change: Identifiable {
        let item: IntegrationItem
        let on: Bool
        var id: String { "\(item)-\(on)" }
    }

    var body: some View {
        Form {
            connection
        }
        .formStyle(.grouped)
        .sheet(item: $pending) { change in confirmation(change) }
        .onAppear {
            integration.refresh()
            integration.markOffered()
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
                Toggle(isOn: Binding(get: { integration.states[item] == true }, set: { pending = Change(item: item, on: $0) })) {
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

    private func confirmation(_ change: Change) -> some View {
        let preview = integration.preview(change.item, turningOn: change.on)
        return VStack(alignment: .leading, spacing: 10) {
            Text(
                change.on
                    ? String(localized: "Turn on \(change.item.title)?")
                    : String(localized: "Turn off \(change.item.title)?")
            )
            .font(.headline)
            Text(preview.place).font(.caption).textSelection(.enabled)
            ScrollView { Text(preview.content).font(.caption.monospaced()).textSelection(.enabled) }
                .frame(maxHeight: 240)
            HStack {
                Spacer()
                Button("Cancel") { self.pending = nil }.keyboardShortcut(.cancelAction)
                Button(change.on ? String(localized: "Turn on") : String(localized: "Turn off")) {
                    pending = nil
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
