// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// The window's ground: the night-sky gradient with faint scanlines over it.
struct ArcadeBackground: View {
    var body: some View {
        ZStack {
            RadialGradient(colors: [Arcade.bgTop.color, Arcade.bgMid.color, Arcade.bgBottom.color],
                           center: UnitPoint(x: 0.5, y: 0.25), startRadius: 0, endRadius: 900)
            Scanlines(opacity: 0.035)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// One lighter pixel row in every three.
struct Scanlines: View {
    let opacity: Double

    var body: some View {
        Canvas { context, size in
            var y: CGFloat = 0
            while y < size.height {
                context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.white.opacity(opacity)))
                y += 3
            }
        }
        .allowsHitTesting(false)
    }
}

/// A screen: fixed header and footer, scrolling content between them.
struct ArcadeScreen<Header: View, Content: View, Footer: View>: View {
    let header: Header
    let content: Content
    let footer: Footer
    /// Vertically centre the content when it's shorter than the window (Home, Migration).
    var centered = false

    init(centered: Bool = false, @ViewBuilder header: () -> Header, @ViewBuilder content: () -> Content,
         @ViewBuilder footer: () -> Footer) {
        self.centered = centered
        self.header = header()
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.horizontal, 28).padding(.vertical, 16)
            GeometryReader { proxy in
                ScrollView {
                    content
                        .padding(.horizontal, 28)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: centered ? proxy.size.height : nil,
                               alignment: centered ? .center : .topLeading)
                }
            }
            footer.padding(.horizontal, 28).padding(.vertical, 16)
        }
        .foregroundStyle(Arcade.text.color)
        .font(Arcade.body())
    }
}

extension ArcadeScreen where Footer == EmptyView {
    init(centered: Bool = false, @ViewBuilder header: () -> Header, @ViewBuilder content: () -> Content) {
        self.init(centered: centered, header: header, content: content, footer: { EmptyView() })
    }
}

/// Grouped content with an optional pixel title, in place of a Form section or GroupBox.
struct ArcadePanel<Content: View>: View {
    let title: String?
    let content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title.uppercased())
                    .font(Arcade.pixel(10))
                    .foregroundStyle(Arcade.lavender.color)
                    .accessibilityAddTraits(.isHeader)
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Arcade.panel.color, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Arcade.panelBorder.color, lineWidth: 2))
    }
}

/// A pixel-font title with a neon glow.
struct ArcadeTitle: View {
    let text: String
    let size: CGFloat
    let color: Arcade.RGB

    init(_ text: String, size: CGFloat = 22, color: Arcade.RGB = Arcade.teal) {
        self.text = text
        self.size = size
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(Arcade.pixel(size))
            .foregroundStyle(color.color)
            .shadow(color: color.color.opacity(0.7), radius: size / 3)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Choose one of a few options; replaces a segmented Picker, whose style can't be customised.
struct ArcadeSegmented<Value: Hashable>: View {
    let label: String
    @Binding var selection: Value
    /// `title` is shown in the pixel font; `spoken` is what VoiceOver says.
    let options: [(value: Value, title: String, spoken: String)]

    init(_ label: String, selection: Binding<Value>, options: [(value: Value, title: String, spoken: String)]) {
        self.label = label
        _selection = selection
        self.options = options
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(label).font(Arcade.body()).foregroundStyle(Arcade.text.color)
            Spacer(minLength: 12)
            HStack(spacing: 0) {
                ForEach(options.indices, id: \.self) { i in
                    let option = options[i]
                    let selected = option.value == selection
                    Button { selection = option.value } label: {
                        Text(option.title)
                            .font(Arcade.pixel(10))
                            .foregroundStyle(selected ? Arcade.bgBottom.color : Arcade.lavender.color)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(selected ? Arcade.teal.color : Arcade.bgBottom.color)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.spoken)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .overlay(Rectangle().strokeBorder(Arcade.panelBorder.color, lineWidth: 2))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(label)
        }
    }
}

private struct ArcadeField: ViewModifier {
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(Arcade.body())
            .foregroundStyle(Arcade.text.color)
            .focused($focused)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Arcade.bgBottom.color, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4)
                .strokeBorder(focused ? Arcade.teal.color : Arcade.panelBorder.color, lineWidth: 2))
    }
}

extension View {
    /// For TextFields: a dark well with a Teal border while focused.
    func arcadeField() -> some View { modifier(ArcadeField()) }
}
