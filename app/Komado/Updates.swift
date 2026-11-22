// SPDX-License-Identifier: Apache-2.0
import AppKit
import KomadoCore
import Sparkle

/// Sparkle's updater for an official build, which checks the komado.dev feed by itself and from the
/// menu (spec 7.9, D-098). A build from source gets none.
@MainActor
final class Updates {
    private let controller: SPUStandardUpdaterController?

    init(info: [String: Any] = Bundle.main.infoDictionary ?? [:]) {
        controller = UpdateFeed.isConfigured(info)
            ? SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
            : nil
    }

    var isAvailable: Bool { controller != nil }

    func checkForUpdates() {
        // A menu bar app is not active when its menu is used, so Sparkle's window would open behind others.
        NSApplication.shared.activate()
        controller?.checkForUpdates(nil)
    }
}
