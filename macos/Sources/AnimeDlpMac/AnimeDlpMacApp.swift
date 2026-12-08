import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        loadDevIconIfNeeded()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func loadDevIconIfNeeded() {
        // Inside .app bundle, Info.plist CFBundleIconFile sets the icon automatically.
        guard Bundle.main.bundleURL.pathExtension != "app" else { return }
        let fm = FileManager.default
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
        let candidates = [
            cwd.appendingPathComponent("macos/scripts/AnimeDlp.icns"),
            cwd.appendingPathComponent("scripts/AnimeDlp.icns"),
            cwd.deletingLastPathComponent().appendingPathComponent("macos/scripts/AnimeDlp.icns"),
        ]
        for url in candidates where fm.fileExists(atPath: url.path) {
            if let icon = NSImage(contentsOf: url) {
                NSApp.applicationIconImage = icon
                break
            }
        }
    }
}

@main
struct AnimeDlpMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @StateObject private var themeManager: ThemeManager
    @StateObject private var appState: AppState
    @StateObject private var playerSession = PlayerSession()

    private let isE2EVerify: Bool
    private let e2eScreenshotDir: String?

    init() {
        let args = CommandLine.arguments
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

        var cliDir: String?
        if let idx = args.firstIndex(where: { $0 == "-d" || $0 == "--dir" }),
           idx + 1 < args.count {
            cliDir = args[idx + 1]
        }

        do {
            try PythonBridge.shared.bootstrap()
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = "Не удалось инициализировать Python-ядро anime-dlp"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            exit(1)
        }

        let meta = PythonBridge.shared.metadata!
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
            MainWindowView(playerSession: playerSession)
                .environmentObject(appState)
                .environmentObject(themeManager)
                .frame(minWidth: 900, minHeight: 620)
                .onAppear {
                    themeManager.attachAppAppearanceObserverIfNeeded()
                    if isE2EVerify {
                        E2EVerifier.start(
                            appState: appState,
                            themeManager: themeManager,
                            playerSession: playerSession,
                            screenshotDir: e2eScreenshotDir
                        )
                    }
                }
        }
        .defaultSize(width: 1080, height: 740)
        .windowToolbarStyle(.unified)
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

    private static func runSelfTestAndExit() -> Never {
        do {
            try PythonBridge.shared.bootstrap()
            let meta = PythonBridge.shared.metadata!
            let settings = try PythonBridge.shared.getSettingsSync()
            let semaphore = DispatchSemaphore(value: 0)
            var postersCount = 0
            var testError: Error?

            Task.detached {
                do {
                    let posters = try await PythonBridge.shared.getGenrePosters()
                    postersCount = posters.count
                } catch {
                    testError = error
                }
                semaphore.signal()
            }
            semaphore.wait()
            if let testError {
                throw testError
            }
            print("SELF_TEST_OK title=\(meta.appTitle) genres=\(meta.genres.count) posters=\(postersCount) theme=\(settings.theme) palette=\(settings.palette)")
            exit(0)
        } catch {
            fputs("SELF_TEST_FAILED: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
}
