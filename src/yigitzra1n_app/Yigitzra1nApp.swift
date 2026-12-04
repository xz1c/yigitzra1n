import SwiftUI
import UIKit

@main
struct Yigitzra1nApp: App {
    @StateObject private var state = AppState()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithOpaqueBackground()
        tabAppearance.backgroundColor = UIColor.black
        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance

        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = UIColor.black
        navAppearance.titleTextAttributes = [.foregroundColor: UIColor.white]
        navAppearance.largeTitleTextAttributes = [.foregroundColor: UIColor.white]
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                FeaturesView()
                    .tabItem {
                        Label("Features", systemImage: "slider.horizontal.3")
                    }

                WallpapersView()
                    .tabItem {
                        Label("Wallpapers", systemImage: "photo.stack")
                    }

                UpdatesView()
                    .tabItem {
                        Label("Updates", systemImage: "arrow.down.circle")
                    }

                MessagesView()
                    .tabItem {
                        Label("Messages", systemImage: "bubble.left.and.bubble.right")
                    }
            }
            .tint(YGTheme.primary)
            .preferredColorScheme(.dark)
            .environmentObject(state)
            .onAppear {
                state.refreshStatus()
                state.checkForAutoUpdate(force: true)
            }
            .onChange(of: scenePhase) { phase in
                if phase == .active {
                    if state.status == nil && !state.isLoading {
                        state.refreshStatus()
                    }
                    state.checkForAutoUpdate(force: false)
                }
            }
            .alert("Update Installed", isPresented: $state.showRestartAlert) {
                Button("Restart Now") {
                    state.restartAppNow()
                }
                Button("Later", role: .cancel) {}
            } message: {
                Text("yigitzra1n \(state.pendingRestartVersion ?? "") has been installed. Restart the app now to apply the update?")
            }
        }
    }
}
