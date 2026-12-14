// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The user's agreement to the terms of use, recorded on the Mac before signing in (spec 6.2).
/// A new version of the terms asks again.
public struct TermsConsent {
    /// Bump when the published terms of use or privacy policy change, to the date they take effect.
    public static let currentVersion = "2026-12-12"

    static let versionKey = "termsAcceptedVersion"
    static let dateKey = "termsAcceptedAt"

    let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var isAccepted: Bool {
        defaults.string(forKey: Self.versionKey) == Self.currentVersion
    }

    public var acceptedAt: Date? {
        isAccepted ? defaults.object(forKey: Self.dateKey) as? Date : nil
    }

    public func accept(at date: Date = Date()) {
        defaults.set(Self.currentVersion, forKey: Self.versionKey)
        defaults.set(date, forKey: Self.dateKey)
    }
}
