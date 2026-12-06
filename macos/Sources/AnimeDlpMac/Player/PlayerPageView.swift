import AppKit
import SwiftUI

/// Lightweight NavigationStack destination that manages window toolbar visibility, title, keyboard shortcuts, and lifecycle.
struct PlayerRouteView: View {
    @ObservedObject var session: PlayerSession
    @EnvironmentObject var appState: AppState

    var body: some View {
        Color.black
            .ignoresSafeArea()
            .navigationTitle(session.currentItem?.title ?? "Плеер")
            .toolbar(session.isWindowFullscreen ? .hidden : .visible, for: .windowToolbar)
            .onDisappear {
                session.exitFullscreenIfNeeded()
                session.handlePageDisappeared()
            }
    }
}

/// Interactive Liquid Glass overlays rendered directly above NativeAVPlayerView without blocking AVPlayerView's native floating bar.
struct PlayerOverlayView: View {
    @ObservedObject var session: PlayerSession
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var themeManager: ThemeManager

    @State private var showTopOverlay: Bool = true
    @State private var hideTimerTask: Task<Void, Never>?
    @State private var keyMonitor: Any?
    @State private var mouseMonitor: Any?

    var body: some View {
        ZStack {
            // Loading / Buffering indicator (centered, non-hit-testing)
            if session.isLoading {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                    if !session.loadingText.isEmpty {
                        Text(session.loadingText)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.white)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
                .glassEffect(.regular.tint(.black.opacity(0.35)), in: .rect(cornerRadius: 18))
                .allowsHitTesting(false)
            }

            // Error panel + Retry button
            if let err = session.errorMessage {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.octagon.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.red)
                    Text(err)
                        .font(.body)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 440)
                    Button {
                        session.retryCurrent()
                    } label: {
                        Label("Повторить", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(SuggestedPillButtonStyle())
                }
                .padding(24)
                .glassEffect(.regular.tint(.black.opacity(0.45)), in: .rect(cornerRadius: 20))
            }

            // Floating Top Liquid Glass Bar (Episode switcher + Quality selector)
            VStack {
                if showTopOverlay || !session.isPlaying || session.errorMessage != nil {
                    topOverlayBar
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                Spacer()
            }
            .padding(.top, 14)
            .padding(.horizontal, 18)

            // Floating "Пропустить заставку" button (OP/ED timecodes from Kodik)
            if session.activeSkipEnd != nil {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Button {
                            session.skipOpeningOrEnding()
                        } label: {
                            HStack(spacing: 6) {
                                Text("Пропустить заставку")
                                Image(systemName: "forward.end.fill")
                            }
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.tint(themeManager.colors.accent.opacity(0.55)).interactive(), in: .capsule)
                        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                    }
                    .padding(.trailing, 24)
                    .padding(.bottom, 96)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
        .onAppear {
            revealOverlayTemporarily()
            installMonitors()
        }
        .onDisappear {
            removeMonitors()
            hideTimerTask?.cancel()
        }
        .onChange(of: session.isPlaying) { _, _ in
            revealOverlayTemporarily()
        }
    }

    private var topOverlayBar: some View {
        HStack(spacing: 12) {
            if session.isWindowFullscreen {
                Button {
                    session.exitFullscreenIfNeeded()
                } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help("Выйти из полноэкранного режима (F, Esc)")
            }

            if session.currentEpisode != 0 {
                Button {
                    session.goPreviousEpisode()
                } label: {
                    Image(systemName: "backward.end.fill")
                        .foregroundStyle(.white.opacity(session.canGoPrevious ? 1.0 : 0.35))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .disabled(!session.canGoPrevious)
                .help("Предыдущая серия (P)")
            }

            Text(session.episodeHeaderSubtitle)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)

            if session.currentEpisode != 0 {
                Button {
                    session.goNextEpisode()
                } label: {
                    Image(systemName: "forward.end.fill")
                        .foregroundStyle(.white.opacity(session.canGoNext ? 1.0 : 0.35))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .disabled(!session.canGoNext)
                .help("Следующая серия (N)")
            }

            Divider()
                .frame(height: 16)
                .overlay(Color.white.opacity(0.25))

            Menu {
                ForEach(session.availableQualities, id: \.self) { q in
                    Button {
                        session.selectQuality(q)
                    } label: {
                        HStack {
                            Text("\(q)p")
                            if q == session.activeQuality {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles.tv")
                    Text("\(session.activeQuality)p")
                        .font(.callout.weight(.semibold).monospacedDigit())
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(session.availableQualities.count <= 1)
            .help("Разрешение видео")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .glassEffect(.regular.tint(.black.opacity(0.38)).interactive(), in: .capsule)
        .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
    }

    private func revealOverlayTemporarily() {
        withAnimation(.easeOut(duration: 0.18)) {
            showTopOverlay = true
        }
        hideTimerTask?.cancel()
        hideTimerTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            if session.isPlaying && session.errorMessage == nil && !session.isLoading {
                withAnimation(.easeInOut(duration: 0.25)) {
                    showTopOverlay = false
                }
            }
        }
    }

    private func installMonitors() {
        removeMonitors()

        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown]) { event in
            Task { @MainActor in
                revealOverlayTemporarily()
            }
            return event
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if mods.contains(.command) || mods.contains(.control) || mods.contains(.option) {
                return event
            }
            if let responder = event.window?.firstResponder, responder is NSTextView {
                return event
            }

            let keyCode = event.keyCode
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

            var handled = true
            switch keyCode {
            case 49: // Space
                session.togglePlayPause()
            case 123: // Left Arrow
                session.seekRelative(-10)
            case 124: // Right Arrow
                session.seekRelative(10)
            case 126: // Up Arrow
                session.adjustVolume(0.05)
            case 125: // Down Arrow
                session.adjustVolume(-0.05)
            case 53: // Escape
                if session.isWindowFullscreen {
                    session.exitFullscreenIfNeeded()
                } else {
                    handled = false
                }
            default:
                switch chars {
                case "k":
                    session.togglePlayPause()
                case "f":
                    session.toggleFullscreen()
                case "m":
                    session.toggleMute()
                case "n":
                    session.goNextEpisode()
                case "p":
                    session.goPreviousEpisode()
                default:
                    handled = false
                }
            }

            if handled {
                revealOverlayTemporarily()
                return nil
            }
            return event
        }
    }

    private func removeMonitors() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
            self.mouseMonitor = nil
        }
    }
}
