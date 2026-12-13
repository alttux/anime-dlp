import Darwin
import Foundation
import PythonKit

enum PythonBridgeError: LocalizedError {
    case runtimeNotFound(String)
    case symbolNotFound(String)
    case invalidUTF8Response
    case pythonFailure(String)

    var errorDescription: String? {
        switch self {
        case .runtimeNotFound(let details):
            return "Не найден Python-рантайм: \(details)"
        case .symbolNotFound(let sym):
            return "Не найден символ CPython: \(sym)"
        case .invalidUTF8Response:
            return "Некорректный JSON-ответ от Python-ядра"
        case .pythonFailure(let msg):
            return msg
        }
    }
}

final class PythonBridge: @unchecked Sendable {
    static let shared = PythonBridge()

    private typealias PyEvalSaveThreadFn = @convention(c) () -> UnsafeMutableRawPointer?
    private typealias PyGILStateEnsureFn = @convention(c) () -> Int32
    private typealias PyGILStateReleaseFn = @convention(c) (Int32) -> Void

    private var pyEvalSaveThread: PyEvalSaveThreadFn?
    private var pyGILStateEnsure: PyGILStateEnsureFn?
    private var pyGILStateRelease: PyGILStateReleaseFn?
    private var savedThreadState: UnsafeMutableRawPointer?

    private let initLock = NSLock()
    private var isBootstrapped = false
    private(set) var metadata: AppMetadataDTO!

    let imageMemoryCache = NSCache<NSString, PlatformImage>()
    private var genrePostersMemoryCache: [GenrePosterDTO]?

    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    private init() {
        imageMemoryCache.countLimit = 400
    }

    // MARK: - Bootstrap

    func bootstrap() throws {
        initLock.lock()
        defer { initLock.unlock() }
        if isBootstrapped { return }

        let envConfig = try locatePythonEnvironment()

        if let pythonHome = envConfig.pythonHome {
            setenv("PYTHONHOME", pythonHome, 1)
        }
        setenv("PYTHONNOUSERSITE", "1", 1)
        setenv("PYTHONDONTWRITEBYTECODE", "1", 1)
        setenv("PYTHONUTF8", "1", 1)

        if let certFile = envConfig.certFile, FileManager.default.fileExists(atPath: certFile) {
            setenv("SSL_CERT_FILE", certFile, 1)
            setenv("REQUESTS_CA_BUNDLE", certFile, 1)
        }

        PythonLibrary.useLibrary(at: envConfig.dylibPath)
        try PythonLibrary.loadLibrary()

        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let saveSym = dlsym(rtldDefault, "PyEval_SaveThread") else {
            throw PythonBridgeError.symbolNotFound("PyEval_SaveThread")
        }
        guard let ensureSym = dlsym(rtldDefault, "PyGILState_Ensure") else {
            throw PythonBridgeError.symbolNotFound("PyGILState_Ensure")
        }
        guard let releaseSym = dlsym(rtldDefault, "PyGILState_Release") else {
            throw PythonBridgeError.symbolNotFound("PyGILState_Release")
        }

        self.pyEvalSaveThread = unsafeBitCast(saveSym, to: PyEvalSaveThreadFn.self)
        self.pyGILStateEnsure = unsafeBitCast(ensureSym, to: PyGILStateEnsureFn.self)
        self.pyGILStateRelease = unsafeBitCast(releaseSym, to: PyGILStateReleaseFn.self)

        // Initialize CPython on this thread; keep all PythonObjects inside a local scope
        // so their PyReference deinits run BEFORE PyEval_SaveThread releases the GIL.
        let metadataJSON: String = try {
            _ = Python.version
            let sys = try Python.attemptImport("sys")
            for extraPath in envConfig.extraSysPaths.reversed() {
                _ = try sys.path.insert.throwing.dynamicallyCall(withArguments: 0, extraPath)
            }
            let bridge = try Python.attemptImport("apple_bridge")
            let resObj = try bridge.init_runtime.throwing.dynamicallyCall(withArguments: envConfig.isBundled)
            guard let str = String(resObj) else {
                throw PythonBridgeError.invalidUTF8Response
            }
            return str
        }()

        guard let data = metadataJSON.data(using: .utf8) else {
            throw PythonBridgeError.invalidUTF8Response
        }
        self.metadata = try decoder.decode(AppMetadataDTO.self, from: data)

        // Release the GIL on the main thread so SwiftUI's runloop never starves Python threads
        // and background Swift tasks can acquire the GIL via PyGILState_Ensure.
        self.savedThreadState = self.pyEvalSaveThread?()
        self.isBootstrapped = true
    }

