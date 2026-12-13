// SPDX-License-Identifier: GPL-3.0-or-later
@testable import retromac
import Testing

@Test func stageTitles() {
    #expect(WizardModel.Step.allCases.map(\.stageTitle) ==
        ["1 DISPLAY", "2 SYSTEMS", "3 CONTROLLERS", "4 CONSOLE MODE", "5 INSTALL"])
}
