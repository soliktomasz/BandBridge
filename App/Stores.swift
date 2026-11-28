import Combine
import Foundation

/// SF Symbol names for Mi metric keys.
enum MetricSymbol {
    static func name(for key: String) -> String {
        switch key {
        case "heart_rate", "hrv": return "heart.fill"
        case "resting_heart_rate": return "heart.circle"
        case "sleep": return "bed.double.fill"
        case "steps": return "figure.walk"
        case "distance": return "ruler"
        case "active_calories": return "flame.fill"
        case "spo2", "blood_pressure": return "drop.fill"
        case "weight": return "scalemass.fill"
        case "workouts", "vo2_max": return "figure.run"
        case "temperature": return "thermometer.medium"
        default: return "circle.grid.2x2"
        }
    }
}

/// Re-runs `body` whenever settings or the sync engine change.
@MainActor
private func observeAppState(_ body: @escaping @MainActor () -> Void) -> AnyCancellable {
    NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).map { _ in () }
        .merge(with: SyncEngine.shared.objectWillChange.map { _ in () })
        .receive(on: DispatchQueue.main)
        .sink { _ in body() }
}

// MARK: - Login

@MainActor
final class LoginStore: ObservableObject {
    @Published private(set) var step: String = "Credentials"
    @Published var email: String = ""
    @Published var password: String = ""
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var otpMaskedTarget = ""
    @Published private(set) var loginSucceeded = false
    /// Per-install browser login URL (carries the stable d= device id).
    @Published private(set) var browserLoginUrl = ""
    @Published private(set) var captchaImage: Data?
    @Published private(set) var captchaLoading = false

    private let auth = MiAuth()
    private var captchaIck = ""
    private var otp: OtpChallenge?
    private var captcha: CaptchaChallenge?
    /// Back from browser returns to OTP only when the user chose browser from the OTP step.
    private var browserBackGoesToOtp = false

    func onEmailChange(_ v: String) { email = v }
    func onPasswordChange(_ v: String) { password = v }

    private func browserUrl() -> String { auth.buildLoginUrl(deviceId: Prefs.ensureDeviceId()) }

    private func toBrowser(_ message: String?, masked: String = "") {
        isLoading = false
        step = "BrowserFallback"
        otpMaskedTarget = masked
        browserLoginUrl = browserUrl()
        errorMessage = message
    }

    func signIn() {
        let e = email.trimmingCharacters(in: .whitespaces)
        guard !e.isBlank, !password.isBlank else { return }
        if DemoAccount.isReviewLogin(email: e, password: password) { return signInDemo() }
        run { try await self.handle(self.auth.login(email: e, password: self.password, deviceId: Prefs.ensureDeviceId())) }
    }

    func signInDemo() { run { await self.persistAndSucceed(DemoAccount.credentials) } }

    private func run(_ body: @escaping @MainActor () async throws -> Void) {
        isLoading = true
        errorMessage = nil
        Task {
            do { try await body() } catch {
                isLoading = false
                errorMessage = error.localizedDescription.nonBlank ?? L10n.loginFailed
            }
        }
    }

    private func handle(_ result: LoginResult) async throws {
        switch result {
        case .success(let c): await persistAndSucceed(c)
        case .captchaRequired(let ch):
            otp = nil
            enterCaptcha(ch, error: nil)
        case .otpRequired(let ch):
            otp = ch
            captcha = nil
            browserBackGoesToOtp = false
            // No email OTP exists without notificationUrl: browser is the only path.
            guard !ch.notificationUrl.isBlank else { otp = nil; return toBrowser(L10n.loginBrowserRequired) }
            do {
                try await ch.sendOtp()
                isLoading = false
                step = "Otp"
                otpMaskedTarget = ch.maskedTarget
            } catch {
                // OTP send failed (rate limit): browser bypasses OTP with the trusted id.
                otp = nil
                toBrowser(error.localizedDescription.nonBlank ?? L10n.loginSendCodeFailed)
            }
        }
    }

