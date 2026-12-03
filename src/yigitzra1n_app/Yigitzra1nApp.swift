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
                        Label("Özellikler", systemImage: "slider.horizontal.3")
                    }

                WallpapersView()
                    .tabItem {
                        Label("Duvar Kağıdı", systemImage: "photo.stack")
                    }

                UpdatesView()
                    .tabItem {
                        Label("Güncelle", systemImage: "arrow.down.circle")
                    }

                MessagesView()
                    .tabItem {
                        Label("Mesajlar", systemImage: "bubble.left.and.bubble.right")
                    }
            }
            .tint(YGTheme.primary)
            .preferredColorScheme(.dark)
            .environmentObject(state)
            .onAppear {
                state.refreshStatus()
            }
            .onChange(of: scenePhase) { phase in
                if phase == .active && state.status == nil && !state.isLoading {
                    state.refreshStatus()
                }
            }
        }
    }
}
