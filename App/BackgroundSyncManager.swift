import BackgroundTasks
import UIKit

/// Schedules and runs opportunistic background auto-sync.
///
/// Two scheduler contracts (both OS-gated): BGAppRefreshTask (~30s) and BGProcessingTask (minutes,
/// network-required). Background runs only sync the **last 1 day** so the work fits either budget.
/// Full-range sync is for "Sync Now", foreground auto-sync on open, and the Shortcuts intent.
///
/// Simulator: tasks won't fire alone — use the `bettermifitness://debug/bg-refresh` URL (Debug only) or:
///   e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateLaunchForTaskWithIdentifier:@"com.ts.bettermifitness.sync.refresh"]
enum BackgroundSyncManager {
    static let taskIdentifier = "com.ts.bettermifitness.sync.refresh"
    static let processingIdentifier = "com.ts.bettermifitness.sync.processing"

    /// Must be called during app launch.
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier, using: nil) { handle($0) }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: processingIdentifier, using: nil) { handle($0) }
    }

    static var isDebugRefreshEnabled: Bool {
        #if DEBUG || targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }

    /// Keeps BGAppRefresh queued only when Auto-sync is on; the session keepalive always.
    static func rescheduleIfEnabled() {
        if Prefs.autoSync { schedule() } else { cancel() }
        scheduleRefresh()
    }

    /// Next opportunistic refresh (earliest ~15 min) plus a deferred network-required processing run.
    static func schedule() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskIdentifier)
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: processingIdentifier)
        let refresh = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        refresh.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        let processing = BGProcessingTaskRequest(identifier: processingIdentifier)
        processing.requiresNetworkConnectivity = true
        processing.requiresExternalPower = false
        for r in [refresh, processing] as [BGTaskRequest] {
            do { try BGTaskScheduler.shared.submit(r) } catch { print("[BGSync] schedule \(r.identifier) failed: \(error)") }
        }
    }

    static func cancel() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskIdentifier)
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: processingIdentifier)
    }

    /// Lightweight keepalive tick (even with data sync off): rolls the passport session forward.
    static func scheduleRefresh() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskIdentifier)
        let refresh = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        refresh.earliestBeginDate = Date(timeIntervalSinceNow: Prefs.autoSync ? 15 * 60 : 12 * 60 * 60)
        do { try BGTaskScheduler.shared.submit(refresh) } catch { print("[BGSync] keepalive schedule failed: \(error)") }
    }

    /// 1-day background sync (requires Auto-sync on). Returns a SyncOutcome status code.
    @MainActor static func runOpportunistic() async -> String {
        await SyncEngine.shared.runJoining(rangeDaysOverride: 1, requireAutoSync: true, requestPermissions: false,
                                           recordAsBackground: true, userInitiated: false).statusCode
    }

    /// Debug/Simulator only: `bettermifitness://debug/bg-refresh` runs the same 1-day path.
    static func handleDebugURL(_ url: URL) {
        guard isDebugRefreshEnabled, url.scheme == "bettermifitness", url.host?.lowercased() == "debug",
              url.path.lowercased().contains("bg-refresh") else { return }
        Task { print("[BGSync] debug opportunistic finished status=\(await runOpportunistic())") }
    }

    private static func handle(_ task: BGTask) {
        // Keepalive chain always continues; the data-sync chain only when enabled.
        rescheduleIfEnabled()
        let work = Task { @MainActor in
            // Session first (cheap, keeps the login alive), then data when enabled.
            if await MiSession.shared.ensureActive() { await MiSession.shared.refreshIfStale() }
            let code = await runOpportunistic()
            print("[BGSync] \(task.identifier) finished status=\(code)")
            task.setTaskCompleted(success: code == SyncOutcome.statusSuccess || code == SyncOutcome.statusSkipped)
        }
        task.expirationHandler = {
            work.cancel()
            Task { @MainActor in SyncEngine.shared.cancel() }
        }
    }
}
