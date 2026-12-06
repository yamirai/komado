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

    func unregister() throws {
        if fails { throw Refused() }
        isEnabled = false
    }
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

@Test func aChoiceInSettingsIsNotUndoneAtTheNextLaunch() throws {
    let item = FakeLoginItem()
    let defaults = freshDefaults()
    try LaunchAtLogin(service: item, defaults: defaults).set(false)
    #expect(!LaunchAtLogin(service: item, defaults: defaults).registerOnFirstLaunch())
    #expect(item.registrations == 0)
    try LaunchAtLogin(service: item, defaults: defaults).set(true)
    #expect(LaunchAtLogin(service: item, defaults: defaults).isEnabled)
}
