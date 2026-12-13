// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct ArcadeDialogButton: Identifiable {
    enum Role { case primary, cancel, normal }
    let id = UUID()
    let title: String
    let role: Role
    let action: () -> Void

    /// macOS order: Cancel first, the default action last.
    static func ordered(_ buttons: [ArcadeDialogButton]) -> [ArcadeDialogButton] {
        buttons.filter { $0.role == .cancel } + buttons.filter { $0.role == .normal } + buttons.filter { $0.role == .primary }
    }
}

/// An in-window alert drawn in the arcade style.
private struct ArcadeDialog: ViewModifier {
    let title: String
    @Binding var isPresented: Bool
    let message: String?
    let buttons: [ArcadeDialogButton]

    func body(content: Content) -> some View {
        // Everything behind the dialog is inert and hidden from VoiceOver while it's up, as with a system alert;
        // that also takes away any default-button shortcut underneath, so Return reaches the dialog.
        content
            .disabled(isPresented)
            .accessibilityHidden(isPresented)
            .onChange(of: isPresented) { _, shown in
                if shown { AccessibilityNotification.Announcement(title).post() }
            }
            .overlay {
            if isPresented {
                ZStack {
                    Color.black.opacity(0.6)
                        .ignoresSafeArea()
                        .onTapGesture { press(buttons.first { $0.role == .cancel }) }
                        .accessibilityHidden(true)
                    ArcadePanel {
                        VStack(alignment: .leading, spacing: 14) {
                            Text(title)
                                .font(Arcade.body(15).weight(.semibold))
                                .foregroundStyle(Arcade.text.color)
                                .fixedSize(horizontal: false, vertical: true)
                            if let message {
                                Text(message)
                                    .font(Arcade.body())
                                    .foregroundStyle(Arcade.lavender.color)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            HStack(spacing: 12) {
                                Spacer()
                                ForEach(ArcadeDialogButton.ordered(buttons)) { button in
                                    Button(button.title.uppercased()) { press(button) }
                                        .buttonStyle(button.role == .primary ? .arcadePrimary : .arcadeSecondary)
                                        .accessibilityLabel(button.title)
                                        .keyboardShortcut(shortcut(button.role))
                                }
                            }
                        }
                    }
                    .frame(maxWidth: 420)
                    .shadow(color: Arcade.teal.color.opacity(0.25), radius: 20)
                    .accessibilityAddTraits(.isModal)
                }
                .transition(.opacity)
            }
        }
    }

    private func press(_ button: ArcadeDialogButton?) {
        guard let button else { return }
        isPresented = false
        button.action()
    }

    private func shortcut(_ role: ArcadeDialogButton.Role) -> KeyboardShortcut? {
        switch role {
        case .primary: .defaultAction
        case .cancel: .cancelAction
        case .normal: nil
        }
    }
}

extension View {
    func arcadeDialog(_ title: String, isPresented: Binding<Bool>, message: String?, buttons: [ArcadeDialogButton]) -> some View {
        modifier(ArcadeDialog(title: title, isPresented: isPresented, message: message, buttons: buttons))
    }
}
