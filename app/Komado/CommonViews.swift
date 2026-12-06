// SPDX-License-Identifier: Apache-2.0
import AppKit
import KomadoAPI
import KomadoCore
import SwiftUI

extension Components.Schemas.Question {
    /// How long the question has waited, as in "12 minutes ago".
    var waitingText: String { createdAt.formatted(.relative(presentation: .named)) }

    /// The thread's name and the question's place in it, such as "Book form · Placement (2/3)".
    var threadText: String {
        [card.thread.title, card.thread.step].compactMap { $0 }.joined(separator: " · ")
    }
}

/// The mark of the option the asker's Claude recommends, the same on every card.
struct RecommendedBadge: View {
    var body: some View {
        Text("Recommended").font(.caption.bold()).foregroundStyle(Color.textBrand)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(Color.bgBrandSubtle))
    }
}

/// Copies the question for the user's own Claude session, and says so for a moment (spec 7.2).
struct CopyForClaudeButton: View {
    let inbox: InboxModel
    let question: Question
    @State private var copied = false

    var body: some View {
        Button {
            inbox.copyForClaude(question)
            copied = true
        } label: {
            Label(copied ? String(localized: "Copied") : String(localized: "Copy for Claude"), systemImage: copied ? "checkmark" : "doc.on.doc")
        }
        .help("Copy this question to paste into your own Claude Code session")
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
        .onChange(of: question.id) { copied = false }
    }
}

/// Why the server did not take the last answer decided in the app (spec 4); compact in the popover,
/// where the question is not opened from the notice.
struct RefusalBanner: View {
    let inbox: InboxModel
    var compact = false

    var body: some View {
        if let unsent = inbox.unsent {
            HStack {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(Color.textWarning)
                Text(unsent.message).lineLimit(compact ? 2 : nil)
                Spacer()
                if !compact && unsent.canDecideAgain {
                    Button("Open the question") { inbox.openUnsent() }
                }
                Button("OK") { inbox.dismissUnsent() }
            }
            .font(compact ? .callout : nil)
            .padding(compact ? 12 : 8)
            .background(compact ? Color.clear : Color.bgWarningSubtle)
        }
    }
}

extension OpenWindowAction {
    /// Opens the window in front: a menu bar app is not active when its popover is used, so the
    /// window would otherwise open behind others.
    func inFront(id: String) {
        callAsFunction(id: id)
        NSApplication.shared.activate()
    }
}

/// A scroll view as tall as its content, up to `maxHeight`. A plain ScrollView in the menu bar popover
/// takes almost no height, because the popover sizes itself to the ideal height of its content.
struct FittingScrollView<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: Content
    @State private var height: CGFloat = 0

    var body: some View {
        ScrollView {
            content.background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { height = proxy.size.height }
                        .onChange(of: proxy.size.height) { _, new in height = new }
                }
            )
        }
        .frame(height: min(height, maxHeight))
    }
}
