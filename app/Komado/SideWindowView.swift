// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import SwiftUI

/// Starts the side window: a Claude Code session that watches questions for the user (spec 8.5).
struct SideWindowView: View {
    let model: SideWindowModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Side window").font(.title2)
            Text("A Claude Code session in ~/.komado checks the questions sent to you every ten minutes and sums each up in one line. It can only read; it answers only when you tell it to, and Claude Code asks you first.")
                .fixedSize(horizontal: false, vertical: true)
            switch model.state {
            case .notOpened:
                EmptyView()
            case .running(let expires):
                Label("Watching until about \(expires.formatted(date: .abbreviated, time: .shortened)).", systemImage: "eye")
            case .stopped:
                Label("The side window has stopped.", systemImage: "eye.slash").foregroundStyle(.orange)
            }
            HStack {
                Button(model.state == .notOpened ? String(localized: "Open the side window") : String(localized: "Reopen the side window")) {
                    Task { await model.open() }
                }
                if case .running = model.state {
                    Button("Show the session") { openWindow(id: "session", value: SideWindowLauncher.sessionName) }
                }
            }
                .keyboardShortcut(.defaultAction)
                .disabled(model.isOpening)
            ForEach(model.updates, id: \.path) { update in
                Divider()
                Text("You edited ~/.komado/\(update.path), and komado's version has changed:")
                    .fixedSize(horizontal: false, vertical: true)
                ScrollView { Text(update.difference).font(.caption.monospaced()).textSelection(.enabled) }
                    .frame(maxHeight: 160)
                HStack {
                    Button("Keep mine") { model.resolve(update, accept: false) }
                    Button("Use komado's version") { model.resolve(update, accept: true) }
                }
            }
            if let message = model.message {
                Text(message).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .padding(24)
        .frame(width: 480)
        .onAppear { model.refreshFiles() }
        .onChange(of: model.attachRequest) { openWindow(id: "session", value: SideWindowLauncher.sessionName) }
    }
}
