// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import RetromacCore
import SwiftUI
import UniformTypeIdentifiers

/// The game library: what's in it, and importing more.
struct LibraryView: View {
    @Bindable var app: AppModel
    @Bindable var games: GamesModel
    @State private var targeted = false
    @State private var showDetails = false
    @State private var showDatabases = false

    /// A network library is read-only: nothing is imported or converted there.
    private var readOnly: Bool { app.wizard.profile.isLibraryReadOnly }

    private var consoles: [(system: SystemID, count: Int)] {
        SystemID.allCases.compactMap { system in games.librarySystems[system].map { (system, $0) } }
    }

    var body: some View {
        ArcadeScreen {
            HStack {
                Button { app.screen = .home } label: { Text("◀ HOME") }
                    .buttonStyle(.arcadeSecondary)
                    .disabled(games.busy)
                    .accessibilityLabel("Home")
                Spacer()
                ArcadeTitle("GAME LIBRARY")
                Spacer()
                let total = consoles.reduce(0) { $0 + $1.count }
                Text(total > 0 ? "HI-SCORE \(total.formatted())" : " ")
                    .font(Arcade.pixel(10))
                    .foregroundStyle(Arcade.gold.color)
                    .accessibilityLabel("\(total) games")
                    .accessibilityHidden(total == 0)
            }
        } content: {
            VStack(alignment: .leading, spacing: 18) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 14) {
                    ForEach(consoles, id: \.system) { entry in
                        ConsoleTile(system: entry.system, count: entry.count)
                    }
                    Button {
                        app.wizard.step = .systems
                        app.screen = .wizard
                    } label: {
                        Text("+ ADD A\nCONSOLE")
                            .font(Arcade.pixel(10))
                            .multilineTextAlignment(.center)
                            .lineSpacing(6)
                            .foregroundStyle(Arcade.lavender.color)
                            .frame(maxWidth: .infinity, minHeight: 96)
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Arcade.panelBorder.color, style: StrokeStyle(lineWidth: 2, dash: [6])))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(games.busy)
                    .accessibilityLabel("Add a console")
                }
                HStack {
                    if let stats = app.libraryStats { Text(stats).foregroundStyle(Arcade.lavender.color) }
                    Spacer()
                    Button("Show in Finder") { app.showGamesInFinder() }.buttonStyle(.arcadeLink)
                }

                if readOnly {
                    Text("Games come from your network library, so Add Games is off. Turn the network library off to add games here.")
                        .foregroundStyle(Arcade.lavender.color)
                }

