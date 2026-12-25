// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// The operating system retromac (Mac), RetroPC (Linux, Windows) or RetroTV (Android) is set up for. A value rather than a
/// compile-time switch, so any host's test run covers every platform's paths and settings.
public enum Platform: String, Codable, Sendable, CaseIterable {
    case macos, linux, windows, android

    public static var current: Platform {
        #if os(macOS)
        .macos
        #elseif os(Windows)
        .windows
        #elseif os(Android)
        .android
        #else
        .linux
        #endif
    }

    /// A libretro core's file extension.
    public var coreExtension: String {
        switch self {
        case .macos: "dylib"
        case .linux, .android: "so"
        case .windows: "dll"
        }
    }

    /// The product's name: what the user sees, and the folder its data lives in.
    public var productName: String {
        switch self {
        case .macos: "retromac"
        case .linux, .windows: "RetroPC"
        case .android: "RetroTV"
        }
    }
}

enum Tools {
    /// The first of `names` found on PATH, or nil.
    static func find(_ names: String...) -> String? {
        #if os(Windows)
        let separator: Character = ";", suffixes = ["", ".exe"]
        #else
        let separator: Character = ":", suffixes = [""]
        #endif
        let dirs = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: separator).map(String.init)
        for name in names {
            for dir in dirs {
                for suffix in suffixes {
                    let candidate = URL(filePath: dir).appending(path: name + suffix).path
                    if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
                }
            }
        }
        return nil
    }
}
