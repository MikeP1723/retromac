// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public enum ImportStatus: Equatable, Hashable, Sendable {
    case identified(SystemID, name: String)
    /// A console BIOS, copied to RetroArch's system folder rather than the library.
    case bios(SystemID, region: String)
    /// Header says which system, but no DAT matched (or none is imported).
    case unverified(SystemID)
    /// Already in the library (or earlier in this drop); nil system for _Unidentified files.
    case duplicate(SystemID?)
    case unidentified(reason: String)
    case notAGame
    /// Recognised, but for a console retromac doesn't support (Wii U): left where it is, never copied.
    case unsupported(SystemID)
    case failed(String)

    /// The system a game will be filed under, for identified and unverified games.
    public var system: SystemID? {
        switch self {
        case .identified(let system, _), .unverified(let system): system
        default: nil
        }
    }
}

public struct ImportCandidate: Identifiable, Equatable, Sendable {
    public let id: UUID
    /// Where it came from, e.g. "pack.zip › a/one.nes".
    public var source: String
    public var status: ImportStatus
    public var destination: URL?
    /// The bytes to write (normalized ROM, or the original for _Unidentified), inside the session dir.
    var staged: URL?
    /// SHA-1 of the bytes that would be written, for duplicate checks.
    var sha1: String?
    /// Disc and console games: every file of the set, copied or (from the session dir) moved.
    var files: [FileCopy] = []
}

struct FileCopy: Equatable, Sendable {
    var from: URL
    var to: URL
    /// True for files extracted into the session dir; never true for the user's own files.
    var move: Bool
}

public enum ImportError: Error, Equatable {
    /// Checked before anything is copied.
    case notEnoughSpace(needed: Int64, free: Int64)
    /// The library is a network share, which retromac never writes to.
    case readOnlyLibrary
}

/// Totals for the summary shown after scanning a folder.
public struct ImportSummary: Equatable, Sendable {
    public var identified = 0
    public var unverified = 0
    public var unidentified = 0
    public var bios = 0
    public var duplicates = 0
    public var skipped = 0
    public var failed = 0
    /// Bytes commit would newly write; files moved out of the session dir need no new space.
    public var bytesToCopy: Int64 = 0
    public var bySystem: [SystemID: Int] = [:]
}

/// Owns the temp files from analyze → commit; removed when released. Reusing a session across
/// analyses (more files dropped before Add) keeps archives from being unpacked again.
public final class ImportSession: @unchecked Sendable {
    let dir: URL
    private let lock = NSLock()
    /// Archive path + size + modification date → the folder it was unpacked into.
    private var unpacked: [String: URL] = [:]

