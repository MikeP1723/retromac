// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct ApplyStep: View {
    @Bindable var model: WizardModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Button("INSTALL & APPLY") { Task { await model.installAndApply() } }
                    .buttonStyle(.arcadePrimary)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.busy || model.loadError != nil)
                    .accessibilityLabel("Install and apply")
                if model.busy { ProgressView().progressViewStyle(.arcade) }
                Spacer()
                Menu("Restore previous config") {
                    ForEach(model.backups, id: \.self) { snapshot in
                        Button(snapshot.lastPathComponent) { model.restore(snapshot) }
                    }
                }
                .disabled(model.backups.isEmpty || model.busy)
                .fixedSize()
            }
            ScrollView {
                Text(model.log.joined(separator: "\n"))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Arcade.teal.color)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            // A fixed height so the log scrolls in place and new lines (errors included) stay in view.
            .frame(height: 240)
            .defaultScrollAnchor(.bottom)
            .background(Arcade.bgBottom.color, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Arcade.panelBorder.color, lineWidth: 2))
        }
    }
}
