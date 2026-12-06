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

/// A short label on an item: a state, an urgency or a recommendation (design: Badge). The tone is
/// never the only cue; the words say the same.
struct Badge: View {
    enum Tone {
        case neutral, warning, success, error, brand

        var text: Color {
            switch self {
            case .neutral: .secondary
            case .warning: .textWarning
            case .success: .textSuccess
            case .error: .textError
            case .brand: .textBrand
            }
        }

        var fill: Color {
            switch self {
            case .neutral: .bgTertiary
            case .warning: .bgWarningSubtle
            case .success: .bgSuccessSubtle
            case .error: .bgErrorSubtle
            case .brand: .bgBrandSubtle
            }
        }
    }

    let title: String
    var tone: Tone = .neutral
    var systemImage: String?

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage) }
            Text(title)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(tone.text)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(tone.fill, in: .rect(cornerRadius: 4))
    }
}

/// The mark of the option the asker's Claude recommends, the same on every card.
struct RecommendedBadge: View {
    var body: some View { Badge(title: String(localized: "Recommended"), tone: .brand) }
}

/// A question whose asker's work is stopped until it is decided (urgency `blocking`).
struct BlockingBadge: View {
    var body: some View { Badge(title: String(localized: "Blocking"), tone: .warning, systemImage: "exclamationmark.circle") }
}

/// A band that stays in the pane while a condition lasts, with what to do next at its end (design:
/// Alert).
struct NoticeBand<Actions: View>: View {
    enum Tone {
        case warning, error

        var systemImage: String { self == .warning ? "exclamationmark.triangle" : "xmark.octagon" }
        var text: Color { self == .warning ? .textWarning : .textError }
        var fill: Color { self == .warning ? .bgWarningSubtle : .bgErrorSubtle }
    }

    let tone: Tone
    let message: String
    var lineLimit: Int?
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: tone.systemImage).foregroundStyle(tone.text)
            Text(message).lineLimit(lineLimit).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            actions
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tone.fill, in: .rect(cornerRadius: 8))
    }
}

extension NoticeBand where Actions == EmptyView {
    init(tone: Tone, message: String, lineLimit: Int? = nil) {
        self.init(tone: tone, message: message, lineLimit: lineLimit) { EmptyView() }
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
            NoticeBand(tone: .warning, message: unsent.message, lineLimit: compact ? 2 : nil) {
                if !compact && unsent.canDecideAgain {
                    Button("Open the question") { inbox.openUnsent() }
                }
                Button("OK") { inbox.dismissUnsent() }
            }
            .font(compact ? .callout : nil)
            .padding(12)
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
