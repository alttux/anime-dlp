#if os(macOS)
import AppKit
#endif
import SwiftUI

/// Wrapping flow layout for genre pills (like Gtk.FlowBox).
struct FlowLayout: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxUsedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            maxUsedWidth = max(maxUsedWidth, x + size.width)
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxUsedWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct DetailsPageView: View {
    let initialItem: AnimeItem
    let onStartPlayback: (AnimeItem, TranslationOptionDTO, Int, Int) -> Void

    @EnvironmentObject var appState: AppState
    @EnvironmentObject var themeManager: ThemeManager
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    @State private var containerWidth: CGFloat = 800
    @State private var details: AnimeDetailsDTO?
    @State private var isLoading: Bool = true
    @State private var posterImage: PlatformImage?
    @State private var relatedItems: [RelatedAnimeDTO] = []
    @State private var selectedTranslationIdx: Int = 0
    @State private var checkedEpisodes: Set<Int> = []
    @State private var isFavorite: Bool = false
    @State private var watchState: WatchStateDTO = WatchStateDTO(
        watchedEpisodes: [], positions: [:], formattedPositions: [:], isFullyWatched: false
    )

    var body: some View {
        Group {
            if isLoading {
                ProgressView("Загрузка информации…")
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let details {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        headerSection(details)

                        if let desc = details.description, !desc.isEmpty {
                            Text(desc)
                                .font(.body)
                                .foregroundStyle(themeManager.colors.primaryText)
                                .lineSpacing(3)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        if !relatedItems.isEmpty {
                            relatedSection
                        }

                        translationSection(details)

                        episodesSection(details)
                    }
                    .padding(22)
                    .padding(.bottom, 12)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    bottomActionBar(details)
                }
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.width
                } action: { newWidth in
                    if newWidth > 0 {
                        containerWidth = newWidth
                    }
                }
            }
        }
        .navigationTitle(details?.title ?? initialItem.title)
        .background(themeManager.colors.viewBackground.ignoresSafeArea())
        .task(id: initialItem.id) {
            await loadAll()
        }
        .onAppear {
            Task { await refreshWatchStateOnly() }
        }
        .onChange(of: appState.watchHistoryGeneration) { _, _ in
            Task { await refreshWatchStateOnly() }
        }
    }

    // MARK: - Sections

    private var isCompactLayout: Bool {
        #if os(iOS)
        return horizontalSizeClass == .compact || containerWidth < 560
        #else
        return containerWidth < 560
        #endif
    }

    @ViewBuilder
    private func headerSection(_ d: AnimeDetailsDTO) -> some View {
        if isCompactLayout {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Spacer()
                    posterView(width: 186, height: 260)
                    Spacer()
                }
                headerMetadataColumn(d, compact: true)
            }
        } else {
            HStack(alignment: .top, spacing: 20) {
                posterView(width: 200, height: 280)
                headerMetadataColumn(d, compact: false)
            }
        }
    }

    private func posterView(width: CGFloat, height: CGFloat) -> some View {
        Group {
            if let img = posterImage {
                Image(platformImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    themeManager.colors.cardBackground
                    Image(systemName: "film")
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(themeManager.colors.secondaryText.opacity(0.5))
                }
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.22), radius: 12, y: 6)
    }

    private func headerMetadataColumn(_ d: AnimeDetailsDTO, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if compact {
                Text(d.title)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(themeManager.colors.primaryText)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let orig = d.titleOrig, !orig.isEmpty {
                    Text(orig)
                        .font(.callout)
                        .foregroundStyle(themeManager.colors.secondaryText)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 10) {
                    headerActionButtons(d)
                    Spacer()
                }
                .padding(.top, 2)
            } else {
                HStack(alignment: .top, spacing: 10) {
                    Text(d.title)
                        .font(.title.weight(.bold))
                        .foregroundStyle(themeManager.colors.primaryText)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    headerActionButtons(d)
                }

                if let orig = d.titleOrig, !orig.isEmpty {
                    Text(orig)
                        .font(.title3)
                        .foregroundStyle(themeManager.colors.secondaryText)
                        .textSelection(.enabled)
                }
            }

            if !d.genres.isEmpty {
                FlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(d.genres, id: \.self) { genre in
                        Text(genre)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(themeManager.colors.primaryText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(
                                Capsule()
                                    .fill(themeManager.colors.accent.opacity(0.16))
                            )
                            .glassEffect(themeManager.barGlass, in: .capsule)
                    }
                }
                .padding(.vertical, 2)
            }

            if !d.detailRows.isEmpty {
                Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 6) {
                    ForEach(d.detailRows) { row in
                        GridRow {
                            Text(row.label)
                                .font(.callout)
                                .foregroundStyle(themeManager.colors.secondaryText)
                                .gridColumnAlignment(.leading)
                            Text(row.value)
                                .font(.callout.weight(.medium))
                                .foregroundStyle(themeManager.colors.primaryText)
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    @ViewBuilder
    private func headerActionButtons(_ d: AnimeDetailsDTO) -> some View {
        if let shikiURLStr = d.shikimoriUrl, let shikiURL = URL(string: shikiURLStr) {
            Link(destination: shikiURL) {
                HStack(spacing: 5) {
                    Image(systemName: "globe")
                    Text("Shikimori")
                        .lineLimit(1)
                }
                .font(.callout.weight(.medium))
                .foregroundStyle(themeManager.colors.primaryText)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .fixedSize(horizontal: true, vertical: false)
            .buttonStyle(.plain)
            .glassEffect(themeManager.interactiveGlass, in: .capsule)
            .help("Открыть на Shikimori (\(shikiURLStr))")
        }

        Button {
            toggleFavorite(d)
        } label: {
            Image(systemName: isFavorite ? "star.fill" : "star")
                .font(.title3)
                .foregroundStyle(isFavorite ? Color.yellow : themeManager.colors.primaryText)
                .frame(width: 32, height: 32)
        }
        .buttonStyle(.glass)
        .help(isFavorite ? "Убрать из избранного" : "Добавить в избранное")
    }

    private var relatedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Связанные аниме")
                .font(.headline)
                .foregroundStyle(themeManager.colors.primaryText)

            ScrollView(.horizontal, showsIndicators: true) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(relatedItems) { rel in
                        RelatedCardView(related: rel) {
                            if rel.shikimoriId == nil || rel.shikimoriId?.isEmpty == true {
                                appState.showToast("Не удалось открыть «\(rel.title)»")
                            } else {
                                appState.openAnimeDetails(rel.toAnimeItem())
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func translationSection(_ d: AnimeDetailsDTO) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Озвучка")
                .font(.headline)
                .foregroundStyle(themeManager.colors.primaryText)

            HStack {
                Text("Вариант озвучки")
                    .font(.body.weight(.medium))
                    .foregroundStyle(themeManager.colors.primaryText)
                Spacer()
                if d.translations.isEmpty {
                    Text("Нет доступных озвучек")
                        .foregroundStyle(themeManager.colors.secondaryText)
                } else {
                    Picker(
                        "",
                        selection: Binding(
                            get: { selectedTranslationIdx },
                            set: { newIdx in
                                selectedTranslationIdx = newIdx
                                onTranslationChanged(d)
                            }
                        )
                    ) {
                        ForEach(Array(d.translations.enumerated()), id: \.offset) { idx, t in
                            Text(t.displayTitle).tag(idx)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .themedCard(cornerRadius: 14)
        }
    }

    private func episodesSection(_ d: AnimeDetailsDTO) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Серии")
                    .font(.headline)
                    .foregroundStyle(themeManager.colors.primaryText)
                Spacer()
                if !d.isMovie && d.seriesCount > 0 {
                    selectAllButton(d)
                }
            }

            if d.isMovie {
                movieRow(d)
                    .themedCard(cornerRadius: 14)
            } else if d.seriesCount > 0 {
                let range = activeEpisodeRange(d)
                VStack(spacing: 0) {
                    ForEach(1...d.seriesCount, id: \.self) { ep in
                        let inRange = range.contains(ep)
                        episodeRow(d: d, episode: ep, inRange: inRange)
                        if ep < d.seriesCount {
                            Divider().padding(.leading, 44)
                        }
                    }
                }
                .themedCard(cornerRadius: 14)
            }
        }
    }

    private func selectAllButton(_ d: AnimeDetailsDTO) -> some View {
        let selectable = Array(activeEpisodeRange(d))
        let selectedInSelectable = selectable.filter { checkedEpisodes.contains($0) }
        let allSelected = !selectable.isEmpty && selectedInSelectable.count == selectable.count
        let isMixed = !selectedInSelectable.isEmpty && !allSelected

        let iconName: String = {
            if allSelected { return "checkmark.square.fill" }
            if isMixed { return "minus.square.fill" }
            return "square"
        }()

        return Button {
            if allSelected {
                checkedEpisodes.subtract(selectable)
            } else {
                checkedEpisodes.formUnion(selectable)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: iconName)
                    .foregroundStyle(
                        (allSelected || isMixed) ? themeManager.colors.accent : themeManager.colors.secondaryText
                    )
                Text("Выбрать все")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(themeManager.colors.primaryText)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(selectable.isEmpty)
    }

    private func movieRow(_ d: AnimeDetailsDTO) -> some View {
        let watched = watchState.watchedSet.contains(0)
        let posText = watchState.formattedPositions["0"]
        let subtitle: String = {
            if watched { return "Просмотрено" }
            if let posText { return "Остановились на \(posText)" }
            return "Определено как фильм"
        }()

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Фильм")
                    .font(.body.weight(.medium))
                    .foregroundStyle(watched ? Color.green : themeManager.colors.primaryText)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(watched ? Color.green.opacity(0.85) : themeManager.colors.secondaryText)
            }
            Spacer()
            Button {
                playEpisode(d, episode: 0)
            } label: {
                Image(systemName: "play.fill")
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.glass)
            .help("Смотреть")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func episodeRow(d: AnimeDetailsDTO, episode: Int, inRange: Bool) -> some View {
        let isChecked = checkedEpisodes.contains(episode)
        let watched = watchState.watchedSet.contains(episode)
        let posText = watchState.formattedPositions[String(episode)]
        let subtitle: String? = {
            if watched { return "Просмотрено" }
            if let posText { return "Остановились на \(posText)" }
            return nil
        }()

        return HStack(spacing: 12) {
            Button {
                guard inRange else { return }
                if isChecked {
                    checkedEpisodes.remove(episode)
                } else {
                    checkedEpisodes.insert(episode)
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                        .font(.title3)
                        .foregroundStyle(
                            isChecked ? themeManager.colors.accent : themeManager.colors.secondaryText
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Серия \(episode)")
                            .font(.body.weight(watched ? .semibold : .regular))
                            .foregroundStyle(watched ? Color.green : themeManager.colors.primaryText)
                        if let subtitle {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(watched ? Color.green.opacity(0.85) : themeManager.colors.secondaryText)
                        }
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!inRange)
            .opacity(inRange ? 1.0 : 0.4)

            if let dur = d.duration, dur > 0 {
                Text("~\(dur) мин")
                    .font(.caption)
                    .foregroundStyle(themeManager.colors.secondaryText)
            }

            Button {
                playEpisode(d, episode: episode)
            } label: {
                Image(systemName: "play.fill")
                    .font(.callout)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.glass)
            .disabled(!inRange)
            .help("Смотреть серию \(episode)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(watched ? Color.green.opacity(0.06) : Color.clear)
    }

    private func bottomActionBar(_ d: AnimeDetailsDTO) -> some View {
        let nextEp = nextPlayEpisode(d)
        let playTooltip = d.isMovie ? "Воспроизвести фильм" : "Воспроизвести (серия \(nextEp))"

        return HStack(spacing: 12) {
            if !isCompactLayout {
                Spacer()
            }

            Button {
                playEpisode(d, episode: nextEp)
            } label: {
                Label("Воспроизвести", systemImage: "play.fill")
                    .lineLimit(1)
            }
            .buttonStyle(GlassPillButtonStyle(fullWidth: isCompactLayout))
            .disabled(d.translations.isEmpty)
            .help(playTooltip)

            Button {
                startDownloadFlow(d)
            } label: {
                Label("Скачать", systemImage: "arrow.down.circle.fill")
                    .lineLimit(1)
                    .frame(maxWidth: isCompactLayout ? .infinity : nil)
            }
            .buttonStyle(SuggestedPillButtonStyle())
            .disabled(d.translations.isEmpty)
        }
        .padding(.horizontal, isCompactLayout ? 16 : 22)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background {
            Rectangle()
                .fill(themeManager.colors.windowBackground.opacity(0.88))
                .glassEffect(themeManager.barGlass, in: .rect(cornerRadius: 0))
                .ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) {
            Divider().opacity(0.35)
        }
    }

    // MARK: - Logic

    private func currentTranslation(_ d: AnimeDetailsDTO) -> TranslationOptionDTO? {
        guard !d.translations.isEmpty,
              selectedTranslationIdx >= 0,
              selectedTranslationIdx < d.translations.count else {
            return nil
        }
        return d.translations[selectedTranslationIdx]
    }

    private func activeEpisodeRange(_ d: AnimeDetailsDTO) -> ClosedRange<Int> {
        guard !d.isMovie, d.seriesCount > 0 else { return 0...0 }
        if let t = currentTranslation(d) {
            let first = max(1, min(t.firstEpisode, d.seriesCount))
            let last = max(first, min(t.lastEpisode, d.seriesCount))
            return first...last
        }
        return 1...d.seriesCount
    }

    private func nextPlayEpisode(_ d: AnimeDetailsDTO) -> Int {
        if d.isMovie { return 0 }
        let range = activeEpisodeRange(d)
        let watched = watchState.watchedSet
        for ep in range where !watched.contains(ep) {
            return ep
        }
        return range.lowerBound
    }

    private func onTranslationChanged(_ d: AnimeDetailsDTO) {
        if let t = currentTranslation(d) {
            Task {
                await PythonBridge.shared.saveSelectedTranslation(
                    shikimoriId: d.shikimoriId,
                    translationRawJson: t.rawJson
                )
            }
        }
        let range = activeEpisodeRange(d)
        checkedEpisodes = checkedEpisodes.filter { range.contains($0) }
    }

    private func toggleFavorite(_ d: AnimeDetailsDTO) {
        Task {
            do {
                let fav = try await PythonBridge.shared.toggleFavorite(rawItemJson: d.rawItemJson)
                isFavorite = fav
                appState.notifyFavoritesChanged()
                appState.showToast(fav ? "Добавлено в избранное" : "Удалено из избранного")
            } catch {
                appState.showToast("Ошибка избранного: \(error.localizedDescription)")
            }
        }
    }

    private func playEpisode(_ d: AnimeDetailsDTO, episode: Int) {
        guard let t = currentTranslation(d) else {
            appState.showToast("Выберите озвучку")
            return
        }
        Task {
            await PythonBridge.shared.saveSelectedTranslation(
                shikimoriId: d.shikimoriId,
                translationRawJson: t.rawJson
            )
        }
        let enrichedItem = AnimeItem(
            id: d.shikimoriId,
            shikimoriId: d.shikimoriId,
            title: d.title,
            titleOrig: d.titleOrig,
            year: initialItem.year,
            typeLabel: initialItem.typeLabel,
            posterUrl: d.posterUrl,
            isFullyWatched: watchState.isFullyWatched,
            watchStatus: initialItem.watchStatus,
            rawItemJson: d.rawItemJson
        )
        onStartPlayback(enrichedItem, t, d.seriesCount, episode)
    }

    private func startDownloadFlow(_ d: AnimeDetailsDTO) {
        guard let t = currentTranslation(d) else {
            appState.showToast("Выберите озвучку")
            return
        }
        let eps: [Int]
        if d.isMovie {
            eps = [0]
        } else {
            eps = checkedEpisodes.sorted()
            if eps.isEmpty {
                appState.showToast("Выберите хотя бы одну серию")
                return
            }
        }

        Task {
            await PythonBridge.shared.saveSelectedTranslation(
                shikimoriId: d.shikimoriId,
                translationRawJson: t.rawJson
            )
        }

        let enrichedItem = AnimeItem(
            id: d.shikimoriId,
            shikimoriId: d.shikimoriId,
            title: d.title,
            titleOrig: d.titleOrig,
            year: initialItem.year,
            typeLabel: initialItem.typeLabel,
            posterUrl: d.posterUrl,
            isFullyWatched: watchState.isFullyWatched,
            watchStatus: initialItem.watchStatus,
            rawItemJson: d.rawItemJson
        )

        #if os(macOS)
        if !appState.settings.askDownloadFolder {
            appState.push(
                .download(
                    item: enrichedItem,
                    translationId: t.id,
                    episodes: eps,
                    downloadDir: appState.downloadDir
                )
            )
            return
        }

        let panel = NSOpenPanel()
        panel.title = "Выберите папку для скачивания"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: appState.downloadDir)
        if panel.runModal() == .OK, let folderURL = panel.url {
            appState.push(
                .download(
                    item: enrichedItem,
                    translationId: t.id,
                    episodes: eps,
                    downloadDir: folderURL.path
                )
            )
        }
        #else
        appState.push(
            .download(
                item: enrichedItem,
                translationId: t.id,
                episodes: eps,
                downloadDir: appState.downloadDir
            )
        )
        #endif
    }

    private func loadAll() async {
        isLoading = true
        // Load poster early if initialItem already has posterUrl
        if let url = initialItem.posterUrl, !url.isEmpty {
            Task {
                posterImage = await PythonBridge.shared.fetchImage(url: url)
            }
        }
        do {
            let loaded = try await PythonBridge.shared.loadAnimeDetails(rawItemJson: initialItem.rawItemJson)
            details = loaded
            isFavorite = loaded.isFavorite
            watchState = loaded.watchState
            if loaded.selectedTranslationIndex >= 0 && loaded.selectedTranslationIndex < loaded.translations.count {
                selectedTranslationIdx = loaded.selectedTranslationIndex
            } else {
                selectedTranslationIdx = 0
            }
            isLoading = false

            if posterImage == nil, let pUrl = loaded.posterUrl, !pUrl.isEmpty {
                posterImage = await PythonBridge.shared.fetchImage(url: pUrl)
            }

            if !loaded.shikimoriId.isEmpty {
                if let rels = try? await PythonBridge.shared.loadRelatedAnime(
                    shikimoriId: loaded.shikimoriId,
                    shikimoriUrl: loaded.shikimoriUrl
                ) {
                    relatedItems = rels
                }
            }
        } catch {
            isLoading = false
            appState.showToast("Ошибка получения информации: \(error.localizedDescription)")
            appState.pop()
        }
    }

    private func refreshWatchStateOnly() async {
        guard let sid = details?.shikimoriId ?? initialItem.shikimoriId, !sid.isEmpty else { return }
        if let ws = try? await PythonBridge.shared.getWatchState(shikimoriId: sid) {
            watchState = ws
        }
    }
}
