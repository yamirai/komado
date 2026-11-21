// SPDX-License-Identifier: Apache-2.0
import AppKit
import KomadoCore
import SwiftTerm
import SwiftUI

/// A background Claude Code session shown inside the app (spec 7.6): `claude attach` runs on a
/// PTY in an embedded terminal. The terminal only relays what the user types; komado never sends
/// text of its own. Closing the window ends the attach, which detaches; the session keeps running.
struct SessionTerminalView: View {
    let sessionID: String

    var body: some View {
        if let claude = ClaudeIntegration.claudeExecutable() {
            SessionTerminal(claude: claude, sessionID: sessionID)
                .frame(minWidth: 640, minHeight: 400)
        } else {
            ContentUnavailableView("Claude Code was not found.", systemImage: "terminal")
                .frame(width: 480, height: 240)
        }
    }
}

private struct SessionTerminal: NSViewRepresentable {
    let claude: URL
    let sessionID: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> LocalProcessTerminalView {
        let terminal = LocalProcessTerminalView(frame: .zero)
        terminal.processDelegate = context.coordinator
        // The user's own environment, so Claude Code finds its configuration, with a terminal type.
        let terminalVariables = Terminal.getEnvironmentVariables(termName: "xterm-256color")
        let names = Set(terminalVariables.compactMap { $0.split(separator: "=", maxSplits: 1).first.map(String.init) })
        let environment = ProcessInfo.processInfo.environment.filter { !names.contains($0.key) }.map { "\($0.key)=\($0.value)" }
        terminal.startProcess(
            executable: claude.path,
            args: ["attach", sessionID],
            environment: environment + terminalVariables,
            currentDirectory: FileManager.default.homeDirectoryForCurrentUser.path
        )
        return terminal
    }

    func updateNSView(_ terminal: LocalProcessTerminalView, context: Context) {}

    static func dismantleNSView(_ terminal: LocalProcessTerminalView, coordinator: Coordinator) {
        terminal.terminate()
    }

    final class Coordinator: NSObject, LocalProcessTerminalViewDelegate {
        func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
        func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        /// The attach ended, so the window goes; opening the session again starts a new attach.
        func processTerminated(source: TerminalView, exitCode: Int32?) {
            DispatchQueue.main.async { source.window?.close() }
        }
    }
}
