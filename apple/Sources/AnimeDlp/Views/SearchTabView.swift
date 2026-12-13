import SwiftUI

struct SearchTabView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var themeManager: ThemeManager

    @State private var query: String = ""
    @State private var results: [AnimeItem] = []
    @State private var state: SearchViewState = .empty
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var searchFocused: Bool

    private enum SearchViewState {
        case empty
        case loading
        case notFound
        case results
    }

    var body: some View {
        VStack(spacing: 14) {
            // Liquid Glass Search Field
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(themeManager.colors.secondaryText)
                TextField("Введите название аниме", text: $query)
                    .textFieldStyle(.plain)
                    .font(.body)
                    .foregroundStyle(themeManager.colors.primaryText)
                    .focused($searchFocused)
                    .onSubmit {
                        triggerImmediateSearch()
                    }
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(themeManager.colors.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .glassEffect(themeManager.interactiveGlass, in: .capsule)
            .padding(.horizontal, 18)
            .padding(.top, 14)

            // Results area
            Group {
                switch state {
                case .empty:
                    VStack(spacing: 12) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 48, weight: .light))
                            .foregroundStyle(themeManager.colors.secondaryText)
                        Text("Поиск аниме")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(themeManager.colors.primaryText)
                        Text("Введите название, чтобы увидеть варианты")
                            .font(.body)
                            .foregroundStyle(themeManager.colors.secondaryText)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                case .loading:
                    ProgressView()
                        .controlSize(.large)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                case .notFound:
                    VStack(spacing: 12) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 48, weight: .light))
                            .foregroundStyle(themeManager.colors.secondaryText)
                        Text("Ничего не найдено")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(themeManager.colors.primaryText)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                case .results:
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { idx, item in
                                SearchResultRowView(item: item) {
                                    searchFocused = false
                                    appState.openAnimeDetails(item)
                                }
                                if idx < results.count - 1 {
                                    Divider()
                                        .padding(.leading, 16)
                                }
                            }
                        }
                        .themedCard(cornerRadius: 14)
                        .padding(.horizontal, 18)
                        .padding(.bottom, 20)
                    }
                }
            }
        }
        .onAppear {
            #if os(macOS)
            if appState.selectedTab == .search {
                searchFocused = true
            }
            #else
            if appState.selectedTab != .search {
                searchFocused = false
            }
            #endif
        }
        .onChange(of: appState.selectedTab) { _, newTab in
            if newTab != .search {
                searchFocused = false
            } else {
                #if os(macOS)
                searchFocused = true
                #endif
            }
        }
        .onChange(of: query) { _, newValue in
            scheduleDebouncedSearch(newValue)
        }
        .onChange(of: appState.refreshGeneration) { _, _ in
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                state = .empty
            } else {
                triggerImmediateSearch()
            }
        }
    }

    private func scheduleDebouncedSearch(_ rawQuery: String) {
        searchTask?.cancel()
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            results = []
            state = .empty
            return
        }
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 300_000_000) // 300 ms debounce (same as GTK)
            guard !Task.isCancelled else { return }
            await performSearch(trimmed)
        }
    }

    private func triggerImmediateSearch() {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            results = []
            state = .empty
            return
        }
        searchTask = Task {
            await performSearch(trimmed)
        }
    }

    @MainActor
    private func performSearch(_ trimmedQuery: String) async {
        state = .loading
        do {
            let found = try await PythonBridge.shared.searchAnime(query: trimmedQuery)
            guard trimmedQuery == query.trimmingCharacters(in: .whitespacesAndNewlines) else {
                return
            }
            results = found
            state = found.isEmpty ? .notFound : .results
        } catch {
            guard trimmedQuery == query.trimmingCharacters(in: .whitespacesAndNewlines) else {
                return
            }
            appState.showToast("Ошибка поиска: \(error.localizedDescription)")
            state = .empty
        }
    }
}

private struct SearchResultRowView: View {
    let item: AnimeItem
    let onActivate: () -> Void

    @EnvironmentObject var themeManager: ThemeManager
    @State private var isHovered = false

    var body: some View {
        Button(action: onActivate) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(themeManager.colors.primaryText)
                        .multilineTextAlignment(.leading)
                    if !item.searchSubtitle.isEmpty {
                        Text(item.searchSubtitle)
                            .font(.subheadline)
                            .foregroundStyle(themeManager.colors.secondaryText)
                    }
                }
                Spacer()
                if item.isFullyWatched {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .help("Всё просмотрено")
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(themeManager.colors.secondaryText)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(isHovered ? themeManager.colors.accent.opacity(0.10) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
