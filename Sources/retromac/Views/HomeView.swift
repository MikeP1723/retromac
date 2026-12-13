// SPDX-License-Identifier: GPL-3.0-or-later
import RetromacCore
import SwiftUI

/// What retromac opens to once it's set up.
struct HomeView: View {
    @Bindable var app: AppModel
    @Bindable var updates: UpdateModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func statusLine(games: Int, consoles: Int) -> String {
        guard games > 0 else { return "NO GAMES YET" }
        return "\(games.formatted()) GAME\(games == 1 ? "" : "S") · \(consoles) CONSOLE\(consoles == 1 ? "" : "S")"
    }

    /// Counts are only meaningful once the library is reachable and has been counted
    /// (a big local library takes a moment; until then it isn't "no games").
    private var libraryReachable: Bool {
        (app.networkStatus == .local || app.networkStatus == .connected) && app.libraryStats != nil
    }

    private var updateCount: Int {
        (updates.plan?.updates.count ?? 0) + (updates.plan?.retromacUpdate == nil ? 0 : 1)
    }

    private var consoles: [(system: SystemID, count: Int)] {
        SystemID.allCases.compactMap { system in app.games.librarySystems[system].map { (system, $0) } }
    }

    var body: some View {
        ArcadeScreen(centered: true) {
            VStack(spacing: 8) {
                if updates.hasUpdates {
                    banner(Arcade.gold) {
                        Label("Updates available", systemImage: "arrow.down.circle")
                        Spacer()
                        Button("SHOW") { updates.showSheet = true }
                            .buttonStyle(.arcadeAttention)
                            .accessibilityLabel("Show updates")
                    }
                }
                if case .notConnected(let reason) = app.networkStatus {
                    banner(Arcade.error) {
                        Label(AppModel.notConnected, systemImage: "externaldrive.badge.xmark")
                        Text(reason).foregroundStyle(Arcade.lavender.color).lineLimit(1)
                        Spacer()
                        Button("RECONNECT") { Task { await app.connectNetworkLibrary() } }
                            .buttonStyle(.arcadeSecondary)
                            .accessibilityLabel("Reconnect")
                    }
                }
            }
        } content: {
            VStack(spacing: 26) {
                ArcadeTitle("RETROMAC", size: 44)
                    .accessibilityLabel("retromac")
                Group {
                    if libraryReachable {
                        Text(Self.statusLine(games: consoles.reduce(0) { $0 + $1.count }, consoles: consoles.count))
                            .font(Arcade.pixel(11))
                    } else {
                        Text(app.libraryStats ?? " ").font(Arcade.body())
                    }
                }
                .foregroundStyle(Arcade.lavender.color)

                Button { Task { await app.play() } } label: {
                    HStack(spacing: 16) {
                        Image(systemName: "play.fill").font(.system(size: 22))
                        TimelineView(.periodic(from: .now, by: 0.55)) { context in
                            let dim = !reduceMotion && app.canPlay
                                && Int(context.date.timeIntervalSinceReferenceDate / 0.55) % 2 == 1
                            Text("PRESS START").font(Arcade.pixel(24)).opacity(dim ? 0.45 : 1)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.arcadePrimary)
                .keyboardShortcut(.defaultAction)
                .disabled(!app.canPlay)
                .help(app.canPlay ? "Open your games on the big screen" : "Finish setup in Settings first")
                .accessibilityLabel("Play")

                if libraryReachable, !consoles.isEmpty {
                    FlowRow(spacing: 10) {
                        ForEach(consoles, id: \.system) { entry in
                            let color = Arcade.accent(for: entry.system).color
                            Text("\(entry.system.arcadeName) \(entry.count)")
                                .font(Arcade.pixel(10))
                                .foregroundStyle(color)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(color, lineWidth: 2))
                                .accessibilityLabel("\(entry.system.displayName), \(entry.count) games")
                        }
                    }
                    .frame(maxWidth: 680)
                }

                HStack(spacing: 14) {
                    Button { app.screen = .library } label: { Label("LIBRARY", systemImage: "square.grid.2x2") }
                        .buttonStyle(.arcadeSecondary)
                        .accessibilityLabel("Library")
                    Button { app.wizard.step = .display; app.screen = .wizard } label: { Label("SETTINGS", systemImage: "gearshape") }
                        .buttonStyle(.arcadeSecondary)
                        .accessibilityLabel("Settings")
                    Button {
                        updates.showSheet = true
                        Task { await updates.check(force: true) }
                    } label: {
                        Label(updates.hasUpdates ? "\(updateCount) UPDATE\(updateCount == 1 ? "" : "S")" : "UPDATES",
                              systemImage: "arrow.down.to.line")
                    }
                    .buttonStyle(updates.hasUpdates ? .arcadeAttention : .arcadeSecondary)
                    .accessibilityLabel("Updates")
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        } footer: {
            HStack {
                if libraryReachable { Text(app.libraryStats ?? " ").foregroundStyle(Arcade.lavender.color) }
                Spacer()
                Button("Show Games in Finder") { app.showGamesInFinder() }.buttonStyle(.arcadeLink)
            }
        }
        .task { await app.refreshLibraryStats() }
        .arcadeDialog(app.playAlert ?? "", isPresented: Binding(get: { app.playAlert != nil }, set: { if !$0 { app.playAlert = nil } }),
                      message: { if case .notConnected(let reason) = app.networkStatus { reason } else { nil } }(),
                      buttons: [ArcadeDialogButton(title: "Try again", role: .primary) { Task { await app.play() } },
                                ArcadeDialogButton(title: "Cancel", role: .cancel) {}])
    }

    private func banner(_ color: Arcade.RGB, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 10) { content() }
            .font(Arcade.body())
            .foregroundStyle(color.color)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(color.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(color.color, lineWidth: 1))
    }
}

/// Lays children left to right, wrapping onto new rows, each row centred.
struct FlowRow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(subviews, width: proposal.width ?? .infinity)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            var x = bounds.minX + (bounds.width - row.width) / 2
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func rows(_ subviews: Subviews, width: CGFloat) -> [(indices: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(indices: [Int], width: CGFloat, height: CGFloat)] = []
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if let last = rows.last, last.width + spacing + size.width <= width {
                rows[rows.count - 1] = (last.indices + [index], last.width + spacing + size.width, max(last.height, size.height))
            } else {
                rows.append(([index], size.width, size.height))
            }
        }
        return rows
    }
}
