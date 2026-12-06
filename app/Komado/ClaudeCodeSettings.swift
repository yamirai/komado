// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import SwiftUI

/// The Claude Code tab of the Settings window: turning the komado plugin on or off, which shows
/// exactly what is run before doing it (D-092).
struct ClaudeCodeSettings: View {
    let integration: IntegrationModel
    /// The change waiting for the user to confirm it after seeing what is run.
    @State private var pending: Change?

    struct Change: Identifiable {
        let on: Bool
        var id: Bool { on }
    }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { integration.isInstalled }, set: { pending = Change(on: $0) })) {
                    Text("komado plugin")
                    Text("Tells Claude when and how to ask a person, lets it ask and check questions, and hands answers to the session that asked.")
                }
                .disabled(integration.isChanging)
                ForEach(integration.problems, id: \.self) { problem in
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Color.textWarning)
                }
                if let message = integration.message {
                    Text(message).foregroundStyle(.secondary).textSelection(.enabled)
                }
            } header: {
                Text("Connect Claude Code")
            }
        }
        .formStyle(.grouped)
        .sheet(item: $pending) { change in confirmation(change) }
        .onAppear {
            integration.refresh()
            integration.markOffered()
        }
    }

    private func confirmation(_ change: Change) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(change.on ? String(localized: "Turn on the komado plugin?") : String(localized: "Turn off the komado plugin?"))
                .font(.headline)
            Text("komado runs these Claude Code commands. Your other settings keep their values.")
                .font(.caption)
            ScrollView { Text(integration.preview(turningOn: change.on)).font(.caption.monospaced()).textSelection(.enabled) }
                .frame(maxHeight: 240)
            HStack {
                Spacer()
                Button("Cancel") { pending = nil }.keyboardShortcut(.cancelAction)
                Button(change.on ? String(localized: "Turn on") : String(localized: "Turn off")) {
                    pending = nil
                    Task { await integration.set(on: change.on) }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }
}
