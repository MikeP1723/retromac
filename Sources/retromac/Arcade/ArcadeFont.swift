// SPDX-License-Identifier: GPL-3.0-or-later
import CoreText
import Foundation
import RetromacCore

/// Press Start 2P (SIL OFL 1.1), shipped with the app and registered for this process only.
enum ArcadeFont {
    static let name = "PressStart2P-Regular"

    @discardableResult
    static func register() -> Bool {
        guard let url = Resources.url(name, ext: "ttf") else { return false }
        var error: Unmanaged<CFError>?
        if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) { return true }
        let code = (error?.takeRetainedValue()).map { CFErrorGetCode($0) }
        return code == CTFontManagerError.alreadyRegistered.rawValue
    }
}
