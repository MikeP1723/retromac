// SPDX-License-Identifier: GPL-3.0-or-later
// RetroPC's window starts this and talks to it: one JSON request per line on stdin, replies and progress on
// stdout. See PCService. `--home DIR` and `--platform linux|windows` are for trying it out.
import Foundation
#if canImport(Android)
import Android
#endif
import RetromacCore

let arguments = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
}

let platform = option("--platform").flatMap(Platform.init(rawValue:)) ?? .current
// On Linux, $HOME wins over the password database, as it does for every other program there.
let environmentHome = platform == .linux ? ProcessInfo.processInfo.environment["HOME"].flatMap { $0.hasPrefix("/") ? URL(filePath: $0) : nil } : nil
let home = option("--home").map { URL(filePath: $0) } ?? environmentHome ?? FileManager.default.homeDirectoryForCurrentUser
let paths = Paths(home: home, platform: platform)

/// The window that started this process.
func parentPID() -> Int32 {
    #if os(Windows)
    0
    #else
    getppid()
    #endif
}

let output = NSLock()
let emit: @Sendable (Data) -> Void = { line in
    output.lock()
    defer { output.unlock() }
    FileHandle.standardOutput.write(line + Data([0x0A]))
}

/// `RETROPC_RELEASE_FIXTURES` rehearses updates against a local fake release (debug builds only).
var fixtures: (any Downloader)?
#if DEBUG
fixtures = ProcessInfo.processInfo.environment["RETROPC_RELEASE_FIXTURES"].map { DirectoryDownloader(root: URL(filePath: $0)) }
#endif

do {
    let service = PCService(paths: paths, manifest: try Manifest.bundled(platform: platform), rules: try DisplayRules.bundled(),
                            downloader: fixtures ?? URLSessionDownloader(), runner: ProcessRunner(),
                            isRunning: { PCApps.isRunning($0, platform: platform) }, launch: PCApps.launch, emit: emit,
                            releases: fixtures.map { ReleaseClient(downloader: $0) } ?? ReleaseClient(),
                            appImage: platform == .linux ? ProcessInfo.processInfo.environment["APPIMAGE"].map { URL(filePath: $0) } : nil,
                            windowPID: parentPID())
    // Each request runs on its own, so "state" still answers while an install is downloading. Detached:
    // a plain Task here would wait for the main thread, which is the one blocked reading stdin.
    while let line = readLine() {
        if line.isEmpty { continue }
        Task.detached { await service.handle(Data(line.utf8)) }
    }
} catch {
    emit(Data(#"{"event":"fatal","text":"RetroPC's files are damaged. Download it again."}"#.utf8))
    exit(1)
}
