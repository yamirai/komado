// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing

/// komado never types into a Claude session (spec 7.6, 9): the embedded terminal only relays the
/// user's keys, the consult session's fixed startup prompt is the only text passed (D-086), and nothing
/// synthesizes key presses. This
/// keeps the review's finding true as the code changes.
@Test func noCodePathTypesIntoAClaudeSession() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let folders = ["Komado", "Sources"].map { app.appending(path: $0) }
    var sources: [(path: String, text: String)] = []
    for folder in folders {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
        while let file = files?.nextObject() as? URL {
            guard file.pathExtension == "swift" else { continue }
            sources.append((file.path, try String(contentsOf: file, encoding: .utf8)))
        }
    }
    #expect(sources.count > 50)
    // Synthesized key presses or scripted typing, anywhere.
    let forbidden = ["CGEvent", "keystroke", "NSAppleScript", "osascript", "insertText", "sendText"]
    for source in sources {
        for word in forbidden {
            #expect(!source.text.contains(word), "\(source.path) uses \(word)")
        }
    }
    // Where the terminal is used, nothing is sent or fed to it; it only relays the user's keys.
    for source in sources where source.text.contains("import SwiftTerm") {
        #expect(!source.text.contains(".send("), "\(source.path) sends input to the terminal")
        #expect(!source.text.contains(".feed("), "\(source.path) feeds text to the terminal")
        #expect(source.text.contains(#"args: ["attach", sessionID]"#), "\(source.path) runs something other than claude attach")
    }
}
