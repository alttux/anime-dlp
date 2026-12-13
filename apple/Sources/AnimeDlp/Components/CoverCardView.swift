import SwiftUI

/// Poster card matching GTK CoverCard (140x200 rounded poster + 2-line centered title + green watched badge).
struct CoverCardView: View {
    let title: String
    let posterUrl: String?
    let staticImage: PlatformImage?
    let shikimoriId: String?
    let initialFullyWatched: Bool
    let onClick: () -> Void

    @EnvironmentObject var appState: AppState
    @EnvironmentObject var themeManager: ThemeManager

    @State private var loadedImage: PlatformImage?
    @State private var isHovered: Bool = false
    @State private var isWatched: Bool = false

    private let cardWidth: CGFloat = 148
    private let posterHeight: CGFloat = 210

    init(item: AnimeItem, onClick: @escaping () -> Void) {
        self.title = item.title
        self.posterUrl = item.posterUrl
        self.staticImage = nil
        self.shikimoriId = item.shikimoriId
        self.initialFullyWatched = item.isFullyWatched
        self.onClick = onClick
    }

    init(genreTitle: String, staticImage: PlatformImage?, onClick: @escaping () -> Void) {
        self.title = genreTitle
        self.posterUrl = nil
        self.staticImage = staticImage
        self.shikimoriId = nil
        self.initialFullyWatched = false
        self.onClick = onClick
    }

    var body: some View {
        Button(action: onClick) {
            VStack(spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    posterContent
                        .frame(width: cardWidth, height: posterHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(
                                    isHovered ? themeManager.colors.accent.opacity(0.75) : Color.primary.opacity(0.1),
                                    lineWidth: isHovered ? 2 : 1
                                )
                        )
                        .shadow(
                            color: .black.opacity(isHovered ? 0.28 : 0.14),
                            radius: isHovered ? 12 : 6,
                            y: isHovered ? 6 : 3
                        )

                    if isWatched {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white, Color.green)
                            .padding(6)
                            .help("Всё просмотрено")
                            .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                    }
                }
                .scaleEffect(isHovered ? 1.025 : 1.0)
                .animation(.easeOut(duration: 0.16), value: isHovered)

                Text(title)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(themeManager.colors.primaryText)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(width: cardWidth, height: 38, alignment: .top)
                    .help(title)
            }
            .padding(6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .onAppear {
            refreshWatchedFlag()
        }
        .onChange(of: appState.watchHistoryGeneration) { _, _ in
            refreshWatchedFlag()
        }
        .task(id: "\(posterUrl ?? "")-\(appState.refreshGeneration)") {
            guard staticImage == nil, let url = posterUrl, !url.isEmpty else { return }
            if let cached = PythonBridge.shared.imageMemoryCache.object(forKey: url as NSString) {
                loadedImage = cached
                return
            }
            loadedImage = await PythonBridge.shared.fetchImage(url: url)
        }
    }

    @ViewBuilder
    private var posterContent: some View {
        if let img = staticImage ?? loadedImage {
            Image(platformImage: img)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                themeManager.colors.cardBackground
                Image(systemName: "film")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(themeManager.colors.secondaryText.opacity(0.5))
            }
        }
    }

    private func refreshWatchedFlag() {
        if let sid = shikimoriId, !sid.isEmpty {
            isWatched = PythonBridge.shared.isFullyWatchedSync(shikimoriId: sid)
        } else {
            isWatched = initialFullyWatched
        }
    }
}
