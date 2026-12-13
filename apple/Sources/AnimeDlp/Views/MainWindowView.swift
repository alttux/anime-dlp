import SwiftUI

struct MainWindowView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var themeManager: ThemeManager
    @ObservedObject var playerSession: PlayerSession

    @Environment(\.colorScheme) private var systemColorScheme
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    @Namespace private var tabGlassNamespace

    private var isCompactWidth: Bool {
        #if os(iOS)
        return horizontalSizeClass == .compact
        #else
        return false
        #endif
    }

    var body: some View {
        ZStack {
            themeManager.colors.windowBackground
                .ignoresSafeArea()

            NavigationStack(path: $appState.navigationPath) {
                homeTabsContent
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if isCompactWidth {
                            compactBottomTabBar
                                .padding(.horizontal, 12)
                                .padding(.bottom, 8)
                        }
                    }
                    .navigationTitle("")
                    .toolbarTitleDisplayMode(.inline)
                    .toolbar {
                        #if os(macOS)
                        ToolbarItemGroup(placement: .navigation) {
                            Button {
                                appState.showSettingsSheet = true
                            } label: {
                                Image(systemName: "gearshape")
                            }
                            .help("Настройки (⌘,)")

                            Button {
                                appState.showAboutSheet = true
                            } label: {
                                Image(systemName: "info.circle")
                            }
                            .help("О программе")
                        }
                        #else
                        ToolbarItemGroup(placement: .topBarLeading) {
                            Button {
                                appState.showSettingsSheet = true
                            } label: {
                                Image(systemName: "gearshape")
                            }

                            Button {
                                appState.showAboutSheet = true
                            } label: {
                                Image(systemName: "info.circle")
                            }
                        }
                        #endif

                        if !isCompactWidth {
                            ToolbarItem(placement: .principal) {
                                liquidGlassTabSwitcher
                            }
                        }

                        ToolbarItem(placement: .primaryAction) {
                            HStack(spacing: 8) {
                                if playerSession.isPiPActive && !appState.isOnPlayerPage {
                                    Button {
                                        playerSession.restorePlayerPageFromPiP()
                                    } label: {
                                        Label("К плееру", systemImage: "pip.exit")
                                    }
                                    .help("Вернуться на экран плеера")
                                }

                                Button {
                                    appState.triggerRefreshAll()
                                } label: {
                                    if appState.isRefreshing {
                                        ProgressView()
                                            .controlSize(.small)
                                    } else {
                                        Image(systemName: "arrow.clockwise")
                                    }
                                }
                                .disabled(appState.isRefreshing)
                                .help("Обновить и очистить кэш (⌘R)")
                            }
                        }
                    }
                    .navigationDestination(for: AppRoute.self) { route in
                        switch route {
                        case .genre(let genre):
                            GenrePageView(genre: genre)

                        case .details(let item):
                            DetailsPageView(initialItem: item) { playItem, tr, sc, ep in
                                playerSession.open(
                                    item: playItem,
                                    translation: tr,
                                    seriesCount: sc,
                                    episode: ep,
                                    appState: appState
                                )
                            }

                        case .download(let item, let translationId, let episodes, let downloadDir):
                            DownloadPageView(
                                item: item,
                                translationId: translationId,
                                episodes: episodes,
                                downloadDir: downloadDir
                            )

                        case .player:
                            PlayerRouteView(session: playerSession)
                        }
                    }
            }

            // Persistent AVPlayerView + Liquid Glass overlay host:
            // Stays mounted in NSWindow when PiP is active so pressing Back never kills native PiP!
            if appState.isOnPlayerPage || playerSession.isPiPActive {
                NativeAVPlayerView(session: playerSession)
                    .id("persistent-avplayer-host")
                    .frame(
                        maxWidth: appState.isOnPlayerPage ? .infinity : 1,
                        maxHeight: appState.isOnPlayerPage ? .infinity : 1
                    )
                    .opacity(appState.isOnPlayerPage ? 1.0 : 0.001)
                    .allowsHitTesting(appState.isOnPlayerPage)
            }

            // Floating Liquid Glass Toast Overlay
            if let toast = appState.toastMessage {
                VStack {
                    Spacer()
                    LiquidGlassToastBanner(message: toast)
                        .padding(.bottom, appState.isOnPlayerPage ? 92 : 24)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(100)
                .allowsHitTesting(false)
            }
        }
        .tint(themeManager.colors.accent)
        .preferredColorScheme(themeManager.preferredColorScheme)
        .sheet(isPresented: $appState.showSettingsSheet) {
            SettingsSheetView()
                .environmentObject(appState)
                .environmentObject(themeManager)
        }
        .sheet(isPresented: $appState.showAboutSheet) {
            AboutSheetView()
                .environmentObject(appState)
                .environmentObject(themeManager)
        }
        .onChange(of: appState.selectedTab) { _, newTab in
            if newTab == .favorites {
                appState.notifyFavoritesChanged()
            }
        }
        .onAppear {
            themeManager.updateSystemColorScheme(systemColorScheme)
            HandoffManager.shared.registerIncomingHandler { activity in
                if activity.activityType == HandoffActivityType.watch {
                    handleContinueWatchActivity(activity)
                } else if activity.activityType == HandoffActivityType.viewAnime {
                    handleContinueViewAnimeActivity(activity)
                }
            }
            syncNavigationHandoff()
        }
        .onChange(of: systemColorScheme) { _, newScheme in
            themeManager.updateSystemColorScheme(newScheme)
        }
        .onChange(of: appState.navigationPath) { _, _ in
            syncNavigationHandoff()
        }
        .onContinueUserActivity(HandoffActivityType.watch) { activity in
            HandoffManager.shared.handleIncomingActivity(activity)
        }
        .onContinueUserActivity(HandoffActivityType.viewAnime) { activity in
            HandoffManager.shared.handleIncomingActivity(activity)
        }
    }

    private func syncNavigationHandoff() {
        // While watching (including connecting or PiP), PlayerSession owns the active watch Handoff activity.
        if appState.isOnPlayerPage || playerSession.hasActiveSession { return }
        if case .details(let item) = appState.navigationPath.last {
            HandoffManager.shared.advertiseViewingAnime(item: item)
        } else {
            HandoffManager.shared.invalidate()
        }
    }

    private func handleContinueWatchActivity(_ activity: NSUserActivity) {
        guard let userInfo = activity.userInfo,
              let payload = WatchHandoffPayload.from(userInfo: userInfo) else {
            return
        }
        let item = payload.makeAnimeItem()
        let translation = payload.makeTranslationOption()

        // Preserve received progress & translation locally so Back -> Details shows it immediately.
        if payload.position >= 1.0 {
            PythonBridge.shared.saveWatchPosition(
                shikimoriId: payload.shikimoriId,
                episode: payload.episode,
                position: payload.position,
                duration: 0,
                seriesCount: payload.seriesCount
            )
        }
        Task {
            await PythonBridge.shared.saveSelectedTranslation(
                shikimoriId: payload.shikimoriId,
                translationRawJson: payload.translationRawJson
            )
        }

        // Put DetailsPage right behind Player so pressing Back opens the anime's page cleanly.
        appState.navigationPath = [.details(item)]
        playerSession.open(
            item: item,
            translation: translation,
            seriesCount: payload.seriesCount,
            episode: payload.episode,
            appState: appState,
            startAt: payload.position,
            preferredQuality: payload.quality,
            autoplay: payload.wasPlaying
        )
    }

    private func handleContinueViewAnimeActivity(_ activity: NSUserActivity) {
        guard let userInfo = activity.userInfo,
              let payload = ViewAnimeHandoffPayload.from(userInfo: userInfo) else {
            return
        }
        let item = payload.makeAnimeItem()
        appState.navigationPath = [.details(item)]
    }

    private var compactBottomTabBar: some View {
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 4) {
                ForEach(HomeTab.allCases) { tab in
                    let isSelected = (appState.selectedTab == tab)
                    Button {
                        withAnimation(.snappy(duration: 0.22)) {
                            appState.selectedTab = tab
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tab.systemImage)
                                .font(.system(size: 16, weight: .semibold))
                            Text(tab.title)
                                .font(.caption2.weight(isSelected ? .semibold : .regular))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .foregroundStyle(
                            isSelected ? themeManager.colors.accent : themeManager.colors.primaryText.opacity(0.85)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .glassEffect(themeManager.barGlass, in: .capsule)
        }
    }

    /// Keeps all 4 tabs mounted in memory like GTK's Adw.ViewStack so scroll positions and search input persist.
    private var homeTabsContent: some View {
        ZStack {
            themeManager.colors.viewBackground
                .ignoresSafeArea()

            CatalogTabView()
                .opacity(appState.selectedTab == .catalog ? 1 : 0)
                .allowsHitTesting(appState.selectedTab == .catalog)

            CategoriesTabView()
                .opacity(appState.selectedTab == .categories ? 1 : 0)
                .allowsHitTesting(appState.selectedTab == .categories)

            FavoritesTabView()
                .opacity(appState.selectedTab == .favorites ? 1 : 0)
                .allowsHitTesting(appState.selectedTab == .favorites)

            SearchTabView()
                .opacity(appState.selectedTab == .search ? 1 : 0)
                .allowsHitTesting(appState.selectedTab == .search)
                .disabled(appState.selectedTab != .search)
                .accessibilityHidden(appState.selectedTab != .search)
        }
    }

    /// Centered 4-tab switcher in the window HeaderBar styled with Liquid Glass (matching GTK Adw.ViewSwitcherTitle).
    private var liquidGlassTabSwitcher: some View {
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 2) {
                ForEach(HomeTab.allCases) { tab in
                    let isSelected = (appState.selectedTab == tab)
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                            appState.selectedTab = tab
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: tab.systemImage)
                                .font(.callout.weight(isSelected ? .semibold : .regular))
                            Text(tab.title)
                                .font(.callout.weight(isSelected ? .semibold : .medium))
                        }
                        .foregroundStyle(
                            isSelected ? themeManager.colors.accent : themeManager.colors.primaryText
                        )
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(themeManager.colors.accent.opacity(0.16))
                                    .matchedGeometryEffect(id: "active-tab-pill", in: tabGlassNamespace)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .glassEffect(themeManager.barGlass, in: .capsule)
        }
    }
}
