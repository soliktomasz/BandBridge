import AppIntents

/// Shortcuts / Siri entry point for a user-initiated full-range sync
/// (uses the range configured in Settings; does not require Auto-sync ON).
struct SyncBetterMiFitnessIntent: AppIntent {
    static var title: LocalizedStringResource = "Sync BandBridge"
    static var description = IntentDescription("Download the latest Mi Fitness health data and write it to the Health app.")

    /// Runs in the background so time-based automations work without opening the app.
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let outcome = await SyncEngine.shared.runJoining(requireAutoSync: false, requestPermissions: false,
                                                         recordAsBackground: false, userInitiated: true)
        let text: String
        switch outcome {
        case .success: text = L10n.outcomeSuccessDetail
        case .partialSuccess: text = L10n.outcomePartialDetail
        case .skipped: text = L10n.outcomeNothingToDo
        case .notLoggedIn: text = L10n.outcomePleaseSignIn
        case .healthUnavailable: text = L10n.outcomeHealthUnavailable
        case .cancelled: text = L10n.outcomeStopped
        default: text = L10n.outcomeCouldNotFinish
        }
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

/// Publishes the intent to the Shortcuts app and Siri suggestions.
struct BetterMiFitnessSyncShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SyncBetterMiFitnessIntent(),
            phrases: [
                "Sync \(.applicationName)",
                "Sync Health with \(.applicationName)",
                "Update Health from \(.applicationName)",
            ],
            shortTitle: "Sync BandBridge",
            systemImageName: "heart.text.square"
        )
    }
}
