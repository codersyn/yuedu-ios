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
        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.059, green: 0.075, blue: 0.078, alpha: 1)
                : UIColor(red: 0.965, green: 0.969, blue: 0.961, alpha: 1)
        }
        navAppearance.shadowColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.165, green: 0.200, blue: 0.212, alpha: 1)
                : UIColor(red: 0.886, green: 0.902, blue: 0.886, alpha: 1)
        }
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance

        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithOpaqueBackground()
        tabAppearance.backgroundColor = navAppearance.backgroundColor
        tabAppearance.shadowColor = navAppearance.shadowColor
        UITabBar.appearance().standardAppearance = tabAppearance
        if #available(iOS 15.0, *) {
            UITabBar.appearance().scrollEdgeAppearance = tabAppearance
        }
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
        .tint(AppPalette.accent)
        .fullScreenCover(item: $state.resumeBook) { saved in
            ChapterReaderView(state: state, savedBook: saved)
        }
    }
}
