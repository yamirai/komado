// SPDX-License-Identifier: Apache-2.0
import KomadoAPI
import KomadoCore
import Testing

@Test func namesOptionsByLetterAndChoosesThemByNumber() {
    let options = ["db", "files", "cloud"].map { Components.Schemas.QuestionOption(id: $0, label: $0, tradeoff: "t") }
    #expect((0..<3).map(OptionKeys.letter(at:)) == ["A", "B", "C"])
    #expect(OptionKeys.option(for: "2", in: options)?.id == "files")
    #expect(OptionKeys.option(for: "4", in: options) == nil)
    #expect(OptionKeys.option(for: "0", in: options) == nil)
    #expect(OptionKeys.option(for: "a", in: options) == nil)
    #expect(OptionKeys.option(for: "1", in: []) == nil)
}
