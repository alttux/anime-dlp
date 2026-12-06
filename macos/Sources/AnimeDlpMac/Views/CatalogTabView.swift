import SwiftUI

/// Infinite-scrolling poster grid used by both "Главное" (popular) and GenrePageView.
struct CatalogGridView: View {
    let genre: String?

    @EnvironmentObject var appState: AppState
    @EnvironmentObject var themeManager: ThemeManager

    @State private var items: [AnimeItem] = []
    @State private var nextCursor: String?
    @State private var isLoading: Bool = false
    @State private var hasLoadedInitial: Bool = false
    @State private var generation: Int = 0

    private let columns = [
        GridItem(.adaptive(minimum: 156, maximum: 185), spacing: 16, alignment: .top)
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    CoverCardView(item: item) {
                        appState.openAnimeDetails(item)
                    }
                    .onAppear {
                        if index >= items.count - 6 {
                            loadNextPageIfNeeded()
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 16)

            if isLoading {
                ProgressView()
                    .controlSize(.regular)
                    .padding(.vertical, 18)
            } else if hasLoadedInitial && items.isEmpty {
                ContentUnavailableView(
                    "Нет данных",
                    systemImage: "film.stack",
                    description: Text("Не удалось загрузить каталог. Попробуйте нажать «Обновить».")
                )
                .padding(.top, 60)
            }
        }
        .onAppear {
            if !hasLoadedInitial && !isLoading {
                reloadFromScratch()
            }
        }
        .onChange(of: appState.refreshGeneration) { _, _ in
            reloadFromScratch()
        }
    }

    private func reloadFromScratch() {
        generation &+= 1
        items = []
        nextCursor = nil
        hasLoadedInitial = false
        isLoading = false
        fetchPage(cursor: nil, expectedGen: generation)
    }

    private func loadNextPageIfNeeded() {
        guard !isLoading, let cursor = nextCursor, !cursor.isEmpty else { return }
        fetchPage(cursor: cursor, expectedGen: generation)
    }

    private func fetchPage(cursor: String?, expectedGen: Int) {
        guard !isLoading else { return }
        isLoading = true
        let currentGenre = genre
        Task {
            do {
                let page: CatalogPageDTO
                if let currentGenre {
                    page = try await PythonBridge.shared.getGenrePage(
                        genre: currentGenre, cursor: cursor, limit: 20
                    )
                } else {
                    page = try await PythonBridge.shared.getPopularPage(
                        cursor: cursor, limit: 20
                    )
                }
                guard expectedGen == generation else { return }
                let existingIds = Set(items.map(\.id))
                let uniqueNew = page.items.filter { !existingIds.contains($0.id) }
                items.append(contentsOf: uniqueNew)
                nextCursor = page.nextCursor
                hasLoadedInitial = true
                isLoading = false
            } catch {
                guard expectedGen == generation else { return }
                hasLoadedInitial = true
                isLoading = false
                appState.showToast("Ошибка загрузки: \(error.localizedDescription)")
            }
        }
    }
}

struct CatalogTabView: View {
    var body: some View {
        CatalogGridView(genre: nil)
    }
}

struct GenrePageView: View {
    let genre: String
    @EnvironmentObject var themeManager: ThemeManager

    var body: some View {
        CatalogGridView(genre: genre)
            .navigationTitle(genre)
            .background(themeManager.colors.viewBackground.ignoresSafeArea())
    }
}
