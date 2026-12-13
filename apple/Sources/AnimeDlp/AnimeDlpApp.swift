#if os(macOS)
import AppKit
#else
import AVFoundation
import UIKit
#endif
import SwiftUI

#if os(macOS)
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func application(
        _ application: NSApplication,
        willContinueUserActivityWithType userActivityType: String
    ) -> Bool {
        userActivityType == HandoffActivityType.watch || userActivityType == HandoffActivityType.viewAnime
    }

    func application(
        _ application: NSApplication,
        continue userActivity: NSUserActivity,
        restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void
    ) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        return HandoffManager.shared.handleIncomingActivity(userActivity)
    }
}
#endif

@main
struct AnimeDlpApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif

    @StateObject private var themeManager: ThemeManager
    @StateObject private var appState: AppState
    @StateObject private var playerSession = PlayerSession()

    private let bootstrapError: String?
    #if os(macOS)
    private let isE2EVerify: Bool
    private let e2eScreenshotDir: String?
    #endif

    init() {
        #if os(iOS)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback, options: [])
            try session.setActive(true)
        } catch {
            // Non-fatal: AVPlayerViewController will retry audio session activation.
        }
        #endif

        let args = CommandLine.arguments
        #if os(macOS)
        if args.contains("--self-test") {
            Self.runSelfTestAndExit()
        }

        if let e2eIdx = args.firstIndex(of: "--e2e-verify") {
            self.isE2EVerify = true
            if e2eIdx + 1 < args.count && !args[e2eIdx + 1].hasPrefix("-") {
                self.e2eScreenshotDir = args[e2eIdx + 1]
            } else {
                self.e2eScreenshotDir = nil
            }
            let sbPath = NSTemporaryDirectory() + "anime-dlp-e2e-\(ProcessInfo.processInfo.processIdentifier)"
            setenv("ANIME_DLP_E2E_SANDBOX_DIR", sbPath, 1)
        } else {
            self.isE2EVerify = false
            self.e2eScreenshotDir = nil
        }
        #endif

        var cliDir: String?
        if let idx = args.firstIndex(where: { $0 == "-d" || $0 == "--dir" }),
           idx + 1 < args.count {
            cliDir = args[idx + 1]
        }

        var bootErr: String?
        do {
            try PythonBridge.shared.bootstrap()
        } catch {
            #if os(macOS)
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = "Не удалось инициализировать Python-ядро anime-dlp"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            exit(1)
            #else
            bootErr = error.localizedDescription
            #endif
        }
        self.bootstrapError = bootErr

        let meta = PythonBridge.shared.metadata ?? AppMetadataDTO(
            appName: "AnimeDlp",
            appId: "io.github.alttux.AnimeDlp",
            version: "0.0.0",
            appTitle: "Anime DLP",
            summary: "",
            developer: "",
            website: "",
            issueUrl: "",
            licenseName: "MIT",
            licenseUrl: "",
            libraries: [],
            defaultDownloadDir: NSHomeDirectory() + "/Documents",
            headers: [:],
            genres: []
        )
        let initialSettings = (try? PythonBridge.shared.getSettingsSync()) ?? SettingsDTO(
            theme: "system",
            palette: "system",
            downloadDir: meta.defaultDownloadDir,
            askDownloadFolder: true
        )

        let tm = ThemeManager()
        let state = AppState(
            metadata: meta,
            initialSettings: initialSettings,
            themeManager: tm,
            cliDownloadDir: cliDir
        )
        _themeManager = StateObject(wrappedValue: tm)
        _appState = StateObject(wrappedValue: state)
    }

    var body: some Scene {
        WindowGroup(appState.metadata.appTitle) {
            Group {
                if let bootstrapError {
                    ContentUnavailableView {
                        Label("Ошибка запуска Python-ядра", systemImage: "exclamationmark.triangle.fill")
                    } description: {
                        Text(bootstrapError)
                    }
                    .padding()
                } else {
                    MainWindowView(playerSession: playerSession)
                        .environmentObject(appState)
                        .environmentObject(themeManager)
                        #if os(macOS)
                        .frame(minWidth: 900, minHeight: 620)
                        #endif
                        .onAppear {
                            themeManager.attachAppAppearanceObserverIfNeeded()
                            #if os(macOS)
                            if isE2EVerify {
                                E2EVerifier.start(
                                    appState: appState,
                                    themeManager: themeManager,
                                    playerSession: playerSession,
                                    screenshotDir: e2eScreenshotDir
                                )
                            }
                            #endif
                        }
                }
            }
        }
        #if os(macOS)
        .defaultSize(width: 1080, height: 740)
        .windowToolbarStyle(.unified)
        #endif
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("О программе \(appState.metadata.appName)") {
                    appState.showAboutSheet = true
                }
            }

            CommandGroup(replacing: .appSettings) {
                Button("Настройки…") {
                    appState.showSettingsSheet = true
                }
                .keyboardShortcut(",", modifiers: .command)
            }

            CommandMenu("Навигация") {
                Button("Главное") {
                    appState.navigationPath.removeAll()
                    appState.selectedTab = .catalog
                }
                .keyboardShortcut("1", modifiers: .command)

                Button("Категории") {
                    appState.navigationPath.removeAll()
                    appState.selectedTab = .categories
                }
                .keyboardShortcut("2", modifiers: .command)

                Button("Избранное") {
                    appState.navigationPath.removeAll()
                    appState.selectedTab = .favorites
                }
                .keyboardShortcut("3", modifiers: .command)

                Button("Поиск") {
                    appState.navigationPath.removeAll()
                    appState.selectedTab = .search
                }
                .keyboardShortcut("4", modifiers: .command)

                Divider()

                Button("Обновить и очистить кэш") {
                    appState.triggerRefreshAll()
                }
                .keyboardShortcut("r", modifiers: .command)
            }
        }
    }

    #if os(macOS)
    private static func runSelfTestAndExit() -> Never {
        final class SelfTestBox: @unchecked Sendable {
            var postersCount = 0
            var error: Error?
        }
        do {
            try PythonBridge.shared.bootstrap()
            let meta = PythonBridge.shared.metadata!
            let settings = try PythonBridge.shared.getSettingsSync()
            let semaphore = DispatchSemaphore(value: 0)
            let box = SelfTestBox()

            Task.detached {
                do {
                    let posters = try await PythonBridge.shared.getGenrePosters()
                    box.postersCount = posters.count
                } catch {
                    box.error = error
                }
                semaphore.signal()
            }
            semaphore.wait()
            if let testError = box.error {
                throw testError
            }
            print("SELF_TEST_OK title=\(meta.appTitle) genres=\(meta.genres.count) posters=\(box.postersCount) theme=\(settings.theme) palette=\(settings.palette)")
            exit(0)
        } catch {
            fputs("SELF_TEST_FAILED: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
    #endif
}
