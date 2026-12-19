import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var auth: AuthStore
    @State private var homePath = NavigationPath()
    @State private var searchPath = NavigationPath()

    var body: some View {
        Group {
            if auth.isCheckingSession {
                ZStack {
                    AppTheme.canvas.ignoresSafeArea()
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                }
            } else if !auth.isAuthenticated {
                QRLoginView()
            } else {
                TabView {
                    NavigationStack(path: $homePath) {
                        HomeView()
                            .navigationDestination(for: ShowRoute.self) { route in
                                ShowDetailView(
                                    collectionId: route.collectionId,
                                    initialTitle: route.title,
                                    initialPoster: route.poster
                                )
                            }
                    }
                    .tabItem {
                        Label("首页", systemImage: "film.stack")
                    }

                    NavigationStack {
                        LiveView()
                    }
                    .tabItem {
                        Label("直播", systemImage: "dot.radiowaves.left.and.right")
                    }

                    NavigationStack {
                        HistoryView()
                    }
                    .tabItem {
                        Label("历史", systemImage: "clock")
                    }

                    NavigationStack(path: $searchPath) {
                        SearchView()
                            .navigationDestination(for: ShowRoute.self) { route in
                                ShowDetailView(
                                    collectionId: route.collectionId,
                                    initialTitle: route.title,
                                    initialPoster: route.poster
                                )
                            }
                    }
                    .tabItem {
                        Label("搜索", systemImage: "magnifyingglass")
                    }

                    NavigationStack {
                        SettingsView()
                    }
                    .tabItem {
                        Label("设置", systemImage: "gearshape")
                    }
                }
            }
        }
        .task {
            await auth.validateSessionOnLaunch()
        }
    }
}
