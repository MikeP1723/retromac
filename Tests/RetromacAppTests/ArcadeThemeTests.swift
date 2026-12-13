// SPDX-License-Identifier: GPL-3.0-or-later
@testable import retromac
import RetromacCore
import Testing

@Test func readableTokensPassContrastOnTheirBackgrounds() {
    for fg in [Arcade.text, Arcade.lavender, Arcade.teal, Arcade.gold, Arcade.error] {
        #expect(fg.contrast(with: Arcade.panel) >= 4.5)
        #expect(fg.contrast(with: Arcade.bgMid) >= 4.5)
    }
}
@Test func errorIsNotPink() { #expect(Arcade.error != Arcade.pink) }
@Test func contrastMatchesWCAG() {
    #expect(abs(Arcade.RGB(hex: 0xFFFFFF).contrast(with: Arcade.RGB(hex: 0x000000)) - 21) < 0.01)
}
@Test func consoleAccentsCycleInOrder() {
    #expect(Arcade.accent(for: .nes) == Arcade.teal)
    #expect(Arcade.accent(for: .snes) == Arcade.lavender)
    #expect(Arcade.accent(for: .genesis) == Arcade.pink)
    #expect(Arcade.accent(for: .n64) == Arcade.gold)
    #expect(Arcade.accent(for: .psx) == Arcade.teal)
}
@Test func arcadeNames() {
    #expect(SystemID.allCases.map(\.arcadeName) ==
        ["NES", "SNES", "GENESIS", "N64", "PS1", "PS2", "SATURN", "GAMECUBE", "WII", "XBOX", "WII U", "SWITCH"])
}
