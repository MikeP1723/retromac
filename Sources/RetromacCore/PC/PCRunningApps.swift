// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// RetroPC's version; the Mac app's is in its bundle.
public enum RetroPC {
    public static let version = "0.11.0"
}

/// Whether one of RetroPC's emulators is open, and how to open one, on Linux and Windows.
public enum PCApps {
    /// `executable` is the program's full path (an AppImage, or an .exe).
    public static func isRunning(_ executable: URL, platform: Platform, runner: any CommandRunner = ProcessRunner()) -> Bool {
        switch platform {
        case .macos, .android:
            return false
        case .windows:
            guard let tasklist = Tools.find("tasklist.exe", "tasklist") else { return false }
            let name = executable.lastPathComponent
            let out = (try? runner.run(tasklist, ["/FI", "IMAGENAME eq \(name)", "/FO", "CSV", "/NH"])) ?? ""
            return out.lowercased().contains("\"\(name.lowercased())\"")
        case .linux:
            return linuxProcesses().contains { $0.command == executable.path || $0.appImage == executable.path }
        }
    }

    /// Each process's first argument and, for one started from an AppImage, the AppImage's path.
    static func linuxProcesses(proc: URL = URL(filePath: "/proc")) -> [(command: String?, appImage: String?)] {
        let fm = FileManager.default
        return ((try? fm.contentsOfDirectory(atPath: proc.path)) ?? []).filter { Int($0) != nil }.map { pid in
            let fields = { (file: String) -> [String] in
                guard let data = fm.contents(atPath: proc.appending(path: "\(pid)/\(file)").path) else { return [] }
                return data.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
            }
            let image = fields("environ").first { $0.hasPrefix("APPIMAGE=") }.map { String($0.dropFirst("APPIMAGE=".count)) }
            return (fields("cmdline").first, image)
        }
    }

    /// An AppImage normally mounts itself with FUSE 2, which newer distributions don't install. Without it,
    /// the AppImage is told to unpack and run instead: slower to start, but it starts.
    public static func launchEnvironment(platform: Platform, fileExists: (String) -> Bool = FileManager.default.fileExists(atPath:)) -> [String: String] {
        guard platform == .linux else { return [:] }
        let folders = ["/usr/lib", "/usr/lib64", "/lib", "/lib64", "/usr/lib/x86_64-linux-gnu", "/lib/x86_64-linux-gnu",
                       "/usr/lib/aarch64-linux-gnu", "/lib/aarch64-linux-gnu"]
        let hasFuse = fileExists("/dev/fuse") && folders.contains { fileExists($0 + "/libfuse.so.2") }
        return hasFuse ? [:] : ["APPIMAGE_EXTRACT_AND_RUN": "1"]
    }

    /// RetroPC on Linux is itself an AppImage, which points library and plugin searches at its own
    /// files. A program it starts must not inherit that: another AppImage would load RetroPC's libraries.
    static func withoutAppImage(_ environment: [String: String]) -> [String: String] {
        guard let appDir = environment["APPDIR"], !appDir.isEmpty else { return environment }
        var out: [String: String] = [:]
        for (name, value) in environment where !["APPDIR", "APPIMAGE", "ARGV0", "OWD"].contains(name) {
            guard value.contains(appDir) else { out[name] = value; continue }
            let kept = value.split(separator: ":").filter { !$0.hasPrefix(appDir) }
            if !kept.isEmpty { out[name] = kept.joined(separator: ":") }
        }
        return out
    }

    /// Starts `executable` and leaves it running after RetroPC closes.
    public static func launch(_ executable: URL, arguments: [String], environment: [String: String]) throws {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = withoutAppImage(ProcessInfo.processInfo.environment).merging(environment) { $1 }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }
}
