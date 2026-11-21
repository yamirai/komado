// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import SwiftUI

/// Starts the side window: a Claude Code session that watches questions for the user (spec 8.5).
struct SideWindowView: View {
    let model: SideWindowModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Side window").font(.title2)
            Text("A Claude Code session in ~/.komado checks the questions sent to you every ten minutes and sums each up in one line. It can only read; it answers only when you tell it to, and Claude Code asks you first.")
                .fixedSize(horizontal: false, vertical: true)
            Button("Open the side window") { Task { await model.open() } }
                .keyboardShortcut(.defaultAction)
                .disabled(model.isOpening)
            if let message = model.message {
                Text(message).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .padding(24)
        .frame(width: 480)
    }
}
