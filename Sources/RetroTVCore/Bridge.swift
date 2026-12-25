// SPDX-License-Identifier: GPL-3.0-or-later
// SPIKE: proves the shared core runs inside an Android app. One JSON request in, one JSON reply out.
import Foundation
#if canImport(Android)
import Android
#endif
import RetromacCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class Box: @unchecked Sendable { var value = "not run" }

func answer(_ request: String) -> String {
    var out: [String: Any] = ["swift": "ok", "platform": Platform.current.rawValue]
    let object = (try? JSONSerialization.jsonObject(with: Data(request.utf8))) as? [String: Any] ?? [:]
    if let tmp = object["tmp"] as? String { setenv("TMPDIR", tmp, 1) }
    out["tmp"] = FileManager.default.temporaryDirectory.path
    if let resources = object["resources"] as? String { setenv("RETROMAC_RESOURCES", resources, 1) }
    if let text = object["manifest"] as? String, let manifest = try? JSONDecoder().decode(Manifest.self, from: Data(text.utf8)) {
        out["cores"] = manifest.cores.count
        out["violations"] = ManifestPolicy.violations(manifest, platform: .linux)
    } else {
        out["manifest"] = "unreadable"
    }
    out["semver"] = SemVer.compare("0.12.0", "0.11.0") == .orderedDescending
    out["bundledRules"] = (try? DisplayRules.bundled()) != nil
    if let address = object["url"] as? String, let url = URL(string: address) {
        let result = Box(), done = DispatchSemaphore(value: 0)
        let dest = FileManager.default.temporaryDirectory.appending(path: "spike-\(UUID().uuidString)")
        Task.detached {
            do {
                try await URLSessionDownloader().download(url, to: dest)
                result.value = "ok, \((try? Data(contentsOf: dest).count) ?? -1) bytes, sha256 \((try? SHA256File.hex(of: dest)) ?? "?")"
            } catch {
                result.value = "failed: \(error)"
            }
            done.signal()
        }
        done.wait()
        out["download"] = result.value
    }
    let data = (try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys])) ?? Data("{}".utf8)
    return String(decoding: data, as: UTF8.self)
}

public typealias JNIEnv = UnsafeMutablePointer<UnsafePointer<UnsafeRawPointer?>>

/// `external fun handle(request: String): String` on com.petersoft.retrotvspike.Core. The JNI function
/// table is reached by index (NewStringUTF 167, GetStringUTFChars 169, ReleaseStringUTFChars 170); a real
/// build would use swift-java.
@_cdecl("Java_com_petersoft_retrotvspike_Core_handle")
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
