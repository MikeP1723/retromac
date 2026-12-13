// SPDX-License-Identifier: GPL-3.0-or-later
@testable import retromac
import Testing

@Test func dialogButtonsFollowMacOrder() {
    let b = [ArcadeDialogButton(title: "Try again", role: .primary) {},
             ArcadeDialogButton(title: "Other", role: .normal) {},
             ArcadeDialogButton(title: "Cancel", role: .cancel) {}]
    #expect(ArcadeDialogButton.ordered(b).map(\.title) == ["Cancel", "Other", "Try again"])
}
