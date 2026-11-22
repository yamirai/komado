// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import SwiftUI

/// Shows exactly what connecting Claude Code runs and writes, then does it when the user agrees (D-092).
struct IntegrationView: View {
    let model: IntegrationModel
    /// The change waiting for the user to confirm it after seeing what is written.
    @State private var pending: (item: IntegrationItem, on: Bool)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Connect Claude Code").font(.title2)
            if model.isInstalled {
                Label("Claude Code is connected.", systemImage: "checkmark.circle")
            } else {
                Text("komado will make these changes. Your other settings keep their values.")
                if model.partsAreManaged {
                    Text("Your organization chose these parts.").foregroundStyle(.secondary)
                }
                if model.connectParts.contains(.plugin) {
                    Text("Install the komado plugin, which holds the komado skill, the MCP server and the hooks, with Claude Code's commands:")
                        .fixedSize(horizontal: false, vertical: true)
                    Text(model.command).font(.caption.monospaced()).textSelection(.enabled)
                }
                if !model.extraParts.isEmpty {
                    Text("Also turn on: \(model.extraParts.map(\.title).formatted(.list(type: .and)))")
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button("Connect") { Task { await model.install() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.isInstalling)
            }
            Divider()
            Text("Each part").font(.headline)
            ForEach(IntegrationItem.allCases, id: \.self) { item in
                Toggle(
                    isOn: Binding(get: { model.states[item] == true }, set: { pending = (item, $0) })
                ) {
                    VStack(alignment: .leading) {
                        Text(item.title)
                        Text(Self.detail(item)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .disabled(model.isChanging)
            }
            ForEach(model.problems, id: \.self) { problem in
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            if let message = model.message {
                Text(message).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .padding(24)
        .frame(width: 560)
        .sheet(isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            if let pending {
                let preview = model.preview(pending.item, turningOn: pending.on)
                VStack(alignment: .leading, spacing: 10) {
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
                            Task { await model.set(change.item, on: change.on) }
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                }
                .padding(20)
                .frame(width: 520)
            }
        }
        .onAppear {
            model.refresh()
            model.markOffered()
        }
    }

    static func detail(_ item: IntegrationItem) -> LocalizedStringKey {
        switch item {
        case .plugin: "Tells Claude when and how to ask a person, lets it ask and check questions, and hands answers to the session that asked."
        case .guidance: "Reminds Claude to use the komado skill for decisions."
        }
    }
}
