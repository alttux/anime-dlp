#if os(macOS)
import AppKit
#endif
import Foundation
import os

private let handoffLog = Logger(subsystem: "io.github.alttux.AnimeDlp", category: "Handoff")

enum HandoffActivityType {
    static let watch = "io.github.alttux.AnimeDlp.watch"
    static let viewAnime = "io.github.alttux.AnimeDlp.viewAnime"
}

struct WatchHandoffPayload: Sendable {
    let shikimoriId: String
    let title: String
    let posterUrl: String
    let translationId: String
    let translationName: String
    let translationType: String
    let translationFirstEpisode: Int
    let translationLastEpisode: Int
    let translationRawJson: String
    let seriesCount: Int
    let episode: Int
    let position: Double
    let quality: Int
    let wasPlaying: Bool

    func toUserInfo() -> [AnyHashable: Any] {
        [
            "v": 1,
            "shikimori_id": shikimoriId,
            "title": title,
            "poster_url": posterUrl,
            "translation_id": translationId,
            "translation_name": translationName,
            "translation_type": translationType,
            "translation_first_ep": translationFirstEpisode,
            "translation_last_ep": translationLastEpisode,
            "translation_raw_json": translationRawJson,
            "series_count": seriesCount,
            "episode": episode,
            "position": position,
            "quality": quality,
            "was_playing": wasPlaying,
        ]
    }

    static func from(userInfo: [AnyHashable: Any]) -> WatchHandoffPayload? {
        guard let sid = userInfo["shikimori_id"] as? String, !sid.isEmpty,
              let title = userInfo["title"] as? String, !title.isEmpty,
              let trId = userInfo["translation_id"] as? String, !trId.isEmpty,
              let trRaw = userInfo["translation_raw_json"] as? String, !trRaw.isEmpty else {
            return nil
        }

        let posterUrl = (userInfo["poster_url"] as? String) ?? ""
        let trName = (userInfo["translation_name"] as? String) ?? ""
        let trType = (userInfo["translation_type"] as? String) ?? ""
        let trFirst = (userInfo["translation_first_ep"] as? NSNumber)?.intValue ?? 1
        let trLast = (userInfo["translation_last_ep"] as? NSNumber)?.intValue ?? 1
        let seriesCount = (userInfo["series_count"] as? NSNumber)?.intValue ?? 0
        let episode = (userInfo["episode"] as? NSNumber)?.intValue ?? 1
        let position = max(0.0, (userInfo["position"] as? NSNumber)?.doubleValue ?? 0.0)
        let quality = (userInfo["quality"] as? NSNumber)?.intValue ?? 720
        let wasPlaying = (userInfo["was_playing"] as? NSNumber)?.boolValue ?? true

        return WatchHandoffPayload(
            shikimoriId: sid,
            title: title,
            posterUrl: posterUrl,
            translationId: trId,
            translationName: trName,
            translationType: trType,
            translationFirstEpisode: trFirst,
            translationLastEpisode: trLast,
            translationRawJson: trRaw,
            seriesCount: seriesCount,
            episode: episode,
            position: position,
            quality: quality,
            wasPlaying: wasPlaying
        )
    }

    func makeAnimeItem() -> AnimeItem {
        HandoffManager.makeMinimalAnimeItem(
            shikimoriId: shikimoriId,
            title: title,
            posterUrl: posterUrl.isEmpty ? nil : posterUrl
        )
    }

    func makeTranslationOption() -> TranslationOptionDTO {
        TranslationOptionDTO(
            id: translationId,
            name: translationName,
            type: translationType,
            firstEpisode: translationFirstEpisode,
            lastEpisode: translationLastEpisode,
            rawJson: translationRawJson
        )
    }
}

struct ViewAnimeHandoffPayload: Sendable {
    let shikimoriId: String
    let title: String
    let posterUrl: String

    func toUserInfo() -> [AnyHashable: Any] {
        [
            "v": 1,
            "shikimori_id": shikimoriId,
            "title": title,
            "poster_url": posterUrl,
        ]
    }

    static func from(userInfo: [AnyHashable: Any]) -> ViewAnimeHandoffPayload? {
        guard let sid = userInfo["shikimori_id"] as? String, !sid.isEmpty,
              let title = userInfo["title"] as? String, !title.isEmpty else {
            return nil
        }
        let posterUrl = (userInfo["poster_url"] as? String) ?? ""
        return ViewAnimeHandoffPayload(shikimoriId: sid, title: title, posterUrl: posterUrl)
    }

    func makeAnimeItem() -> AnimeItem {
        HandoffManager.makeMinimalAnimeItem(
            shikimoriId: shikimoriId,
            title: title,
            posterUrl: posterUrl.isEmpty ? nil : posterUrl
        )
    }
}

