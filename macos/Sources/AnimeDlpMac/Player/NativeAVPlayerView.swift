import AppKit
import AVKit
import SwiftUI

final class InteractiveAVPlayerView: AVPlayerView {
    weak var session: PlayerSession?

    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            Task { @MainActor [weak self] in
                self?.session?.toggleFullscreen()
            }
            return
        }
        super.mouseDown(with: event)
    }
}

struct NativeAVPlayerView: NSViewRepresentable {
    @ObservedObject var session: PlayerSession

    func makeCoordinator() -> Coordinator {
        Coordinator(session: session)
    }

    func makeNSView(context: Context) -> InteractiveAVPlayerView {
        let playerView = InteractiveAVPlayerView()
        playerView.session = session
        playerView.player = session.player
        playerView.controlsStyle = .floating
        playerView.allowsPictureInPicturePlayback = true
        playerView.showsFullScreenToggleButton = true
        playerView.updatesNowPlayingInfoCenter = true
        playerView.videoGravity = .resizeAspect
        playerView.pictureInPictureDelegate = context.coordinator
        playerView.delegate = context.coordinator
        playerView.actionPopUpButtonMenu = session.buildActionMenu()
        session.playerViewRef = playerView
        context.coordinator.observeWindowFullscreen(for: playerView)
        return playerView
    }

    func updateNSView(_ nsView: InteractiveAVPlayerView, context: Context) {
        nsView.session = session
        if nsView.player !== session.player {
            nsView.player = session.player
        }
        nsView.actionPopUpButtonMenu = session.buildActionMenu()
        session.playerViewRef = nsView
    }

    @MainActor
    final class Coordinator: NSObject, AVPlayerViewPictureInPictureDelegate, AVPlayerViewDelegate {
        let session: PlayerSession
        private var isRestoringUI = false
        private var enterFSObserver: NSObjectProtocol?
        private var exitFSObserver: NSObjectProtocol?

        init(session: PlayerSession) {
            self.session = session
        }

        deinit {
            if let enterFSObserver { NotificationCenter.default.removeObserver(enterFSObserver) }
            if let exitFSObserver { NotificationCenter.default.removeObserver(exitFSObserver) }
        }

        func observeWindowFullscreen(for view: NSView) {
            enterFSObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didEnterFullScreenNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.session.isWindowFullscreen = true
                }
            }
            exitFSObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didExitFullScreenNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.session.isWindowFullscreen = false
                }
            }
        }

        // MARK: - AVPlayerViewPictureInPictureDelegate

        nonisolated func playerViewShouldAutomaticallyDismissAtPicture(
            inPictureStart playerView: AVPlayerView
        ) -> Bool {
            // Keep main window open so user can navigate catalog/favorites while PiP floats!
            false
        }

        nonisolated func playerViewDidStartPicture(inPicture playerView: AVPlayerView) {
            Task { @MainActor in
                self.isRestoringUI = false
                self.session.isPiPActive = true
            }
        }

        nonisolated func playerView(
            _ playerView: AVPlayerView,
            restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
        ) {
            Task { @MainActor in
                self.isRestoringUI = true
                self.session.restorePlayerPageFromPiP()
                completionHandler(true)
            }
        }

        nonisolated func playerViewDidStopPicture(inPicture playerView: AVPlayerView) {
            Task { @MainActor in
                let wasRestoring = self.isRestoringUI
                self.isRestoringUI = false
                self.session.isPiPActive = false
                if !wasRestoring, self.session.appState?.isOnPlayerPage != true {
                    self.session.stopAndCleanup()
                }
            }
        }

        // MARK: - AVPlayerViewDelegate

        nonisolated func playerViewWillEnterFullScreen(_ playerView: AVPlayerView) {
            Task { @MainActor in
                self.session.isWindowFullscreen = true
            }
        }

        nonisolated func playerViewDidExitFullScreen(_ playerView: AVPlayerView) {
            Task { @MainActor in
                self.session.isWindowFullscreen = false
            }
        }
    }
}
