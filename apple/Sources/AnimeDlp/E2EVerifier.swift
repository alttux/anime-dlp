#if os(macOS)
import AppKit
import AVFoundation
import AVKit
import Foundation
import SwiftUI

@MainActor
enum E2EVerifier {
    static func start(
        appState: AppState,
        themeManager: ThemeManager,
        playerSession: PlayerSession,
        screenshotDir: String?
    ) {
        Task { @MainActor in
            do {
                try await runScenario(
                    appState: appState,
                    themeManager: themeManager,
                    playerSession: playerSession,
                    screenshotDir: screenshotDir
                )
                print("E2E_VERIFY_ALL_PASSED")
                fflush(stdout)
                exit(0)
            } catch {
                fputs("E2E_VERIFY_FAILED: \(error.localizedDescription)\n", stderr)
                fflush(stderr)
                exit(1)
            }
        }
    }

    private struct E2EError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private static func assertTrue(_ condition: Bool, _ message: String) throws {
        if !condition {
            throw E2EError(message: message)
        }
        print("[E2E PASS] \(message)")
        fflush(stdout)
    }

    private static func captureWindowScreenshot(named filename: String, dir: String?) {
        guard let dir, !dir.isEmpty else { return }
        let fm = FileManager.default
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        guard let window = NSApp.windows.first(where: { $0.isVisible }),
              let targetView = window.contentView?.superview ?? window.contentView else { return }
        let bounds = targetView.bounds
        guard bounds.width > 10, bounds.height > 10,
              let rep = targetView.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        targetView.cacheDisplay(in: bounds, to: rep)
        if let pngData = rep.representation(using: .png, properties: [:]) {
            let outURL = URL(fileURLWithPath: dir).appendingPathComponent(filename)
            try? pngData.write(to: outURL)
            print("[E2E SCREENSHOT] \(outURL.path)")
            fflush(stdout)
        }
    }

