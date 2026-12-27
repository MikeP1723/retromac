// SPDX-License-Identifier: GPL-3.0-or-later
// RetroTV's side of the core: the Android app (tv/) loads this library and sends it one JSON request at a
// time, the same shape RetroPC's window sends retropc-core over a pipe.
import Foundation
#if canImport(Android)
import Android
#endif
import RetromacCore

/// The service `start` made. Requests are answered one at a time.
final class Session: @unchecked Sendable {
    let lock = NSLock()
    var service: TVService?
    /// Where the games are: a folder per console.
    var library: URL?
    /// Storage the app may read: the box's shared storage and any USB drives, as last reported.
    var volumes: [URL] = []
    /// The Android apps installed on the box that RetroTV cares about (Dolphin), as last reported.
    var packages: Set<String> = []
    /// Tests swap in a folder of files for the internet.
    var downloader: any Downloader = URLSessionDownloader()
    /// Where RetroTV's own releases are read from. Tests swap this too.
    var releases = ReleaseClient()
}
let session = Session()

/// One request in, one reply out. Replies carry `ok`; a failed one carries `error`, worded for the screen.
func answer(_ request: String) -> String {
    session.lock.lock()
    defer { session.lock.unlock() }
    let object = (try? JSONSerialization.jsonObject(with: Data(request.utf8))) as? [String: Any] ?? [:]
    var reply: [String: Any]
    do {
        reply = try handle(object)
        reply["ok"] = true
    } catch let error as Refusal {
        reply = ["ok": false, "error": error.message]
        if let detail = error.detail { reply["detail"] = detail }
    } catch {
        reply = ["ok": false, "error": "Something went wrong. Try again.", "detail": "\(error)"]
    }
    let data = (try? JSONSerialization.data(withJSONObject: reply, options: [.sortedKeys])) ?? Data("{}".utf8)
    return String(decoding: data, as: UTF8.self)
}

/// `message` is for the screen; `detail` is for the log.
struct Refusal: Error {
    let message: String
    var detail: String? = nil
}

private func handle(_ object: [String: Any]) throws -> [String: Any] {
    // Drives come and go, so every request may say what is plugged in now.
    if let volumes = object["volumes"] as? [String] { session.volumes = volumes.map { URL(filePath: $0) } }
    if let packages = object["packages"] as? [String] { session.packages = Set(packages) }
    switch object["method"] as? String {
    case "start":
        // An Android app has no program folder and no usable temporary folder until it names them.
        if let resources = object["resources"] as? String { setenv("RETROMAC_RESOURCES", resources, 1) }
        if let tmp = object["tmp"] as? String { setenv("TMPDIR", tmp, 1) }
        guard let home = object["home"] as? String, let abi = object["abi"] as? String else {
            throw Refusal(message: "RetroTV could not start.")
        }
        do {
            session.service = try TVService(home: URL(filePath: home), abi: abi, downloader: session.downloader)
        } catch TVError.unsupportedProcessor {
            throw Refusal(message: "RetroTV needs a 64-bit TV box. This one is 32-bit.")
        }
        session.library = (object["library"] as? String).map { URL(filePath: $0) }
        if let library = session.library { session.service?.prepare(library: library) }
        return ["version": RetroPC.version, "systems": try systems(), "games": games(), "libraries": libraries()]
    case "state":
        return ["systems": try systems(), "games": games(), "libraries": libraries()]
    case "install":
        guard let service = session.service else { throw Refusal(message: "RetroTV could not start.") }
        guard let system = (object["system"] as? String).flatMap(SystemID.init(rawValue:)) else {
            throw Refusal(message: "RetroTV doesn't know that console.")
        }
        do {
            try wait { try await service.install(system) }
        } catch {
            throw Refusal(message: "Couldn't get the \(system.displayName) emulator. Check the internet connection and try again.", detail: "\(error)")
        }
        return ["systems": try systems(), "games": games(), "libraries": libraries()]
    case "fetch":
        // The installer file of the app that plays a console (Dolphin), for Android to install.
        guard let service = session.service else { throw Refusal(message: "RetroTV could not start.") }
        guard let system = (object["system"] as? String).flatMap(SystemID.init(rawValue:)), let app = service.app(for: system) else {
            throw Refusal(message: "RetroTV doesn't know that console.")
        }
        final class Fetched: @unchecked Sendable { var apk: URL? }
        let fetched = Fetched()
        do {
            try wait { fetched.apk = try await service.fetchApp(for: system) }
        } catch {
            throw Refusal(message: "Couldn't download \(app.id.capitalized). Check the internet connection and try again.", detail: "\(error)")
        }
        return ["systems": try systems(), "games": games(), "libraries": libraries(), "apk": fetched.apk?.path ?? ""]
    case "update":
        // Silent: the screen is told nothing but the new state, and a failure waits for the next check.
        guard let service = session.service else { throw Refusal(message: "RetroTV could not start.") }
        final class Updated: @unchecked Sendable { var systems: [SystemID] = [] }
        let updated = Updated()
        do {
            try wait { updated.systems = try await service.updateCores() }
        } catch {
            throw Refusal(message: "Couldn't check for newer emulators.", detail: "\(error)")
        }
        var reply: [String: Any] = ["systems": try systems(), "games": games(), "libraries": libraries(),
                                    "updated": updated.systems.map(\.rawValue)]
        // RetroTV's own newer version, for the screen to offer. Not finding out is not a failure.
        final class Found: @unchecked Sendable { var entry: SelfEntry? }
        let found = Found(), releases = session.releases
        try? wait { found.entry = try await service.newerRelease(releases) }
        if let entry = found.entry { reply["release"] = entry.version }
        return reply
    case "fetchSelf":
        // The newer RetroTV's installer file, for Android to install over this one.
        guard let service = session.service else { throw Refusal(message: "RetroTV could not start.") }
        final class Fetched: @unchecked Sendable { var apk: URL? }
        let fetched = Fetched(), releases = session.releases
        do {
            try wait {
                guard let entry = try await service.newerRelease(releases) else { return }
                fetched.apk = try await service.fetchSelf(entry)
            }
        } catch {
            throw Refusal(message: "Couldn't download the update. Check the internet connection and try again.", detail: "\(error)")
        }
        guard let apk = fetched.apk else { throw Refusal(message: "RetroTV is already up to date.") }
        return ["systems": try systems(), "games": games(), "libraries": libraries(), "apk": apk.path]
    default:
        throw Refusal(message: "RetroTV could not do that.")
    }
}

