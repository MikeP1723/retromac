// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Unpacks and lists archives with whatever this platform has: bsdtar and ditto on the Mac (as before),
/// tar.exe (also bsdtar) on Windows, and bsdtar, unzip or 7z on Linux, which guarantees none of them.
public struct Archive: Sendable {
    let runner: any CommandRunner
    /// A standalone 7-Zip that opens .7z files in place of tar. Windows 10's tar.exe is built without
    /// LZMA, so it can't read the .7z downloads; Windows 11's can.
    let sevenZip: URL?

    public init(runner: any CommandRunner, sevenZip: URL? = nil) { self.runner = runner; self.sevenZip = sevenZip }

    /// bsdtar, which reads zip, 7z and tar alike; nil on a Linux without libarchive's tools.
    public static var tar: String? {
        #if os(macOS)
        "/usr/bin/tar"
        #elseif os(Windows)
        (ProcessInfo.processInfo.environment["SystemRoot"] ?? "C:\\Windows") + "\\System32\\tar.exe"
        #else
        Tools.find("bsdtar")
        #endif
    }

    /// `tar -tv` lines: mode, links, owner, group, size, three date columns, name.
    public func list(_ archive: URL) throws -> String {
        guard let tar = Self.tar else { throw Self.missing("bsdtar") }
        return try runner.run(tar, ["-tvf", archive.path])
    }

    /// Unpacks into `directory`, which must exist. `excluding` are bsdtar patterns.
    public func extract(_ archive: URL, to directory: URL, excluding: [String] = []) throws {
        if let sevenZip, excluding.isEmpty, archive.pathExtension.lowercased() == "7z" {
            try runner.run(sevenZip.path, ["x", "-y", "-bso0", "-bsp0", "-o" + directory.path, archive.path])
            return
        }
        if let tar = Self.tar {
            try runner.run(tar, ["-xf", archive.path, "-C", directory.path] + excluding.flatMap { ["--exclude", $0] })
            return
        }
        #if !os(macOS) && !os(Windows)
        // No bsdtar: plain extraction still works with the tool for each format; patterns don't.
        guard excluding.isEmpty else { throw Self.missing("bsdtar") }
        let name = archive.lastPathComponent.lowercased()
        // A download has no name to go by, so a zip is also known by its first bytes. Android has no
        // bsdtar and its apps may have no PATH, but every version RetroTV runs on has this unzip.
        let isZip = name.hasSuffix(".zip") || (try? FileHandle(forReadingFrom: archive).read(upToCount: 2)) == Data("PK".utf8)
        let androidUnzip = "/system/bin/unzip"
        if isZip, let unzip = Tools.find("unzip") ?? (FileManager.default.isExecutableFile(atPath: androidUnzip) ? androidUnzip : nil) {
            try runner.run(unzip, ["-q", "-o", archive.path, "-d", directory.path])
        } else if name.hasSuffix(".7z"), let sevenZip = Tools.find("7z", "7zz", "7za", "7zr") {
            try runner.run(sevenZip, ["x", "-y", "-o" + directory.path, archive.path])
        } else if name.contains(".tar") || name.hasSuffix(".txz") || name.hasSuffix(".tgz"), let tar = Tools.find("tar") {
            try runner.run(tar, ["-xf", archive.path, "-C", directory.path])
        } else {
            throw Self.missing("bsdtar")
        }
        #endif
    }

    /// Unpacks a zip into `directory`, creating it. On the Mac this is ditto, which keeps what a Mac app
    /// bundle needs (resource forks, extended attributes).
    public func unzip(_ zip: URL, to directory: URL) throws {
        #if os(macOS)
        try runner.run("/usr/bin/ditto", ["-x", "-k", zip.path, directory.path])
        #else
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try extract(zip, to: directory)
        #endif
    }

    /// Copies a file or folder tree to `destination`, which must not exist.
    public func copy(_ source: URL, to destination: URL) throws {
        #if os(macOS)
        try runner.run("/usr/bin/ditto", [source.path, destination.path])
        #else
        try FileManager.default.copyItem(at: source, to: destination)
        #endif
    }

    static func missing(_ tool: String) -> InstallError {
        .commandFailed(tool, 127, "\(tool) isn't installed")
    }
}
