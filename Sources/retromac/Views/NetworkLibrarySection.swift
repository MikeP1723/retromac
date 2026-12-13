// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import RetromacCore
import SwiftUI

/// Library › Advanced: use a server share as the game library, read-only.
struct NetworkLibrarySection: View {
    @Bindable var app: AppModel
    @State private var expanded = false
    @State private var address = ""
    @State private var checking = false
    @State private var check: AppModel.NetworkCheck?
    @State private var error: String?

    static let readOnlyNote = "retromac only reads from this folder. It never adds, moves, converts or deletes anything there. Multi-disc PS1 and Saturn games need their .m3u playlist, and .bin discs their .cue, already on the share."

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            ArcadePanel {
                if let network = app.wizard.profile.networkLibrary {
                    Text("Games come from \(network.url.absoluteString.removingPercentEncoding ?? network.url.absoluteString).")
                    HStack(spacing: 12) {
                        Button("TURN OFF") { error = app.switchLibrary { $0.useLocalLibrary() } }
                            .buttonStyle(.arcadeSecondary)
                            .accessibilityLabel("Turn off network library")
                        if case .notConnected = app.networkStatus {
                            Button("RECONNECT") { Task { await app.connectNetworkLibrary() } }
                                .buttonStyle(.arcadeSecondary)
                                .accessibilityLabel("Reconnect")
                        }
                    }
                } else {
                    HStack(spacing: 12) {
                        TextField("smb://server/share/folder", text: $address)
                            .arcadeField()
                            .onSubmit(connect)
                        Button("CONNECT", action: connect)
                            .buttonStyle(.arcadeSecondary)
                            .disabled(checking || address.isEmpty)
                            .accessibilityLabel("Connect")
                        Button("BROWSE", action: browse)
                            .buttonStyle(.arcadeSecondary)
                            .disabled(checking)
                            .accessibilityLabel("Browse")
                        if checking { ProgressView().progressViewStyle(.arcade) }
                    }
                    if case .found(let url, let folder, let consoles, let other) = check {
                        Text(consoles.isEmpty ? "No console folders found. Name them like snes, psx, gc."
                             : "Found: " + consoles.map(\.displayName).joined(separator: ", "))
                        if !other.isEmpty {
                            Text("Not used: " + other.joined(separator: ", ")).foregroundStyle(Arcade.lavender.color)
                        }
                        Text("Expected folder names: " + SystemID.allCases.map(\.rawValue).joined(separator: ", "))
                            .foregroundStyle(Arcade.lavender.color)
                        Button("USE THIS LIBRARY") { error = app.switchLibrary { $0.useNetworkLibrary(url, at: folder) } }
                            .buttonStyle(.arcadePrimary)
                            .disabled(consoles.isEmpty)
                            .accessibilityLabel("Use this library")
                    } else if case .failed(let message) = check {
                        Text(message).foregroundStyle(Arcade.error.color)
                    }
                }
                if let error { Text(error).foregroundStyle(Arcade.error.color) }
                Text(Self.readOnlyNote).foregroundStyle(Arcade.lavender.color)
            }
        } label: {
            Text("ADVANCED: NETWORK LIBRARY").accessibilityLabel("Advanced: network library")
        }
        .disclosureGroupStyle(.arcade)
    }

    /// The folder panel's sidebar lists servers under Network; the picked folder's share address is filled in.
    private func browse() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = URL(filePath: "/Volumes", directoryHint: .isDirectory)
        panel.prompt = "Choose"
        panel.message = "Choose your games folder on a network share. Your servers are under Network in the sidebar."
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        guard let url = NetworkLibrary.address(forMountedFolder: folder) else {
            check = .failed("That folder isn't on a network share. Choose one under Network in the sidebar.")
            return
        }
        address = url.absoluteString.removingPercentEncoding ?? url.absoluteString
        connect()
    }

    private func connect() {
        guard !checking else { return }
        checking = true
        error = nil
        Task {
            check = await app.checkNetworkLibrary(address)
            checking = false
        }
    }
}