/// Manages Apple Handoff (`NSUserActivity`) advertising and reception across macOS, iPadOS, and iOS.
/// Uses `OSAllocatedUnfairLock` so `NSUserActivityDelegate` callbacks invoked off the main queue
/// can always fetch the exact live playback timestamp safely under Swift 6 strict concurrency.
final class HandoffManager: NSObject, NSUserActivityDelegate, @unchecked Sendable {
    static let shared = HandoffManager()

    private enum ActiveSnapshot: Sendable {
        case none
        case watch(WatchHandoffPayload)
        case viewAnime(ViewAnimeHandoffPayload)
    }

    private let snapshotLock = OSAllocatedUnfairLock<ActiveSnapshot>(initialState: .none)

    @MainActor private var currentActivity: NSUserActivity?
    @MainActor private var currentType: String?
    @MainActor private var currentTrackKey: String?
    @MainActor var onWatchActivityContinued: (() -> Void)?

    @MainActor private var onIncomingActivity: ((NSUserActivity) -> Void)?
    @MainActor private var pendingIncomingActivity: NSUserActivity?
    @MainActor private var lastHandledFingerprint: String?
    @MainActor private var lastHandledAt: Date = .distantPast

    private override init() {
        super.init()
    }

    // MARK: - Receiving (unified across AppDelegate & SwiftUI .onContinueUserActivity)

    @MainActor
    func registerIncomingHandler(_ handler: @escaping (NSUserActivity) -> Void) {
        self.onIncomingActivity = handler
        if let pending = pendingIncomingActivity {
            pendingIncomingActivity = nil
            handoffLog.notice("Delivering buffered incoming Handoff activity: \(pending.activityType, privacy: .public)")
            handler(pending)
        }
    }

    @MainActor
    @discardableResult
    func handleIncomingActivity(_ activity: NSUserActivity) -> Bool {
        let type = activity.activityType
        guard type == HandoffActivityType.watch || type == HandoffActivityType.viewAnime else {
            return false
        }

        let keys = activity.userInfo?.keys.map { String(describing: $0) }.sorted().joined(separator: ",") ?? "nil"
        let sid = (activity.userInfo?["shikimori_id"] as? String) ?? ""
        let ep = (activity.userInfo?["episode"] as? NSNumber)?.intValue ?? -1
        let pos = (activity.userInfo?["position"] as? NSNumber)?.doubleValue ?? -1
        let fingerprint = "\(type)|\(sid)|\(ep)|\(Int(pos))"

        // Deduplicate if both NSApplicationDelegate and SwiftUI .onContinueUserActivity deliver the same click.
        let now = Date()
        if lastHandledFingerprint == fingerprint && now.timeIntervalSince(lastHandledAt) < 1.5 {
            handoffLog.notice("Skipping duplicate Handoff delivery: \(fingerprint, privacy: .public)")
            return true
        }
        lastHandledFingerprint = fingerprint
        lastHandledAt = now

        handoffLog.notice(
            "Received Handoff activity type=\(type, privacy: .public) sid=\(sid, privacy: .public) ep=\(ep) pos=\(pos, format: .fixed(precision: 1)) keys=[\(keys, privacy: .public)]"
        )

        if let handler = onIncomingActivity {
            handler(activity)
        } else {
            pendingIncomingActivity = activity
        }
        return true
    }

    // MARK: - Advertising

    @MainActor
    func advertiseWatching(_ payload: WatchHandoffPayload) {
        snapshotLock.withLock { $0 = .watch(payload) }

        let trackKey = "\(payload.shikimoriId)|\(payload.translationId)|\(payload.episode)"
        let epLabel = payload.episode == 0 ? "Фильм" : "Серия \(payload.episode)"
        let activityTitle = "\(payload.title) — \(epLabel)"

        if currentType == HandoffActivityType.watch,
           let activity = currentActivity {
            if currentTrackKey != trackKey {
                currentTrackKey = trackKey
                activity.title = activityTitle
                activity.userInfo = payload.toUserInfo()
            }
            activity.needsSave = true
            return
        }

        invalidateCurrentActivityOnly()

        let activity = NSUserActivity(activityType: HandoffActivityType.watch)
        activity.title = activityTitle
        activity.isEligibleForHandoff = true
        activity.isEligibleForSearch = false
        activity.isEligibleForPublicIndexing = false
        activity.requiredUserInfoKeys = [
            "v", "shikimori_id", "title", "poster_url",
            "translation_id", "translation_name", "translation_type",
            "translation_first_ep", "translation_last_ep", "translation_raw_json",
            "series_count", "episode", "position", "quality", "was_playing",
        ]
        activity.userInfo = payload.toUserInfo()
        activity.delegate = self
        attachToActiveWindowIfMacOS(activity)
        activity.becomeCurrent()

        currentActivity = activity
        currentType = HandoffActivityType.watch
        currentTrackKey = trackKey
        handoffLog.notice("Advertising watch Handoff: \(activityTitle, privacy: .public) pos=\(payload.position, format: .fixed(precision: 1))")
    }

