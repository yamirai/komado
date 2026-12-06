// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import SwiftUI

/// Claude Code's sessions in the main window's sidebar, with what each is doing (spec 7.6).
struct SessionList: View {
    let model: SessionsModel
    @Binding var selection: String?

    var body: some View {
        List(Self.sorted(model.sessions), selection: $selection) { session in
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    if session.name == ConsultSessionLauncher.sessionName {
                        Image(systemName: "eye").foregroundStyle(.secondary).accessibilityLabel("Consult session")
                    }
                    Text(SessionList.title(session)).lineLimit(1)
                    Spacer()
                    Text(SessionList.label(session.activity)).font(.caption).foregroundStyle(.secondary)
                }
                Text(session.directory ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .tag(session.id)
        }
        .overlay {
            if model.sessions.isEmpty {
                ContentUnavailableView(
                    "No Claude Code sessions",
                    systemImage: "terminal",
                    description: model.problem.map { Text($0) }
                )
            }
        }
        .task { await model.watch() }
    }

    /// The consult session first, then as `claude agents` lists them.
    static func sorted(_ sessions: [ClaudeSession]) -> [ClaudeSession] {
        sessions.filter { $0.name == ConsultSessionLauncher.sessionName } + sessions.filter { $0.name != ConsultSessionLauncher.sessionName }
    }

    static func title(_ session: ClaudeSession) -> String {
        if session.name == ConsultSessionLauncher.sessionName { return String(localized: "Consult session") }
        return session.name ?? session.sessionID ?? session.attachID ?? ""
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

/// One session: what it is doing, the questions it sent, and opening it in the app.
struct SessionDetail: View {
    let session: ClaudeSession
    let questions: [Question]
    let openQuestion: (Question) -> Void
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(SessionList.title(session)).font(.title2.bold())
                LabeledContent("State", value: SessionList.label(session.activity))
                if let directory = session.directory {
                    LabeledContent("Folder") { Text(directory).textSelection(.enabled) }
                }
                if session.canOpen, let attachID = session.attachID {
                    Button("Open the session") { openWindow(id: "session", value: attachID) }
                        .buttonStyle(.borderedProminent)
                } else {
                    Text("Only background sessions can be opened in komado.").font(.caption).foregroundStyle(.secondary)
                }
                if !questions.isEmpty {
                    Text("Questions this session sent").font(.headline).padding(.top, 8)
                    ForEach(questions, id: \.id) { question in
                        Button {
                            openQuestion(question)
                        } label: {
                            HStack {
                                Text(question.card.title)
                                Spacer()
                                StateBadge(state: question.state)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
    }
}