                VStack(spacing: 8) {
                    Text("INSERT GAMES")
                        .font(Arcade.pixel(16))
                        .foregroundStyle(Arcade.teal.color)
                        .shadow(color: Arcade.teal.color.opacity(0.6), radius: 6)
                    Text("Drop games, folders or .zip files here").foregroundStyle(Arcade.lavender.color)
                }
                .frame(maxWidth: .infinity, minHeight: 110)
                .background(Arcade.teal.color.opacity(targeted ? 0.16 : 0.05), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Arcade.teal.color.opacity(targeted ? 1 : 0.7), style: StrokeStyle(lineWidth: 3, dash: [8, 6])))
                .opacity(readOnly ? 0.4 : 1)
                .dropDestination(for: URL.self) { urls, _ in
                    guard !games.committing, !games.updatingDats, !readOnly else { return false }
                    Task { await games.analyze(urls) }
                    return true
                } isTargeted: { targeted = $0 }
                .accessibilityElement(children: .combine)

                HStack(spacing: 14) {
                    Button { chooseFolder() } label: { Label("IMPORT FOLDER", systemImage: "folder.badge.plus") }
                        .buttonStyle(.arcadePrimary)
                        .disabled(games.busy || readOnly)
                        .accessibilityLabel("Import folder")
                    Button("CHOOSE FILES") { chooseFiles() }
                        .buttonStyle(.arcadeSecondary)
                        .disabled(games.busy || readOnly)
                        .accessibilityLabel("Choose files")
                    Spacer()
                }

                if let progress = games.scanProgress {
                    HStack(spacing: 12) {
                        if progress.total > 0 {
                            ProgressView(value: Double(progress.scanned), total: Double(max(progress.total, 1)))
                                .progressViewStyle(.arcade)
                            Text("Scanning \(progress.scanned.formatted()) of \(progress.total.formatted()) files…")
                                .foregroundStyle(Arcade.lavender.color).monospacedDigit()
                        } else {
                            ProgressView().progressViewStyle(.arcade)
                            Text("Looking for games…").foregroundStyle(Arcade.lavender.color)
                        }
                        Button("CANCEL") { games.cancel() }
                            .buttonStyle(.arcadeSecondary)
                            .accessibilityLabel("Cancel")
                    }
                } else if let summary = games.summary {
                    SummaryCard(summary: summary, games: games, enabled: app.wizard.profile.systems, showDetails: $showDetails)
                }

                if let message = games.message {
                    Text(message).foregroundStyle(message.hasPrefix("Not enough") ? Arcade.error.color : Arcade.lavender.color)
                }

                if !readOnly, games.convertibleCount > 0 || games.converting {
                    ArcadePanel("Save space") {
                        HStack(spacing: 12) {
                            Button("SHRINK DISC GAMES") { Task { await games.convertToCHD() } }
                                .buttonStyle(.arcadeSecondary)
                                .disabled(games.busy)
                                .accessibilityLabel("Shrink disc games")
                            if let progress = games.convertProgress {
                                ProgressView().progressViewStyle(.arcade)
                                Text(progress).foregroundStyle(Arcade.lavender.color).lineLimit(1).truncationMode(.middle)
                            }
                        }
                        Text("Converts PlayStation and Saturn discs to CHD, which usually takes about half the space. The first time, retromac installs the chdman tool with Homebrew. Each game takes a minute or two.")
                            .foregroundStyle(Arcade.lavender.color)
                    }
                }

                NetworkLibrarySection(app: app)

                DisclosureGroup(isExpanded: $showDatabases) {
                    ArcadePanel {
                        ForEach(SystemID.allCases.filter { DatUpdater.sources[$0] != nil }, id: \.self) { system in
                            HStack {
                                Text(system.displayName)
                                Spacer()
                                if let dat = games.dats[system] {
                                    let date = games.updated(system).map { " · updated \($0.formatted(date: .abbreviated, time: .omitted))" } ?? ""
                                    Text("\((dat.entries.count + dat.serials.count).formatted()) entries\(date)").foregroundStyle(Arcade.lavender.color)
                                } else {
                                    Text("Not downloaded").foregroundStyle(Arcade.lavender.color)
                                }
                            }
                        }
                        HStack(spacing: 12) {
                            Button("UPDATE DATABASES") { Task { await games.updateDats() } }
                                .buttonStyle(.arcadeSecondary)
                                .disabled(games.busy)
                                .accessibilityLabel("Update game databases")
                            Button("IMPORT DAT FILES") { chooseDats() }
                                .buttonStyle(.arcadeSecondary)
                                .disabled(games.busy)
                                .accessibilityLabel("Import DAT files")
                            if let progress = games.datProgress { Text(progress).foregroundStyle(Arcade.lavender.color) }
                            if let error = games.datError { Text(error).foregroundStyle(Arcade.error.color) }
                        }
                        Text("Game databases name your games. They download from libretro-database on GitHub.")
                            .foregroundStyle(Arcade.lavender.color)
                    }
                } label: {
                    Text("GAME DATABASES").accessibilityLabel("Game databases")
                }
                .disclosureGroupStyle(.arcade)
            }
            .padding(.bottom, 16)
        }
        .task {
            await app.refreshLibraryStats()
            games.refreshConvertible()
        }
        .onChange(of: games.converting) { _, converting in
            if !converting { Task { await app.refreshLibraryStats() } }
        }
        .onChange(of: games.committing) { _, committing in
            if !committing {
                games.refreshConvertible()
                Task { await app.refreshLibraryStats() }
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Import"
        panel.message = "Choose a folder of games. retromac copies them and leaves the originals where they are."
        if panel.runModal() == .OK, let url = panel.url { Task { await games.analyze([url]) } }
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        if panel.runModal() == .OK { Task { await games.analyze(panel.urls) } }
    }

    private func chooseDats() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [UTType(filenameExtension: "dat") ?? .data, .xml, .zip]
        if panel.runModal() == .OK { games.importDats(panel.urls) }
    }
}

private struct SummaryCard: View {
    let summary: ImportSummary
    @Bindable var games: GamesModel
    let enabled: Set<SystemID>
    @Binding var showDetails: Bool

    var body: some View {
        ArcadePanel {
            Text(headline).font(Arcade.body(15).weight(.semibold))
            Text(detail).foregroundStyle(Arcade.lavender.color)
            HStack(spacing: 12) {
                DisclosureGroup("DETAILS", isExpanded: $showDetails) { EmptyView() }
                    .disclosureGroupStyle(.arcade)
                    .fixedSize()
                    .accessibilityLabel("Show details")
                Spacer()
                Button("CLEAR") { games.clear() }
                    .buttonStyle(.arcadeSecondary)
                    .disabled(games.busy)
                    .accessibilityLabel("Clear")
                Button("IMPORT ALL") { Task { await games.commit() } }
                    .buttonStyle(.arcadePrimary)
                    .disabled(games.toAdd == 0 || games.busy || games.readOnly())
                    .accessibilityLabel("Import all")
            }
            if showDetails {
                List(games.candidates) { item in
                    CandidateRow(item: item, enabledSystems: enabled, installable: games.installable)
                        .listRowBackground(Color.clear)
                }
                .scrollContentBackground(.hidden)
                .background(Arcade.bgBottom.color, in: RoundedRectangle(cornerRadius: 4))
                .frame(minHeight: 160)
            }
        }
    }

