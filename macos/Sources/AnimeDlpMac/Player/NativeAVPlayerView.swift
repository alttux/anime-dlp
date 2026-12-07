import AppKit
import AVKit
import SwiftUI

final class PassthroughHostingView<Content: View>: NSHostingView<Content> {
    weak var session: PlayerSession?

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, bounds.contains(point), let session else { return nil }
        let yFromTop = isFlipped ? point.y : (bounds.height - point.y)

        // 1. Error retry card in center
        if session.errorMessage != nil {
            if abs(point.x - bounds.midX) < 250 && abs(yFromTop - bounds.midY) < 130 {
                return super.hitTest(point)
            }
        }

        // 2. Top Liquid Glass episode/quality pill
        if yFromTop >= 0 && yFromTop <= 68 && abs(point.x - bounds.midX) < 340 {
            return super.hitTest(point)
        }

        // 3. Bottom-right "Пропустить заставку" button
        if session.activeSkipEnd != nil {
            if point.x >= bounds.width - 280
                && yFromTop >= bounds.height - 156
                && yFromTop <= bounds.height - 82 {
                return super.hitTest(point)
            }
        }

        // Pass all other mouse events straight through to AVPlayerView & its native controls!
        return nil
    }
}

final class InteractiveAVPlayerView: AVPlayerView {
    weak var session: PlayerSession?
    var overlayHostingView: NSView?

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
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var themeManager: ThemeManager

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

        let overlayRoot = PlayerOverlayView(session: session)
            .environmentObject(appState)
            .environmentObject(themeManager)
        let hostingView = PassthroughHostingView(rootView: overlayRoot)
        hostingView.session = session
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        hostingView.layer?.backgroundColor = .clear
        playerView.addSubview(hostingView)
        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: playerView.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: playerView.trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: playerView.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: playerView.bottomAnchor),
        ])
        playerView.overlayHostingView = hostingView

        session.playerViewRef = playerView
        context.coordinator.observeWindowFullscreen(for: playerView)
        return playerView
    }

    func updateNSView(_ nsView: InteractiveAVPlayerView, context: Context) {
        nsView.session = session
        if nsView.player !== session.player {
            nsView.player = session.player
        }
        nsView.overlayHostingView?.isHidden = !appState.isOnPlayerPage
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