    func verifyOtp(_ code: String) {
        guard let ch = otp else { return }
        isLoading = true
        errorMessage = nil
        Task {
            do { await persistAndSucceed(try await ch.verifyOtp(code)) } catch {
                let msg = error.localizedDescription.nonBlank ?? L10n.loginVerificationFailed
                if ["OTP_ACCEPTED_NEEDS_BROWSER", "still require", "still won't", "browser login"].contains(where: { msg.localizedCaseInsensitiveContains($0) }) {
                    browserBackGoesToOtp = true
                    toBrowser(L10n.loginBrowserRequired)
                } else {
                    isLoading = false
                    errorMessage = msg
                }
            }
        }
    }

    func resendOtp() {
        errorMessage = nil
        Task {
            do {
                try await otp?.sendOtp()
                errorMessage = L10n.loginCodeResent
            } catch { errorMessage = L10n.loginResendFailed(error.localizedDescription) }
        }
    }

    /// Parks a picture challenge and loads its image (each fetch rotates image + ick).
    private func enterCaptcha(_ ch: CaptchaChallenge, error: String?) {
        captcha = ch
        isLoading = false
        step = "Captcha"
        errorMessage = error
        loadCaptchaImage(ch)
    }

    private func loadCaptchaImage(_ ch: CaptchaChallenge) {
        captchaLoading = true
        Task {
            do {
                let img = try await ch.fetchImage()
                captchaImage = img.bytes
                captchaIck = img.ick
            } catch { errorMessage = error.localizedDescription.nonBlank ?? L10n.loginCaptchaLoadFailed }
            captchaLoading = false
        }
    }

    func refreshCaptcha() {
        guard let ch = captcha, !captchaLoading else { return }
        errorMessage = nil
        loadCaptchaImage(ch)
    }

    func submitCaptcha(_ code: String) {
        guard let ch = captcha else { return }
        let trimmed = code.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { errorMessage = L10n.loginCaptchaEmpty; return }
        guard !captchaIck.isBlank else { errorMessage = L10n.loginCaptchaLoadFailed; return }
        let ick = captchaIck
        run {
            let result = try await ch.submitCode(trimmed, ick: ick)
            if case .captchaRequired(let next) = result { return self.enterCaptcha(next, error: L10n.loginCaptchaWrong) }
            try await self.handle(result)
        }
    }

    func goBackFromCaptcha() {
        captcha = nil
        step = "Credentials"
        errorMessage = nil
        captchaImage = nil
        captchaIck = ""
        captchaLoading = false
    }

    /// The pasted STS URL only carries the browser-trusted device id (d=): adopt it, then retry password login on it.
    func completeBrowserLogin(_ callbackUrl: String) {
        let cleaned = callbackUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isBlank else { errorMessage = "Paste the full redirect URL from the address bar first."; return }
        let device = Self.extractDeviceId(cleaned)
        guard !device.isBlank else { errorMessage = "That URL has no device id (d=…). Copy the full address bar URL."; return }
        Prefs.deviceId = device
        let e = email.trimmingCharacters(in: .whitespaces)
        guard !e.isBlank, !password.isBlank else {
            errorMessage = "Enter your email and password first, then paste the browser URL."
            return
        }
        run {
            switch try await self.auth.login(email: e, password: self.password, deviceId: device) {
            case .success(let c): await self.persistAndSucceed(c)
            case .otpRequired(let ch):
                self.otp = ch
                self.browserBackGoesToOtp = false
                self.toBrowser(ch.notificationUrl.nonBlank ?? L10n.loginBrowserRequired, masked: ch.maskedTarget)
            case .captchaRequired(let ch):
                self.otp = nil
                self.enterCaptcha(ch, error: nil)
            }
        }
    }

