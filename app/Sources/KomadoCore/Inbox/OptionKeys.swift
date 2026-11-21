// SPDX-License-Identifier: Apache-2.0
import KomadoAPI

/// Options are named A to D on screen and chosen with the number keys 1 to 4 (spec 7.2).
public enum OptionKeys {
    public static func letter(at index: Int) -> String {
        String(UnicodeScalar(UInt8(ascii: "A") + UInt8(index)))
    }

    /// The option for a typed character, if it is a number key for one of the card's options.
    public static func option(for key: Character, in options: [Components.Schemas.QuestionOption]) -> Components.Schemas.QuestionOption? {
        guard let number = key.wholeNumberValue, number >= 1, number <= options.count else { return nil }
        return options[number - 1]
    }
}
