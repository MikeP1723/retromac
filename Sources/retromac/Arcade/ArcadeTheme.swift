// SPDX-License-Identifier: GPL-3.0-or-later
import RetromacCore
import SwiftUI

/// Arcade Night: the colours and type every screen is drawn with.
enum Arcade {
    struct RGB: Equatable, Sendable {
        let r, g, b: Double

        init(r: Double, g: Double, b: Double) {
            self.r = r; self.g = g; self.b = b
        }

        init(hex: UInt32) {
            r = Double((hex >> 16) & 0xFF) / 255
            g = Double((hex >> 8) & 0xFF) / 255
            b = Double(hex & 0xFF) / 255
        }

        var color: Color { Color(red: r, green: g, blue: b) }

        /// WCAG 2.x contrast ratio, 1–21.
        func contrast(with other: RGB) -> Double {
            let (a, b) = (luminance, other.luminance)
            return (max(a, b) + 0.05) / (min(a, b) + 0.05)
        }

        private var luminance: Double {
            func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }
    }

    static let bgTop = RGB(hex: 0x2B1D6B)
    static let bgMid = RGB(hex: 0x120C2A)
    static let bgBottom = RGB(hex: 0x08061A)
    static let panel = RGB(hex: 0x1C1440)
    static let panelBorder = RGB(hex: 0x3E2F86)
    static let teal = RGB(hex: 0x6BF5DC)
    /// The one main action on a screen.
    static let pink = RGB(hex: 0xF2607A)
    static let lavender = RGB(hex: 0xB9A9FF)
    static let gold = RGB(hex: 0xFFD166)
    static let text = RGB(hex: 0xE9E6FF)
    static let error = RGB(hex: 0xFF7A7A)

    /// Each console keeps the same colour everywhere.
    static func accent(for system: SystemID) -> RGB {
        let cycle = [teal, lavender, pink, gold]
        return cycle[(SystemID.allCases.firstIndex(of: system) ?? 0) % cycle.count]
    }

    /// Titles, button labels, names and numbers. Short text only.
    static func pixel(_ size: CGFloat) -> Font { .custom(ArcadeFont.name, size: size) }

    /// Anything that's a sentence.
    static func body(_ size: CGFloat = 13) -> Font { .system(size: size) }
}
