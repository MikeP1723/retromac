// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public enum Chip {
    /// e.g. "Apple M4 Pro".
    public static func brand() -> String {
        #if canImport(Darwin)
        var size = 0
        guard sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0) == 0, size > 0 else { return "" }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0) == 0 else { return "" }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        #elseif os(Linux)
        // "model name : AMD Ryzen 7 7840U ..." on x86; ARM boards often have no such line.
        let info = (try? String(contentsOfFile: "/proc/cpuinfo", encoding: .utf8)) ?? ""
        let line = info.split(separator: "\n").first { $0.hasPrefix("model name") }
        return line?.split(separator: ":", maxSplits: 1).last.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        #else
        return ProcessInfo.processInfo.environment["PROCESSOR_IDENTIFIER"] ?? ""
        #endif
    }
}
