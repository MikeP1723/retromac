// SPDX-License-Identifier: GPL-3.0-or-later
@testable import retromac
import Testing

@Test func homeStatusLine() {
    #expect(HomeView.statusLine(games: 128, consoles: 9) == "128 GAMES · 9 CONSOLES")
    #expect(HomeView.statusLine(games: 1, consoles: 1) == "1 GAME · 1 CONSOLE")
    #expect(HomeView.statusLine(games: 0, consoles: 0) == "NO GAMES YET")
    #expect(HomeView.statusLine(games: 1234, consoles: 2) == "1,234 GAMES · 2 CONSOLES")
}
