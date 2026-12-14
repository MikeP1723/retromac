// SPDX-License-Identifier: GPL-3.0-or-later
import RetromacCore
import SwiftUI

struct DisplayStep: View {
    @Bindable var model: WizardModel
    @AppStorage(ScreenEffect.defaultsKey) private var screenEffect = ScreenEffect.standard.rawValue

    /// Unknown stored values read as the default.
    private var effect: Binding<ScreenEffect> {
        Binding { ScreenEffect(rawValue: screenEffect) ?? .standard } set: { screenEffect = $0.rawValue }
    }

    var body: some View {
        let d = model.profile.display
        VStack(alignment: .leading, spacing: 16) {
            ArcadePanel("Detected") {
                ArcadeRow("Resolution", "\(d.widthPx) × \(d.heightPx)")
                ArcadeRow("Refresh rate", "\(Int(d.refreshHz)) Hz")
                ArcadeRow("HDR", d.hdr ? "Yes" : "No")
                ArcadeRow("Variable refresh", d.vrr ? "Yes" : "No")
            }
            ArcadePanel("Your setup") {
                ArcadeRow("Screen size (inches, diagonal)") {
                    TextField("Screen size", value: $model.profile.display.diagonalInches, format: .number)
                        .arcadeField()
                        .frame(width: 90)
                }
                ArcadeRow("Seating distance (inches)") {
                    TextField("Seating distance", value: $model.profile.display.distanceInches, format: .number)
                        .arcadeField()
                        .frame(width: 90)
                }
                ArcadeSegmented("Look", selection: $model.profile.look, options: [
                    (Look.crisp, "CRISP", "Crisp pixels"),
                    (Look.crt, "CRT", "CRT look"),
                    (Look.smooth, "SMOOTH", "Smooth"),
                ])
                ArcadeRow("Shader", model.shaderDescription)
                ArcadeRow("Pixels per degree", model.pixelsPerDegree.formatted(.number.precision(.fractionLength(0))))
            }
            ArcadePanel("retromac's screen") {
                ArcadeSegmented("Screen effect", selection: effect, options: [
                    (ScreenEffect.full, ScreenEffect.full.title, "Full"),
                    (ScreenEffect.light, ScreenEffect.light.title, "Light"),
                    (ScreenEffect.off, ScreenEffect.off.title, "Off"),
                ])
                Text("Scanlines and glow over retromac's own windows. Your games aren't affected.")
                    .foregroundStyle(Arcade.lavender.color)
            }
        }
    }
}

/// A label on the left and a value or control on the right, in place of LabeledContent.
struct ArcadeRow<Value: View>: View {
    let label: String
    let value: Value

    init(_ label: String, @ViewBuilder value: () -> Value) {
        self.label = label
        self.value = value()
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(label).foregroundStyle(Arcade.lavender.color)
            Spacer(minLength: 12)
            value
        }
    }
}

extension ArcadeRow where Value == Text {
    init(_ label: String, _ value: String) {
        self.init(label) { Text(value).foregroundStyle(Arcade.text.color) }
    }
}
