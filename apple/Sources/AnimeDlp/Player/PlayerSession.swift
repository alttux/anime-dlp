#if os(macOS)
import AppKit
#else
import UIKit
#endif
import AVFoundation
import AVKit
import Combine
import Foundation

@MainActor
final class PlayerSession: ObservableObject {
    let player = AVPlayer()

    @Published private(set) var currentItem: AnimeItem?
    @Published private(set) var translation: TranslationOptionDTO?
    @Published private(set) var seriesCount: Int = 0
    @Published private(set) var episodes: [Int] = []
    @Published private(set) var currentEpisode: Int = 1

    @Published private(set) var resolved: ResolvedEpisodeDTO?
    @Published private(set) var availableQualities: [Int] = [720]
    @Published private(set) var activeQuality: Int = 720
    @Published var preferredQuality: Int = 720

    @Published private(set) var isLoading: Bool = false
    @Published private(set) var loadingText: String = ""
    @Published private(set) var errorMessage: String?
    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var currentPosition: Double = 0.0
    @Published private(set) var duration: Double = 0.0
    @Published private(set) var activeSkipEnd: Double?
    @Published var isPiPActive: Bool = false
    @Published var isWindowFullscreen: Bool = false

    weak var appState: AppState?
    #if os(macOS)
    weak var playerViewRef: AVPlayerView?
    weak var skipButtonViewRef: NSView?
    #endif

    private var pythonSessionId: Int?
    private var loadToken: Int = 0
    private var wantPlaying: Bool = true
    private var lastSavedAt: Double = 0.0
    private var notifiedNinetyPercentForEpisode: Int?
    private var didAttemptHLSFallback: Bool = false
    private var didHandleReadyForCurrentItem: Bool = false
    private var activeSeekCount: Int = 0

    private var timeObserverToken: Any?
    private var itemStatusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var terminateObserver: NSObjectProtocol?

    private let nowPlaying = NowPlayingManager()
    private var lastNowPlayingSyncAt: Double = -10.0
    private var lastHandoffSaveAt: Double = -10.0

