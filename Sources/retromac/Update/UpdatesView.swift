// SPDX-License-Identifier: GPL-3.0-or-later
import RetromacCore
import SwiftUI

struct UpdatesView: View {
    @Bindable var model: UpdateModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ArcadeScreen {
            HStack {
                ArcadeTitle("UPDATES")
                Spacer()
            }
        } content: {
            VStack(alignment: .leading, spacing: 14) {
                if let error = model.error {
                    Text(error).foregroundStyle(Arcade.error.color).textSelection(.enabled)
                }

                if let update = model.plan?.retromacUpdate {
                    ArcadePanel("retromac") {
                        HStack(spacing: 12) {
                            Text("retromac \(model.appVersion) → \(update.version)")
                            Spacer()
                            Button("UPDATE & RELAUNCH") { Task { await model.updateSelf() } }
                                .buttonStyle(.arcadePrimary)
                                .disabled(model.busy)
                                .accessibilityLabel("Update and relaunch")
                        }
                    }
                }

                if let required = model.plan?.blockedByMinAppVersion {
                    Text("This update needs retromac \(required) or newer. Update retromac first.")
                        .foregroundStyle(Arcade.gold.color)
                } else if let updates = model.plan?.updates, !updates.isEmpty {
                    ArcadePanel("Emulators and cores") {
                        ForEach(updates) { update in
                            ComponentRow(update: update, model: model)
                        }
                    }
                } else if model.plan != nil && model.plan?.retromacUpdate == nil {
                    Text("Everything is up to date.").foregroundStyle(Arcade.lavender.color)
                }

                if !model.revertible.isEmpty {
                    ArcadePanel("Installed") {
                        ForEach(model.revertible, id: \.self) { id in
                            HStack {
                                Text(id)
                                Spacer()
                                Button("REVERT") { model.revert(id) }
                                    .buttonStyle(.arcadeSecondary)
                                    .disabled(model.busy)
                                    .accessibilityLabel("Revert \(id)")
                            }
                        }
                    }
                }

                if !model.log.isEmpty {
                    ScrollView {
                        Text(model.log.joined(separator: "\n"))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Arcade.teal.color)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                    }
                    .frame(maxHeight: 120)
                    .background(Arcade.bgBottom.color, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Arcade.panelBorder.color, lineWidth: 2))
                }
            }
        } footer: {
            HStack(spacing: 12) {
                Button("CHECK AGAIN") { Task { await model.check(force: true) } }
                    .buttonStyle(.arcadeSecondary)
                    .disabled(model.busy)
                    .accessibilityLabel("Check again")
                if model.busy { ProgressView().progressViewStyle(.arcade) }
                Spacer()
                Button("CLOSE") { dismiss() }
                    .buttonStyle(.arcadeSecondary)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Close")
                // Pink unless retromac's own update above already is the main action.
                Button("UPDATE SELECTED") { Task { await model.applySelected() } }
                    .buttonStyle(model.plan?.retromacUpdate == nil ? .arcadePrimary : .arcadeSecondary)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.busy || model.selected.isEmpty || model.plan?.blockedByMinAppVersion != nil)
                    .accessibilityLabel("Update selected")
            }
        }
        .background { ArcadeBackground() }
        .frame(minWidth: 520, minHeight: 420)
    }
}

private struct ComponentRow: View {
    let update: ComponentUpdate
    @Bindable var model: UpdateModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding(
                get: { model.selected.contains(update.id) },
                set: { on in
                    if on { model.selected.insert(update.id) } else { model.selected.remove(update.id) }
                })) {
                Text("\(update.id)  \(update.installed) → \(update.available)")
            }
            .toggleStyle(.arcade)
            .disabled(!update.managed && !model.adopt.contains(update.id))

            if !update.managed {
                Toggle("Adopt", isOn: Binding(
                    get: { model.adopt.contains(update.id) },
                    set: { on in
                        if on {
                            model.adopt.insert(update.id)
                        } else {
                            model.adopt.remove(update.id)
                            model.selected.remove(update.id)
                        }
                    }))
                    .toggleStyle(.arcade)
                Text("Replaces your existing copy; the old one is kept and can be reverted.")
                    .foregroundStyle(Arcade.lavender.color)
            }
            if let previous = update.previousLicense {
                Text("License changed from \(previous) to \(update.license)").foregroundStyle(Arcade.error.color)
            }
            if update.requiresRosetta {
                Text("Needs Rosetta").foregroundStyle(Arcade.gold.color)
            }
        }
    }
}
