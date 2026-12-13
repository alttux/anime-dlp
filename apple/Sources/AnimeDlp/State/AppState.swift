import Combine
import Foundation
import SwiftUI

enum HomeTab: String, CaseIterable, Identifiable {
    case catalog = "catalog"
    case categories = "categories"
    case favorites = "favorites"
    case search = "search"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .catalog: return "Главное"
        case .categories: return "Категории"
        case .favorites: return "Избранное"
        case .search: return "Поиск"
        }
    }

    var systemImage: String {
        switch self {
        case .catalog: return "house"
        case .categories: return "square.grid.2x2"
        case .favorites: return "star"
        case .search: return "magnifyingglass"
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var selectedTab: HomeTab = .catalog
    @Published var navigationPath: [AppRoute] = []

    @Published var showSettingsSheet: Bool = false
    @Published var showAboutSheet: Bool = false

    @Published var toastMessage: String?
    @Published var isRefreshing: Bool = false

    /// Increments when "Обновить" clears caches so tabs reload from network.
    @Published var refreshGeneration: Int = 0
    /// Increments when favorites or backup change.
    @Published var favoritesGeneration: Int = 0
    /// Increments when watch history changes (player progress / completion / backup import).
    @Published var watchHistoryGeneration: Int = 0

    @Published var settings: SettingsDTO
    @Published var downloadDir: String

    let metadata: AppMetadataDTO
    let themeManager: ThemeManager

    private var toastTask: Task<Void, Never>?

    init(metadata: AppMetadataDTO, initialSettings: SettingsDTO, themeManager: ThemeManager, cliDownloadDir: String? = nil) {
        self.metadata = metadata
        self.settings = initialSettings
        self.themeManager = themeManager
        #if os(iOS)
        // Always resolve the live iOS sandbox Documents directory because iOS rotates
        // the app container UUID across reinstalls/updates and backup imports.
        self.downloadDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.path
            ?? metadata.defaultDownloadDir
        #else
        if let cliDownloadDir, !cliDownloadDir.isEmpty {
            self.downloadDir = cliDownloadDir
        } else if !initialSettings.downloadDir.isEmpty {
            self.downloadDir = initialSettings.downloadDir
        } else {
            self.downloadDir = metadata.defaultDownloadDir
        }
        #endif
        themeManager.sync(from: initialSettings)
    }

    var isOnPlayerPage: Bool {
        if case .player = navigationPath.last {
            return true
        }
        return false
    }

    func push(_ route: AppRoute) {
        navigationPath.append(route)
    }

    func pop() {
        if !navigationPath.isEmpty {
            navigationPath.removeLast()
        }
    }

    func openAnimeDetails(_ item: AnimeItem) {
        guard let sid = item.shikimoriId, !sid.isEmpty else {
            showToast("У этого аниме нет shikimori_id, скачивание невозможно")
            return
        }
        push(.details(item))
    }

    func showToast(_ message: String, durationSeconds: Double = 3.0) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
            toastMessage = message
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(durationSeconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                self?.toastMessage = nil
            }
        }
    }

    func triggerRefreshAll() {
        guard !isRefreshing else { return }
        isRefreshing = true
        Task {
            do {
                try await PythonBridge.shared.clearAllCaches()
                self.refreshGeneration &+= 1
                self.favoritesGeneration &+= 1
                self.watchHistoryGeneration &+= 1
                self.showToast("Кэш очищен, данные обновлены")
            } catch {
                self.showToast("Ошибка очистки кэша: \(error.localizedDescription)")
            }
            self.isRefreshing = false
        }
    }

    func notifyWatchHistoryChanged() {
        watchHistoryGeneration &+= 1
    }

    func notifyFavoritesChanged() {
        favoritesGeneration &+= 1
    }

    // MARK: - Settings Mutations

    func updateTheme(_ newTheme: AppThemeOption) {
        guard settings.theme != newTheme.rawValue else { return }
        settings.theme = newTheme.rawValue
        themeManager.theme = newTheme
        Task {
            try? await PythonBridge.shared.setSetting(key: "theme", value: newTheme.rawValue)
        }
    }

    func updatePalette(_ newPalette: AppPaletteOption) {
        guard settings.palette != newPalette.rawValue else { return }
        settings.palette = newPalette.rawValue
        themeManager.palette = newPalette
        Task {
            try? await PythonBridge.shared.setSetting(key: "palette", value: newPalette.rawValue)
        }
    }

    func updateAskDownloadFolder(_ ask: Bool) {
        guard settings.askDownloadFolder != ask else { return }
        settings.askDownloadFolder = ask
        Task {
            try? await PythonBridge.shared.setSetting(key: "ask_download_folder", value: ask)
        }
    }

    func updateDownloadDir(_ newPath: String) {
        settings.downloadDir = newPath
        downloadDir = newPath
        Task {
            try? await PythonBridge.shared.setSetting(key: "download_dir", value: newPath)
        }
    }

    func resetDownloadDirToDefault() {
        Task {
            if let defDir = try? await PythonBridge.shared.resetDownloadDir(), !defDir.isEmpty {
                settings.downloadDir = defDir
                downloadDir = defDir
                showToast("Папка загрузок сброшена по умолчанию")
            }
        }
    }

    func applyImportedSettings(_ imported: SettingsDTO) {
        settings = imported
        #if os(iOS)
        downloadDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.path
            ?? metadata.defaultDownloadDir
        #else
        downloadDir = imported.downloadDir.isEmpty ? metadata.defaultDownloadDir : imported.downloadDir
        #endif
        themeManager.sync(from: imported)
        favoritesGeneration &+= 1
        watchHistoryGeneration &+= 1
    }
}
