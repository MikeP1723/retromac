// SPDX-License-Identifier: GPL-3.0-or-later
/// How strong the CRT effect over the window is; a per-Mac app preference.
enum ScreenEffect: String, CaseIterable {
    case full, light, off

    static let defaultsKey = "screenEffect"
    static let standard = ScreenEffect.light

    var title: String { rawValue.uppercased() }

    /// nil when the effect is off. Reduce Motion turns the flicker off.
    func params(reduceMotion: Bool) -> CRTParams? {
        switch self {
        case .full: CRTParams(scanlineOpacity: 0.08, glow: 0.5, vignette: 0.16, flicker: !reduceMotion)
        case .light: CRTParams(scanlineOpacity: 0.04, glow: 0.25, vignette: 0.12, flicker: false)
        case .off: nil
        }
    }
}

/// `vignette` is the darkening at the window's very corners; it's capped so error text there stays ≥ 4.5:1.
struct CRTParams: Equatable {
    let scanlineOpacity: Double
    let glow: Double
    let vignette: Double
    let flicker: Bool
}
