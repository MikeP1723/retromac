// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Shown once while an older install is moved into retromac's own folder.
struct MigrationView: View {
    @Bindable var app: AppModel

    var body: some View {
        ArcadeScreen(centered: true) {
            EmptyView()
        } content: {
            VStack(spacing: 20) {
                if let error = app.migrationError {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 36))
                        .foregroundStyle(Arcade.gold.color)
                        .accessibilityHidden(true)
                    Text(error).foregroundStyle(Arcade.error.color).multilineTextAlignment(.center)
                    Button("TRY AGAIN") { Task { await app.migrate() } }
                        .buttonStyle(.arcadePrimary)
                        .accessibilityLabel("Try again")
                } else {
                    ArcadeTitle("PLEASE WAIT")
                    ProgressView().progressViewStyle(.arcade)
                    Text("Updating retromac's files…").foregroundStyle(Arcade.text.color)
                    Text("Your games and settings are moving into retromac's own folder. This only happens once.")
                        .foregroundStyle(Arcade.lavender.color)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
        }
        .task { if app.migrationError == nil { await app.migrate() } }
    }
}
