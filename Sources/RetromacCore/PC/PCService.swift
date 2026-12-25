// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// What RetroPC's window asks of the core, one JSON object per line:
///
///     → {"id": 1, "method": "state"}
///     ← {"id": 1, "result": {…}}          or  {"id": 1, "error": "what to tell the user"}
///     ← {"event": "log", "text": "…"}     (while something long is running)
///
/// The Mac app does the same work in its own models (WizardModel, GamesModel); this is that for a window
/// that isn't written in Swift.
public actor PCService {
    public typealias Launch = @Sendable (_ executable: URL, _ arguments: [String], _ environment: [String: String]) throws -> Void

    let paths: Paths
    let manifest: Manifest
    let rules: DisplayRules
    let downloader: any Downloader
    let runner: any CommandRunner
    let isRunning: @Sendable (URL) -> Bool
    let launch: Launch
    let emit: @Sendable (Data) -> Void
    let releases: ReleaseClient
    /// Where the running RetroPC is, when it's an AppImage.
    let appImage: URL?
    /// The window's process, which a new RetroPC waits to see closed.
    let windowPID: Int32
    let now: @Sendable () -> Date

    private var latest: Manifest?
    private var coreIndex: CoreIndex?
    private var profile: Profile
    /// What's running ("install", "import"…); one long job at a time.
    private var busy: String?
    private var session: ImportSession?
    private var candidates: [ImportCandidate] = []

    struct Failure: Error { let message: String }

    public init(paths: Paths, manifest: Manifest, rules: DisplayRules, downloader: any Downloader, runner: any CommandRunner,
                isRunning: @escaping @Sendable (URL) -> Bool, launch: @escaping Launch, emit: @escaping @Sendable (Data) -> Void,
                releases: ReleaseClient = ReleaseClient(), appImage: URL? = nil, windowPID: Int32 = 0,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.paths = paths; self.manifest = manifest; self.rules = rules
        self.downloader = downloader; self.runner = runner
        self.isRunning = isRunning; self.launch = launch; self.emit = emit
        self.releases = releases; self.appImage = appImage; self.windowPID = windowPID; self.now = now
        profile = Self.loadProfile(paths, manifest: manifest)
    }

    static let defaultDisplay = DisplayProfile(widthPx: 1920, heightPx: 1080, refreshHz: 60, hdr: false, vrr: false,
                                               diagonalInches: 24, distanceInches: 24)

    static func loadProfile(_ paths: Paths, manifest: Manifest) -> Profile {
        let saved = try? Profile.load(from: paths.profile)
        let profile = saved ?? Profile(display: defaultDisplay, look: .crisp, systems: Set(manifest.defaultSystems(osMajor: 0)),
                                       controllers: [], facePolicy: .position, libraryRoot: paths.defaultLibraryRoot)
        return profile.resolvingLibrary(paths: paths)
    }

    // MARK: - The wire

    /// Answers one request line. Never throws: a bad line gets an error reply (or, without an id, nothing).
    public func handle(_ line: Data) async {
        guard let request = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let method = request["method"] as? String else {
            send(["error": "RetroPC couldn't read a request.", "id": NSNull()])
            return
        }
        let id = request["id"] ?? NSNull()
        let params = request["params"] as? [String: Any] ?? [:]
        do {
            send(["id": id, "result": try await dispatch(method, params)])
        } catch let failure as Failure {
            send(["id": id, "error": failure.message])
        } catch {
            send(["id": id, "error": Self.describe(error)])
        }
    }

    private func dispatch(_ method: String, _ params: [String: Any]) async throws -> [String: Any] {
        switch method {
        case "state": return state()
        case "setProfile": return try setProfile(params)
        case "install":
            // The state is read once the job is over, so it doesn't say "busy".
            _ = try await exclusively("install") { try await self.install() }
            return state()
        case "play": return try play()
        case "library": return await library()
        case "analyze": return try await exclusively("import") { try await self.analyze(params) }
        case "commit": return try await exclusively("import") { try await self.commit() }
        case "clearImport": return clearImport()
        case "updateDats": return try await exclusively("dats") { await self.updateDats() }
        case "checkUpdates": return await checkUpdates(force: params["force"] as? Bool ?? false)
        case "applyUpdates": return try await exclusively("update") { try await self.applyUpdates() }
        case "updateApp": return try await exclusively("update") { try await self.updateApp() }
        default: throw Failure(message: "RetroPC doesn't know how to \(method).")
        }
    }

    private func exclusively(_ job: String, _ body: () async throws -> [String: Any]) async throws -> [String: Any] {
        if busy != nil { throw Failure(message: "Wait for the current job to finish, then try again.") }
        busy = job
        defer { busy = nil }
        return try await body()
    }

    private func send(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return }
        emit(data)
    }

    private func log(_ text: String) { send(["event": "log", "text": text]) }

    // MARK: - State

    var isSetUp: Bool {
        FileManager.default.fileExists(atPath: paths.profile.path)
            && FileManager.default.fileExists(atPath: paths.installed(appID: "esde").path)
    }

    func isInstalled(_ system: SystemID) -> Bool {
        let fm = FileManager.default
        if let core = manifest.core(for: system) { return fm.fileExists(atPath: paths.retroarchCores.appending(path: core.file).path) }
        if let app = manifest.app(for: system) { return fm.fileExists(atPath: paths.installed(appID: app.id).path) }
        return false
    }

    func state() -> [String: Any] {
        let display = profile.display
        return [
            "product": paths.platform.productName,
            "platform": paths.platform.rawValue,
            "version": RetroPC.version,
            "setUp": isSetUp,
            // Only about the computer it's really running on, not a platform chosen with --platform.
            "problem": (paths.platform == .current ? Self.problem(paths.platform) : nil) ?? NSNull(),
            "busy": busy ?? NSNull(),
            "libraryPath": Self.native(profile.libraryRoot, paths.platform),
            "look": profile.look.rawValue,
            "looks": Look.allCases.map(\.rawValue),
            "shader": rules.shaderPreset(for: display, look: profile.look)?.path ?? NSNull(),
            "pixelsPerDegree": Optics.pixelsPerDegree(display),
            "display": ["widthPx": display.widthPx, "heightPx": display.heightPx, "refreshHz": display.refreshHz,
                        "diagonalInches": display.diagonalInches, "distanceInches": display.distanceInches],
            "systems": manifest.installableSystems(osMajor: 0).map { system in
                ["id": system.rawValue, "name": system.displayName, "selected": profile.systems.contains(system),
                 "installed": isInstalled(system)] as [String: Any]
            },
        ]
    }

    /// Why RetroPC can't work on this computer at all, if it can't. The emulators are built for Intel and
    /// AMD processors; Windows on ARM runs those anyway, Linux on ARM doesn't.
    static func problem(_ platform: Platform, isX86: Bool = PCService.isX86) -> String? {
        platform == .linux && !isX86 ? "RetroPC needs a PC with an Intel or AMD processor. This one has an ARM processor, which the emulators don't support on Linux." : nil
    }

    static var isX86: Bool {
        #if arch(x86_64)
        true
        #else
        false
        #endif
    }

    /// A path as the user's file manager shows it.
    static func native(_ url: URL, _ platform: Platform) -> String {
        let path = url.path(percentEncoded: false)
        guard platform == .windows else { return path }
        return String(path.drop { $0 == "/" }).replacingOccurrences(of: "/", with: "\\")
    }

    func setProfile(_ params: [String: Any]) throws -> [String: Any] {
        var next = profile
        if let look = params["look"] as? String {
            guard let value = Look(rawValue: look) else { throw Failure(message: "RetroPC doesn't have a \(look) look.") }
            next.look = value
        }
        if let systems = params["systems"] as? [String] {
            let installable = Set(manifest.installableSystems(osMajor: 0))
            let chosen = Set(systems.compactMap(SystemID.init(rawValue:)))
            guard chosen.count == systems.count, chosen.isSubset(of: installable) else {
                throw Failure(message: "RetroPC can't set up one of those consoles on this computer.")
            }
            next.systems = chosen
        }
        if let display = params["display"] as? [String: Any] {
            // The window reports the screen; a nonsense value keeps what's there.
            let number = { (key: String, range: ClosedRange<Double>) -> Double? in
                (display[key] as? NSNumber).map(\.doubleValue).flatMap { range.contains($0) ? $0 : nil }
            }
            if let width = number("widthPx", 320...16384) { next.display.widthPx = Int(width) }
            if let height = number("heightPx", 200...16384) { next.display.heightPx = Int(height) }
            if let refresh = number("refreshHz", 24...500) { next.display.refreshHz = refresh }
            if let diagonal = number("diagonalInches", 5...300) { next.display.diagonalInches = diagonal }
            if let distance = number("distanceInches", 6...600) { next.display.distanceInches = distance }
        }
        profile = next
        try profile.save(to: paths.profile)
        return state()
    }

    // MARK: - Install, play

    /// "RetroArch.AppImage" → "RetroArch".
    static func friendly(_ appName: String) -> String {
        URL(filePath: appName).deletingPathExtension().lastPathComponent
    }

    func install() async throws -> [String: Any] {
        try profile.save(to: paths.profile)
        log("Downloading emulators… this can take a few minutes.")
        let installer = Installer(manifest: manifest, paths: paths, downloader: downloader, runner: runner)
        let report = try await installer.install(systems: profile.systems)
        report.installed.forEach { log("Installed \($0)") }
        report.removed.forEach { log("Removed \($0), no longer used") }
        report.skipped.forEach { log("Already installed: \($0)") }
        report.warnings.forEach { log("Note: \($0)") }

        let files = ProfileRenderer.render(profile, manifest: manifest, rules: rules, paths: paths)
        let running = runningByName(manifest)
        do {
            let applied = try Applier(paths: paths, apps: Applier.blockingApps(manifest: manifest, profile: profile), isRunning: running).apply(files)
            log("Wrote \(applied.written.count) settings files.")
        } catch ApplyError.appRunning(let app) {
            throw Failure(message: "Close \(Self.friendly(app)), then click Install again.")
        }
        if !profile.isLibraryReadOnly { DiscSets.organizeLibrary(profile.libraryRoot) }
        log("Done.")
        return [:]
    }

    /// Whether an app, named as the manifest installs it, is open.
    private func runningByName(_ manifest: Manifest) -> @Sendable (String) -> Bool {
        { [isRunning, paths] appName in
            manifest.apps.first { $0.appName == appName }.map { isRunning(paths.executable(appID: $0.id)) } ?? false
        }
    }

    func play() throws -> [String: Any] {
        guard isSetUp else { throw Failure(message: "Finish setup first.") }
        do {
            try launch(paths.executable(appID: "esde"), ESDELauncher.arguments(paths: paths), PCApps.launchEnvironment(platform: paths.platform))
        } catch {
            throw Failure(message: "The game menu couldn't be started. Click Install to repair it, then try again.")
        }
        return [:]
    }

    // MARK: - Library

    func library() async -> [String: Any] {
        let root = profile.libraryRoot
        let stats = await Task.detached { LibraryStats.scan(root) }.value
        return ["games": stats.count, "bytes": stats.bytes,
                "bySystem": Dictionary(uniqueKeysWithValues: stats.bySystem.map { ($0.key.rawValue, $0.value) })]
    }

    private func importer() -> Importer {
        Importer(libraryRoot: profile.libraryRoot, dats: DatStore(paths: paths), runner: runner,
                 biosDirectory: paths.retroarchSystem, readOnly: profile.isLibraryReadOnly)
    }

    /// Looks at dropped files and folders and says what each is; nothing is copied until `commit`.
    func analyze(_ params: [String: Any]) async throws -> [String: Any] {
        guard let dropped = params["paths"] as? [String], !dropped.isEmpty else { throw Failure(message: "Nothing was dropped.") }
        let urls = dropped.map { URL(filePath: $0) }
        let importer = importer()
        let previous = session
        let emit = self.emit
        let progress: @Sendable (Int, Int) -> Void = { scanned, total in
            // Every file would flood the window; every 25th (and the last) is enough to draw a bar.
            guard scanned % 25 == 0 || scanned == total,
                  let data = try? JSONSerialization.data(withJSONObject: ["event": "scan", "scanned": scanned, "total": total], options: [.sortedKeys]) else { return }
            emit(data)
        }
        let (session, found) = try await Task.detached { try importer.analyze(urls, reusing: previous, progress: progress) }.value
        self.session = session
        candidates = found
        return importResult()
    }

    private func importResult() -> [String: Any] {
        let summary = Importer.summarize(candidates)
        return [
            "items": candidates.map(Self.describe),
            "summary": ["identified": summary.identified, "unverified": summary.unverified, "unidentified": summary.unidentified,
                        "bios": summary.bios, "duplicates": summary.duplicates, "skipped": summary.skipped, "failed": summary.failed,
                        "bytesToCopy": summary.bytesToCopy,
                        "toAdd": summary.identified + summary.unverified + summary.unidentified + summary.bios],
        ]
    }

    static func describe(_ item: ImportCandidate) -> [String: Any] {
        var out: [String: Any] = ["source": item.source]
        switch item.status {
        case .identified(let system, let name): out["kind"] = "identified"; out["system"] = system.displayName; out["name"] = name
        case .bios(let system, let region): out["kind"] = "bios"; out["system"] = system.displayName; out["name"] = "\(system.displayName) system file (\(region))"
        case .unverified(let system): out["kind"] = "unverified"; out["system"] = system.displayName
        case .duplicate(let system): out["kind"] = "duplicate"; if let system { out["system"] = system.displayName }
        case .unidentified(let reason): out["kind"] = "unidentified"; out["detail"] = reason
        case .notAGame: out["kind"] = "notAGame"
        case .unsupported(let system): out["kind"] = "unsupported"; out["system"] = system.displayName
        case .failed(let reason): out["kind"] = "failed"; out["detail"] = reason
        }
        return out
    }

    func commit() async throws -> [String: Any] {
        guard let session, !candidates.isEmpty else { throw Failure(message: "There's nothing to add.") }
        let importer = importer()
        let pending = candidates
        do {
            let added = try await Task.detached { try importer.commit(session, pending) }.value
            let before = Importer.summarize(pending), after = Importer.summarize(added)
            self.session = nil
            candidates = []
            return ["added": before.identified + before.unverified + before.unidentified + before.bios, "failed": after.failed]
        } catch ImportError.notEnoughSpace(let needed, let free) {
            let format = { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
            throw Failure(message: "These games need \(format(needed)), and the disk has \(format(free)) free.")
        }
    }

    func clearImport() -> [String: Any] {
        session = nil
        candidates = []
        return [:]
    }

    /// Fetches the game lists RetroPC names games from.
    func updateDats() async -> [String: Any] {
        let results = await DatUpdater.update(store: DatStore(paths: paths), downloader: downloader, runner: runner)
        let failed = results.filter { if case .failure = $0.1 { true } else { false } }.map { $0.0.displayName }
        return ["updated": results.count - failed.count, "failed": failed]
    }

    // MARK: - Updates

    static let checkInterval: TimeInterval = 24 * 60 * 60

    /// What's newer than what's installed. Asks the network at most once a day unless forced; in between,
    /// and when the network fails, it answers from the last check.
    func checkUpdates(force: Bool) async -> [String: Any] {
        let cache = UpdateCache(paths: paths)
        let checked = (try? FileManager.default.attributesOfItem(atPath: cache.url.path))?[.modificationDate] as? Date
        if !force, let checked, now().timeIntervalSince(checked) < Self.checkInterval, let cached = cache.load() {
            latest = cached.manifest
            coreIndex = cached.coreIndex
            return updates()
        }
        do {
            let release = try await releases.latest(platform: paths.platform)
            latest = release.manifest
            coreIndex = try? await releases.coreIndex(platform: paths.platform)
            try? cache.save(manifest: release.manifest, coreIndex: coreIndex)
        } catch {
            // No release for this platform yet, or no network: nothing new to offer, and nothing to say.
            if latest == nil, let cached = cache.load() {
                latest = cached.manifest
                coreIndex = cached.coreIndex
            }
        }
        return updates()
    }

    private func plan() -> UpdatePlan? {
        guard let latest, let state = try? InstallState.load(from: paths.state) else { return nil }
        let applied = (try? Data(contentsOf: paths.appliedManifest)).flatMap { try? JSONDecoder().decode(Manifest.self, from: $0) }
        return UpdatePlanner.plan(state: state, applied: applied ?? manifest, latest: latest, coreIndex: coreIndex, appVersion: RetroPC.version)
    }

    /// What `plan` offers, in the window's words. Only what RetroPC installed itself is offered.
    private func updates() -> [String: Any] {
        let plan = plan()
        let items = (plan?.updates ?? []).filter(\.managed).map { update -> [String: Any] in
            let name: String
            switch update.kind {
            case .app: name = latest?.apps.first { $0.id == update.id }.map { Self.friendly($0.appName) } ?? update.id
            case .core: name = latest?.cores.first { $0.id == update.id }.map { "\($0.system.displayName) emulator" } ?? update.id
            }
            return ["id": update.id, "name": name, "installed": update.installed, "available": update.available]
        }
        return ["updates": items,
                "app": plan?.retromacUpdate.map { ["version": $0.version] as [String: Any] } ?? NSNull(),
                // The newest emulators need a newer RetroPC first.
                "needsNewerApp": plan?.blockedByMinAppVersion != nil]
    }

    func applyUpdates() async throws -> [String: Any] {
        guard let latest, let plan = plan() else { throw Failure(message: "Check for updates first.") }
        let chosen = plan.updates.filter(\.managed)
        guard !chosen.isEmpty else { return updates().merging(["updated": 0, "failed": [String]()]) { $1 } }
        log("Downloading updates… this can take a few minutes.")
        let running = runningByName(latest)
        let apps = latest.apps.map(\.appName)
        let updater = Updater(paths: paths,
                              installer: Installer(manifest: latest, paths: paths, downloader: downloader, runner: runner),
                              applier: Applier(paths: paths, apps: apps, isRunning: running), apps: apps, isRunning: running)
        do {
            let report = try await updater.apply(chosen, adopt: [], latest: latest, profile: profile, rules: rules)
            report.updated.forEach { log("Updated \($0)") }
            report.failed.forEach { log("Couldn't update \($0)") }
            log("Done.")
            return updates().merging(["updated": report.updated.count, "failed": report.failed.map { String($0.prefix { $0 != ":" }) }]) { $1 }
        } catch UpdateError.appRunning(let app), ApplyError.appRunning(let app) {
            throw Failure(message: "Close \(Self.friendly(app)), then try again.")
        }
    }

    /// Replaces RetroPC with the newest build. The reply tells the window to close; the new one opens after.
    func updateApp() async throws -> [String: Any] {
        guard let entry = plan()?.retromacUpdate else { throw Failure(message: "RetroPC is already up to date.") }
        if let reason = PCSelfUpdater.cannotReplace(appImage: appImage, platform: paths.platform) { throw Failure(message: reason) }
        log("Downloading RetroPC \(entry.version)…")
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appending(path: "retropc-self-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            let staged = try await PCSelfUpdater.stage(entry, in: dir, platform: paths.platform, downloader: downloader)
            if paths.platform == .windows {
                // The installer outlives this folder's usefulness; Windows clears its temp folder itself.
                try launch(staged, PCSelfUpdater.installerArguments, [:])
            } else if let appImage {
                try PCSelfUpdater.replace(appImage: appImage, with: staged)
                try? fm.removeItem(at: dir)
                try launch(URL(filePath: "/bin/sh"), ["-c", PCSelfUpdater.relaunchScript(pid: windowPID, appImage: appImage)], [:])
            }
        } catch let error as InstallError {
            try? fm.removeItem(at: dir)
            if case .checksumMismatch = error { throw Failure(message: "The download was damaged. Try again later.") }
            throw error
        }
        return ["restart": true]
    }

    static func describe(_ error: Error) -> String {
        let text = (error as? LocalizedError)?.errorDescription ?? "\(error)"
        return text.isEmpty ? "Something went wrong." : text
    }
}
