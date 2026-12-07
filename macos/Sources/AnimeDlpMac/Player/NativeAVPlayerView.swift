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

/// Container NSView keeping AVPlayerView's internal subview hierarchy 100% untouched
/// while positioning compact, native NSHostingViews strictly over their own bounds
/// (centered status/error card + bottom-right "Пропустить заставку" button).
final class PlayerContainerNSView: NSView {
    let playerView: InteractiveAVPlayerView
    let statusHostingView: NSView
    let skipHostingView: NSView

    init(
        playerView: InteractiveAVPlayerView,
        statusHostingView: NSView,
        skipHostingView: NSView
    ) {
        self.playerView = playerView
        self.statusHostingView = statusHostingView
        self.skipHostingView = skipHostingView
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor

        playerView.translatesAutoresizingMaskIntoConstraints = true
        playerView.autoresizingMask = [.width, .height]
        addSubview(playerView)

        statusHostingView.translatesAutoresizingMaskIntoConstraints = true
        addSubview(statusHostingView, positioned: .above, relativeTo: playerView)

        skipHostingView.translatesAutoresizingMaskIntoConstraints = true
        addSubview(skipHostingView, positioned: .above, relativeTo: statusHostingView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        if playerView.superview === self && playerView.frame != bounds {
            playerView.frame = bounds
        }
        layoutStatusOverlay(in: self)
        if skipHostingView.superview === self {
            Self.layoutSkipOverlay(skipHostingView, in: self)
        }
    }

    func layoutStatusOverlay(in parent: NSView) {
        guard !statusHostingView.isHidden else { return }
        let size = statusHostingView.fittingSize
        let w = max(size.width, 180)
        let h = max(size.height, 90)
        let rect = NSRect(
            x: round((parent.bounds.width - w) / 2.0),
            y: round((parent.bounds.height - h) / 2.0),
            width: ceil(w),
            height: ceil(h)
        )
        if statusHostingView.frame != rect {
            statusHostingView.frame = rect
        }
    }

    static func layoutSkipOverlay(_ skipView: NSView, in parent: NSView) {
        let size = skipView.fittingSize
        let w = max(ceil(size.width), 220)
        let h = max(ceil(size.height), 44)
        // parent is standard unflipped NSView (y=0 at bottom); y=96 places pill cleanly above AVPlayerView floating bar
        let yPos: CGFloat = parent.isFlipped ? max(0, parent.bounds.height - h - 96) : 96
        let rect = NSRect(
            x: max(16, parent.bounds.width - w - 24),
            y: yPos,
            width: w,
            height: h
        )
        if skipView.frame != rect {
            skipView.frame = rect
        }
    }
}

struct NativeAVPlayerView: NSViewRepresentable {
    @ObservedObject var session: PlayerSession
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var themeManager: ThemeManager

    func makeCoordinator() -> Coordinator {
        Coordinator(session: session)
    }

    func makeNSView(context: Context) -> PlayerContainerNSView {
        let playerView = InteractiveAVPlayerView(frame: .zero)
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

        let statusRoot = PlayerStatusCardView(session: session)
            .environmentObject(themeManager)
        let statusView = NSHostingView(rootView: statusRoot)
        statusView.sizingOptions = [.intrinsicContentSize]

        let skipRoot = SkipOpeningButtonView(session: session)
            .environmentObject(themeManager)
        let skipView = NSHostingView(rootView: skipRoot)
        skipView.sizingOptions = [.intrinsicContentSize]

        let container = PlayerContainerNSView(
            playerView: playerView,
            statusHostingView: statusView,
            skipHostingView: skipView
        )

        context.coordinator.containerView = container
        session.playerViewRef = playerView
        session.skipButtonViewRef = skipView
        context.coordinator.observeWindowFullscreen(for: playerView)
        return container
    }

    func updateNSView(_ nsView: PlayerContainerNSView, context: Context) {
        let playerView = nsView.playerView
        playerView.session = session
        if playerView.player !== session.player {
            playerView.player = session.player
        }

        let showOverlays = appState.isOnPlayerPage || session.isWindowFullscreen
        let shouldShowStatus = showOverlays && (session.isLoading || session.errorMessage != nil)
        let shouldShowSkip = showOverlays && (session.activeSkipEnd != nil)

        nsView.statusHostingView.isHidden = !shouldShowStatus
        nsView.skipHostingView.isHidden = !shouldShowSkip

        playerView.actionPopUpButtonMenu = session.buildActionMenu()
        session.playerViewRef = playerView
        session.skipButtonViewRef = nsView.skipHostingView

        if let skipParent = nsView.skipHostingView.superview, skipParent !== nsView {
            PlayerContainerNSView.layoutSkipOverlay(nsView.skipHostingView, in: skipParent)
        } else {
            nsView.needsLayout = true
            nsView.layoutSubtreeIfNeeded()
        }
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: PlayerContainerNSView,
        context: Context
    ) -> CGSize? {
        guard let w = proposal.width, let h = proposal.height,
              w.isFinite, h.isFinite else {
            return nil
        }
        return CGSize(width: w, height: h)
    }

    @MainActor
    final class Coordinator: NSObject, AVPlayerViewPictureInPictureDelegate, AVPlayerViewDelegate {
        let session: PlayerSession
        weak var containerView: PlayerContainerNSView?
        private var isRestoringUI = false
        private var enterFSObserver: NSObjectProtocol?
        private var exitFSObserver: NSObjectProtocol?
        private var fsFrameObserver: NSObjectProtocol?

        init(session: PlayerSession) {
            self.session = session
        }

        deinit {
            if let enterFSObserver { NotificationCenter.default.removeObserver(enterFSObserver) }
            if let exitFSObserver { NotificationCenter.default.removeObserver(exitFSObserver) }
            if let fsFrameObserver { NotificationCenter.default.removeObserver(fsFrameObserver) }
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

        // MARK: - AVPlayerViewDelegate (re-parents skip button if AVPlayerView uses its own fullscreen window)

        nonisolated func playerViewWillEnterFullScreen(_ playerView: AVPlayerView) {
            Task { @MainActor in
                self.session.isWindowFullscreen = true
            }
        }

        nonisolated func playerViewDidEnterFullScreen(_ playerView: AVPlayerView) {
            Task { @MainActor in
                self.session.isWindowFullscreen = true
                guard let container = self.containerView,
                      let fsSuper = playerView.superview,
                      fsSuper !== container else { return }
                let skipView = container.skipHostingView
                skipView.removeFromSuperview()
                fsSuper.addSubview(skipView, positioned: .above, relativeTo: playerView)
                skipView.autoresizingMask = [.minXMargin, .maxYMargin]
                PlayerContainerNSView.layoutSkipOverlay(skipView, in: fsSuper)
            }
        }

        nonisolated func playerViewDidExitFullScreen(_ playerView: AVPlayerView) {
            Task { @MainActor in
                self.session.isWindowFullscreen = false
                guard let container = self.containerView else { return }
                let skipView = container.skipHostingView
                if skipView.superview !== container {
                    skipView.removeFromSuperview()
                    skipView.autoresizingMask = []
                    container.addSubview(skipView, positioned: .above, relativeTo: container.statusHostingView)
                    container.needsLayout = true
                }
            }
        }
    }
}
