// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
@testable import retromac
import Testing

@Test func pixelFontRegistersAndResolves() {
    #expect(ArcadeFont.register())
    #expect(ArcadeFont.register())
    #expect(NSFont(name: ArcadeFont.name, size: 12) != nil)
}
