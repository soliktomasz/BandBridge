import SwiftUI

/// Native SwiftUI shell: auth bootstrap + tab navigation (Home, Sync, Settings).
struct RootView: View {
    enum AuthPhase: Equatable {
        case loading
        case loggedOut
        case loggedIn
    }

    enum MainRoute: Hashable {
        case home
        case settings
        case sync
    }

    @State private var auth: AuthPhase = .loading
    @State private var tab: MainRoute = .home

    var body: some View {
        Group {
            switch auth {
            case .loading:
                ZStack {
                    Brand.pageBackground.ignoresSafeArea()
                    ProgressView(L10n.homeLoadingProfile)
                        .tint(Brand.primary)
                }
            case .loggedOut:
                LoginView {
                    tab = .home
                    auth = .loggedIn
                }
            case .loggedIn:
                TabView(selection: $tab) {
                    NavigationStack {
                        HomeView(
                            onSync: { tab = .sync },
                            onSettings: { tab = .settings },
                            onLogout: { auth = .loggedOut }
                        )
                    }
                    .tabItem { Label(L10n.tabHome, systemImage: "house.fill") }
                    .tag(MainRoute.home)

                    NavigationStack { SyncView() }
                        .tabItem { Label(L10n.syncTitle, systemImage: "arrow.triangle.2.circlepath") }
                        .tag(MainRoute.sync)

                    NavigationStack { SettingsView(onLogout: { auth = .loggedOut }) }
                        .tabItem { Label(L10n.settingsTitle, systemImage: "gearshape.fill") }
                        .tag(MainRoute.settings)
                }
            }
        }
        .tint(Brand.primary)
        .task {
            await restoreSession()
        }
    }

    private func restoreSession() async {
        auth = await AppSession.restore() ? .loggedIn : .loggedOut
    }
}
