import SwiftUI
import YueduCore

enum AppTab: Hashable {
    case bookshelf
    case search
    case sources
}

@main
struct YueduApp: App {
    @StateObject private var state = AppState()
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
        .fullScreenCover(item: $state.resumeBook) { saved in
            ChapterReaderView(state: state, savedBook: saved)
        }
    }
}
