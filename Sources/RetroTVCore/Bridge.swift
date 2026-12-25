// SPDX-License-Identifier: GPL-3.0-or-later
// RetroTV's side of the core: the Android app (tv/) loads this library and sends it one JSON request at a
// time, the same shape RetroPC's window sends retropc-core over a pipe.
import Foundation
#if canImport(Android)
import Android
#endif
import RetromacCore

/// One request in, one reply out. Replies carry `ok`; a failed one carries `error`.
func answer(_ request: String) -> String {
    let object = (try? JSONSerialization.jsonObject(with: Data(request.utf8))) as? [String: Any] ?? [:]
    let reply: [String: Any]
    switch object["method"] as? String {
    case "start":
        // An Android app has no program folder and no usable temporary folder until it names them.
        if let resources = object["resources"] as? String { setenv("RETROMAC_RESOURCES", resources, 1) }
        if let tmp = object["tmp"] as? String { setenv("TMPDIR", tmp, 1) }
        reply = ["ok": true, "version": RetroPC.version, "rules": (try? DisplayRules.bundled()) != nil]
    default:
        reply = ["ok": false, "error": "unknown method"]
    }
    let data = (try? JSONSerialization.data(withJSONObject: reply, options: [.sortedKeys])) ?? Data("{}".utf8)
    return String(decoding: data, as: UTF8.self)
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
