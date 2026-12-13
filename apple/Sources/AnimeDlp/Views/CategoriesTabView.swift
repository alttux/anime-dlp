import SwiftUI

struct CategoriesTabView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var themeManager: ThemeManager

    @State private var genrePosters: [(genre: String, image: PlatformImage?)] = []
    @State private var isLoaded: Bool = false

    private let columns = [
        GridItem(.adaptive(minimum: 156, maximum: 185), spacing: 16, alignment: .top)
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(genrePosters, id: \.genre) { entry in
                    CoverCardView(genreTitle: entry.genre, staticImage: entry.image) {
                        appState.push(.genre(entry.genre))
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 20)
        }
        .task {
            guard !isLoaded else { return }
            await loadGenreCards()
        }
        .onChange(of: appState.refreshGeneration) { _, _ in
            Task { await loadGenreCards() }
        }
    }

    private func loadGenreCards() async {
        do {
            let dtos = try await PythonBridge.shared.getGenrePosters()
            genrePosters = dtos.map { dto in
                let img: PlatformImage?
                if !dto.posterB64.isEmpty, let data = Data(base64Encoded: dto.posterB64) {
                    img = PlatformImage(data: data)
                } else {
                    img = nil
                }
                return (genre: dto.genre, image: img)
            }
            isLoaded = true
        } catch {
            appState.showToast("Ошибка загрузки категорий: \(error.localizedDescription)")
        }
    }
}
