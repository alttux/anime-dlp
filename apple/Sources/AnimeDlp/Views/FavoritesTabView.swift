import SwiftUI

struct FavoritesTabView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var themeManager: ThemeManager

    @State private var groups: [FavoriteGroupDTO] = []
    @State private var totalCount: Int = 0
    @State private var hasLoaded: Bool = false

    private let columns = [
        GridItem(.adaptive(minimum: 156, maximum: 185), spacing: 16, alignment: .top)
    ]

    var body: some View {
        Group {
            if hasLoaded && groups.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "star")
                        .font(.system(size: 52, weight: .light))
                        .foregroundStyle(themeManager.colors.secondaryText)
                    Text("Избранное пусто")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(themeManager.colors.primaryText)
                    Text("Отмечайте аниме звёздочкой на странице аниме")
                        .font(.body)
                        .foregroundStyle(themeManager.colors.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(groups) { group in
                            sectionHeader(status: group.status, count: group.items.count)
                            LazyVGrid(columns: columns, spacing: 18) {
                                ForEach(group.items) { item in
                                    CoverCardView(item: item) {
                                        appState.openAnimeDetails(item)
                                    }
                                }
                            }
                            .padding(.horizontal, 18)
                            .padding(.bottom, 12)
                        }
                    }
                    .padding(.vertical, 12)
                }
            }
        }
        .onAppear {
            reloadFavorites()
        }
        .onChange(of: appState.favoritesGeneration) { _, _ in
            reloadFavorites()
        }
        .onChange(of: appState.watchHistoryGeneration) { _, _ in
            reloadFavorites()
        }
    }

    private func sectionHeader(status: String, count: Int) -> some View {
        HStack(spacing: 8) {
            Image(systemName: statusIcon(for: status))
                .foregroundStyle(statusColor(for: status))
                .font(.callout.weight(.semibold))
            Text(status)
                .font(.headline)
                .foregroundStyle(themeManager.colors.primaryText)
            Text("(\(count))")
                .font(.subheadline)
                .foregroundStyle(themeManager.colors.secondaryText)
            Rectangle()
                .fill(Color.primary.opacity(0.12))
                .frame(height: 1)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    private func statusIcon(for status: String) -> String {
        switch status {
        case "Просмотрено": return "checkmark.circle.fill"
        case "Начато": return "play.circle.fill"
        default: return "star.fill"
        }
    }

    private func statusColor(for status: String) -> Color {
        switch status {
        case "Просмотрено": return .green
        case "Начато": return themeManager.colors.accent
        default: return themeManager.colors.secondaryText
        }
    }

    private func reloadFavorites() {
        Task {
            if let res = try? await PythonBridge.shared.getFavoritesGrouped() {
                groups = res.groups
                totalCount = res.totalCount
                hasLoaded = true
            } else {
                hasLoaded = true
            }
        }
    }
}
