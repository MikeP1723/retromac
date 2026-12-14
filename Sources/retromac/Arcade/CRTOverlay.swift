// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// A flat CRT look drawn over the content: scanlines, a soft phosphor glow and darkened corners.
/// It never takes clicks, drops or focus, and nothing under it moves.
private struct CRTOverlay: ViewModifier {
    @AppStorage(ScreenEffect.defaultsKey) private var stored = ScreenEffect.standard.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay {
            if let p = (ScreenEffect(rawValue: stored) ?? .standard).params(reduceMotion: reduceMotion) {
                Group {
                    if p.flicker {
                        TimelineView(.periodic(from: .now, by: 0.3)) { context in
                            // A faint, uneven brightness wobble, ±2%.
                            let t = context.date.timeIntervalSinceReferenceDate
                            layers(p).opacity(0.98 + 0.02 * sin(t * 7.3) * cos(t * 3.1))
                        }
                    } else {
                        layers(p)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .ignoresSafeArea()
            }
        }
    }

    private func layers(_ p: CRTParams) -> some View {
        ZStack {
            Scanlines(opacity: p.scanlineOpacity)
            // Phosphor glow: a faint teal and pink bloom, added light rather than paint.
            RadialGradient(colors: [Arcade.teal.color.opacity(0.10 * p.glow), .clear],
                           center: UnitPoint(x: 0.3, y: 0.35), startRadius: 0, endRadius: 600)
                .blendMode(.screen)
            RadialGradient(colors: [Arcade.pink.color.opacity(0.08 * p.glow), .clear],
                           center: UnitPoint(x: 0.75, y: 0.7), startRadius: 0, endRadius: 600)
                .blendMode(.screen)
            // Darkened corners, like the edge of a tube. Sized to the window, so the corners reach
            // exactly `vignette` at any window size.
            EllipticalGradient(colors: [.clear, .black.opacity(p.vignette)],
                               center: .center, startRadiusFraction: 0.5, endRadiusFraction: 0.72)
        }
    }
}

extension View {
    func crtOverlay() -> some View { modifier(CRTOverlay()) }
}
