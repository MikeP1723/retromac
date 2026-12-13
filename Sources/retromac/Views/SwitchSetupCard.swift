// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import RetromacCore
import SwiftUI

/// The guided Switch setup: the user installs Ryubing and adds their keys and firmware in it; retromac
/// only checks for the app and, after Done, sets Ryubing's few settings and adds Switch to ES-DE.
struct SwitchSetupCard: View {
    @Bindable var model: WizardModel
    @State private var status: Ryubing.Status = .notInstalled
    @State private var message: String?
    @State private var applied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            step(1, "Install Ryubing", done: status != .notInstalled) {
                if status == .notInstalled {
                    Link("Get Ryubing", destination: URL(string: "https://ryubing.org")!)
                        .foregroundStyle(Arcade.teal.color)
                    Text(Ryubing.installStep).foregroundStyle(Arcade.lavender.color)
                }
            }
            step(2, "Set up Ryubing", done: confirmed) {
                Text(Ryubing.setupStep).foregroundStyle(Arcade.lavender.color)
                HStack(spacing: 12) {
                    Button("OPEN RYUBING") { NSWorkspace.shared.open(model.paths.ryubingApp) }
                        .buttonStyle(.arcadeSecondary)
                        .accessibilityLabel("Open Ryubing")
                    Button("DONE") {
                        message = model.confirmSwitchSetup()
                        refresh()
                    }
                    .buttonStyle(.arcadeSecondary)
                    .accessibilityLabel("Done")
                }
                .disabled(status == .notInstalled)
                if let message {
                    Text(message).foregroundStyle(Arcade.gold.color)
                }
            }
            if confirmed, message == nil, let ready = readyText {
                step(3, "Ready", done: applied) {
                    Text(ready).foregroundStyle(status == .ready ? Arcade.lavender.color : Arcade.gold.color)
                }
            }
        }
        .padding(12)
        .background(Arcade.bgBottom.color, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Arcade.panelBorder.color, lineWidth: 1))
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private var confirmed: Bool { model.profile.switchSetup?.confirmed == true }

    private var readyText: String? {
        switch status {
        // Only once an apply wrote Ryubing's settings: a Done refused while Ryubing was open wrote nothing.
        case .ready: applied ? Ryubing.ready : nil
        case .noConfig: Ryubing.noConfig
        case .unknownVersion: Ryubing.unknownVersion
        case .notInstalled: nil
        }
    }

    private func refresh() {
        status = Ryubing.status(paths: model.paths)
        applied = RyubingRenderer.isApplied(model.profile, paths: model.paths)
    }

    private func step(_ n: Int, _ title: String, done: Bool, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("\(n). \(title)", systemImage: done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done ? Arcade.teal.color : Arcade.text.color)
            content()
        }
    }
}
