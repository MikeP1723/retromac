// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Buttons: primary (Pink, the one main action on a screen), secondary, attention (Gold) and link.
struct ArcadeButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, attention, link }
    let kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        Styled(kind: kind, configuration: configuration)
    }

    private struct Styled: View {
        let kind: Kind
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let pressed = configuration.isPressed
            Group {
                if kind == .link {
                    configuration.label
                        .font(Arcade.body())
                        .foregroundStyle(Arcade.teal.color)
                        .underline(pressed)
                } else {
                    configuration.label
                        .font(Arcade.pixel(kind == .primary ? 13 : 11))
                        .foregroundStyle(foreground)
                        .padding(.horizontal, kind == .primary ? 22 : 16)
                        .padding(.vertical, kind == .primary ? 14 : 11)
                        .background(fill, in: RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(border, lineWidth: 2))
                        .shadow(color: glow, radius: isEnabled ? 8 : 0)
                        // A darker bottom edge that disappears while pressed, so the button pushes in.
                        .background(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 4).fill(edge).offset(y: pressed ? 0 : 4)
                        }
                        .offset(y: pressed ? 3 : 0)
                }
            }
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Rectangle())
        }

        private var foreground: Color {
            switch kind {
            case .primary: Color(red: 0.10, green: 0.04, blue: 0.08)
            case .attention: Arcade.gold.color
            default: Arcade.text.color
            }
        }
        private var fill: Color { kind == .primary ? Arcade.pink.color : Arcade.panel.color }
        private var border: Color {
            switch kind {
            case .primary: Arcade.pink.color
            case .attention: Arcade.gold.color
            default: Arcade.panelBorder.color
            }
        }
        private var edge: Color {
            kind == .primary ? Color(red: 0.65, green: 0.23, blue: 0.31) : Color.black.opacity(0.5)
        }
        private var glow: Color {
            switch kind {
            case .primary: Arcade.pink.color.opacity(0.6)
            case .attention: Arcade.gold.color.opacity(0.45)
            default: .clear
            }
        }
    }
}

extension ButtonStyle where Self == ArcadeButtonStyle {
    static var arcadePrimary: ArcadeButtonStyle { ArcadeButtonStyle(kind: .primary) }
    static var arcadeSecondary: ArcadeButtonStyle { ArcadeButtonStyle(kind: .secondary) }
    static var arcadeAttention: ArcadeButtonStyle { ArcadeButtonStyle(kind: .attention) }
    static var arcadeLink: ArcadeButtonStyle { ArcadeButtonStyle(kind: .link) }
}

/// A pixel switch. The label stays in the system font: toggle labels here are sentences.
struct ArcadeToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Styled(configuration: configuration)
    }

    private struct Styled: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            HStack(spacing: 12) {
                configuration.label
                    .font(Arcade.body())
                    .foregroundStyle(Arcade.text.color)
                Spacer(minLength: 12)
                Button { configuration.isOn.toggle() } label: {
                    ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                        Rectangle()
                            .fill(configuration.isOn ? Arcade.teal.color.opacity(0.35) : Arcade.bgBottom.color)
                            .frame(width: 40, height: 20)
                            .overlay(Rectangle().strokeBorder(configuration.isOn ? Arcade.teal.color : Arcade.panelBorder.color, lineWidth: 2))
                        Rectangle()
                            .fill(configuration.isOn ? Arcade.teal.color : Arcade.lavender.color)
                            .frame(width: 12, height: 12)
                            .padding(4)
                    }
                }
                .buttonStyle(.plain)
            }
            .opacity(isEnabled ? 1 : 0.4)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isToggle)
            .accessibilityValue(configuration.isOn ? "On" : "Off")
        }
    }
}

extension ToggleStyle where Self == ArcadeToggleStyle {
    static var arcade: ArcadeToggleStyle { ArcadeToggleStyle() }
}

/// A segmented pixel bar when the amount is known, otherwise a ring of squares lit in turn.
struct ArcadeProgressStyle: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        Styled(fraction: configuration.fractionCompleted)
    }

    private struct Styled: View {
        let fraction: Double?
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            if let fraction {
                let lit = Int((fraction * 10).rounded(.down))
                HStack(spacing: 3) {
                    ForEach(0..<10, id: \.self) { i in
                        Rectangle()
                            .fill(i < lit ? Arcade.teal.color : Arcade.panel.color)
                            .overlay(Rectangle().strokeBorder(Arcade.panelBorder.color, lineWidth: 1))
                            .frame(height: 12)
                    }
                }
                .frame(minWidth: 120)
            } else {
                TimelineView(.periodic(from: .now, by: 0.12)) { context in
                    let step = reduceMotion ? 0 : Int(context.date.timeIntervalSinceReferenceDate / 0.12) % 8
                    spinner(lit: step)
                }
                .frame(width: 18, height: 18)
            }
        }

        /// Eight squares around a 3×3 grid, clockwise from the top left.
        private func spinner(lit: Int) -> some View {
            let order = [(0, 0), (1, 0), (2, 0), (2, 1), (2, 2), (1, 2), (0, 2), (0, 1)]
            return ZStack(alignment: .topLeading) {
                ForEach(0..<8, id: \.self) { i in
                    Rectangle()
                        .fill(i == lit ? Arcade.teal.color : Arcade.teal.color.opacity(0.25))
                        .frame(width: 5, height: 5)
                        .offset(x: CGFloat(order[i].0) * 6.5, y: CGFloat(order[i].1) * 6.5)
                }
            }
        }
    }
}

extension ProgressViewStyle where Self == ArcadeProgressStyle {
    static var arcade: ArcadeProgressStyle { ArcadeProgressStyle() }
}

/// A pixel-font heading with a ▶/▼ marker that shows or hides the content.
struct ArcadeDisclosureStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.easeOut(duration: 0.15)) { configuration.isExpanded.toggle() } } label: {
                HStack(spacing: 10) {
                    Text(configuration.isExpanded ? "▼" : "▶").font(Arcade.pixel(9)).accessibilityHidden(true)
                    configuration.label.font(Arcade.pixel(10))
                }
                .foregroundStyle(Arcade.lavender.color)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(configuration.isExpanded ? "Expanded" : "Collapsed")
            if configuration.isExpanded { configuration.content }
        }
    }
}

extension DisclosureGroupStyle where Self == ArcadeDisclosureStyle {
    static var arcade: ArcadeDisclosureStyle { ArcadeDisclosureStyle() }
}
