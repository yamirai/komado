// SPDX-License-Identifier: Apache-2.0
import SwiftUI

/// Shows exactly what connecting Claude Code writes, then writes it when the user agrees (D-075).
struct IntegrationView: View {
    let model: IntegrationModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Connect Claude Code").font(.title2)
            if model.isInstalled {
                Label("Claude Code is connected.", systemImage: "checkmark.circle")
            } else {
                Text("komado will make these changes. Your other settings keep their values; the file is reformatted.")
                Text("1. Add this entry under the Stop and UserPromptSubmit hooks in \(model.settingsPath) (the current file is kept as settings.json.komado-backup):")
                    .fixedSize(horizontal: false, vertical: true)
                ScrollView { Text(model.preview).font(.caption.monospaced()).textSelection(.enabled) }
                    .frame(maxHeight: 120)
                Text("2. Register the MCP server:")
                Text(model.command).font(.caption.monospaced()).textSelection(.enabled)
                Button("Connect") { Task { await model.install() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.isInstalling)
            }
            if let message = model.message {
                Text(message).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .padding(24)
        .frame(width: 560)
        .onAppear {
            model.refresh()
            model.markOffered()
        }
    }
}
