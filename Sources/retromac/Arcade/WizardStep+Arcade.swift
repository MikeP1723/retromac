// SPDX-License-Identifier: GPL-3.0-or-later
extension WizardModel.Step {
    /// The step as a numbered stage, for the pixel-font stage bar.
    var stageTitle: String { "\(rawValue + 1) \(title.uppercased())" }
}