    private struct PythonEnvConfig {
        let dylibPath: String
        let pythonHome: String?
        let extraSysPaths: [String]
        let certFile: String?
        let isBundled: Bool
    }

    private func locatePythonEnvironment() throws -> PythonEnvConfig {
        let fm = FileManager.default

        // 0. Embedded BeeWare Python.xcframework (unified iOS / iPadOS / macOS Xcode app)
        if let frameworksURL = Bundle.main.privateFrameworksURL {
            let pyFrameworkURL = frameworksURL.appendingPathComponent("Python.framework")
            let pyBinaryURL = pyFrameworkURL.appendingPathComponent("Python")
            if fm.fileExists(atPath: pyBinaryURL.path) {
                #if os(iOS)
                let pythonHomeURL = Bundle.main.bundleURL.appendingPathComponent("python")
                let sitePackagesURL = pythonHomeURL
                    .appendingPathComponent("lib/python3.14/site-packages")
                let fallbackSitePackages = Bundle.main.bundleURL
                    .appendingPathComponent("site-packages")
                let sitePackages = fm.fileExists(atPath: sitePackagesURL.path)
                    ? sitePackagesURL.path
                    : fallbackSitePackages.path
                let certPath = URL(fileURLWithPath: sitePackages)
                    .appendingPathComponent("certifi/cacert.pem").path
                var extraPaths = [sitePackages, Bundle.main.bundleURL.path]
                if let resPath = Bundle.main.resourceURL?.path, !extraPaths.contains(resPath) {
                    extraPaths.append(resPath)
                }
                return PythonEnvConfig(
                    dylibPath: pyBinaryURL.path,
                    pythonHome: pythonHomeURL.path,
                    extraSysPaths: extraPaths,
                    certFile: certPath,
                    isBundled: true
                )
                #else
                let pythonHomeURL = pyFrameworkURL.appendingPathComponent("Versions/3.14")
                let resourcesURL = Bundle.main.resourceURL ?? Bundle.main.bundleURL
                let sitePackages = resourcesURL.appendingPathComponent("site-packages").path
                let certPath = URL(fileURLWithPath: sitePackages)
                    .appendingPathComponent("certifi/cacert.pem").path
                return PythonEnvConfig(
                    dylibPath: pyBinaryURL.path,
                    pythonHome: fm.fileExists(atPath: pythonHomeURL.path) ? pythonHomeURL.path : nil,
                    extraSysPaths: [resourcesURL.path, sitePackages],
                    certFile: certPath,
                    isBundled: true
                )
                #endif
            }
        }

        // 1. Check if running inside a standalone macOS AnimeDlp.app bundle (legacy libpython*.dylib)
        #if os(macOS)
        let bundleURL = Bundle.main.bundleURL
        if bundleURL.pathExtension == "app" {
            let contentsURL = bundleURL.appendingPathComponent("Contents")
            let frameworksURL = contentsURL.appendingPathComponent("Frameworks")
            let resourcesURL = contentsURL.appendingPathComponent("Resources")
            if let fwEntries = try? fm.contentsOfDirectory(atPath: frameworksURL.path) {
                if let pyDylibName = fwEntries.first(where: { $0.hasPrefix("libpython") && $0.hasSuffix(".dylib") }) {
                    let dylibURL = frameworksURL.appendingPathComponent(pyDylibName)
                    let pythonHomeURL = resourcesURL.appendingPathComponent("python")
                    let sitePackages = resourcesURL.appendingPathComponent("site-packages").path
                    let certPath = resourcesURL
                        .appendingPathComponent("site-packages/certifi/cacert.pem").path
                    return PythonEnvConfig(
                        dylibPath: dylibURL.path,
                        pythonHome: pythonHomeURL.path,
                        extraSysPaths: [resourcesURL.path, sitePackages],
                        certFile: certPath,
                        isBundled: true
                    )
                }
            }
        }
        #endif

        // 2. Development mode (swift run / local binary): locate repo root & .venv
        var extraPaths: [String] = []
        if let moduleResURL = Bundle.moduleSafeResourceURL {
            extraPaths.append(moduleResURL.path)
        }

        let repoRoot = findRepoRoot()
        if let repoRoot {
            let srcPath = repoRoot.appendingPathComponent("src").path
            if fm.fileExists(atPath: srcPath) {
                extraPaths.append(srcPath)
            }
            let bridgeResDir = repoRoot
                .appendingPathComponent("apple/Sources/AnimeDlp/Resources").path
            if fm.fileExists(atPath: bridgeResDir) && !extraPaths.contains(bridgeResDir) {
                extraPaths.append(bridgeResDir)
            }

            // Inspect .venv
            let venvURL = repoRoot.appendingPathComponent(".venv")
            if let venvConfig = resolveVenv(at: venvURL) {
                extraPaths.append(contentsOf: venvConfig.sitePackages)
                return PythonEnvConfig(
                    dylibPath: venvConfig.dylibPath,
                    pythonHome: nil,
                    extraSysPaths: extraPaths,
                    certFile: venvConfig.certFile,
                    isBundled: false
                )
            }
        }

        // 3. Explicit override or Homebrew fallback
        if let envLib = ProcessInfo.processInfo.environment["ANIME_DLP_PYTHON_LIB"],
           fm.fileExists(atPath: envLib) {
            return PythonEnvConfig(
                dylibPath: envLib,
                pythonHome: nil,
                extraSysPaths: extraPaths,
                certFile: nil,
                isBundled: false
            )
        }

        let brewCandidates = [
            "/opt/homebrew/opt/python@3.14/Frameworks/Python.framework/Versions/3.14/Python",
            "/opt/homebrew/opt/python@3.15/Frameworks/Python.framework/Versions/3.15/Python",
            "/opt/homebrew/opt/python@3.13/Frameworks/Python.framework/Versions/3.13/Python",
        ]
        for candidate in brewCandidates where fm.fileExists(atPath: candidate) {
            return PythonEnvConfig(
                dylibPath: candidate,
                pythonHome: nil,
                extraSysPaths: extraPaths,
                certFile: nil,
                isBundled: false
            )
        }

        throw PythonBridgeError.runtimeNotFound(
            "Не найден встроенный Python.framework или локальный .venv"
        )
    }

