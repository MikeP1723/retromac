// SPDX-License-Identifier: GPL-3.0-or-later
import RetromacCore
import SwiftUI

struct SystemsStep: View {
    @Bindable var model: WizardModel

    var body: some View {
        ArcadePanel("Set up these systems") {
            ForEach((try? Manifest.bundled())?.installableSystems ?? [], id: \.self) { system in
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(system.displayName, isOn: Binding(
                        get: { model.profile.systems.contains(system) },
                        set: { on in
                            if on { model.profile.systems.insert(system) } else { model.profile.systems.remove(system) }
                        }))
                        .toggleStyle(.arcade)
                    if let caption = biosCaption(system) {
                        Text(caption).foregroundStyle(Arcade.lavender.color)
                    }
                    if (try? Manifest.bundled())?.needsRosetta(system) == true {
                        Text(Rosetta.warning).foregroundStyle(Arcade.gold.color)
                    }
                }
                .padding(.vertical, 4)
            }
            VStack(alignment: .leading, spacing: 4) {
                Toggle(SystemID.switch.displayName, isOn: Binding(
                    get: { model.profile.systems.contains(.switch) },
                    set: { on in
                        if on { model.profile.systems.insert(.switch) } else { model.profile.systems.remove(.switch) }
                    }))
                    .toggleStyle(.arcade)
                Text(Ryubing.warning).foregroundStyle(Arcade.gold.color)
                if model.profile.systems.contains(.switch) {
                    SwitchSetupCard(model: model).padding(.top, 6)
                }
            }
            .padding(.vertical, 4)
        }
        .task { bios = BiosStatus.present(in: model.paths.retroarchSystem) }
    }

    @State private var bios: [SystemID: [BiosFile]] = [:]

    private func biosCaption(_ system: SystemID) -> String? {
        let regions = (bios[system] ?? []).map(\.region).joined(separator: ", ")
        switch system {
        case .psx:
            return regions.isEmpty
                ? "Works without a BIOS. Adding your PlayStation's BIOS file improves compatibility — add it in Games like any game file."
                : "BIOS found for: \(regions)"
        case .saturn:
            return regions.isEmpty ? "Needs your Saturn's BIOS file to play. Add it in Games like any game file." : "BIOS found for: \(regions)"
        case .ps2:
            return Ps2Bios.first(in: model.paths.ps2Bios) == nil
                ? "Needs your PlayStation 2's BIOS file. Add it in Games like any game file." : "BIOS found."
        case .xbox:
            let flash = "a BIOS xemu can boot games with (Complex_4627.bin or the 4627 debug BIOS)"
            let missing = BiosStatus.missing(.xbox, in: model.paths.retroarchSystem)
            switch missing.count {
            case 0: return "BIOS found."
            case 1: return missing[0] == "Complex_4627.bin" ? "Still needs \(flash)." : "Still needs \(missing[0])."
            default: return "Needs your Xbox's MCPX boot ROM (mcpx_1.0.bin) and \(flash). Add them in Games like any game file."
            }
        default:
            return nil
        }
    }
}
