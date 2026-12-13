// SPDX-License-Identifier: GPL-3.0-or-later
@testable import retromac
import Testing

@Test func screenEffectParams() {
    #expect(ScreenEffect.standard == .light)
    #expect(ScreenEffect.off.params(reduceMotion: false) == nil)
    #expect(ScreenEffect.full.params(reduceMotion: false) == CRTParams(scanlineOpacity: 0.08, glow: 0.5, vignette: 0.45, flicker: true))
    #expect(ScreenEffect.light.params(reduceMotion: false) == CRTParams(scanlineOpacity: 0.04, glow: 0.25, vignette: 0.25, flicker: false))
    #expect(ScreenEffect.full.params(reduceMotion: true)?.flicker == false)
    #expect(ScreenEffect(rawValue: "bogus") == nil)
}
