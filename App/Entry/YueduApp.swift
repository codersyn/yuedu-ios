import SwiftUI
import UIKit
import YueduCore

enum AppTab: Hashable {
    case bookshelf
    case search
    case sources
}

@main
struct YueduApp: App {
    @StateObject private var state = AppState()

    init() {
        AppPalette.applySystemBarsAppearance()
    }

    var body: some Scene {
        WindowGroup {
            MainTabView(state: state)
                .onOpenURL { state.openExternalURL($0) }
        }
    }
}

@MainActor
struct MainTabView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var settings: ReaderSettings

    init(state: AppState) {
        self.state = state
        self._settings = ObservedObject(wrappedValue: state.settings)
    }

    var body: some View {
        TabView(selection: $state.selectedTab) {
            BookshelfView(state: state)
                .tabItem { Label("书架", systemImage: "books.vertical") }
                .tag(AppTab.bookshelf)
            DiscoverSearchView(state: state)
                .tabItem { Label("搜书", systemImage: "magnifyingglass") }
                .tag(AppTab.search)
            SourceManagerView(state: state)
                .tabItem { Label("书源", systemImage: "tray.full") }
                .tag(AppTab.sources)
        }
        .id(settings.appThemeID)
        .tint(AppPalette.accent)
        .preferredColorScheme(settings.appColorScheme)
        .fullScreenCover(item: $state.resumeBook) { saved in
            ChapterReaderView(state: state, savedBook: saved)
        }
        .sheet(isPresented: $state.showThemeManager) {
            ThemeManagerView(state: state)
        }
        .sheet(isPresented: $state.showTTSManager) {
            TTSManagerView(state: state)
        }
        .sheet(isPresented: $state.showReadConfigManager) {
            ReadConfigManagerView(state: state)
        }
    }
}
