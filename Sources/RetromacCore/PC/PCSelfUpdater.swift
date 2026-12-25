// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Replaces RetroPC itself with the build a release manifest names. On Linux RetroPC is one AppImage
/// file, swapped in place; on Windows the new build is its installer, which does the replacing.
public enum PCSelfUpdater {
    /// Downloads the new build into `dir` and checks it is the file the manifest pins.
    public static func stage(_ entry: SelfEntry, in dir: URL, platform: Platform, downloader: any Downloader) async throws -> URL {
        let file = dir.appending(path: platform == .windows ? "RetroPC-setup.exe" : "RetroPC.AppImage")
        try await downloader.download(entry.url, to: file)
        let actual = try SHA256File.hex(of: file)
        guard actual == entry.sha256 else {
            throw InstallError.checksumMismatch(id: "retropc", expected: entry.sha256, actual: actual)
        }
        return file
    }

    /// Why this copy can't replace itself, or nil. `appImage` is where the running AppImage is ($APPIMAGE).
    public static func cannotReplace(appImage: URL?, platform: Platform) -> String? {
        guard platform == .linux else { return nil }
        guard let appImage else { return "This copy of RetroPC can't update itself. Download the new version from the RetroPC website." }
        let folder = appImage.deletingLastPathComponent().path
        return FileManager.default.isWritableFile(atPath: folder) ? nil
            : "RetroPC can't replace itself in \(folder). Move RetroPC to your home folder, then try again."
    }

    /// Puts the staged AppImage where the running one is. The running copy keeps working: it has the old
    /// file open, and the swap is a rename.
    public static func replace(appImage: URL, with staged: URL) throws {
        let fm = FileManager.default
        // Beside the target first, so the final step stays on one disk.
        let beside = appImage.deletingLastPathComponent().appending(path: ".RetroPC-update-\(UUID().uuidString)")
        try fm.moveItem(at: staged, to: beside)
        do {
            _ = try fm.replaceItemAt(appImage, withItemAt: beside)
            // After the swap: replacing keeps the old file's permissions, and that file may not have been
            // executable for everyone who needs it.
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: appImage.path)
        } catch {
            try? fm.removeItem(at: beside)
            throw error
        }
    }

    /// POSIX sh: opens `appImage` once the window (process `pid`) has closed.
    public static func relaunchScript(pid: Int32, appImage: URL) -> String {
        // 0 and 1 aren't a window: `kill -0 0` is this script's own group, which never goes away.
        (pid > 1 ? "while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done\n" : "") + "exec \(SelfUpdater.quote(appImage.path))\n"
    }

    /// The installer's switches: show progress but ask nothing, and open RetroPC when done.
    public static let installerArguments = ["/P", "/R"]
}
