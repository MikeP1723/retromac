// SPDX-License-Identifier: GPL-3.0-or-later
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

/// A console BIOS an emulator looks for in RetroArch's system folder, identified by size and MD5
/// (libretro-core-info; Xbox from Batocera's batocera-systems table).
public struct BiosFile: Equatable, Hashable, Sendable {
    public let system: SystemID
    /// The name the core expects.
    public let fileName: String
    public let region: String
    public let md5: String
    /// The sizes the dump circulates at; a file of any other size is never hashed.
    public let sizes: Set<Int>
    /// Files sharing a slot are alternatives: any one of them satisfies it. Defaults to the file's own name.
    public let slot: String

    public init(system: SystemID, fileName: String, region: String, md5: String, sizes: Set<Int>, slot: String? = nil) {
        self.system = system
        self.fileName = fileName
        self.region = region
        self.md5 = md5
        self.sizes = sizes
        self.slot = slot ?? fileName
    }

    public init(system: SystemID, fileName: String, region: String, md5: String, size: Int = 524_288) {
        self.init(system: system, fileName: fileName, region: region, md5: md5, sizes: [size])
    }

    public static let known: [BiosFile] = [
        BiosFile(system: .psx, fileName: "scph5500.bin", region: "Japan", md5: "8dd7d5296a650fac7319bce665a6a53c"),
        BiosFile(system: .psx, fileName: "scph5501.bin", region: "USA", md5: "490f666e1afb15b7362b406ed1cea246"),
        BiosFile(system: .psx, fileName: "scph5502.bin", region: "Europe", md5: "32736f17079d0b2b7024407c39bd3050"),
        BiosFile(system: .saturn, fileName: "sega_101.bin", region: "Japan", md5: "85ec9ca47d8f6807718151cbcca8b964"),
        BiosFile(system: .saturn, fileName: "mpr-17933.bin", region: "USA/Europe", md5: "3240872c70984b6cbfda1586cab68dbe"),
        BiosFile(system: .xbox, fileName: "mcpx_1.0.bin", region: "All", md5: "d49c52a4102f6df7bcf8d0617ac475ed", size: 512),
        // Batocera gives only the MD5. The dump circulates as 256 KiB and as 1 MiB (four copies of the
        // 256 KiB image), and which one this MD5 is hasn't been confirmed against a real file, so both
        // sizes are hashed.
        BiosFile(system: .xbox, fileName: "Complex_4627.bin", region: "All", md5: "39cee882148a87f93cb440b99dde3ceb",
                 sizes: [262_144, 1_048_576]),
        // Complex 4627 v1.0, a different dump from the one above (ConsoleMods lists that one as v1.02).
        // Both MD5s were checked against a real v1.0 file: the 1 MiB dump is four copies of the 256 KiB one.
        BiosFile(system: .xbox, fileName: "Complex_4627.bin", region: "All", md5: "4132e24c64b7a8d4ea34ff448051e923",
                 sizes: [262_144]),
        BiosFile(system: .xbox, fileName: "Complex_4627.bin", region: "All", md5: "ec00e31e746de2473acfe7903c5a4cb7",
                 sizes: [1_048_576]),
        // xemu boots games with a debug BIOS too. This MD5 is the 4627 debug dump as it circulates; no
        // independent published hash was found to confirm it.
        BiosFile(system: .xbox, fileName: "xbox-4627_debug.bin", region: "All", md5: "e8dd61cc6abdbd06aac185e371312dc1",
                 sizes: [1_048_576], slot: "Complex_4627.bin"),
    ]

    static func md5(_ data: Data) -> String {
        Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// The BIOS `file` is, with its bytes, or nil.
    /// Only files of a known BIOS size are ever read and hashed.
    static func match(_ file: URL, in known: [BiosFile]) -> (BiosFile, Data)? {
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              known.contains(where: { $0.sizes.contains(size) }),
              let data = try? Data(contentsOf: file), data.count == size else { return nil }
        let hash = md5(data)
        return known.first { $0.sizes.contains(size) && $0.md5 == hash }.map { ($0, data) }
    }
}

public enum BiosStatus {
    /// The BIOS files present in `directory` under the name the core expects and with the right MD5.
    public static func present(in directory: URL, known: [BiosFile] = BiosFile.known) -> [SystemID: [BiosFile]] {
        var found: [SystemID: [BiosFile]] = [:]
        for bios in known {
            guard let (match, _) = BiosFile.match(directory.appending(path: bios.fileName), in: [bios]) else { continue }
            found[match.system, default: []].append(match)
        }
        return found
    }

    /// The slots `system` still needs, in table order; a slot is filled by any one of its files.
    public static func missing(_ system: SystemID, in directory: URL, known: [BiosFile] = BiosFile.known) -> [String] {
        let filled = Set((present(in: directory, known: known)[system] ?? []).map(\.slot))
        var out: [String] = []
        for bios in known where bios.system == system && !filled.contains(bios.slot) && !out.contains(bios.slot) {
            out.append(bios.slot)
        }
        return out
    }

    /// The file present for `slot`, in table order; nil when the slot is empty.
    public static func file(for slot: String, in directory: URL, known: [BiosFile] = BiosFile.known) -> String? {
        known.first { $0.slot == slot && BiosFile.match(directory.appending(path: $0.fileName), in: [$0]) != nil }?.fileName
    }
}