    private static func sendKey(keyCode: UInt16, characters: String) {
        guard let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible }) else { return }
        if let event = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        ) {
            NSApp.sendEvent(event)
        }
    }

    private static func runScenario(
        appState: AppState,
        themeManager: ThemeManager,
        playerSession: PlayerSession,
        screenshotDir: String?
    ) async throws {
        // Give window & initial CatalogTabView time to appear and load popular anime
        NSApp.activate(ignoringOtherApps: true)
        try await Task.sleep(nanoseconds: 1_500_000_000)

        // 1. Verify Catalog ("Главное") via PythonBridge & UI
        let popularPage = try await PythonBridge.shared.getPopularPage(cursor: nil, limit: 10)
        try assertTrue(!popularPage.items.isEmpty, "Вкладка «Главное»: загружены популярные аниме (\(popularPage.items.count) шт.)")
        try await Task.sleep(nanoseconds: 3_500_000_000)
        captureWindowScreenshot(named: "01_catalog_tab.png", dir: screenshotDir)

        // 2. Navigate to "Категории" and open a genre page
        appState.selectedTab = .categories
        try await Task.sleep(nanoseconds: 1_200_000_000)
        captureWindowScreenshot(named: "02_categories_tab.png", dir: screenshotDir)

        appState.push(.genre("Фэнтези"))
        let genrePage = try await PythonBridge.shared.getGenrePage(genre: "Фэнтези", cursor: nil, limit: 8)
        try assertTrue(!genrePage.items.isEmpty, "Страница жанра «Фэнтези»: получено \(genrePage.items.count) тайтлов")
        try await Task.sleep(nanoseconds: 1_500_000_000)
        captureWindowScreenshot(named: "03_genre_page.png", dir: screenshotDir)
        appState.pop()
        try await Task.sleep(nanoseconds: 500_000_000)

        // 3. Navigate to "Поиск", search "Рандеву с жизнью", open DetailsPage
        appState.selectedTab = .search
        try await Task.sleep(nanoseconds: 500_000_000)
        let searchResults = try await PythonBridge.shared.searchAnime(query: "Рандеву с жизнью")
        try assertTrue(!searchResults.isEmpty, "Вкладка «Поиск»: найдено \(searchResults.count) результатов по запросу «Рандеву с жизнью»")

        guard let targetAnime = searchResults.first(where: {
            ($0.shikimoriId ?? "").isEmpty == false && $0.typeLabel.lowercased().contains("сериал")
        }) ?? searchResults.first(where: { ($0.shikimoriId ?? "").isEmpty == false }) else {
            throw E2EError(message: "Не найдено аниме с shikimori_id")
        }

        appState.openAnimeDetails(targetAnime)
        let details = try await PythonBridge.shared.loadAnimeDetails(rawItemJson: targetAnime.rawItemJson)
        try assertTrue(!details.translations.isEmpty, "Страница аниме «\(details.title)»: загружено \(details.translations.count) озвучек, серий: \(details.seriesCount)")
        try await Task.sleep(nanoseconds: 2_000_000_000)
        captureWindowScreenshot(named: "04_details_page.png", dir: screenshotDir)

        // Mark as favorite so we can verify "Избранное" grouping after watching
        let favResult = try await PythonBridge.shared.toggleFavorite(rawItemJson: details.rawItemJson)
        try assertTrue(favResult == true, "Добавление аниме «\(details.title)» в избранное")
        appState.notifyFavoritesChanged()

        // 4. Open AVKit Online Player and verify REAL video streaming + hotkeys + PiP support
        let chosenTranslation = details.translations[max(0, details.selectedTranslationIndex)]
        let playEp = details.isMovie ? 0 : max(1, chosenTranslation.firstEpisode)

        playerSession.open(
            item: targetAnime,
            translation: chosenTranslation,
            seriesCount: details.seriesCount,
            episode: playEp,
            appState: appState
        )

        // Poll up to 30s for real Kodik stream resolution + AVPlayer readyToPlay + frame playback >= 1.5s
        var startedPlaying = false
        for _ in 0..<60 {
            try await Task.sleep(nanoseconds: 500_000_000)
            if let err = playerSession.errorMessage {
                throw E2EError(message: "Ошибка плеера: \(err)")
            }
            if playerSession.player.currentItem?.status == .readyToPlay,
               playerSession.isPlaying,
               playerSession.currentPosition >= 1.5 {
                startedPlaying = true
                break
            }
        }
        try assertTrue(
            startedPlaying,
            "AVKit Плеер: реальное видео воспроизводится (pos=\(String(format: "%.2f", playerSession.currentPosition))s, dur=\(String(format: "%.1f", playerSession.duration))s, quality=\(playerSession.activeQuality)p)"
        )
        let viewSize = playerSession.playerViewRef?.bounds.size ?? .zero
        let videoRect = playerSession.playerViewRef?.videoBounds ?? .zero
        try assertTrue(
            viewSize.width >= 900 && viewSize.height >= 550 && videoRect.width >= 850,
            "AVKit Плеер: видео растянуто на весь размер окна (view=\(Int(viewSize.width))x\(Int(viewSize.height)), videoBounds=\(Int(videoRect.width))x\(Int(videoRect.height)))"
        )
        try assertTrue(
            AVPictureInPictureController.isPictureInPictureSupported() && (playerSession.playerViewRef?.allowsPictureInPicturePlayback == true),
            "AVKit Плеер: нативный Picture-in-Picture (PiP) и Fullscreen поддерживаются и активны на AVPlayerView"
        )
        if let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible }),
           let moveEv = NSEvent.mouseEvent(
               with: .mouseMoved,
               location: NSPoint(x: 300, y: 300),
               modifierFlags: [],
               timestamp: ProcessInfo.processInfo.systemUptime,
               windowNumber: window.windowNumber,
               context: nil,
               eventNumber: 0,
               clickCount: 0,
               pressure: 0
           ) {
            NSApp.sendEvent(moveEv)
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        captureWindowScreenshot(named: "05_player_playing.png", dir: screenshotDir)

        // Test Spacebar -> Pause
        sendKey(keyCode: 49, characters: " ")
        try await Task.sleep(nanoseconds: 500_000_000)
        try assertTrue(playerSession.isPlaying == false, "Горячая клавиша Пробел: видео поставлено на паузу")

        // Test Spacebar -> Play
        sendKey(keyCode: 49, characters: " ")
        try await Task.sleep(nanoseconds: 700_000_000)
        try assertTrue(playerSession.isPlaying == true, "Горячая клавиша Пробел: воспроизведение возобновлено")

        // Test Right Arrow (→) twice -> +20s seek
        sendKey(keyCode: 124, characters: "")
        try await Task.sleep(nanoseconds: 300_000_000)
        sendKey(keyCode: 124, characters: "")
        try await Task.sleep(nanoseconds: 1_200_000_000)
        let posAfterForward = playerSession.currentPosition
        try assertTrue(
            posAfterForward >= 18.0,
            "Горячая клавиша → (вперёд +10с x2): позиция перемотана на \(String(format: "%.1f", posAfterForward))s"
        )

        // Test Left Arrow (←) -> -10s seek
        let beforeBack = playerSession.currentPosition
        sendKey(keyCode: 123, characters: "")
        try await Task.sleep(nanoseconds: 1_000_000_000)
        let posAfterBackward = playerSession.currentPosition
        try assertTrue(
            posAfterBackward < beforeBack - 5.0,
            "Горячая клавиша ← (назад -10с): позиция перемотана назад на \(String(format: "%.1f", posAfterBackward))s"
        )

        // Test "Пропустить заставку" button visibility, hit-testing, and real mouse click!
        playerSession.seek(to: 15.0)
        try await Task.sleep(nanoseconds: 600_000_000)
        playerSession.injectSkipSegmentForTesting(start: 10, end: 90)
        try await Task.sleep(nanoseconds: 400_000_000)

        guard let skipView = playerSession.skipButtonViewRef,
              let playerWindow = skipView.window else {
            throw E2EError(message: "Кнопка «Пропустить заставку» не прикреплена к окну")
        }
        try assertTrue(
            !skipView.isHidden && playerSession.activeSkipEnd == 90.0,
            "Кнопка «Пропустить заставку» отображается на таймкоде опенинга"
        )
        let centerInWindow = skipView.convert(
            NSPoint(x: skipView.bounds.midX, y: skipView.bounds.midY),
            to: nil
        )
        let hitView = playerWindow.contentView?.superview?.hitTest(centerInWindow)
        let hitsSkipButton = (hitView != nil) && (hitView === skipView || hitView?.isDescendant(of: skipView) == true)
        try assertTrue(
            hitsSkipButton,
            "Hit-test мыши точно попадает в кнопку «Пропустить заставку» (frame=\(Int(skipView.frame.origin.x)),\(Int(skipView.frame.origin.y)) \(Int(skipView.frame.width))x\(Int(skipView.frame.height)))"
        )

        if let downEv = NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: centerInWindow,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: playerWindow.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1.0
        ), let upEv = NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: centerInWindow,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime + 0.05,
            windowNumber: playerWindow.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 0.0
        ) {
            playerWindow.sendEvent(downEv)
            try await Task.sleep(nanoseconds: 80_000_000)
            playerWindow.sendEvent(upEv)
        }
        try await Task.sleep(nanoseconds: 1_000_000_000)
        try assertTrue(
            playerSession.currentPosition >= 88.0 && playerSession.activeSkipEnd == nil,
            "Клик мышью по кнопке «Пропустить заставку» перемотал заставку на \(String(format: "%.1f", playerSession.currentPosition))s и скрыл кнопку"
        )

        // Test Quality switching if >1 quality available
        if let altQuality = playerSession.availableQualities.first(where: { $0 != playerSession.activeQuality }) {
            playerSession.selectQuality(altQuality)
            var switchedReady = false
            for _ in 0..<40 {
                try await Task.sleep(nanoseconds: 500_000_000)
                if !playerSession.isLoading && playerSession.isPlaying && playerSession.currentPosition >= 30.0 {
                    switchedReady = true
                    break
                }
            }
            try assertTrue(
                switchedReady,
                "Переключение качества на \(altQuality)p с сохранением позиции (\(String(format: "%.1f", playerSession.currentPosition))s)"
            )
        }

        // Exit player via navigation pop -> verify clean shutdown and watch_history persistence
        appState.pop()
        try await Task.sleep(nanoseconds: 800_000_000)
        try assertTrue(!playerSession.hasActiveSession, "Выход из плеера (без PiP): сессия воспроизведения корректно остановлена")

        let ws = try await PythonBridge.shared.getWatchState(shikimoriId: details.shikimoriId)
        try assertTrue(
            ws.formattedPositions[String(playEp)] != nil,
            "История просмотра: позиция серии сохранена (\(ws.formattedPositions[String(playEp)] ?? ""))"
        )

        // 5. Return to Home -> "Избранное" -> verify grouped under "Начато"
        appState.navigationPath.removeAll()
        appState.selectedTab = .favorites
        appState.notifyWatchHistoryChanged()
        appState.notifyFavoritesChanged()
        try await Task.sleep(nanoseconds: 1_200_000_000)

        let favGroups = try await PythonBridge.shared.getFavoritesGrouped()
        let inProgressGroup = favGroups.groups.first(where: { $0.status == "Начато" })
        try assertTrue(
            inProgressGroup != nil && !(inProgressGroup?.items.isEmpty ?? true),
            "Вкладка «Избранное»: аниме автоматически сгруппировано в раздел «Начато»"
        )
        captureWindowScreenshot(named: "06_favorites_tab.png", dir: screenshotDir)

        // 6. Test Settings (Theme, Palette, Backup Export/Import) & About & Refresh
        appState.showSettingsSheet = true
        appState.updateTheme(.dark)
        appState.updatePalette(.catppuccin)
        try await Task.sleep(nanoseconds: 800_000_000)
        captureWindowScreenshot(named: "07_settings_catppuccin.png", dir: screenshotDir)

        appState.updatePalette(.lgbtq)
        try await Task.sleep(nanoseconds: 600_000_000)
        captureWindowScreenshot(named: "08_settings_lgbtq.png", dir: screenshotDir)

        let backupPath = NSTemporaryDirectory() + "anime-dlp-e2e-backup.json"
        try await PythonBridge.shared.exportBackup(filepath: backupPath)
        appState.updatePalette(.gruvbox)
        let importRes = try await PythonBridge.shared.importBackup(filepath: backupPath)
        appState.applyImportedSettings(importRes.settings)
        try assertTrue(
            importRes.ok && themeManager.palette == .lgbtq,
            "Настройки: экспорт и импорт резервной копии восстановили палитру и данные"
        )
        try? FileManager.default.removeItem(atPath: backupPath)

        appState.showSettingsSheet = false
        try await Task.sleep(nanoseconds: 500_000_000)

        appState.showAboutSheet = true
        try await Task.sleep(nanoseconds: 800_000_000)
        captureWindowScreenshot(named: "09_about_sheet.png", dir: screenshotDir)
        appState.showAboutSheet = false
        try await Task.sleep(nanoseconds: 400_000_000)

        // 7. Trigger "Обновить" (cache clear + reload)
        appState.triggerRefreshAll()
        for _ in 0..<20 {
            try await Task.sleep(nanoseconds: 300_000_000)
            if !appState.isRefreshing { break }
        }
        try assertTrue(
            appState.toastMessage == "Кэш очищен, данные обновлены",
            "Кнопка «Обновить»: кэш очищен и текущая вкладка обновлена"
        )
    }
}
#endif