    static func extractDeviceId(_ url: String) -> String {
        guard let line = url.components(separatedBy: .newlines).first(where: { !$0.isBlank })?.trimmingCharacters(in: .whitespaces) else { return "" }
        for p in [#"[?&]d=([^&]+)"#, #"[?&]deviceId=([^&]+)"#, #"[?&]device_id=([^&]+)"#] {
            if let r = line.range(of: p, options: .regularExpression) {
                let v = String(line[r]).after("=")
                if !v.isBlank { return v }
            }
        }
        return ""
    }

    func goToBrowserFallback() {
        browserBackGoesToOtp = otp != nil
        step = "BrowserFallback"
        errorMessage = nil
        browserLoginUrl = browserUrl()
    }

    func goBackFromBrowser() {
        if browserBackGoesToOtp && otp != nil {
            step = "Otp"
            errorMessage = nil
            return
        }
        goBackToCredentials()
    }

    func goBackToCredentials() {
        otp = nil
        captcha = nil
        browserBackGoesToOtp = false
        step = "Credentials"
        errorMessage = nil
        otpMaskedTarget = ""
        browserLoginUrl = ""
        captchaImage = nil
        captchaIck = ""
        captchaLoading = false
    }

    func consumeLoginSuccess() { loginSucceeded = false }

    private func persistAndSucceed(_ c: MiCredentials) async {
        if c.passToken.isBlank {
            isLoading = false
            errorMessage = "Login did not return a passToken, so the app cannot stay signed in across days. Try again or use the other login method."
            return
        }
        if c.deviceId.isBlank {
            isLoading = false
            errorMessage = "Login missing device id — try again."
            return
        }
        await MiSession.shared.activate(c)
        Prefs.saveCredentials(c)
        // Pick the health cloud shard that actually holds the newest samples.
        Prefs.setDiscoveredRegion(await MiRegionDiscovery.discover(c))
        await MiSession.shared.reloadFromStore()
        isLoading = false
        loginSucceeded = true
        errorMessage = nil
        step = "Credentials"
        browserLoginUrl = ""
    }
}

// MARK: - Health readiness shared by Home / Settings

@MainActor
private func openHealthFlow(_ health: HealthKitWriter) async {
    try? await health.requestPermissions()
    if !health.hasWritePermissions() { health.openHealthService() }
}

// MARK: - Home

@MainActor
final class HomeStore: ObservableObject {
    struct HomeSnapshot {
        var profileName: String = L10n.homeAccount
        var profileError: String?
        var lastSyncLabel: String = L10n.homeNever
        var lastSyncStatusTitle: String = L10n.outcomeNotSynced
        var lastSyncDetail: String = L10n.outcomeIdleDetail
        var lastSyncIsError = false
        var lastSyncIsWarning = false
        var lastBackgroundLabel: String = L10n.homeNever
        var lastBackgroundDetail: String = L10n.outcomeIdleDetail
        var lastBackgroundIsError = false
        var enabledMetricsCount: Int32 = 0
        var enabledMetrics: Set<String> = []
        /// Metrics whose latest run in this app session failed (engine progress is in-memory only).
        var failedMetrics: Set<String> = []
        var totalMetricsCount: Int32 = Int32(Prefs.allMetricKeys.count)
        var rangeDays: Int32 = 7
        var autoSync = false
        var canSync = true
        var isSyncing = false
        var healthServiceName: String = HealthKitWriter.serviceName
        var healthReady = true
        var healthStatusTitle = ""
        var healthStatusDetail = ""
        var healthNeedsAction = false
        var loggedOut = false
    }

    @Published private(set) var state = HomeSnapshot()
    private var profileName: String?
    private var profileError: String?
    private var health = HealthReadiness(available: true, permissionsGranted: true)
    private var loggedOut = false
    private var sub: AnyCancellable?

    init() {
        sub = observeAppState { [weak self] in self?.rebuild() }
        rebuild()
    }

