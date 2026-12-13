// SPDX-License-Identifier: GPL-3.0-or-later
import RetromacCore

extension SystemID {
    /// Short enough for the pixel font.
    var arcadeName: String {
        switch self {
        case .nes: "NES"
        case .snes: "SNES"
        case .genesis: "GENESIS"
        case .n64: "N64"
        case .psx: "PS1"
        case .ps2: "PS2"
        case .saturn: "SATURN"
        case .gc: "GAMECUBE"
        case .wii: "WII"
        case .xbox: "XBOX"
        case .wiiu: "WII U"
        case .switch: "SWITCH"
        }
    }
}
