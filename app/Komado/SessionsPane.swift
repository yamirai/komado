// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import SwiftUI

/// Claude Code's sessions and what each is doing; a background one opens in the app (spec 7.6).
struct SessionsView: View {
    let model: SessionsModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let problem = model.problem {
                Text(problem).foregroundStyle(.secondary)
            }
            List(model.sessions) { session in
                HStack {
                    VStack(alignment: .leading) {
                        Text(session.name ?? session.sessionID ?? session.attachID ?? "").lineLimit(1)
                        Text(session.directory ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text(Self.label(session.activity)).font(.caption).foregroundStyle(.secondary)
                    if session.canOpen, let attachID = session.attachID {
                        Button("Open") { openWindow(id: "session", value: attachID) }
                    }
                }
            }
            .overlay {
                if model.sessions.isEmpty, model.problem == nil {
                    ContentUnavailableView("No Claude Code sessions", systemImage: "terminal")
                }
            }
        }
        .padding(12)
        .frame(minWidth: 520, minHeight: 300)
        .task { await model.watch() }
    }

    static func label(_ activity: ClaudeSession.Activity) -> String {
        switch activity {
        case .working: String(localized: "Working")
        case .waitingForInput: String(localized: "Waiting for input")
        case .waitingForConfirmation: String(localized: "Waiting for confirmation")
        case .other(let state): state.isEmpty ? String(localized: "Unknown") : state
        }
    }
}