    private func rebuild() {
        let enabled = Prefs.enabledMetrics
        var s = HomeSnapshot()
        s.profileName = profileName?.nonBlank ?? L10n.homeAccount
        s.profileError = profileError
        s.lastSyncLabel = RelativeTime.format(Prefs.lastSync)
        s.lastSyncStatusTitle = SyncOutcomeLabels.title(Prefs.lastSyncStatus)
        s.lastSyncDetail = SyncOutcomeLabels.detail(Prefs.lastSyncStatus, Prefs.lastSyncMessage)
        s.lastSyncIsError = SyncOutcomeLabels.isError(Prefs.lastSyncStatus)
        s.lastSyncIsWarning = SyncOutcomeLabels.isWarning(Prefs.lastSyncStatus)
        s.lastBackgroundLabel = RelativeTime.format(Prefs.lastBackgroundSync)
        s.lastBackgroundDetail = SyncOutcomeLabels.detail(Prefs.lastBackgroundStatus, Prefs.lastBackgroundMessage)
        s.lastBackgroundIsError = SyncOutcomeLabels.isError(Prefs.lastBackgroundStatus)
        s.enabledMetricsCount = Int32(enabled.count)
        s.enabledMetrics = enabled
        s.failedMetrics = Set(SyncEngine.shared.progress.compactMap { key, state in
            if case .error = state { return key } else { return nil }
        })
        s.rangeDays = Int32(Prefs.syncRangeDays)
        s.autoSync = Prefs.autoSync
        s.canSync = !enabled.isEmpty
        s.isSyncing = SyncEngine.shared.isRunning
        s.healthReady = health.isReady
        s.healthStatusTitle = health.statusTitle
        s.healthStatusDetail = health.statusDetail
        s.healthNeedsAction = !health.isReady
        s.loggedOut = loggedOut
        state = s
    }

    func refresh() {
        loadProfile()
        health = SyncEngine.shared.health.readiness()
        rebuild()
    }

    private func loadProfile() {
        Task {
            guard let api = await MiSession.shared.api else { profileError = L10n.homeSignedIn; return rebuild() }
            do {
                profileName = try await api.profile().name
                profileError = nil
            } catch MiApiError.authExpired {
                let r = await MiSession.shared.refresh()
                if r == .success, let fresh = await MiSession.shared.api {
                    do { profileName = try await fresh.profile().name; profileError = nil } catch { profileError = error.localizedDescription }
                } else { profileError = r.userMessage }
            } catch { profileError = error.localizedDescription.nonBlank ?? L10n.homeSignedIn }
            rebuild()
        }
    }

    func openHealth() {
        Task {
            await openHealthFlow(SyncEngine.shared.health)
            health = SyncEngine.shared.health.readiness()
            rebuild()
        }
    }

    /// Starts sync if idle; caller navigates to Sync to observe.
    func startSyncIfIdle() {
        guard !SyncEngine.shared.isRunning else { return }
        Task { _ = await SyncEngine.shared.run(requestPermissions: true, resetProgress: true, userInitiated: true) }
    }

    func logout() {
        Task {
            await AppSession.logout()
            loggedOut = true
            rebuild()
        }
    }

    func consumeLoggedOut() { loggedOut = false; rebuild() }
}

// MARK: - Settings

@MainActor
final class SettingsStore: ObservableObject {
    struct Snapshot {
        var enabledMetrics: Set<String> = []
        var rangeDays: Int32 = 7
        var autoSync = false
        var lastBackgroundSyncLabel: String = L10n.homeNever
        var lastBackgroundStatusTitle: String = L10n.outcomeNotSynced
        var lastBackgroundDetail = ""
        var lastBackgroundIsError = false
        var lastSyncLabel: String = L10n.homeNever
        var lastSyncStatusTitle: String = L10n.outcomeNotSynced
        var lastSyncDetail = ""
        var lastSyncIsError = false
        var lastSyncIsWarning = false
        var canTestBgRefresh = false
        var bgTestStatus: String?
        var bgTestRunning = false
        var showShortcutsHelp = true
        var healthServiceName: String = HealthKitWriter.serviceName
        var healthStatusTitle = ""
        var healthStatusDetail = ""
        var healthNeedsAction = false
    }

