// SPDX-License-Identifier: GPL-3.0-or-later
@testable import retromac
import Testing

@Test func screenEffectParams() {
    #expect(ScreenEffect.standard == .light)
    #expect(ScreenEffect.off.params(reduceMotion: false) == nil)
    #expect(ScreenEffect.full.params(reduceMotion: false) == CRTParams(scanlineOpacity: 0.08, glow: 0.5, vignette: 0.16, flicker: true))
    #expect(ScreenEffect.light.params(reduceMotion: false) == CRTParams(scanlineOpacity: 0.04, glow: 0.25, vignette: 0.12, flicker: false))
    #expect(ScreenEffect.full.params(reduceMotion: true)?.flicker == false)
    #expect(ScreenEffect(rawValue: "bogus") == nil)
}

/// What a pixel looks like after `alpha` of `over` is painted on it (sRGB-space blending, as the overlay composites).
private func blend(_ c: Arcade.RGB, _ over: Double, _ alpha: Double) -> Arcade.RGB {
    func ch(_ v: Double) -> Double { v * (1 - alpha) + over * alpha }
    return Arcade.RGB(r: ch(c.r), g: ch(c.g), b: ch(c.b))
}

@Test func errorTextStaysReadableUnderTheStrongestEffect() {
    for effect in ScreenEffect.allCases {
        guard let p = effect.params(reduceMotion: true) else { continue }
        // In the darkest corner, on a scanline row (the line is drawn over text and panel alike) and between lines.
        for scanline in [p.scanlineOpacity, 0] {
            let background = blend(blend(Arcade.panel, 1, scanline), 0, p.vignette)
            let text = blend(blend(Arcade.error, 1, scanline), 0, p.vignette)
            #expect(text.contrast(with: background) >= 4.5, "\(effect), scanline \(scanline)")
        }
    }
}
