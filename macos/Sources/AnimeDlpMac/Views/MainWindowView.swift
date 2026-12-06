import SwiftUI

struct MainWindowView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var themeManager: ThemeManager
    @ObservedObject var playerSession: PlayerSession

    @Namespace private var tabGlassNamespace

    var body: some View {
        ZStack {
            themeManager.colors.windowBackground
                .ignoresSafeArea()

            NavigationStack(path: $appState.navigationPath) {
                homeTabsContent
                    .navigationTitle(appState.metadata.appTitle)
                    .toolbarTitleDisplayMode(.inline)
                    .toolbar {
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

                        ToolbarItem(placement: .principal) {
                            liquidGlassTabSwitcher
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
                ZStack {
                    NativeAVPlayerView(session: playerSession)

                    if appState.isOnPlayerPage {
                        PlayerOverlayView(session: playerSession)
                    }
                }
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
