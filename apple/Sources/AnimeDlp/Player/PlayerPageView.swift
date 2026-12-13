#if os(macOS)
import AppKit
#endif
import SwiftUI

/// NavigationStack destination managing window toolbar, keyboard shortcuts, and lifecycle.
struct PlayerRouteView: View {
    @ObservedObject var session: PlayerSession
    @EnvironmentObject var appState: AppState

    #if os(macOS)
    @State private var keyMonitor: Any?
    #endif

    var body: some View {
        Color.black
            .ignoresSafeArea()
            .navigationTitle(session.currentItem?.title ?? "Плеер")
            #if os(macOS)
            .navigationSubtitle(session.episodeHeaderSubtitle)
            .toolbar(session.isWindowFullscreen ? .hidden : .visible, for: .windowToolbar)
            #else
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .onAppear {
                #if os(macOS)
                installKeyMonitor()
                #endif
            }
            .onDisappear {
                #if os(macOS)
                removeKeyMonitor()
                session.exitFullscreenIfNeeded()
                #endif
                session.handlePageDisappeared()
            }
    }

    #if os(macOS)
    private func installKeyMonitor() {
        removeKeyMonitor()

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

            return handled ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }
    #endif
}

/// Compact centered card for loading spinner or playback error + retry button.
struct PlayerStatusCardView: View {
    @ObservedObject var session: PlayerSession
    @EnvironmentObject var themeManager: ThemeManager

    var body: some View {
        if let err = session.errorMessage {
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.octagon.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.red)
                Text(err)
                    .font(.body)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
                Button {
                    session.retryCurrent()
                } label: {
                    Label("Повторить", systemImage: "arrow.clockwise")
                }
                .buttonStyle(SuggestedPillButtonStyle())
            }
            .padding(24)
            .glassEffect(.regular.tint(.black.opacity(0.45)), in: .rect(cornerRadius: 20))
            .fixedSize()
        } else if session.isLoading {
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
            .fixedSize()
        }
    }
}

/// Compact clickable Liquid Glass pill button to skip opening/ending segments.
struct SkipOpeningButtonView: View {
    @ObservedObject var session: PlayerSession
    @EnvironmentObject var themeManager: ThemeManager

    var body: some View {
        Button {
            session.skipOpeningOrEnding()
        } label: {
            HStack(spacing: 8) {
                Text("Пропустить заставку")
                Image(systemName: "forward.end.fill")
            }
            .font(.callout.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(themeManager.colors.accent.opacity(0.55)).interactive(), in: .capsule)
        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
        .fixedSize()
    }
}
