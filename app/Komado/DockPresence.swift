// SPDX-License-Identifier: Apache-2.0
import AppKit

/// Shows komado in the Dock, with its app menu, while one of its windows is open, and only in the
/// menu bar otherwise (D-109). `LSUIElement` keeps the launch in the menu bar only.
@MainActor
final class DockPresence {
    private var observers: [NSObjectProtocol] = []

    func start() {
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification, NSWindow.didDeminiaturizeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { self.update(closing: nil) }
            })
        }
        observers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated { self.update(closing: window) }
        })
    }

    /// The menu bar's own panels and menus are not windows the user opened, so they do not count.
    private func update(closing: NSWindow?) {
        let open = NSApp.windows.contains { window in
            window !== closing && (window.isVisible || window.isMiniaturized) && window.canBecomeMain
                && window.styleMask.contains(.titled) && !(window is NSPanel)
        }
        let policy: NSApplication.ActivationPolicy = open ? .regular : .accessory
        guard NSApp.activationPolicy() != policy else { return }
        NSApp.setActivationPolicy(policy)
        guard open else { return }
        // The Dock icon appears without the badge set while komado was in the menu bar only, and a
        // badge set before the policy change has reached the Dock is not shown, so it is set again
        // a moment later, cleared first so the Dock sees a change.
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            NSApp.dockTile.badgeLabel = nil
            Self.setBadge(Self.badgeCount)
        }
        // Becoming a regular app does not bring it forward by itself.
        NSApp.activate()
    }

    private static var badgeCount = 0

    /// The number of questions waiting, on the Dock icon while it is shown.
    static func setBadge(_ count: Int) {
        badgeCount = count
        NSApp.dockTile.badgeLabel = count > 0 ? "\(count)" : nil
    }
}
