// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

@main
struct RetromacApp: App {
    @State private var app: AppModel

    init() {
        // Lets `swift run retromac` show a normal window and Dock icon outside an .app bundle.
        NSApplication.shared.setActivationPolicy(.regular)
        // Arcade Night is dark-only; this also darkens the open panel, menus and sheets.
        NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        ArcadeFont.register()
        _app = State(initialValue: AppModel())
    }

    var body: some Scene {
        WindowGroup("retromac") {
            RootView(app: app, updates: app.updates)
                .frame(minWidth: 640, minHeight: 520)
                .task {
                    app.retryPendingApply()
                    await app.connectNetworkLibrary()
                    app.wizard.repairConsoleAgent()
                    await app.updates.check(force: false)
                }
        }
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    app.updates.showSheet = true
                    Task { await app.updates.check(force: true) }
                }
                .keyboardShortcut("u")
            }
        }
    }
}

struct RootView: View {
    @Bindable var app: AppModel
    @Bindable var updates: UpdateModel

    var body: some View {
        Group {
            switch app.screen {
            case .migrating: MigrationView(app: app)
            case .wizard: WizardView(app: app, model: app.wizard)
            case .home: HomeView(app: app, updates: updates)
            case .library: LibraryView(app: app, games: app.games)
            }
        }
        .background { ArcadeBackground() }
        .sheet(isPresented: $updates.showSheet) { UpdatesView(model: updates) }
    }
}

struct WizardView: View {
    @Bindable var app: AppModel
    @Bindable var model: WizardModel

    var body: some View {
        ArcadeScreen {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    // Every stage's name when they fit; otherwise numbers, with the current stage named.
                    ViewThatFits(in: .horizontal) {
                        stageBar(compact: false)
                        stageBar(compact: true)
                    }
                    Spacer(minLength: 8)
                    if app.isSetUp {
                        Button { app.screen = .home } label: { Text("HOME") }
                            .buttonStyle(.arcadeSecondary)
                            .disabled(model.busy)
                            .accessibilityLabel("Home")
                    }
                }
                if let error = model.loadError {
                    Text(error).foregroundStyle(Arcade.error.color)
                }
                if let notice = model.notice {
                    Label(notice, systemImage: "info.circle").foregroundStyle(Arcade.lavender.color)
                }
            }
        } content: {
            Group {
                switch model.step {
                case .display: DisplayStep(model: model)
                case .systems: SystemsStep(model: model)
                case .controllers: ControllersStep(model: model)
                case .console: ConsoleStep(model: model, console: model.console)
                case .apply: ApplyStep(model: model)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        } footer: {
            HStack {
                Button("◀ BACK") { model.step = WizardModel.Step(rawValue: model.step.rawValue - 1) ?? .display }
                    .buttonStyle(.arcadeSecondary)
                    .disabled(model.step == .display || model.busy)
                    .accessibilityLabel("Back")
                Spacer()
                if model.step != .apply {
                    Button("NEXT ▶") { model.step = WizardModel.Step(rawValue: model.step.rawValue + 1) ?? .apply }
                        .buttonStyle(.arcadePrimary)
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.busy)
                        .accessibilityLabel("Next")
                } else {
                    // Pink once there's nothing left to install; until then INSTALL & APPLY is the main action.
                    Button("CONTINUE ▶") { app.screen = .home }
                        .buttonStyle(model.applied ? .arcadePrimary : .arcadeSecondary)
                        .disabled(model.busy || !(model.applied || app.isSetUp))
                        .accessibilityLabel("Continue")
                }
            }
        }
    }

    private func stageBar(compact: Bool) -> some View {
        HStack(spacing: 8) {
            ForEach(WizardModel.Step.allCases, id: \.self) { step in
                let current = step == model.step
                Button { model.step = step } label: {
                    Text(compact && !current ? "\(step.rawValue + 1)" : step.stageTitle)
                        .font(Arcade.pixel(9))
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(current ? Arcade.bgBottom.color : Arcade.lavender.color)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(current ? Arcade.teal.color : Arcade.panel.color, in: RoundedRectangle(cornerRadius: 3))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(model.busy)
                .accessibilityLabel(step.title)
                .accessibilityAddTraits(current ? .isSelected : [])
            }
        }
    }
}