private func systems() throws -> [[String: Any]] {
    guard let service = session.service else { throw Refusal(message: "RetroTV could not start.") }
    return service.systems(packages: session.packages).map { system in
        var out: [String: Any] = ["id": system.id.rawValue, "name": system.id.displayName, "installed": system.installed]
        if let core = system.core { out["core"] = core.path }
        if let app = system.app { out["app"] = app }
        return out
    }
}

/// The games folders found on drives, for the settings screen to name.
private func libraries() -> [String] {
    session.service?.libraries(on: session.volumes).map(\.path) ?? []
}

private func games() -> [[String: Any]] {
    guard let service = session.service, let library = session.library else { return [] }
    return service.games(in: [library] + service.libraries(on: session.volumes)).map { game in
        var out = ["system": game.system.rawValue, "name": game.name, "path": game.file.path]
        if let core = game.core { out["core"] = core.path }
        if let app = game.app { out["app"] = app }
        var reply: [String: Any] = out
        if !game.discs.isEmpty { reply["discs"] = game.discs.map(\.path) }
        return reply
    }
}

/// Runs async work to its end on the calling thread: Kotlin calls from a background thread and waits.
private func wait(_ work: @escaping @Sendable () async throws -> Void) throws {
    final class Outcome: @unchecked Sendable { var error: (any Error)? }
    let outcome = Outcome(), done = DispatchSemaphore(value: 0)
    Task.detached {
        do { try await work() } catch { outcome.error = error }
        done.signal()
    }
    done.wait()
    if let error = outcome.error { throw error }
}

public typealias JNIEnv = UnsafeMutablePointer<UnsafePointer<UnsafeRawPointer?>>

/// `external fun handle(request: String): String` on com.petersoft.retrotv.Core. The JNI function table is
/// reached by index (NewStringUTF 167, GetStringUTFChars 169, ReleaseStringUTFChars 170), which the JNI
/// specification fixes; one function does not justify a binding generator.
@_cdecl("Java_com_petersoft_retrotv_Core_handle")
public func jniHandle(_ env: JNIEnv, _ receiver: UnsafeRawPointer?, _ request: UnsafeRawPointer?) -> UnsafeRawPointer? {
    typealias GetChars = @convention(c) (JNIEnv, UnsafeRawPointer?, UnsafeMutablePointer<UInt8>?) -> UnsafePointer<CChar>?
    typealias Release = @convention(c) (JNIEnv, UnsafeRawPointer?, UnsafePointer<CChar>?) -> Void
    typealias NewString = @convention(c) (JNIEnv, UnsafePointer<CChar>?) -> UnsafeRawPointer?
    let table = env.pointee
    let get = unsafeBitCast(table[169], to: GetChars.self)
    let release = unsafeBitCast(table[170], to: Release.self)
    let new = unsafeBitCast(table[167], to: NewString.self)
    guard let chars = get(env, request, nil) else { return nil }
    let text = String(cString: chars)
    release(env, request, chars)
    return answer(text).withCString { new(env, $0) }
}
