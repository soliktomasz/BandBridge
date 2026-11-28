import SwiftUI

@main
struct iOSApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Brand.applyAppearance()
        BackgroundSyncManager.register()
        BackgroundSyncManager.rescheduleIfEnabled()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .onOpenURL { BackgroundSyncManager.handleDebugURL($0) }
        }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .background:
                BackgroundSyncManager.rescheduleIfEnabled()
            case .active:
                // Foreground auto-sync over the full user range; joins any in-flight Shortcuts sync.
                Task { @MainActor in
                    let outcome = await SyncEngine.shared.runJoining(requireAutoSync: true, requestPermissions: true,
                                                                     recordAsBackground: false, userInitiated: false)
                    print("[BGSync] foreground auto-sync status=\(outcome.statusCode)")
                }
            default:
                break
            }
        }
    }
}