    private func findRepoRoot() -> URL? {
        let fm = FileManager.default
        var candidates = [
            URL(fileURLWithPath: fm.currentDirectoryPath),
            URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent(),
        ]
        if let resURL = Bundle.moduleSafeResourceURL {
            candidates.append(resURL)
        }
        for start in candidates {
            var dir = start.standardizedFileURL
            for _ in 0..<8 {
                let pyproject = dir.appendingPathComponent("pyproject.toml")
                let srcAnime = dir.appendingPathComponent("src/anime_dlp")
                if fm.fileExists(atPath: pyproject.path) && fm.fileExists(atPath: srcAnime.path) {
                    return dir
                }
                let parent = dir.deletingLastPathComponent()
                if parent.path == dir.path { break }
                dir = parent
            }
        }
        return nil
    }

    private func resolveVenv(
        at venvURL: URL
    ) -> (dylibPath: String, sitePackages: [String], certFile: String?)? {
        let fm = FileManager.default
        let pyBin = venvURL.appendingPathComponent("bin/python")
        guard fm.fileExists(atPath: pyBin.path) else { return nil }

        let resolvedPy = pyBin.resolvingSymlinksInPath()
        // e.g. /opt/homebrew/Cellar/python@3.14/3.14.9/Frameworks/Python.framework/Versions/3.14/bin/python3.14
        let verDir = resolvedPy.deletingLastPathComponent().deletingLastPathComponent()
        let dylibURL = verDir.appendingPathComponent("Python")

        var dylibPath: String?
        if fm.fileExists(atPath: dylibURL.path) {
            dylibPath = dylibURL.path
        } else {
            // Parse pyvenv.cfg if needed
            let cfgURL = venvURL.appendingPathComponent("pyvenv.cfg")
            if let cfgText = try? String(contentsOf: cfgURL, encoding: .utf8) {
                for line in cfgText.split(separator: "\n") {
                    let parts = line.split(separator: "=", maxSplits: 1).map {
                        $0.trimmingCharacters(in: .whitespaces)
                    }
                    if parts.count == 2, parts[0] == "home" {
                        let homeBin = URL(fileURLWithPath: parts[1]).resolvingSymlinksInPath()
                        let candidate = homeBin.deletingLastPathComponent()
                            .appendingPathComponent("Python")
                        if fm.fileExists(atPath: candidate.path) {
                            dylibPath = candidate.path
                        }
                    }
                }
            }
        }

        guard let finalDylib = dylibPath else { return nil }

        var sitePackages: [String] = []
        var certFile: String?
        let libDir = venvURL.appendingPathComponent("lib")
        if let pyDirs = try? fm.contentsOfDirectory(atPath: libDir.path) {
            for pyDir in pyDirs where pyDir.hasPrefix("python") {
                let sp = libDir.appendingPathComponent("\(pyDir)/site-packages")
                if fm.fileExists(atPath: sp.path) {
                    sitePackages.append(sp.path)
                    let cert = sp.appendingPathComponent("certifi/cacert.pem").path
                    if fm.fileExists(atPath: cert) {
                        certFile = cert
                    }
                }
            }
        }
        return (finalDylib, sitePackages, certFile)
    }