    init() throws {
        dir = FileManager.default.temporaryDirectory.appending(path: "retromac-import-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    func unpacked(_ key: String) -> URL? { lock.withLock { unpacked[key] } }
    func remember(_ key: String, _ folder: URL) { lock.withLock { unpacked[key] = folder } }

    deinit {
        try? FileManager.default.removeItem(at: dir)
    }
}

/// Identifies dropped files and copies games into the library. Never modifies the originals.
public struct Importer: Sendable {
    static let maxCartridgeBytes = 64 << 20
    static let tooLarge = "too large for a cartridge system"
    /// Archives inside archives are opened one level deep.
    static let maxArchiveDepth = 1
    static let unrecognized = "not a recognized NES, SNES, Genesis or N64 image"
    static let unrecognizedImage = "not a recognized game image"
    public static let gameOnReadOnlyLibrary = "games come from your network library; put it on the share instead"
    public static let unrecognizedOnReadOnlyLibrary = "not a BIOS file retromac recognizes; games go on your network share"
    /// Archives holding disc images may be large; beyond this they aren't unpacked.
    static let maxArchiveBytes = 16 << 30

    let libraryRoot: URL
    /// A network library: nothing is ever committed to it.
    let readOnly: Bool
    let dats: DatStore
    let runner: any CommandRunner
    /// Bytes free on the volume holding a folder.
    let freeSpace: @Sendable (URL) -> Int64?
    /// Where BIOS files go (RetroArch's system folder); nil leaves BIOS files to the normal checks.
    let biosDirectory: URL?
    let bios: [BiosFile]

    public init(libraryRoot: URL, dats: DatStore, runner: any CommandRunner,
                freeSpace: @escaping @Sendable (URL) -> Int64? = Importer.availableCapacity,
                biosDirectory: URL? = nil, bios: [BiosFile] = BiosFile.known, readOnly: Bool = false) {
        self.libraryRoot = libraryRoot
        self.readOnly = readOnly
        self.dats = dats
        self.runner = runner
        self.freeSpace = freeSpace
        self.biosDirectory = biosDirectory
        self.bios = bios
    }

    public static let availableCapacity: @Sendable (URL) -> Int64? = { url in
        #if canImport(Darwin)
        (try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
        #else
        ((try? FileManager.default.attributesOfFileSystem(forPath: url.path))?[.systemFreeSize] as? NSNumber)?.int64Value
        #endif
    }

    public var unidentifiedDir: URL { libraryRoot.appending(path: "_Unidentified") }

    /// Works out what each dropped item would become; writes nothing under the library.
    /// `progress` reports top-level files scanned against the total found by one quick walk first;
    /// an archive counts as one file.
    public func analyze(_ urls: [URL], reusing existing: ImportSession? = nil,
                        progress: (@Sendable (_ scanned: Int, _ total: Int) -> Void)? = nil) throws -> (ImportSession, [ImportCandidate]) {
        let session = try existing ?? ImportSession()
        var groups: [[(URL, String)]] = []
        var loose: [(URL, String)] = []
        for url in urls {
            if url.hasDirectoryPath || (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                groups.append(walk(url).map { ($0.0, "\(url.lastPathComponent)/\($0.1)") })
            } else {
                loose.append((url, url.lastPathComponent))
            }
        }
        groups.append(loose)
        var state = Analysis(session: session, index: dats.load(), progress: progress, total: groups.reduce(0) { $0 + $1.count })
        for group in groups { handleGroup(group, depth: 0, &state) }
        return (session, readOnly ? Self.refusingGames(state.candidates) : state.candidates)
    }

    public static func summarize(_ candidates: [ImportCandidate]) -> ImportSummary {
        var summary = ImportSummary()
        for item in candidates {
            switch item.status {
            case .identified(let system, _): summary.identified += 1; summary.bySystem[system, default: 0] += 1
            case .unverified(let system): summary.unverified += 1; summary.bySystem[system, default: 0] += 1
            case .unidentified: summary.unidentified += 1
            case .bios: summary.bios += 1
            case .duplicate: summary.duplicates += 1
            case .notAGame, .unsupported: summary.skipped += 1
            case .failed: summary.failed += 1
            }
            summary.bytesToCopy += bytesToCopy(item)
        }
        return summary
    }

    static func bytesToCopy(_ item: ImportCandidate) -> Int64 {
        switch item.status {
        case .identified, .unverified, .unidentified, .bios: break
        default: return 0
        }
        let size = { (url: URL) in Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        if !item.files.isEmpty { return item.files.filter { !$0.move }.reduce(0) { $0 + size($1.from) } }
        return item.staged.map(size) ?? 0
    }

    struct Analysis {
        let session: ImportSession
        let index: [SystemID: DatFile]
        var candidates: [ImportCandidate] = []
        /// SHA-1 → destination of everything staged so far in this analysis.
        var seen: [String: URL] = [:]
        /// SHA-1 → file, per library folder, built on first use.
        var existing: [URL: [String: URL]] = [:]
        /// "system:serial:disc" of disc games already planned in this analysis.
        var seenDiscs: Set<String> = []
        /// "serial:disc" of disc games already in each library folder, from header reads, built on first use.
        var libraryDiscs: [URL: Set<String>] = [:]
        var libraryNames: [URL: Set<String>] = [:]
        var progress: (@Sendable (Int, Int) -> Void)?
        var total = 0
        var scanned = 0
    }

    /// Handles files dropped together; a .bin a .cue in the same group refers to belongs to that cue.
    func handleGroup(_ files: [(URL, String)], depth: Int, _ state: inout Analysis) {
        let cues = files.filter { $0.0.pathExtension.lowercased() == "cue" }
        let claimed = Set(cues.flatMap { DiscSniffer.cueFiles($0.0).map { $0.url.standardizedFileURL.path.lowercased() } })
        // Wii U title folders (code/, content/, meta/) are skipped whole: one row, none of their files filed.
        var wiiUTitles: [String: String] = [:]
        for (file, source) in files {
            guard let root = Self.wiiUTitleRoot(file.standardizedFileURL.path) else { continue }
            let suffix = "/" + file.pathComponents.suffix(2).joined(separator: "/")
            wiiUTitles[root + "/"] = source.hasSuffix(suffix) && source.count > suffix.count
                ? String(source.dropLast(suffix.count)) : URL(filePath: root).lastPathComponent
        }
        var reported: Set<String> = []
        for (file, source) in files {
            if Task.isCancelled { return }
            if let (root, title) = wiiUTitles.first(where: { file.standardizedFileURL.path.hasPrefix($0.key) }) {
                if reported.insert(root).inserted { state.candidates.append(candidate(title, .unsupported(.wiiu))) }
            } else if !claimed.contains(file.standardizedFileURL.path.lowercased()) {
                handle(file, source: source, depth: depth, &state)
            }
            if depth == 0 {
                state.scanned += 1
                state.progress?(state.scanned, state.total)
            }
        }
    }

    func handle(_ file: URL, source: String, depth: Int, _ state: inout Analysis) {
        let real = file.resolvingSymlinksInPath()
        let ext = file.pathExtension.lowercased()
        if ["zip", "7z"].contains(ext) {
            openArchive(real, source: source, depth: depth, &state)
            return
        }

        if let biosDirectory, let (match, data) = BiosFile.match(real, in: bios) {
            let destination = biosDirectory.appending(path: match.fileName)
            // The core opens only this exact name, so a suffixed copy would never be used. RetroArch's
            // folder isn't retromac's: an existing different file there is reported, never replaced.
            if FileManager.default.fileExists(atPath: destination.path) {
                if BiosFile.match(destination, in: [match]) != nil {
                    var item = candidate(source, .duplicate(nil))
                    item.destination = destination
                    state.candidates.append(item)
                } else {
                    state.candidates.append(failed(source, "a different file named \(match.fileName) is already in RetroArch's system folder"))
                }
                return
            }
            stage(source, .bios(match.system, region: match.region), bytes: data, destination: destination, checkFolder: false, &state)
            return
        }

        // PS2 BIOS dumps come in many versions and regions; PCSX2 recognizes them by their ROM directory and
        // picks one by name, so each keeps its own name in PCSX2's BIOS folder.
        if let biosDirectory, Ps2Bios.isBios(real), let data = try? Data(contentsOf: real) {
            let destination = biosDirectory.appending(path: "pcsx2/bios/\(file.lastPathComponent)")
            if FileManager.default.fileExists(atPath: destination.path) {
                if (try? Data(contentsOf: destination)) == data {
                    var item = candidate(source, .duplicate(nil))
                    item.destination = destination
                    state.candidates.append(item)
                } else {
                    state.candidates.append(failed(source, "a different file named \(file.lastPathComponent) is already in PCSX2's BIOS folder"))
                }
                return
            }
            stage(source, .bios(.ps2, region: ""), bytes: data, destination: destination, checkFolder: false, &state)
            return
        }

        if DiscSniffer.extensions.contains(ext), let result = DiscSniffer.sniff(real) {
            switch result {
            case .success(let id) where id.system == .wiiu: state.candidates.append(candidate(source, .unsupported(.wiiu)))
            case .success(let id): planDisc(real, source: source, id: id, &state)
            case .failure(let unsupported): state.candidates.append(candidate(source, .unidentified(reason: unsupported.reason)))
            }
            return
        }

        let looksLikeROM = RomSniffer.romExtensions.contains(ext)
        let size = (try? real.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if size > Self.maxCartridgeBytes {
            let reason = DiscSniffer.extensions.contains(ext) && !looksLikeROM ? Self.unrecognizedImage : Self.tooLarge
            state.candidates.append(candidate(source, looksLikeROM || DiscSniffer.extensions.contains(ext) ? .unidentified(reason: reason) : .notAGame))
            return
        }
        // Other files (PDFs, photos…) are only read in full when their first bytes carry a ROM signature.
        if !looksLikeROM, !RomSniffer.hasMagic(Self.read(real, upTo: 0x200) ?? Data()) {
            state.candidates.append(candidate(source, .notAGame))
            return
        }
        guard let data = Self.read(real, upTo: Self.maxCartridgeBytes + 1) else {
            state.candidates.append(failed(source, "couldn't read the file"))
            return
        }
        guard data.count <= Self.maxCartridgeBytes else {
            state.candidates.append(candidate(source, looksLikeROM ? .unidentified(reason: Self.tooLarge) : .notAGame))
            return
        }
        guard let sniffed = RomSniffer.sniff(data, ext: ext) else {
            guard looksLikeROM else {
                state.candidates.append(candidate(source, .notAGame))
                return
            }
            stage(source, .unidentified(reason: Self.unrecognized), bytes: data,
                  destination: unidentifiedDir.appending(path: RomSniffer.sanitize(file.lastPathComponent)), &state)
            return
        }

        let system = sniffed.system
        let match = state.index[system].flatMap { dat in sniffed.hashes.lazy.compactMap { dat.entries[$0] }.first }
        let name = RomSniffer.sanitize(match?.name ?? file.deletingPathExtension().lastPathComponent)
        let destination = libraryRoot.appending(path: system.rawValue).appending(path: "\(name).\(sniffed.ext)")
        let status: ImportStatus = match.map { .identified(system, name: $0.name) } ?? .unverified(system)
        stage(source, status, bytes: sniffed.normalized, destination: destination, &state)
    }

    /// Lists the archive first so oversized members are never extracted, then imports each member.
    func openArchive(_ archive: URL, source: String, depth: Int, _ state: inout Analysis) {
        guard depth <= Self.maxArchiveDepth else {
            state.candidates.append(failed(source, "archive nested too deeply"))
            return
        }
        let listing: String
        do {
            listing = try Archive(runner: runner).list(archive)
        } catch {
            state.candidates.append(failed(source, "couldn't open archive: \(Self.firstLine(of: error))"))
            return
        }
        let listed: [(size: Int, name: String)] = listing.split(separator: "\n").compactMap { line in
            let columns = line.split(separator: " ", omittingEmptySubsequences: true)
            guard columns.count > 8, let size = Int(columns[4]) else { return nil }
            return (size, columns.dropFirst(8).joined(separator: " "))
        }
        // Wii U members are reported from the listing and never unpacked: they're often many gigabytes.
        let titleRoots = Set(listed.compactMap { Self.wiiUTitleRoot("/" + $0.name) })
        let titleOf = { (name: String) in titleRoots.first { ("/" + name).hasPrefix($0 + "/") } }
        var excluded: [String] = []
        for root in titleRoots.sorted() {
            state.candidates.append(candidate(root.isEmpty ? source : "\(source) › \(root.dropFirst())", .unsupported(.wiiu)))
            excluded.append(root.isEmpty ? "*" : Self.tarPattern(String(root.dropFirst())))
        }
        for member in listed where titleOf(member.name) == nil
            && Self.wiiUExtensions.contains(URL(filePath: member.name).pathExtension.lowercased()) {
            state.candidates.append(candidate("\(source) › \(member.name)", .unsupported(.wiiu)))
            excluded.append(Self.tarPattern(member.name))
        }
        let members = listed.filter { member in
            titleOf(member.name) == nil && !Self.wiiUExtensions.contains(URL(filePath: member.name).pathExtension.lowercased())
        }
        guard members.contains(where: { !$0.name.hasSuffix("/") }) else { return }
        let total = members.reduce(0) { $0 + $1.size }
        if total > Self.maxArchiveBytes {
            state.candidates.append(candidate(source, .unidentified(reason: "archive too large to unpack")))
            return
        }
        // Big members are only unpacked when they're disc images; anything else that big isn't a cartridge.
        if members.contains(where: { $0.size > Self.maxCartridgeBytes
            && !DiscSniffer.extensions.contains(URL(filePath: $0.name).pathExtension.lowercased()) }) {
            state.candidates.append(candidate(source, .unidentified(reason: Self.tooLarge)))
            return
        }
        let attributes = try? FileManager.default.attributesOfItem(atPath: archive.path)
        let cacheKey = "\(archive.standardizedFileURL.path)|\(attributes?[.size] ?? 0)|\(attributes?[.modificationDate] ?? "")"
        let out: URL
        if let known = state.session.unpacked(cacheKey) {
            out = known
        } else {
            // Unpacking needs the space now and again when the files are filed; leave a margin.
            if let free = freeSpace(state.session.dir), Int64(total) + (512 << 20) > free {
                state.candidates.append(candidate(source, .unidentified(reason: "not enough free disk space to unpack")))
                return
            }
            out = state.session.dir.appending(path: UUID().uuidString)
            do {
                try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
                try Archive(runner: runner).extract(archive, to: out, excluding: excluded)
            } catch {
                state.candidates.append(failed(source, "couldn't open archive: \(Self.firstLine(of: error))"))
                return
            }
            state.session.remember(cacheKey, out)
        }
        handleGroup(walk(out).map { ($0.0, "\(source) › \($0.1)") }, depth: depth + 1, &state)
    }

    /// Names and plans a disc or console game; nothing is read beyond what the sniffer already read.
    func planDisc(_ file: URL, source: String, id: DiscID, _ state: inout Analysis) {
        let system = id.system
        let entry = id.serial.flatMap { state.index[system]?.lookup(serial: $0, disc: id.disc, region: id.region) }
        let stem = file.deletingPathExtension().lastPathComponent
        let name = RomSniffer.sanitize(entry?.name ?? NameCleaner.clean(stem, headerTitle: id.title))
        let folder = libraryRoot.appending(path: system.rawValue)
        let ext = file.pathExtension.lowercased()
        let sessionRoot = state.session.dir.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        /// Only files retromac itself unpacked into the session dir are ever moved.
        func movable(_ url: URL) -> Bool { url.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(sessionRoot) }
        var item = candidate(source, entry.map { .identified(system, name: $0.name) } ?? .unverified(system))
        let destination = folder.appending(path: "\(name).\(ext)")
        item.destination = destination

        if ext == "cue" {
            let tracks = DiscSniffer.cueFiles(file)
            // A cue may only name files beside it: no "../", absolute paths or symlinks out of its folder.
            let cueFolder = file.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path
            if let outside = tracks.first(where: {
                $0.url.resolvingSymlinksInPath().standardizedFileURL.deletingLastPathComponent().path != cueFolder
            }) {
                state.candidates.append(failed(source, "the .cue refers to a file outside its folder: \(outside.name)"))
                return
            }
            if let missing = tracks.first(where: { !FileManager.default.fileExists(atPath: $0.url.path) }) {
                state.candidates.append(failed(source, "the .cue refers to a missing file: \(missing.name)"))
                return
            }
            let names = tracks.count == 1 ? ["\(name).bin"] : tracks.indices.map { "\(name) (Track \($0 + 1)).bin" }
            let original = (try? String(contentsOf: file, encoding: .utf8)) ?? (try? String(contentsOf: file, encoding: .isoLatin1)) ?? ""
            // Rewrite each FILE line in order with its new, always-quoted name, keeping the file type.
            var next = names.makeIterator()
            // Lines are split exactly as DiscSniffer.cueFiles splits them (any newline character, CRLF being
            // one), each kept with its own ending. Every FILE line must be one cueFiles checked: a sheet where
            // the two disagree would carry an unchecked path into the library.
            var lines: [(text: String, ending: String)] = [("", "")]
            for character in original {
                if character.isNewline {
                    // Only LF, CR and CRLF are written back. Any other line break (VT, FF, NEL, U+2028…) becomes
                    // LF: a reader that doesn't break lines there would otherwise see several joined into one.
                    lines[lines.count - 1].ending = ["\n", "\r", "\r\n"].contains(character) ? String(character) : "\n"
                    lines.append(("", ""))
                } else {
                    lines[lines.count - 1].text.append(character)
                }
            }
            guard lines.filter({ DiscSniffer.isFileLine($0.text) }).count == tracks.count else {
                state.candidates.append(failed(source, "the .cue has a FILE entry with no track"))
                return
            }
            // The sheet is rebuilt from known commands only; a line that is neither blank nor one of them is left out.
            let sheet = lines.compactMap { raw -> String? in
                guard let keyword = DiscSniffer.cueKeyword(raw.text) else { return raw.ending }
                if DiscSniffer.cuePassThrough.contains(keyword) {
                    // Kept as written only when short and free of control characters: a reader with a fixed
                    // line buffer would split a long line, and its tail could then read as a FILE command.
                    return DiscSniffer.isPlainCueLine(raw.text) ? raw.text + raw.ending : nil
                }
                guard keyword == "FILE", let newName = next.next() else { return nil }
                let type = raw.text.split(whereSeparator: \.isWhitespace).last.map { $0.filter { $0.isLetter || $0.isNumber } } ?? "BINARY"
                return "FILE \"\(newName)\" \(type.isEmpty ? "BINARY" : type)" + raw.ending
            }.joined()
            let staged = state.session.dir.appending(path: "\(UUID().uuidString).cue")
            guard (try? sheet.write(to: staged, atomically: true, encoding: .utf8)) != nil else {
                state.candidates.append(failed(source, "couldn't stage the file"))
                return
            }
            item.files = [FileCopy(from: staged, to: destination, move: true)]
                + zip(tracks, names).map { FileCopy(from: $0.url, to: folder.appending(path: $1), move: movable($0.url)) }
        } else {
            item.files = [FileCopy(from: file, to: destination, move: movable(file))]
        }

        // Same disc = same serial and disc number, wherever it's filed and whatever it's called.
        let discKey = id.serial.map { "\(SerialKey.normalize($0)):\(id.disc ?? 0)" }
        let payload = item.files.last!
        let duplicate: Bool
        if libraryNames(in: folder, &state).contains("\(name).chd".lowercased()) {
            // Converted to CHD, which can't be read back for its serial: the same name is the same game.
            duplicate = true
        } else if let discKey {
            duplicate = state.seenDiscs.contains("\(system.rawValue):\(discKey)") || libraryDiscs(in: folder, &state).contains(discKey)
            state.seenDiscs.insert("\(system.rawValue):\(discKey)")
        } else {
            duplicate = Self.sameSize(payload.from, payload.to)
        }
        if duplicate {
            item.status = .duplicate(system)
            item.files = []
        }
        state.candidates.append(item)
    }

    /// Lowercased names of every file in a library folder, including multi-disc folders.
    func libraryNames(in folder: URL, _ state: inout Analysis) -> Set<String> {
        if let known = state.libraryNames[folder] { return known }
        let names = Set(walk(folder).map { $0.0.lastPathComponent.lowercased() })
        state.libraryNames[folder] = names
        return names
    }

    func libraryDiscs(in folder: URL, _ state: inout Analysis) -> Set<String> {
        if let known = state.libraryDiscs[folder] { return known }
        var keys: Set<String> = []
        for (file, _) in walk(folder) where DiscSniffer.extensions.contains(file.pathExtension.lowercased()) {
            if case .success(let id) = DiscSniffer.sniff(file), let serial = id.serial {
                keys.insert("\(SerialKey.normalize(serial)):\(id.disc ?? 0)")
            }
        }
        state.libraryDiscs[folder] = keys
        return keys
    }

    static func sameSize(_ a: URL, _ b: URL) -> Bool {
        let size = { (url: URL) in try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? UInt64 }
        guard let target = size(b) else { return false }
        return size(a) == target
    }

    /// `checkFolder: false` skips hashing the destination folder for duplicates (the BIOS folder may be
    /// large and isn't retromac's; its one relevant name is checked by the caller).
    func stage(_ source: String, _ status: ImportStatus, bytes: Data, destination: URL, checkFolder: Bool = true,
               _ state: inout Analysis) {
        let sha = Self.sha1(bytes)
        var item = candidate(source, status)
        item.sha1 = sha
        item.destination = destination
        if let earlier = state.seen[sha] ?? (checkFolder ? libraryFile(sha, in: destination.deletingLastPathComponent(), &state) : nil) {
            item.status = .duplicate(status.system)
            item.destination = earlier
            state.candidates.append(item)
            return
        }
        state.seen[sha] = destination
        let staged = state.session.dir.appending(path: "\(UUID().uuidString).\(destination.pathExtension)")
        do {
            try bytes.write(to: staged)
            item.staged = staged
        } catch {
            item = failed(source, "couldn't stage the file")
        }
        state.candidates.append(item)
    }

    /// A file already in `folder` with this SHA-1, from a per-folder index built once per analysis.
    func libraryFile(_ sha: String, in folder: URL, _ state: inout Analysis) -> URL? {
        if state.existing[folder] == nil {
            var index: [String: URL] = [:]
            for (file, relative) in walk(folder) where file.pathExtension != "txt" {
                if let data = Self.read(file, upTo: Self.maxCartridgeBytes + 1), data.count <= Self.maxCartridgeBytes {
                    index[Self.sha1(data)] = folder.appending(path: relative)
                }
            }
            state.existing[folder] = index
        }
        return state.existing[folder]?[sha]
    }

    /// Reads at most `limit` bytes, whatever the file's metadata claims.
    static func read(_ url: URL, upTo limit: Int) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return try? handle.read(upToCount: limit) ?? Data()
    }

    static func firstLine(of error: Error) -> String {
        if case InstallError.commandFailed(_, _, let stderr) = error {
            return stderr.split(separator: "\n").first.map(String.init) ?? "unreadable"
        }
        return error.localizedDescription
    }

    /// Copies identified, unverified and unidentified candidates; returns them with final destinations.
    /// On a network library only BIOS files go in (to this Mac's system folder); games are refused.
    public func commit(_ session: ImportSession, _ candidates: [ImportCandidate]) throws -> [ImportCandidate] {
        var candidates = candidates
        if readOnly {
            // The library may have become the share since the scan.
            candidates = Self.refusingGames(candidates)
            guard candidates.contains(where: { if case .bios = $0.status { true } else { false } }) else {
                throw ImportError.readOnlyLibrary
            }
        }
        let fm = FileManager.default
        let needed = Self.summarize(candidates).bytesToCopy
        var probe = readOnly ? biosDirectory ?? libraryRoot : libraryRoot
        while !fm.fileExists(atPath: probe.path), probe.pathComponents.count > 1 { probe.deleteLastPathComponent() }
        if needed > 0, let free = freeSpace(probe), needed + (512 << 20) > free {
            throw ImportError.notEnoughSpace(needed: needed, free: free)
        }
        var result: [ImportCandidate] = []
        for var item in candidates {
            defer { result.append(item) }
            // One item failing (disk full, permissions) is reported on that item; the rest still go in.
            do {
                if !item.files.isEmpty {
                    item = try commitSet(item)
                    continue
                }
                guard let staged = item.staged, let wanted = item.destination, let sha = item.sha1 else { continue }
                switch item.status {
                case .identified, .unverified, .unidentified, .bios: break
                default: continue
                }
                if existingMatches(wanted, sha) {
                    item.status = .duplicate(item.status.system)
                    continue
                }
                let destination = Self.freeName(for: wanted)
                try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: staged, to: destination)
                if case .unidentified(let reason) = item.status {
                    try (reason + "\n").write(to: destination.appendingPathExtension("txt"), atomically: true, encoding: .utf8)
                }
                item.destination = destination
            } catch {
                item.status = .failed("couldn't add it: \(error.localizedDescription)")
                item.files = []
            }
        }
        return Self.organizeDiscSets(result, libraryRoot: libraryRoot)
    }

    /// A network library takes no games; BIOS files still go to this Mac's system folder.
    static func refusingGames(_ candidates: [ImportCandidate]) -> [ImportCandidate] {
        candidates.map { item in
            var item = item
            switch item.status {
            case .identified, .unverified:
                item.status = .failed(gameOnReadOnlyLibrary)
                item.files = []
            case .unidentified:
                // Could be a game or a BIOS version retromac doesn't know; don't claim it's a game.
                item.status = .failed(unrecognizedOnReadOnlyLibrary)
                item.files = []
            default: break
            }
            return item
        }
    }

    /// Gives new PS1/Saturn games their cue or multi-disc folder; destinations follow any move.
    /// The games are already filed, so a failure here leaves them as they are.
    static func organizeDiscSets(_ items: [ImportCandidate], libraryRoot: URL) -> [ImportCandidate] {
        let touched = Set(items.compactMap { item -> SystemID? in
            guard item.destination != nil, let system = item.status.system, DiscSets.systems.contains(system) else { return nil }
            return system
        })
        var moves: [URL: URL] = [:]
        for system in touched {
            moves.merge((try? DiscSets.organize(libraryRoot.appending(path: system.rawValue))) ?? [:]) { $1 }
        }
        guard !moves.isEmpty else { return items }
        return items.map { item in
            var item = item
            if let destination = item.destination, let moved = moves[destination] { item.destination = moved }
            return item
        }
    }

    /// Files a disc game's set: a shared " (n)" suffix on collisions, each file written to a temp name
    /// in its folder first and then renamed, so an interrupted copy never sits at the final name.
    func commitSet(_ item: ImportCandidate) throws -> ImportCandidate {
        var item = item
        let fm = FileManager.default
        var suffix = ""
        var n = 2
        while item.files.contains(where: { fm.fileExists(atPath: Self.suffixed($0.to, suffix).path) }) {
            suffix = " (\(n))"
            n += 1
        }
        if !suffix.isEmpty, let cue = item.files.first, cue.to.pathExtension == "cue" {
            var sheet = try String(contentsOf: cue.from, encoding: .utf8)
            for file in item.files.dropFirst() {
                sheet = sheet.replacingOccurrences(of: "\"\(file.to.lastPathComponent)\"",
                                                   with: "\"\(Self.suffixed(file.to, suffix).lastPathComponent)\"")
            }
            try sheet.write(to: cue.from, atomically: true, encoding: .utf8)
        }
        // All or nothing: if any file of the set fails, the ones already placed are taken back out.
        var placed: [(file: FileCopy, target: URL)] = []
        do {
            for file in item.files {
                let target = Self.suffixed(file.to, suffix)
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                let partial = target.deletingLastPathComponent().appending(path: ".retromac-\(UUID().uuidString).part")
                do {
                    if file.move { try fm.moveItem(at: file.from, to: partial) } else { try fm.copyItem(at: file.from, to: partial) }
                    try fm.moveItem(at: partial, to: target)
                } catch {
                    try? fm.removeItem(at: partial)
                    throw error
                }
                placed.append((file, target))
            }
        } catch {
            for (file, target) in placed.reversed() {
                if file.move { try? fm.moveItem(at: target, to: file.from) } else { try? fm.removeItem(at: target) }
            }
            throw error
        }
        item.destination = item.destination.map { Self.suffixed($0, suffix) }
        item.files = []
        return item
    }

    static func suffixed(_ url: URL, _ suffix: String) -> URL {
        guard !suffix.isEmpty else { return url }
        return url.deletingLastPathComponent()
            .appending(path: "\(url.deletingPathExtension().lastPathComponent)\(suffix).\(url.pathExtension)")
    }

    func existingMatches(_ url: URL, _ sha: String) -> Bool {
        guard let data = Self.read(url, upTo: Self.maxCartridgeBytes + 1) else { return false }
        return Self.sha1(data) == sha
    }

    /// `name.ext`, else `name (2).ext`, `name (3).ext`…
    static func freeName(for url: URL) -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return url }
        let dir = url.deletingLastPathComponent(), stem = url.deletingPathExtension().lastPathComponent, ext = url.pathExtension
        var n = 2
        while fm.fileExists(atPath: dir.appending(path: "\(stem) (\(n)).\(ext)").path) { n += 1 }
        return dir.appending(path: "\(stem) (\(n)).\(ext)")
    }

    /// Regular, non-hidden files under `root` with their root-relative paths.
    /// Files only Wii U uses; a title folder is recognised by its code/*.rpx (see `wiiUTitleRoot`).
    static let wiiUExtensions: Set<String> = ["wud", "wux", "wua", "wuhb", "rpx"]

    /// The title folder of a Wii U `<title>/code/<name>.rpx` path, without a trailing slash.
    static func wiiUTitleRoot(_ path: String) -> String? {
        let url = URL(filePath: path)
        guard url.pathExtension.lowercased() == "rpx",
              url.deletingLastPathComponent().lastPathComponent.lowercased() == "code" else { return nil }
        let root = url.deletingLastPathComponent().deletingLastPathComponent().path
        return root == "/" ? "" : root
    }

    /// A tar --exclude pattern matching exactly `name` (and everything under it).
    static func tarPattern(_ name: String) -> String {
        String(name.flatMap { "[]*?\\".contains($0) ? ["\\", $0] : [$0] })
    }

    func walk(_ root: URL) -> [(URL, String)] {
        let base = root.standardizedFileURL.path + "/"
        let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey],
                                                    options: [.skipsHiddenFiles, .skipsPackageDescendants])
        var files: [(URL, String)] = []
        while let url = walker?.nextObject() as? URL {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            let path = url.standardizedFileURL.path
            files.append((url, path.hasPrefix(base) ? String(path.dropFirst(base.count)) : url.lastPathComponent))
        }
        return files.sorted { $0.1 < $1.1 }
    }

    func candidate(_ source: String, _ status: ImportStatus) -> ImportCandidate {
        ImportCandidate(id: UUID(), source: source, status: status, destination: nil, staged: nil, sha1: nil, files: [])
    }

    func failed(_ source: String, _ reason: String) -> ImportCandidate {
        candidate(source, .failed(reason))
    }

    static func sha1(_ data: Data) -> String {
        Hash.sha1Hex(data)
    }
}