    init() {
        player.volume = 1.0
        player.preventsDisplaySleepDuringVideoPlayback = true
        nowPlaying.attach(to: self)
        HandoffManager.shared.onWatchActivityContinued = { [weak self] in
            self?.pauseForHandoff()
        }

        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let playingNow = (player.timeControlStatus == .playing)
                if self.isPlaying && !playingNow {
                    self.saveProgressNow()
                }
                self.isPlaying = playingNow
                if player.timeControlStatus == .waitingToPlayAtSpecifiedRate && !self.isLoading && self.errorMessage == nil {
                    self.loadingText = "Буферизация…"
                }
                self.syncNowPlayingPlaybackState()
                self.syncHandoffState(markNeedsSave: true)
            }
        }

        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                self?.onPeriodicTick(time: time)
            }
        }

        #if os(macOS)
        let terminateName = NSApplication.willTerminateNotification
        #else
        let terminateName = UIApplication.willTerminateNotification
        #endif
        terminateObserver = NotificationCenter.default.addObserver(
            forName: terminateName,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stopAndCleanup()
            }
        }
    }

    var hasActiveSession: Bool {
        pythonSessionId != nil && currentItem != nil
    }

    var episodeTitle: String {
        currentEpisode == 0 ? "Фильм" : "Серия \(currentEpisode)"
    }

    var episodeHeaderSubtitle: String {
        let epPart: String
        if currentEpisode == 0 {
            epPart = "Фильм"
        } else if let last = episodes.last, last > 0 {
            epPart = "Серия \(currentEpisode) из \(last)"
        } else {
            epPart = "Серия \(currentEpisode)"
        }
        if let trName = translation?.name, !trName.isEmpty {
            return "\(epPart) · \(trName)"
        }
        return epPart
    }

    var canGoPrevious: Bool {
        resolved?.previousEpisode != nil && currentEpisode != 0
    }

    var canGoNext: Bool {
        resolved?.nextEpisode != nil && currentEpisode != 0
    }

    // MARK: - Open / Lifecycle

    func open(
        item: AnimeItem,
        translation: TranslationOptionDTO,
        seriesCount: Int,
        episode: Int,
        appState: AppState,
        startAt: Double? = nil,
        preferredQuality: Int? = nil,
        autoplay: Bool = true
    ) {
        self.appState = appState
        if let preferredQuality, preferredQuality > 0 {
            self.preferredQuality = preferredQuality
        }

        // If already playing this exact anime + translation + episode (e.g. returning from PiP or Handoff),
        // navigate and optionally seek to the handed-off timestamp.
        if hasActiveSession,
           currentItem?.shikimoriId == item.shikimoriId,
           self.translation?.id == translation.id,
           currentEpisode == episode {
            if let startAt, startAt >= 0 {
                seek(to: startAt)
            }
            if autoplay && !isPlaying {
                wantPlaying = true
                player.play()
            } else if !autoplay && isPlaying {
                wantPlaying = false
                player.pause()
            }
            if !appState.isOnPlayerPage {
                appState.push(.player(item: item, translation: translation, seriesCount: seriesCount, episode: episode))
            }
            syncHandoffAdvertise()
            return
        }

        // Tear down any previous session first
        stopAndCleanup()

        self.currentItem = item
        self.translation = translation
        self.seriesCount = seriesCount
        self.currentEpisode = episode
        if let startAt, startAt >= 0 {
            self.currentPosition = startAt
        }
        syncNowPlayingTrack()
        syncHandoffAdvertise()

        appState.push(.player(item: item, translation: translation, seriesCount: seriesCount, episode: episode))

        loadToken &+= 1
        let token = loadToken
        isLoading = true
        errorMessage = nil
        loadingText = "\(episodeTitle) — подключение…"

        Task {
            do {
                let initDTO = try await PythonBridge.shared.createPlaybackSession(
                    shikimoriId: item.shikimoriId ?? "",
                    translationRawJson: translation.rawJson,
                    seriesCount: seriesCount
                )
                guard token == self.loadToken else {
                    await PythonBridge.shared.closePlaybackSession(playerId: initDTO.playerId)
                    return
                }
                self.pythonSessionId = initDTO.playerId
                self.episodes = initDTO.episodes
                self.loadEpisode(episode, startAt: startAt, autoplay: autoplay)
            } catch {
                guard token == self.loadToken else { return }
                self.isLoading = false
                self.errorMessage = "Не удалось открыть плеер: \(error.localizedDescription)"
            }
        }
    }

    func pauseForHandoff() {
        guard hasActiveSession else { return }
        wantPlaying = false
        player.pause()
        saveProgressNow()
        syncNowPlayingPlaybackState()
        appState?.showToast("Просмотр продолжен на другом устройстве")
    }

    func restorePlayerPageFromPiP() {
        guard let appState,
              let item = currentItem,
              let translation = translation else { return }
        #if os(macOS)
        NSApp.activate(ignoringOtherApps: true)
        #endif
        if !appState.isOnPlayerPage {
            appState.push(.player(item: item, translation: translation, seriesCount: seriesCount, episode: currentEpisode))
        }
    }

    func handlePageDisappeared() {
        guard let appState else { return }
        if !appState.isOnPlayerPage && !isPiPActive {
            stopAndCleanup()
        }
    }

    func stopAndCleanup() {
        saveProgressNow()
        loadToken &+= 1
        teardownCurrentItemObservers()
        player.pause()
        player.replaceCurrentItem(with: nil)

        if let pid = pythonSessionId {
            pythonSessionId = nil
            Task {
                await PythonBridge.shared.closePlaybackSession(playerId: pid)
            }
        }

        isLoading = false
        errorMessage = nil
        activeSkipEnd = nil
        resolved = nil
        currentPosition = 0.0
        duration = 0.0
        isPlaying = false
        lastNowPlayingSyncAt = -10.0
        lastHandoffSaveAt = -10.0
        nowPlaying.clear()
        if case .details(let item) = appState?.navigationPath.last {
            HandoffManager.shared.advertiseViewingAnime(item: item)
        } else {
            HandoffManager.shared.invalidate()
        }
    }

    // MARK: - Episode Loading & Quality Switching

    func loadEpisode(_ episode: Int, startAt: Double?, autoplay: Bool) {
        guard let pid = pythonSessionId else { return }
        saveProgressNow()

        loadToken &+= 1
        let token = loadToken

        teardownCurrentItemObservers()
        player.pause()
        player.replaceCurrentItem(with: nil)

        currentEpisode = episode
        resolved = nil
        wantPlaying = autoplay
        didAttemptHLSFallback = false
        didHandleReadyForCurrentItem = false
        activeSeekCount = 0
        notifiedNinetyPercentForEpisode = nil
        duration = 0.0
        currentPosition = startAt ?? 0.0
        lastSavedAt = currentPosition
        activeSkipEnd = nil
        errorMessage = nil
        isLoading = true
        loadingText = "\(episodeTitle) — загрузка…"

        let prefQ = preferredQuality
        Task {
            do {
                let res = try await PythonBridge.shared.resolveEpisode(
                    playerId: pid,
                    episode: episode,
                    preferredQuality: prefQ
                )
                guard token == self.loadToken else { return }
                self.resolved = res
                self.availableQualities = res.qualities
                self.activeQuality = res.pickedQuality

                var resumeTarget = startAt
                if resumeTarget == nil && res.savedPosition >= 1.0 {
                    resumeTarget = res.savedPosition
                }

                self.startStreamingURL(
                    urlString: res.streamUrl,
                    fallbackHLSUrl: res.hlsUrl,
                    seekTarget: resumeTarget,
                    token: token
                )
            } catch {
                guard token == self.loadToken else { return }
                self.isLoading = false
                self.errorMessage = "Не удалось получить ссылку на \(self.episodeTitle.lowercased()): \(error.localizedDescription)"
            }
        }
    }

    func selectQuality(_ quality: Int) {
        guard quality != activeQuality, let res = resolved else { return }
        preferredQuality = quality
        activeQuality = quality

        let pos = currentPosition
        let shouldPlay = wantPlaying

        let streamStr = res.streamUrls[String(quality)] ?? res.streamUrl
        let hlsStr = res.hlsUrls[String(quality)] ?? res.hlsUrl

        loadToken &+= 1
        let token = loadToken
        didAttemptHLSFallback = false
        didHandleReadyForCurrentItem = false
        activeSeekCount = 0
        errorMessage = nil
        isLoading = true
        loadingText = "Переключение на \(quality)p…"

        teardownCurrentItemObservers()
        player.pause()
        wantPlaying = shouldPlay

        startStreamingURL(
            urlString: streamStr,
            fallbackHLSUrl: hlsStr,
            seekTarget: pos > 1.0 ? pos : nil,
            token: token
        )
    }

    func retryCurrent() {
        if let pid = pythonSessionId {
            let ep = currentEpisode
            let pos = currentPosition > 1.0 ? currentPosition : nil
            Task {
                await PythonBridge.shared.invalidateEpisode(playerId: pid, episode: ep)
                self.loadEpisode(ep, startAt: pos, autoplay: true)
            }
        }
    }

    private func startStreamingURL(
        urlString: String,
        fallbackHLSUrl: String,
        seekTarget: Double?,
        token: Int
    ) {
        guard let url = URL(string: urlString) else {
            isLoading = false
            errorMessage = "Некорректный URL видеопотока: \(urlString)"
            return
        }

        didHandleReadyForCurrentItem = false
        let headers = PythonBridge.shared.metadata?.headers ?? [:]
        let asset = AVURLAsset(
            url: url,
            options: ["AVURLAssetHTTPHeaderFieldsKey": headers]
        )
        let playerItem = AVPlayerItem(asset: asset)
        playerItem.preferredForwardBufferDuration = 15

        itemStatusObservation = playerItem.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                guard let self, token == self.loadToken else { return }
                switch item.status {
                case .readyToPlay:
                    guard !self.didHandleReadyForCurrentItem else { return }
                    self.didHandleReadyForCurrentItem = true
                    self.onItemReadyToPlay(item: item, seekTarget: seekTarget, token: token)
                case .failed:
                    let errDesc = item.error?.localizedDescription ?? "Неизвестная ошибка потока"
                    if !self.didAttemptHLSFallback && urlString != fallbackHLSUrl && !fallbackHLSUrl.isEmpty {
                        self.didAttemptHLSFallback = true
                        self.loadingText = "Переключение на HLS-поток…"
                        self.teardownCurrentItemObservers()
                        self.startStreamingURL(
                            urlString: fallbackHLSUrl,
                            fallbackHLSUrl: fallbackHLSUrl,
                            seekTarget: seekTarget,
                            token: token
                        )
                    } else {
                        self.isLoading = false
                        self.errorMessage = "Ошибка воспроизведения: \(errDesc)"
                    }
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: playerItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, token == self.loadToken else { return }
                self.onEpisodeEnded()
            }
        }

        nowPlaying.applyExternalMetadata(to: playerItem)
        player.replaceCurrentItem(with: playerItem)
        syncNowPlayingTrack()
        syncHandoffAdvertise()
        #if os(macOS)
        playerViewRef?.actionPopUpButtonMenu = buildActionMenu()
        #endif
    }

    private func onItemReadyToPlay(item: AVPlayerItem, seekTarget: Double?, token: Int) {
        let rawDur = item.duration.seconds
        if rawDur.isFinite && rawDur > 0 {
            duration = rawDur
        }
        syncNowPlayingTrack()
        syncHandoffState(markNeedsSave: true)

        if let target = seekTarget,
           target >= 1.0,
           (duration <= 0 || target < duration - 15.0) {
            let cmTarget = CMTime(seconds: target, preferredTimescale: 600)
            let tol = CMTime(seconds: 0.5, preferredTimescale: 600)
            activeSeekCount += 1
            currentPosition = target
            player.seek(to: cmTarget, toleranceBefore: tol, toleranceAfter: tol) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.activeSeekCount = max(0, self.activeSeekCount - 1)
                    guard token == self.loadToken else { return }
                    self.isLoading = false
                    if self.wantPlaying {
                        self.player.play()
                    }
                    self.syncNowPlayingPlaybackState()
                }
            }
        } else {
            isLoading = false
            if wantPlaying {
                player.play()
            }
            syncNowPlayingPlaybackState()
        }
    }

    private func teardownCurrentItemObservers() {
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
    }

    // MARK: - Playback Controls & Shortcuts

    func togglePlayPause() {
        if errorMessage != nil {
            retryCurrent()
            return
        }
        if player.timeControlStatus == .playing {
            wantPlaying = false
            player.pause()
            saveProgressNow()
        } else {
            // If at the very end, restart from 0
            if duration > 0 && currentPosition >= duration - 1.0 {
                seek(to: 0)
            }
            wantPlaying = true
            player.play()
        }
    }

    func seekRelative(_ deltaSeconds: Double) {
        let base = currentPosition
        seek(to: base + deltaSeconds)
    }

    func seek(to seconds: Double) {
        guard player.currentItem != nil else { return }
        let clamped: Double
        if duration > 0 {
            clamped = min(max(0.0, seconds), max(0.0, duration - 0.5))
        } else {
            clamped = max(0.0, seconds)
        }
        currentPosition = clamped
        syncNowPlayingPlaybackState()
        syncHandoffState(markNeedsSave: true)
        activeSeekCount += 1
        let cm = CMTime(seconds: clamped, preferredTimescale: 600)
        let tol = CMTime(seconds: 0.25, preferredTimescale: 600)
        player.seek(to: cm, toleranceBefore: tol, toleranceAfter: tol) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.activeSeekCount = max(0, self.activeSeekCount - 1)
                self.syncNowPlayingPlaybackState()
                self.syncHandoffState(markNeedsSave: true)
            }
        }
    }

    func adjustVolume(_ delta: Float) {
        let newVol = min(1.0, max(0.0, player.volume + delta))
        player.volume = newVol
        if newVol > 0 && player.isMuted {
            player.isMuted = false
        }
    }

    func toggleMute() {
        player.isMuted.toggle()
    }

    func skipOpeningOrEnding() {
        guard let skipEnd = activeSkipEnd else { return }
        activeSkipEnd = nil
        seek(to: skipEnd)
    }

    func injectSkipSegmentForTesting(start: Int, end: Int) {
        guard let res = resolved else { return }
        resolved = ResolvedEpisodeDTO(
            episode: res.episode,
            qualities: res.qualities,
            pickedQuality: res.pickedQuality,
            streamUrl: res.streamUrl,
            hlsUrl: res.hlsUrl,
            supportsMp4: res.supportsMp4,
            streamUrls: res.streamUrls,
            hlsUrls: res.hlsUrls,
            skipSegments: [[start, end]],
            savedPosition: res.savedPosition,
            previousEpisode: res.previousEpisode,
            nextEpisode: res.nextEpisode
        )
        if currentPosition >= Double(start) && currentPosition < Double(end - 2) {
            activeSkipEnd = Double(end)
        }
    }

    func goPreviousEpisode() {
        guard let prev = resolved?.previousEpisode else { return }
        loadEpisode(prev, startAt: nil, autoplay: true)
    }

    func goNextEpisode() {
        guard let next = resolved?.nextEpisode else { return }
        loadEpisode(next, startAt: nil, autoplay: true)
    }

    func toggleFullscreen() {
        #if os(macOS)
        if let window = playerViewRef?.window ?? NSApp.keyWindow {
            window.toggleFullScreen(nil)
        }
        #endif
    }

    func exitFullscreenIfNeeded() {
        #if os(macOS)
        if let window = playerViewRef?.window ?? NSApp.keyWindow,
           window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        }
        #endif
    }

    // MARK: - Periodic Tick, EOS & Watch History

    private func onPeriodicTick(time: CMTime) {
        guard player.currentItem != nil, !isLoading, errorMessage == nil else { return }
        let secs = time.seconds
        guard secs.isFinite && secs >= 0 else { return }
        if activeSeekCount == 0 {
            currentPosition = secs
        }

        if let itemDur = player.currentItem?.duration.seconds, itemDur.isFinite && itemDur > 0 {
            duration = itemDur
        }

        // Check OP/ED skip segments against currentPosition (so seeking past OP hides button immediately)
        let posForSkip = currentPosition
        if let segments = resolved?.skipSegments {
            var matchedEnd: Double?
            for seg in segments where seg.count == 2 {
                let start = Double(seg[0])
                let end = Double(seg[1])
                if posForSkip >= start && posForSkip < end - 2.0 {
                    matchedEnd = end
                    break
                }
            }
            if activeSkipEnd != matchedEnd {
                activeSkipEnd = matchedEnd
            }
        } else if activeSkipEnd != nil {
            activeSkipEnd = nil
        }

        // Save position every 5s (matching GTK player_page.py)
        if player.timeControlStatus == .playing && secs - lastSavedAt >= 5.0 {
            saveProgressNow()
        } else if secs < lastSavedAt {
            lastSavedAt = secs
        }

        // Keep Control Center / Lock Screen scrubber synced on seeks and periodic playback
        if abs(currentPosition - lastNowPlayingSyncAt) >= 5.0 {
            syncNowPlayingPlaybackState()
        }

        // Keep live Handoff snapshot up-to-date every tick; mark needsSave periodically
        let shouldMarkSave = abs(currentPosition - lastHandoffSaveAt) >= 10.0
        syncHandoffState(markNeedsSave: shouldMarkSave)
    }

    private func buildHandoffPayload() -> WatchHandoffPayload? {
        guard let item = currentItem,
              let sid = item.shikimoriId, !sid.isEmpty,
              let tr = translation else {
            return nil
        }
        return WatchHandoffPayload(
            shikimoriId: sid,
            title: item.title,
            posterUrl: item.posterUrl ?? "",
            translationId: tr.id,
            translationName: tr.name,
            translationType: tr.type,
            translationFirstEpisode: tr.firstEpisode,
            translationLastEpisode: tr.lastEpisode,
            translationRawJson: tr.rawJson,
            seriesCount: seriesCount,
            episode: currentEpisode,
            position: currentPosition,
            quality: activeQuality,
            wasPlaying: wantPlaying || isPlaying
        )
    }

    private func syncHandoffAdvertise() {
        guard let payload = buildHandoffPayload() else { return }
        lastHandoffSaveAt = currentPosition
        HandoffManager.shared.advertiseWatching(payload)
    }

    private func syncHandoffState(markNeedsSave: Bool) {
        guard let payload = buildHandoffPayload() else { return }
        if markNeedsSave {
            lastHandoffSaveAt = currentPosition
        }
        HandoffManager.shared.updateWatchingSnapshot(payload, markNeedsSave: markNeedsSave)
    }

    private func syncNowPlayingTrack() {
        guard let item = currentItem else { return }
        lastNowPlayingSyncAt = currentPosition
        nowPlaying.updateTrack(
            title: item.title,
            subtitle: episodeHeaderSubtitle,
            posterUrl: item.posterUrl,
            duration: duration,
            elapsed: currentPosition,
            isPlaying: isPlaying,
            rate: player.rate,
            canGoNext: canGoNext,
            canGoPrevious: canGoPrevious
        )
    }

    private func syncNowPlayingPlaybackState() {
        guard currentItem != nil else { return }
        lastNowPlayingSyncAt = currentPosition
        nowPlaying.updatePlaybackState(
            duration: duration,
            elapsed: currentPosition,
            isPlaying: isPlaying,
            rate: player.rate,
            canGoNext: canGoNext,
            canGoPrevious: canGoPrevious
        )
    }

    func saveProgressNow() {
        guard let sid = currentItem?.shikimoriId, !sid.isEmpty, duration > 0 else { return }
        let pos = currentPosition
        lastSavedAt = pos
        PythonBridge.shared.saveWatchPosition(
            shikimoriId: sid,
            episode: currentEpisode,
            position: pos,
            duration: duration,
            seriesCount: seriesCount
        )
        if pos >= duration * 0.9 && notifiedNinetyPercentForEpisode != currentEpisode {
            notifiedNinetyPercentForEpisode = currentEpisode
            appState?.notifyWatchHistoryChanged()
        }
    }

    private func onEpisodeEnded() {
        if let sid = currentItem?.shikimoriId, !sid.isEmpty {
            PythonBridge.shared.markEpisodeWatched(
                shikimoriId: sid,
                episode: currentEpisode,
                seriesCount: seriesCount
            )
            appState?.notifyWatchHistoryChanged()
        }
        currentPosition = 0.0
        if let nextEp = resolved?.nextEpisode {
            appState?.showToast("\(episodeTitle) просмотрена, включаю следующую")
            loadEpisode(nextEp, startAt: 0, autoplay: true)
        } else {
            wantPlaying = false
            player.pause()
            appState?.showToast("Это была последняя серия")
        }
    }

    #if os(macOS)
    // MARK: - Native AVPlayerView Action Menu

    func buildActionMenu() -> NSMenu {
        let menu = NSMenu(title: "Параметры плеера")

        let qualityHeader = NSMenuItem(title: "Качество видео", action: nil, keyEquivalent: "")
        qualityHeader.isEnabled = false
        menu.addItem(qualityHeader)

        for q in availableQualities {
            let item = NSMenuItem(
                title: "\(q)p",
                action: #selector(MenuActionTarget.selectQualityAction(_:)),
                keyEquivalent: ""
            )
            item.target = MenuActionTarget.shared
            item.representedObject = (self, q)
            item.state = (q == activeQuality) ? .on : .off
            menu.addItem(item)
        }

        if currentEpisode != 0 {
            menu.addItem(.separator())
            let prevItem = NSMenuItem(
                title: "Предыдущая серия",
                action: #selector(MenuActionTarget.prevEpisodeAction(_:)),
                keyEquivalent: ""
            )
            prevItem.target = MenuActionTarget.shared
            prevItem.representedObject = self
            prevItem.isEnabled = canGoPrevious
            menu.addItem(prevItem)

            let nextItem = NSMenuItem(
                title: "Следующая серия",
                action: #selector(MenuActionTarget.nextEpisodeAction(_:)),
                keyEquivalent: ""
            )
            nextItem.target = MenuActionTarget.shared
            nextItem.representedObject = self
            nextItem.isEnabled = canGoNext
            menu.addItem(nextItem)
        }

        return menu
    }
    #endif
}

private extension AppState {
    func callAsFunction(_ block: (AppState) -> Void) {
        block(self)
    }
}

#if os(macOS)
@MainActor
private final class MenuActionTarget: NSObject {
    static let shared = MenuActionTarget()

    @objc func selectQualityAction(_ sender: NSMenuItem) {
        if let pair = sender.representedObject as? (PlayerSession, Int) {
            pair.0.selectQuality(pair.1)
        }
    }

    @objc func prevEpisodeAction(_ sender: NSMenuItem) {
        if let session = sender.representedObject as? PlayerSession {
            session.goPreviousEpisode()
        }
    }

    @objc func nextEpisodeAction(_ sender: NSMenuItem) {
        if let session = sender.representedObject as? PlayerSession {
            session.goNextEpisode()
        }
    }
}
#endif
