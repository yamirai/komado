// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

final class FakeLoginItem: LoginItemService, @unchecked Sendable {
    var isEnabled = false
    var registrations = 0
    var fails = false

    struct Refused: Error {}

    func register() throws {
        if fails { throw Refused() }
        registrations += 1
        isEnabled = true
    }
}

private func freshDefaults() -> UserDefaults {
    let name = "LaunchAtLoginTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

@Test func registersOnTheFirstLaunchOnly() {
    let item = FakeLoginItem()
    let defaults = freshDefaults()
    #expect(LaunchAtLogin(service: item, defaults: defaults).registerOnFirstLaunch())
    #expect(LaunchAtLogin(service: item, defaults: defaults).registerOnFirstLaunch())
    #expect(item.registrations == 1)
}

@Test func respectsTheUserTurningItOffLater() {
    let item = FakeLoginItem()
    let defaults = freshDefaults()
    LaunchAtLogin(service: item, defaults: defaults).registerOnFirstLaunch()
    item.isEnabled = false  // turned off in System Settings
    #expect(!LaunchAtLogin(service: item, defaults: defaults).registerOnFirstLaunch())
    #expect(item.registrations == 1)
}

@Test func triesAgainAtTheNextLaunchAfterAFailure() {
    let item = FakeLoginItem()
    item.fails = true
    let defaults = freshDefaults()
    #expect(!LaunchAtLogin(service: item, defaults: defaults).registerOnFirstLaunch())
    item.fails = false
    #expect(LaunchAtLogin(service: item, defaults: defaults).registerOnFirstLaunch())
    #expect(item.registrations == 1)
}
