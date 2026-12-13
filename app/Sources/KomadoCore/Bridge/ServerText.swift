// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Strings from the server that reach Claude outside a komado-message wrapper. komado.dev checks
/// their form, but the app also talks to servers it does not control, so they are checked here
/// before Claude reads them as part of komado's own words.
public enum ServerText {
    /// An ID such as `qst_01J…`, or a placeholder when it is anything but a type prefix and
    /// letters and digits: the point is that no words can travel in it, not the exact ULID form.
    public static func id(_ value: String) -> String {
        value.wholeMatch(of: /[a-z]{3}_[0-9A-Za-z]{1,40}/) == nil ? "(invalid ID)" : value
    }

    /// A user's ID such as `@tanaka`; `missing` when there is none, a placeholder when it does not
    /// have that form.
    public static func handle(_ value: String?, missing: String = "(unknown user)") -> String {
        guard let value else { return missing }
        return ProfileSetup.isValidHandle(value) ? value : "(invalid user ID)"
    }

    /// One of the contract's open values, such as `decided` (D-129), or a placeholder when it is
    /// anything but a short lowercase word, since a value added later is still the server's text.
    public static func word(_ value: String) -> String {
        value.wholeMatch(of: /[a-z][a-z0-9_]{0,29}/) == nil ? "(unknown)" : value
    }

    /// A server's error message as one short line, with "<" escaped like wrapped text.
    public static func line(_ value: String) -> String {
        let flat = value.split(whereSeparator: \.isNewline).joined(separator: " ")
        let short = flat.count > 300 ? flat.prefix(300) + "…" : flat
        return KomadoMessage.escape(short)
    }
}
