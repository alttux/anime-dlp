import AVFoundation
import AVKit
import Foundation
import MediaPlayer

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Manages Control Center / Lock Screen Now Playing metadata (anime title, episode subtitle,
/// poster artwork, elapsed/duration, playback state) and remote transport commands
/// across both macOS and iOS/iPadOS.
@MainActor
final class NowPlayingManager {
    private weak var session: PlayerSession?
    private var commandsInstalled = false

    private var currentTitle: String = ""
    private var currentSubtitle: String = ""
    private var currentPosterUrl: String?
    private var currentArtworkImage: PlatformImage?
    private var currentArtwork: MPMediaItemArtwork?
    private var artworkTask: Task<Void, Never>?

    private var currentDuration: Double = 0.0
    private var currentElapsed: Double = 0.0
    private var currentIsPlaying: Bool = false
    private var currentRate: Float = 0.0

    func attach(to session: PlayerSession) {
        self.session = session
        installRemoteCommandsIfNeeded()
    }

    func updateTrack(
        title: String,
        subtitle: String,
        posterUrl: String?,
        duration: Double,
        elapsed: Double,
        isPlaying: Bool,
        rate: Float,
        canGoNext: Bool,
        canGoPrevious: Bool
    ) {
        currentTitle = title
        currentSubtitle = subtitle
        currentDuration = duration
        currentElapsed = elapsed
        currentIsPlaying = isPlaying
        currentRate = rate

        setRemoteCommandsEnabled(true, canGoNext: canGoNext, canGoPrevious: canGoPrevious)

        if posterUrl != currentPosterUrl {
            currentPosterUrl = posterUrl
            currentArtworkImage = nil
            currentArtwork = nil
            artworkTask?.cancel()

            if let posterUrl, !posterUrl.isEmpty {
                if let cached = PythonBridge.shared.imageMemoryCache.object(forKey: posterUrl as NSString) {
                    setArtwork(image: cached)
                } else {
                    artworkTask = Task { [weak self] in
                        let fetched = await PythonBridge.shared.fetchImage(url: posterUrl)
                        guard !Task.isCancelled, let self, self.currentPosterUrl == posterUrl else { return }
                        if let fetched {
                            self.setArtwork(image: fetched)
                            self.publishNowPlayingInfo()
                            if let item = self.session?.player.currentItem {
                                self.applyExternalMetadata(to: item)
                            }
                        }
                    }
                }
            }
        }

        publishNowPlayingInfo()
        if let item = session?.player.currentItem {
            applyExternalMetadata(to: item)
        }
    }

    func updatePlaybackState(
        duration: Double,
        elapsed: Double,
        isPlaying: Bool,
        rate: Float,
        canGoNext: Bool,
        canGoPrevious: Bool
    ) {
        guard !currentTitle.isEmpty else { return }
        currentDuration = duration
        currentElapsed = elapsed
        currentIsPlaying = isPlaying
        currentRate = rate

        setRemoteCommandsEnabled(true, canGoNext: canGoNext, canGoPrevious: canGoPrevious)
        publishNowPlayingInfo()
    }

    func applyExternalMetadata(to playerItem: AVPlayerItem) {
        #if os(iOS)
        var items: [AVMetadataItem] = []

        if !currentTitle.isEmpty {
            let titleItem = AVMutableMetadataItem()
            titleItem.identifier = .commonIdentifierTitle
            titleItem.value = currentTitle as NSString
            titleItem.extendedLanguageTag = "und"
            items.append(titleItem)
        }

        if !currentSubtitle.isEmpty {
            let subtitleItem = AVMutableMetadataItem()
            subtitleItem.identifier = .commonIdentifierArtist
            subtitleItem.value = currentSubtitle as NSString
            subtitleItem.extendedLanguageTag = "und"
            items.append(subtitleItem)
        }

        if let img = currentArtworkImage, let imgData = Self.jpegData(from: img) {
            let artItem = AVMutableMetadataItem()
            artItem.identifier = .commonIdentifierArtwork
            artItem.dataType = kCMMetadataBaseDataType_JPEG as String
            artItem.value = imgData as NSData
            items.append(artItem)
        }

        playerItem.externalMetadata = items
        #endif
    }

    func clear() {
        artworkTask?.cancel()
        artworkTask = nil
        currentTitle = ""
        currentSubtitle = ""
        currentPosterUrl = nil
        currentArtworkImage = nil
        currentArtwork = nil
        currentDuration = 0.0
        currentElapsed = 0.0
        currentIsPlaying = false
        currentRate = 0.0

        setRemoteCommandsEnabled(false, canGoNext: false, canGoPrevious: false)
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = nil
        center.playbackState = .stopped
    }

    // MARK: - Private

    private func setArtwork(image: PlatformImage) {
        currentArtworkImage = image
        currentArtwork = Self.makeArtwork(image: image)
    }

    /// Must be `nonisolated` so the closure does NOT inherit `@MainActor` isolation:
    /// MediaPlayer invokes the `requestHandler` on its internal background serial queue.
    private nonisolated static func makeArtwork(image: PlatformImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in
            image
        }
    }

    private func publishNowPlayingInfo() {
        guard !currentTitle.isEmpty else { return }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: currentTitle,
            MPMediaItemPropertyArtist: currentSubtitle,
            MPMediaItemPropertyAlbumTitle: "Anime DLP",
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: max(0.0, currentElapsed),
            MPNowPlayingInfoPropertyPlaybackRate: currentIsPlaying ? Double(max(currentRate, 1.0)) : 0.0,
        ]

        if currentDuration.isFinite && currentDuration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = currentDuration
        }

        if let artwork = currentArtwork {
            info[MPMediaItemPropertyArtwork] = artwork
        }

        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = info
        center.playbackState = currentIsPlaying ? .playing : .paused
    }

    private func installRemoteCommandsIfNeeded() {
        guard !commandsInstalled else { return }
        commandsInstalled = true
        Self.registerRemoteCommands(for: self)
        setRemoteCommandsEnabled(false, canGoNext: false, canGoPrevious: false)
    }

    /// Must be `nonisolated` so `MPRemoteCommandCenter` target closures do NOT inherit
    /// `@MainActor` isolation (MediaRemote can invoke command handlers off the main queue).
    private nonisolated static func registerRemoteCommands(for manager: NowPlayingManager) {
        let cc = MPRemoteCommandCenter.shared()

        cc.playCommand.addTarget { [weak manager] _ in
            Task { @MainActor [weak manager] in
                guard let session = manager?.session, session.hasActiveSession else { return }
                if !session.isPlaying {
                    session.togglePlayPause()
                }
            }
            return .success
        }

        cc.pauseCommand.addTarget { [weak manager] _ in
            Task { @MainActor [weak manager] in
                guard let session = manager?.session, session.hasActiveSession else { return }
                if session.isPlaying {
                    session.togglePlayPause()
                }
            }
            return .success
        }

        cc.togglePlayPauseCommand.addTarget { [weak manager] _ in
            Task { @MainActor [weak manager] in
                guard let session = manager?.session, session.hasActiveSession else { return }
                session.togglePlayPause()
            }
            return .success
        }

        cc.changePlaybackPositionCommand.addTarget { [weak manager] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let target = posEvent.positionTime
            Task { @MainActor [weak manager] in
                guard let session = manager?.session, session.hasActiveSession else { return }
                session.seek(to: target)
            }
            return .success
        }

        cc.nextTrackCommand.addTarget { [weak manager] _ in
            Task { @MainActor [weak manager] in
                guard let session = manager?.session, session.canGoNext else { return }
                session.goNextEpisode()
            }
            return .success
        }

        cc.previousTrackCommand.addTarget { [weak manager] _ in
            Task { @MainActor [weak manager] in
                guard let session = manager?.session, session.canGoPrevious else { return }
                session.goPreviousEpisode()
            }
            return .success
        }

        cc.skipForwardCommand.preferredIntervals = [10]
        cc.skipForwardCommand.addTarget { [weak manager] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 10
            Task { @MainActor [weak manager] in
                guard let session = manager?.session, session.hasActiveSession else { return }
                session.seekRelative(interval)
            }
            return .success
        }

        cc.skipBackwardCommand.preferredIntervals = [10]
        cc.skipBackwardCommand.addTarget { [weak manager] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 10
            Task { @MainActor [weak manager] in
                guard let session = manager?.session, session.hasActiveSession else { return }
                session.seekRelative(-interval)
            }
            return .success
        }
    }

    private func setRemoteCommandsEnabled(_ enabled: Bool, canGoNext: Bool, canGoPrevious: Bool) {
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.isEnabled = enabled
        cc.pauseCommand.isEnabled = enabled
        cc.togglePlayPauseCommand.isEnabled = enabled
        cc.changePlaybackPositionCommand.isEnabled = enabled
        cc.skipForwardCommand.isEnabled = enabled
        cc.skipBackwardCommand.isEnabled = enabled
        cc.nextTrackCommand.isEnabled = enabled && canGoNext
        cc.previousTrackCommand.isEnabled = enabled && canGoPrevious
    }

    private static func jpegData(from image: PlatformImage) -> Data? {
        #if os(macOS)
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85])
        #else
        return image.jpegData(compressionQuality: 0.85)
        #endif
    }
}
