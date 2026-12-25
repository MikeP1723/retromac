// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public enum Resources {
    /// Bundle.main first: the .app copies resources into Contents/Resources, because
    /// SwiftPM's Bundle.module expects its bundle at the .app root, which breaks codesign.
    /// RetroPC's installer puts them in a `resources` folder near the program instead.
    /// A host with no program folder (an Android app) names the folder in `RETROMAC_RESOURCES`.
    public static func url(_ name: String, ext: String) -> URL? {
        if let folder = ProcessInfo.processInfo.environment["RETROMAC_RESOURCES"] {
            let url = URL(fileURLWithPath: folder).appending(path: "\(name).\(ext)")
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        if let url = Bundle.main.url(forResource: name, withExtension: ext) { return url }
        if let program = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent(),
           let url = installed(name, ext: ext, programFolder: program) {
            return url
        }
        return Bundle.module.url(forResource: name, withExtension: ext)
    }

    /// Where RetroPC's packages put resources: beside the program on Windows, and under `lib/RetroPC`
    /// next to `bin` on Linux. Checked before Bundle.module, which stops the program when its bundle is missing.
    static func installed(_ name: String, ext: String, programFolder: URL) -> URL? {
        let file = "\(name).\(ext)"
        let folders = [programFolder.appending(path: "resources"),
                       programFolder.deletingLastPathComponent().appending(path: "lib/RetroPC/resources")]
        return folders.map { $0.appending(path: file) }.first { FileManager.default.fileExists(atPath: $0.path) }
    }
}