    @MainActor
    func updateWatchingSnapshot(_ payload: WatchHandoffPayload, markNeedsSave: Bool) {
        snapshotLock.withLock { $0 = .watch(payload) }
        if markNeedsSave, currentType == HandoffActivityType.watch {
            currentActivity?.needsSave = true
        }
    }

    @MainActor
    func advertiseViewingAnime(item: AnimeItem) {
        guard let sid = item.shikimoriId, !sid.isEmpty else { return }
        let payload = ViewAnimeHandoffPayload(
            shikimoriId: sid,
            title: item.title,
            posterUrl: item.posterUrl ?? ""
        )
        snapshotLock.withLock { $0 = .viewAnime(payload) }

        if currentType == HandoffActivityType.viewAnime,
           currentTrackKey == sid,
           let activity = currentActivity {
            activity.needsSave = true
            return
        }

        invalidateCurrentActivityOnly()

        let activity = NSUserActivity(activityType: HandoffActivityType.viewAnime)
        activity.title = item.title
        activity.isEligibleForHandoff = true
        activity.isEligibleForSearch = false
        activity.isEligibleForPublicIndexing = false
        activity.requiredUserInfoKeys = ["v", "shikimori_id", "title", "poster_url"]
        activity.userInfo = payload.toUserInfo()
        activity.delegate = self
        attachToActiveWindowIfMacOS(activity)
        activity.becomeCurrent()

        currentActivity = activity
        currentType = HandoffActivityType.viewAnime
        currentTrackKey = sid
        handoffLog.notice("Advertising viewAnime Handoff: \(item.title, privacy: .public) (sid=\(sid, privacy: .public))")
    }

    @MainActor
    func invalidate() {
        snapshotLock.withLock { $0 = .none }
        invalidateCurrentActivityOnly()
    }

    @MainActor
    private func invalidateCurrentActivityOnly() {
        attachToActiveWindowIfMacOS(nil)
        if let activity = currentActivity {
            activity.delegate = nil
            activity.invalidate()
        }
        currentActivity = nil
        currentType = nil
        currentTrackKey = nil
    }

    @MainActor
    private func attachToActiveWindowIfMacOS(_ activity: NSUserActivity?) {
        #if os(macOS)
        if let win = NSApp?.keyWindow ?? NSApp?.mainWindow ?? NSApp?.windows.first(where: { $0.isVisible }) {
            win.contentViewController?.userActivity = activity
            win.contentView?.userActivity = activity
        }
        #endif
    }

    // MARK: - NSUserActivityDelegate (invoked on arbitrary system threads)

    func userActivityWillSave(_ userActivity: NSUserActivity) {
        let snap = snapshotLock.withLock { $0 }
        switch snap {
        case .watch(let payload) where userActivity.activityType == HandoffActivityType.watch:
            userActivity.addUserInfoEntries(from: payload.toUserInfo())
            handoffLog.notice("userActivityWillSave(watch): sid=\(payload.shikimoriId, privacy: .public) ep=\(payload.episode) pos=\(payload.position, format: .fixed(precision: 1))")
        case .viewAnime(let payload) where userActivity.activityType == HandoffActivityType.viewAnime:
            userActivity.addUserInfoEntries(from: payload.toUserInfo())
            handoffLog.notice("userActivityWillSave(viewAnime): sid=\(payload.shikimoriId, privacy: .public)")
        default:
            break
        }
    }

    func userActivityWasContinued(_ userActivity: NSUserActivity) {
        handoffLog.notice("userActivityWasContinued: \(userActivity.activityType, privacy: .public)")
        guard userActivity.activityType == HandoffActivityType.watch else { return }
        Task { @MainActor [weak self] in
            self?.onWatchActivityContinued?()
        }
    }

    // MARK: - Helpers

    static func makeMinimalAnimeItem(shikimoriId: String, title: String, posterUrl: String?) -> AnimeItem {
        var rawDict: [String: Any] = [
            "shikimori_id": shikimoriId,
            "title": title,
        ]
        if let posterUrl, !posterUrl.isEmpty {
            rawDict["material_data"] = ["poster_url": posterUrl]
        }
        let rawJson: String
        if let data = try? JSONSerialization.data(withJSONObject: rawDict, options: []),
           let str = String(data: data, encoding: .utf8) {
            rawJson = str
        } else {
            rawJson = "{\"shikimori_id\":\"\(shikimoriId)\"}"
        }

        return AnimeItem(
            id: shikimoriId,
            shikimoriId: shikimoriId,
            title: title,
            titleOrig: nil,
            year: nil,
            typeLabel: "",
            posterUrl: posterUrl,
            isFullyWatched: false,
            watchStatus: "Не начато",
            rawItemJson: rawJson
        )
    }
}
