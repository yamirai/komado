// SPDX-License-Identifier: Apache-2.0
import AppKit
import KomadoCore
import SwiftUI

extension View {
    /// Asks before opening a link in the default browser, showing the full address (spec 7.4, 7.5).
    func confirmsOpening(_ link: Binding<LinkDestination?>) -> some View {
        confirmationDialog(
            "Open this link in your browser?",
            isPresented: Binding(get: { link.wrappedValue != nil }, set: { if !$0 { link.wrappedValue = nil } }),
            presenting: link.wrappedValue
        ) { destination in
            Button("Open \(destination.host)") { NSWorkspace.shared.open(destination.url) }
        } message: { destination in
            Text(destination.url.absoluteString)
        }
    }
}