    @Published private(set) var state = Snapshot()
    let metricKeys = Prefs.allMetricKeys
    let metricLabels = Prefs.allMetricKeys.map(L10n.metric)
    private var health = HealthReadiness(available: true, permissionsGranted: true)
    private var bgTestStatus: String?
    private var bgTestRunning = false
    private var sub: AnyCancellable?

    init() {
        sub = observeAppState { [weak self] in self?.rebuild() }
        refreshHealth()
    }

    private func rebuild() {
        var s = Snapshot()
        s.enabledMetrics = Prefs.enabledMetrics
        s.rangeDays = Int32(Prefs.syncRangeDays)
        s.autoSync = Prefs.autoSync
        s.lastBackgroundSyncLabel = RelativeTime.format(Prefs.lastBackgroundSync)
        s.lastBackgroundStatusTitle = SyncOutcomeLabels.title(Prefs.lastBackgroundStatus)
        s.lastBackgroundDetail = SyncOutcomeLabels.detail(Prefs.lastBackgroundStatus, Prefs.lastBackgroundMessage)
        s.lastBackgroundIsError = SyncOutcomeLabels.isError(Prefs.lastBackgroundStatus)
        s.lastSyncLabel = RelativeTime.format(Prefs.lastSync)
        s.lastSyncStatusTitle = SyncOutcomeLabels.title(Prefs.lastSyncStatus)
        s.lastSyncDetail = SyncOutcomeLabels.detail(Prefs.lastSyncStatus, Prefs.lastSyncMessage)
        s.lastSyncIsError = SyncOutcomeLabels.isError(Prefs.lastSyncStatus)
        s.lastSyncIsWarning = SyncOutcomeLabels.isWarning(Prefs.lastSyncStatus)
        // Debug test control was removed from the original Settings UI; keep it hidden.
        s.canTestBgRefresh = false
        s.bgTestStatus = bgTestStatus
        s.bgTestRunning = bgTestRunning
        s.healthStatusTitle = health.statusTitle
        s.healthStatusDetail = health.statusDetail
        s.healthNeedsAction = !health.isReady
        state = s
    }

    func setMetric(_ key: String, enabled: Bool) {
        var set = Prefs.enabledMetrics
        if enabled { set.insert(key) } else { set.remove(key) }
        Prefs.enabledMetrics = set
    }

    func setRangeDays(_ days: Int) { Prefs.syncRangeDays = days }

    func setAutoSync(_ on: Bool) {
        Prefs.autoSync = on
        if on { BackgroundSyncManager.schedule() } else {
            BackgroundSyncManager.cancel()
            // Staying logged in must not depend on the data-sync toggle.
            BackgroundSyncManager.scheduleRefresh()
        }
    }

    func refreshHealth() {
        health = SyncEngine.shared.health.readiness()
        rebuild()
    }

    func openHealth() {
        Task {
            await openHealthFlow(SyncEngine.shared.health)
            refreshHealth()
        }
    }

    func runBgTest() {
        guard !bgTestRunning, Prefs.autoSync else { return }
        bgTestRunning = true
        bgTestStatus = L10n.settingsRunningRefresh
        rebuild()
        Task {
            let status = await BackgroundSyncManager.runOpportunistic()
            bgTestRunning = false
            switch status {
            case SyncOutcome.statusSuccess: bgTestStatus = L10n.settingsTestOk
            case SyncOutcome.statusPartial: bgTestStatus = L10n.settingsPartialOk
            case SyncOutcome.statusSkipped: bgTestStatus = L10n.settingsSkipped
            case SyncOutcome.statusNotLoggedIn: bgTestStatus = L10n.settingsNotSignedIn
            case SyncOutcome.statusCancelled: bgTestStatus = L10n.settingsCancelled
            default: bgTestStatus = L10n.settingsFailedStatus(status)
            }
            rebuild()
        }
    }

