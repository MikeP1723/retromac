// SPDX-License-Identifier: GPL-3.0-or-later
import RetromacCore
import SwiftUI

struct ControllersStep: View {
    @Bindable var model: WizardModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ArcadePanel("Connected controllers") {
                if model.profile.controllers.isEmpty {
                    Text("No controllers found — pair one in System Settings › Bluetooth, then it appears here.")
                        .foregroundStyle(Arcade.lavender.color)
                }
                ForEach(Array(model.profile.controllers.enumerated()), id: \.offset) { index, pad in
                    ArcadeRow("Player \(index + 1)", pad.deviceName)
                }
            }
            ArcadePanel("Face buttons") {
                Picker("Face buttons", selection: $model.profile.facePolicy) {
                    Text("Match button position").tag(FacePolicy.position)
                    Text("Match button label (Xbox pads)").tag(FacePolicy.label)
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                .foregroundStyle(Arcade.text.color)
                .tint(Arcade.teal.color)
                Text("Label matching applies only when every connected pad is an Xbox controller.")
                    .foregroundStyle(Arcade.lavender.color)
            }
            ArcadePanel("Swapped buttons") {
                Toggle("Swap A/B and X/Y", isOn: Binding(
                    get: { model.profile.swapsFaceButtons },
                    set: { model.profile.swapFaceButtons = $0 }))
                    .toggleStyle(.arcade)
                Text("Turn on if the buttons come out swapped in games, as they do with Switch-style controllers like the 8BitDo Ultimate C. Applies to NES through Wii and PS2 games. Switch games already match; Xbox games aren't covered yet.")
                    .foregroundStyle(Arcade.lavender.color)
            }
        }
    }
}
