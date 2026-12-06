// SPDX-License-Identifier: Apache-2.0
import Foundation
import ServiceManagement

/** Registers the app to open at login (spec 7.1), the way ServiceManagement does it. */
public protocol LoginItemService: Sendable {
    var isEnabled: Bool { get }
    func register() throws
    func unregister() throws
}

/** The real login item: the app itself, through SMAppService. */
public struct MainAppLoginItem: LoginItemService {
    public init() {}

    public var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    public func register() throws { try SMAppService.mainApp.register() }

    public func unregister() throws { try SMAppService.mainApp.unregister() }
}

/**
 * Opens the app at login from its first launch on. Registration happens once: if the user later
 * turns it off in System Settings, the app respects that and does not register again.
 */
public struct LaunchAtLogin {
    static let registeredKey = "launchAtLoginRegistered"

    let service: any LoginItemService
    let defaults: UserDefaults

    public init(service: any LoginItemService = MainAppLoginItem(), defaults: UserDefaults = .standard) {
        self.service = service
        self.defaults = defaults
    }

    public var isEnabled: Bool { service.isEnabled }

    /// Turns opening at login on or off from the Settings window; the choice is the user's from then on.
    public func set(_ enabled: Bool) throws {
        try enabled ? service.register() : service.unregister()
        defaults.set(true, forKey: Self.registeredKey)
    }

    /// Returns whether the app is now registered; a failure leaves it to be tried at the next launch.
    @discardableResult
    public func registerOnFirstLaunch() -> Bool {
        if defaults.bool(forKey: Self.registeredKey) { return service.isEnabled }
        do {
            try service.register()
            defaults.set(true, forKey: Self.registeredKey)
            return true
        } catch {
            return false
        }
    }
}