    // MARK: - Thread-safe GIL Execution

    private func withGIL<T>(_ body: (PythonObject) throws -> T) throws -> T {
        guard let ensure = pyGILStateEnsure, let release = pyGILStateRelease else {
            throw PythonBridgeError.runtimeNotFound("PythonBridge не инициализирован")
        }
        let gstate = ensure()
        defer { release(gstate) }
        return try autoreleasepool {
            do {
                let bridge = try Python.attemptImport("apple_bridge")
                return try body(bridge)
            } catch let pyErr as PythonError {
                throw PythonBridgeError.pythonFailure(cleanPythonErrorMessage(pyErr))
            }
        }
    }

    private func cleanPythonErrorMessage(_ error: PythonError) -> String {
        switch error {
        case .exception(let obj, _):
            return String(Python.str(obj)) ?? String(obj) ?? error.description
        case .invalidCall(let obj):
            return "Invalid Python call: \(String(Python.str(obj)) ?? "")"
        case .invalidModule(let name):
            return "Invalid Python module: \(name)"
        }
    }

    private func runAsync<T: Sendable>(
        qos: DispatchQoS.QoSClass = .userInitiated,
        _ block: @escaping @Sendable () throws -> T
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: qos).async {
                do {
                    let value = try block()
                    continuation.resume(returning: value)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, from pyResult: PythonObject) throws -> T {
        guard let str = String(pyResult), let data = str.data(using: .utf8) else {
            throw PythonBridgeError.invalidUTF8Response
        }
        return try decoder.decode(T.self, from: data)
    }

    // MARK: - Public Core / GUI API

    func getPopularPage(cursor: String?, limit: Int = 12) async throws -> CatalogPageDTO {
        try await runAsync {
            try self.withGIL { bridge in
                let argCursor: PythonConvertible = cursor ?? Python.None
                let res = try bridge.get_popular_page.throwing.dynamicallyCall(
                    withArguments: argCursor, limit
                )
                return try self.decodeJSON(CatalogPageDTO.self, from: res)
            }
        }
    }

    func getGenrePage(genre: String, cursor: String?, limit: Int = 12) async throws -> CatalogPageDTO {
        try await runAsync {
            try self.withGIL { bridge in
                let argCursor: PythonConvertible = cursor ?? Python.None
                let res = try bridge.get_genre_page.throwing.dynamicallyCall(
                    withArguments: genre, argCursor, limit
                )
                return try self.decodeJSON(CatalogPageDTO.self, from: res)
            }
        }
    }

    func getGenrePosters() async throws -> [GenrePosterDTO] {
        if let cached = genrePostersMemoryCache {
            return cached
        }
        let posters: [GenrePosterDTO] = try await runAsync {
            try self.withGIL { bridge in
                let res = try bridge.get_genre_posters.throwing.dynamicallyCall(withArguments: [])
                return try self.decodeJSON([GenrePosterDTO].self, from: res)
            }
        }
        genrePostersMemoryCache = posters
        return posters
    }

    func getFavoritesGrouped() async throws -> FavoritesGroupedDTO {
        try await runAsync {
            try self.withGIL { bridge in
                let res = try bridge.get_favorites_grouped.throwing.dynamicallyCall(withArguments: [])
                return try self.decodeJSON(FavoritesGroupedDTO.self, from: res)
            }
        }
    }

    func searchAnime(query: String) async throws -> [AnimeItem] {
        try await runAsync {
            try self.withGIL { bridge in
                let res = try bridge.search_anime_items.throwing.dynamicallyCall(withArguments: query)
                return try self.decodeJSON([AnimeItem].self, from: res)
            }
        }
    }

    func clearAllCaches() async throws {
        imageMemoryCache.removeAllObjects()
        try await runAsync {
            try self.withGIL { bridge in
                _ = try bridge.clear_all_caches.throwing.dynamicallyCall(withArguments: [])
            }
        }
    }

    func fetchImage(url: String) async -> PlatformImage? {
        if url.isEmpty { return nil }
        if let cached = imageMemoryCache.object(forKey: url as NSString) {
            return cached
        }
        let b64: String? = try? await runAsync(qos: .utility) {
            try self.withGIL { bridge in
                let res = try bridge.fetch_image_b64.throwing.dynamicallyCall(withArguments: url)
                return String(res)
            }
        }
        guard let b64, !b64.isEmpty,
              let data = Data(base64Encoded: b64),
              let image = PlatformImage(data: data) else {
            return nil
        }
        imageMemoryCache.setObject(image, forKey: url as NSString)
        return image
    }

    func loadAnimeDetails(rawItemJson: String) async throws -> AnimeDetailsDTO {
        try await runAsync {
            try self.withGIL { bridge in
                let res = try bridge.load_anime_details.throwing.dynamicallyCall(
                    withArguments: rawItemJson
                )
                return try self.decodeJSON(AnimeDetailsDTO.self, from: res)
            }
        }
    }

    func loadRelatedAnime(shikimoriId: String, shikimoriUrl: String?) async throws -> [RelatedAnimeDTO] {
        try await runAsync(qos: .utility) {
            try self.withGIL { bridge in
                let urlArg: PythonConvertible = shikimoriUrl ?? Python.None
                let res = try bridge.load_related_anime.throwing.dynamicallyCall(
                    withArguments: shikimoriId, urlArg
                )
                return try self.decodeJSON([RelatedAnimeDTO].self, from: res)
            }
        }
    }

    func getWatchState(shikimoriId: String) async throws -> WatchStateDTO {
        try await runAsync {
            try self.withGIL { bridge in
                let res = try bridge.get_watch_state.throwing.dynamicallyCall(
                    withArguments: shikimoriId
                )
                return try self.decodeJSON(WatchStateDTO.self, from: res)
            }
        }
    }

    func isFullyWatchedSync(shikimoriId: String?) -> Bool {
        guard let sid = shikimoriId, !sid.isEmpty else { return false }
        return (try? withGIL { bridge in
            let res = try bridge.is_fully_watched.throwing.dynamicallyCall(withArguments: sid)
            return Bool(res) ?? false
        }) ?? false
    }

    func toggleFavorite(rawItemJson: String) async throws -> Bool {
        try await runAsync {
            try self.withGIL { bridge in
                let res = try bridge.toggle_favorite.throwing.dynamicallyCall(
                    withArguments: rawItemJson
                )
                return Bool(res) ?? false
            }
        }
    }

    func saveSelectedTranslation(shikimoriId: String, translationRawJson: String) async {
        _ = try? await runAsync(qos: .utility) {
            try self.withGIL { bridge in
                _ = try bridge.save_selected_translation.throwing.dynamicallyCall(
                    withArguments: shikimoriId, translationRawJson
                )
            }
        }
    }

    // MARK: - Settings & Backup

    func getSettingsSync() throws -> SettingsDTO {
        try withGIL { bridge in
            let res = try bridge.get_settings.throwing.dynamicallyCall(withArguments: [])
            return try decodeJSON(SettingsDTO.self, from: res)
        }
    }

    func setSetting<T: Encodable>(key: String, value: T) async throws {
        let data = try encoder.encode(value)
        let jsonStr = String(data: data, encoding: .utf8) ?? "null"
        try await runAsync(qos: .utility) {
            try self.withGIL { bridge in
                _ = try bridge.set_setting_value.throwing.dynamicallyCall(
                    withArguments: key, jsonStr
                )
            }
        }
    }

    func resetDownloadDir() async throws -> String {
        try await runAsync {
            try self.withGIL { bridge in
                let res = try bridge.reset_download_dir.throwing.dynamicallyCall(withArguments: [])
                return String(res) ?? ""
            }
        }
    }

    func exportBackup(filepath: String) async throws {
        try await runAsync {
            try self.withGIL { bridge in
                _ = try bridge.export_backup.throwing.dynamicallyCall(withArguments: filepath)
            }
        }
    }

    func importBackup(filepath: String) async throws -> ImportBackupResultDTO {
        try await runAsync {
            try self.withGIL { bridge in
                let res = try bridge.import_backup.throwing.dynamicallyCall(
                    withArguments: filepath
                )
                return try self.decodeJSON(ImportBackupResultDTO.self, from: res)
            }
        }
    }

    // MARK: - Downloader

    func startBatchDownload(
        rawItemJson: String,
        translationId: String,
        episodes: [Int],
        downloadDir: String
    ) async throws -> Int {
        let epsData = try encoder.encode(episodes)
        let epsJson = String(data: epsData, encoding: .utf8) ?? "[]"
        return try await runAsync {
            try self.withGIL { bridge in
                let res = try bridge.start_batch_download.throwing.dynamicallyCall(
                    withArguments: rawItemJson, translationId, epsJson, downloadDir
                )
                return Int(res) ?? 0
            }
        }
    }

    func pollDownloadEvents(sessionId: Int) async throws -> [DownloadEventDTO] {
        try await runAsync(qos: .utility) {
            try self.withGIL { bridge in
                let res = try bridge.poll_download_events.throwing.dynamicallyCall(
                    withArguments: sessionId
                )
                return try self.decodeJSON([DownloadEventDTO].self, from: res)
            }
        }
    }

    func cancelBatchDownload(sessionId: Int) async {
        _ = try? await runAsync {
            try self.withGIL { bridge in
                _ = try bridge.cancel_batch_download.throwing.dynamicallyCall(
                    withArguments: sessionId
                )
            }
        }
    }

    // MARK: - Playback

    func createPlaybackSession(
        shikimoriId: String,
        translationRawJson: String,
        seriesCount: Int
    ) async throws -> PlaybackSessionInitDTO {
        try await runAsync {
            try self.withGIL { bridge in
                let res = try bridge.create_playback_session.throwing.dynamicallyCall(
                    withArguments: shikimoriId, translationRawJson, seriesCount
                )
                return try self.decodeJSON(PlaybackSessionInitDTO.self, from: res)
            }
        }
    }

    func resolveEpisode(
        playerId: Int,
        episode: Int,
        preferredQuality: Int
    ) async throws -> ResolvedEpisodeDTO {
        try await runAsync {
            try self.withGIL { bridge in
                let res = try bridge.resolve_episode.throwing.dynamicallyCall(
                    withArguments: playerId, episode, preferredQuality
                )
                return try self.decodeJSON(ResolvedEpisodeDTO.self, from: res)
            }
        }
    }

    func invalidateEpisode(playerId: Int, episode: Int) async {
        _ = try? await runAsync(qos: .utility) {
            try self.withGIL { bridge in
                _ = try bridge.invalidate_episode.throwing.dynamicallyCall(
                    withArguments: playerId, episode
                )
            }
        }
    }

    func closePlaybackSession(playerId: Int) async {
        _ = try? await runAsync(qos: .utility) {
            try self.withGIL { bridge in
                _ = try bridge.close_playback_session.throwing.dynamicallyCall(
                    withArguments: playerId
                )
            }
        }
    }

    func saveWatchPosition(
        shikimoriId: String,
        episode: Int,
        position: Double,
        duration: Double,
        seriesCount: Int
    ) {
        DispatchQueue.global(qos: .utility).async {
            _ = try? self.withGIL { bridge in
                _ = try bridge.save_watch_position.throwing.dynamicallyCall(
                    withArguments: shikimoriId, episode, position, duration, seriesCount
                )
            }
        }
    }

    func markEpisodeWatched(shikimoriId: String, episode: Int, seriesCount: Int) {
        DispatchQueue.global(qos: .utility).async {
            _ = try? self.withGIL { bridge in
                _ = try bridge.mark_episode_watched.throwing.dynamicallyCall(
                    withArguments: shikimoriId, episode, seriesCount
                )
            }
        }
    }
}

private extension Bundle {
    /// Safe lookup for SwiftPM's Bundle.module that does not fatalError inside a manually assembled .app bundle.
    static var moduleSafeResourceURL: URL? {
        let bundleName = "AnimeDlp_AnimeDlp.bundle"
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent(bundleName),
            Bundle.main.bundleURL.appendingPathComponent(bundleName),
            URL(fileURLWithPath: CommandLine.arguments[0])
                .deletingLastPathComponent()
                .appendingPathComponent(bundleName),
        ]
        for candidate in candidates {
            if let candidate, let bundle = Bundle(url: candidate) {
                return bundle.resourceURL
            }
        }
        return Bundle.main.resourceURL
    }
}
