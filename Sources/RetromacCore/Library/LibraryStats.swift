// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Games per system in the library: disc tracks referenced by a .cue count once, sidecars not at all.
public struct LibraryStats: Sendable {
    public var count = 0
    public var bytes: Int64 = 0
    public var bySystem: [SystemID: Int] = [:]

    public init() {}

    public static func scan(_ library: URL, sizes: Bool = true) -> LibraryStats {
        var stats = LibraryStats()
        let fm = FileManager.default
        let keys: [URLResourceKey] = sizes ? [.totalFileAllocatedSizeKey] : []
        func size(_ url: URL) -> Int64 {
            sizes ? Int64((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0) : 0
        }
        for system in SystemID.allCases {
            let folder = library.appending(path: system.rawValue)
            guard let files = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys,
                                                          options: [.skipsHiddenFiles]) else { continue }
            let hasCue = files.contains { $0.pathExtension.lowercased() == "cue" }
            var games = 0
            for file in files {
                let ext = file.pathExtension.lowercased()
                if ext == "m3u", let set = try? fm.contentsOfDirectory(at: file, includingPropertiesForKeys: keys,
                                                                         options: [.skipsHiddenFiles]) {
                    // A multi-disc game's folder (see DiscSets) is one game.
                    stats.bytes += set.reduce(0) { $0 + size($1) }
                    games += 1
                    continue
                }
                stats.bytes += size(file)
                if ext == "txt" || (hasCue && ext == "bin") { continue }
                // A bare image that got its own cue (see DiscSets) is counted through the cue.
                if ["img", "iso"].contains(ext), fm.fileExists(atPath: file.deletingPathExtension().appendingPathExtension("cue").path) { continue }
                games += 1
            }
            if games > 0 { stats.bySystem[system] = games }
            stats.count += games
        }
        return stats
    }

    /// What RetroTV starts for each game in one system's folder, by `scan`'s rules for what counts as one.
    /// A multi-disc game's `Game.m3u/` folder is started through the playlist inside it.
    public static func games(in folder: URL) -> [URL] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey],
                                                      options: [.skipsHiddenFiles]) else { return [] }
        let hasCue = files.contains { $0.pathExtension.lowercased() == "cue" }
        return files.compactMap { file in
            let ext = file.pathExtension.lowercased()
            if (try? file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                let playlist = file.appending(path: file.lastPathComponent)
                return ext == "m3u" && fm.fileExists(atPath: playlist.path) ? playlist : nil
            }
            if ext == "txt" || (hasCue && ext == "bin") { return nil }
            if ["img", "iso"].contains(ext), fm.fileExists(atPath: file.deletingPathExtension().appendingPathExtension("cue").path) { return nil }
            return file
        }
    }
}