    func logout() { Task { await AppSession.logout() } }
}

// MARK: - Sync

@MainActor
final class SyncStore: ObservableObject {
    struct MetricRow: Identifiable {
        let id: String
        let label: String
        let kind: String
        let text: String
    }

    struct Snapshot {
        var isSyncing = false
        var healthAvailable = true
        var availabilityHint: String?
        var permissionError: String?
        var outcomeMessage: String?
        var outcomeIsWarning = false
        var healthServiceName: String = HealthKitWriter.serviceName
        var rangeDays: Int32 = 7
        var readinessChecked = false
        var metrics: [MetricRow] = []
    }

    @Published private(set) var state = Snapshot()
    private var local = Snapshot()
    private var sub: AnyCancellable?
    private var engine: SyncEngine { .shared }

    init() {
        sub = observeAppState { [weak self] in self?.rebuild() }
        checkReadiness()
        local.readinessChecked = true
        rebuild()
    }

    private func rebuild() {
        var s = local
        s.isSyncing = engine.isRunning
        s.rangeDays = Int32(Prefs.syncRangeDays)
        let enabled = Prefs.enabledMetrics
        s.metrics = Prefs.allMetricKeys.filter(enabled.contains).map { key in
            let (kind, text): (String, String)
            switch engine.progress[key] ?? .idle {
            case .idle: (kind, text) = ("idle", L10n.syncStatusWaiting)
            case .inProgress: (kind, text) = ("progress", L10n.syncStatusSyncing)
            case .success(let n): (kind, text) = ("success", n > 0 ? L10n.syncRecords(n) : L10n.syncStatusDone)
            case .error(let m): (kind, text) = ("error", m)
            }
            return MetricRow(id: key, label: L10n.metric(key), kind: kind, text: text)
        }
        state = s
    }

    /// Health check only; never auto-starts a sync on screen enter.
    private func checkReadiness() {
        let h = engine.health
        local.healthAvailable = h.isAvailable
        local.availabilityHint = !h.isAvailable ? h.availabilityHint()
            : !h.hasWritePermissions() ? (h.availabilityHint() ?? L10n.healthPermissionsIncomplete) : nil
    }

    func startSync() {
        guard !engine.isRunning else { return }
        local.permissionError = nil
        local.outcomeMessage = nil
        local.outcomeIsWarning = false
        rebuild()
        Task {
            switch await engine.run(requestPermissions: true, resetProgress: true, userInitiated: true) {
            case .alreadyRunning: break
            case .failed(let m, _): local.permissionError = m ?? L10n.syncFailed
            case .cancelled: local.permissionError = L10n.outcomeStopped
            case .healthUnavailable:
                local.healthAvailable = false
                local.permissionError = L10n.syncHealthUnavailable(local.healthServiceName)
            case .notLoggedIn: local.permissionError = L10n.syncNotLoggedIn
            case .skipped: local.outcomeMessage = L10n.syncNothingToSync
            case .success: local.outcomeMessage = L10n.syncAllMetricsSynced; local.outcomeIsWarning = false
            case .partialSuccess(let summary): local.outcomeMessage = summary; local.outcomeIsWarning = true
            }
            checkReadiness()
            rebuild()
        }
    }

    func openHealth() {
        Task {
            await openHealthFlow(engine.health)
            checkReadiness()
            rebuild()
        }
    }
}

/// App-level auth lifecycle used by RootView and logout.
enum AppSession {
    /// True when stored credentials can back an API session.
    static func restore() async -> Bool { await MiSession.shared.ensureActive() }

    static func logout() async {
        Prefs.clearAll()
        await MiSession.shared.clear()
        BackgroundSyncManager.cancel()
    }
}