    private var headline: String {
        let found = summary.identified + summary.unverified
        if found == 0 && summary.bios > 0 { return "Found \(summary.bios.formatted()) BIOS file\(summary.bios == 1 ? "" : "s") to add" }
        return found == 0 ? "No new games found" : "Found \(found.formatted()) game\(found == 1 ? "" : "s") to import"
    }

    private var detail: String {
        var parts: [String] = []
        if summary.identified > 0 { parts.append("\(summary.identified.formatted()) found in the databases") }
        if summary.unverified > 0 { parts.append("\(summary.unverified.formatted()) not in a database") }
        if summary.bios > 0 { parts.append("\(summary.bios.formatted()) BIOS files") }
        if summary.duplicates > 0 { parts.append("\(summary.duplicates.formatted()) already in your library") }
        if summary.unidentified > 0 { parts.append("\(summary.unidentified.formatted()) not recognized") }
        if summary.skipped > 0 { parts.append("\(summary.skipped.formatted()) other files skipped") }
        if summary.failed > 0 { parts.append("\(summary.failed.formatted()) couldn't be read") }
        if summary.bytesToCopy > 0 { parts.append("\(ByteCountFormatter.string(fromByteCount: summary.bytesToCopy, countStyle: .file)) to copy") }
        return parts.joined(separator: " · ")
    }
}

struct CandidateRow: View {
    let item: ImportCandidate
    let enabledSystems: Set<SystemID>
    let installable: Set<SystemID>

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: icon.name).foregroundStyle(icon.color)
                Text(item.source).foregroundStyle(Arcade.text.color).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(detail).foregroundStyle(Arcade.lavender.color).lineLimit(1).truncationMode(.middle)
            }
            if let system = item.status.system, !installable.contains(system) {
                Text("\(name(system)) emulator arrives in a later update — this game is filed and waiting.")
                    .foregroundStyle(Arcade.lavender.color)
            } else if let system = item.status.system, !enabledSystems.contains(system) {
                Text("\(name(system)) isn't set up — enable it on the Systems step.")
                    .foregroundStyle(Arcade.gold.color)
            }
        }
    }

    private func name(_ system: SystemID) -> String { system.displayName }

    private var icon: (name: String, color: Color) {
        switch item.status {
        case .identified: ("checkmark.circle.fill", Arcade.teal.color)
        case .bios: ("cpu", Arcade.teal.color)
        case .unverified: ("circle.fill", Arcade.gold.color)
        case .duplicate, .notAGame, .unsupported: ("minus.circle", Arcade.lavender.color)
        case .unidentified: ("questionmark.circle.fill", Arcade.gold.color)
        case .failed: ("xmark.octagon.fill", Arcade.error.color)
        }
    }

    private var detail: String {
        let file = item.destination?.deletingPathExtension().lastPathComponent ?? ""
        switch item.status {
        case .identified(let system, let title): return "→ \(name(system)) · \(title)"
        case .unverified(let system): return "→ \(name(system)) · \(file) (not in database)"
        case .bios(let system, let region): return region.isEmpty ? "→ BIOS · \(name(system))" : "→ BIOS · \(name(system)) (\(region))"
        case .duplicate: return "already in library"
        case .unidentified(let reason): return "→ _Unidentified (\(reason))"
        case .notAGame: return "not a game file"
        case .unsupported(let system): return "\(name(system)) isn't supported"
        case .failed(let reason): return reason
        }
    }
}

/// A console in the library: cartridge-shaped for cartridge consoles, with a disc for disc ones.
private struct ConsoleTile: View {
    let system: SystemID
    let count: Int

    var body: some View {
        let color = Arcade.accent(for: system).color
        VStack(alignment: .leading, spacing: 10) {
            if system.isCartridge {
                Rectangle()
                    .fill(color)
                    .frame(height: 6)
                    .mask(HStack(spacing: 4) { ForEach(0..<14, id: \.self) { _ in Rectangle() } })
            } else {
                Circle()
                    .strokeBorder(color, lineWidth: 3)
                    .background(Circle().fill(Arcade.bgBottom.color).padding(7))
                    .frame(width: 20, height: 20)
            }
            Spacer(minLength: 0)
            Text(system.arcadeName).font(Arcade.pixel(11)).foregroundStyle(Arcade.text.color)
            Text(count.formatted()).font(Arcade.pixel(16)).foregroundStyle(color)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
        .background(Arcade.panel.color, in: UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 2, bottomTrailingRadius: 2, topTrailingRadius: 8))
        .overlay(UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 2, bottomTrailingRadius: 2, topTrailingRadius: 8)
            .strokeBorder(color, lineWidth: 2))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(system.displayName), \(count) games")
    }
}
