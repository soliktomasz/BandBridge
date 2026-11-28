import Foundation
import Security

/// Mi tokens live in the Keychain (readable after first unlock so background tasks work).
enum CredentialVault {
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                               kSecAttrService as String: "com.bettermifitness.sync.credentials"]

    static func load() -> MiCredentials? {
        var q = query
        q[kSecReturnData as String] = true
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(MiCredentials.self, from: data)
    }

    static func save(_ c: MiCredentials) {
        guard let data = try? JSONEncoder().encode(c) else { return }
        let attrs: [String: Any] = [kSecValueData as String: data,
                                    kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        if SecItemUpdate(query as CFDictionary, attrs as CFDictionary) == errSecItemNotFound {
            SecItemAdd(query.merging(attrs) { $1 } as CFDictionary, nil)
        }
    }

    static func clear() { SecItemDelete(query as CFDictionary) }
}

/// Non-secret settings and last-run status (UserDefaults; observe `UserDefaults.didChangeNotification`).
enum Prefs {
    static let allMetricKeys = ["heart_rate", "resting_heart_rate", "sleep", "hrv", "steps", "distance", "active_calories",
                                "spo2", "weight", "workouts", "blood_pressure", "temperature", "vo2_max"]
    private static var d: UserDefaults { .standard }

    static var autoSync: Bool { get { d.bool(forKey: "auto_sync") } set { d.set(newValue, forKey: "auto_sync") } }
    static var enabledMetrics: Set<String> {
        get { (d.stringArray(forKey: "enabled_metrics")).map(Set.init) ?? Set(allMetricKeys) }
        set { d.set(Array(newValue).sorted(), forKey: "enabled_metrics") }
    }
    static var syncRangeDays: Int {
        get { d.object(forKey: "sync_range_days") as? Int ?? 7 }
        set { d.set(newValue, forKey: "sync_range_days") }
    }
    static var lastSync: Date? { get { d.object(forKey: "last_sync_time") as? Date } set { d.set(newValue, forKey: "last_sync_time") } }
    static var lastSyncStatus: String? { d.string(forKey: "last_sync_status") }
    static var lastSyncMessage: String? { d.string(forKey: "last_sync_message") }
    static var lastBackgroundSync: Date? {
        get { d.object(forKey: "last_background_sync_time") as? Date }
        set { d.set(newValue, forKey: "last_background_sync_time") }
    }
    static var lastBackgroundStatus: String? { d.string(forKey: "last_background_sync_status") }
    static var lastBackgroundMessage: String? { d.string(forKey: "last_background_sync_message") }

    static func setOutcome(background: Bool, status: String, message: String?) {
        let prefix = background ? "last_background_sync" : "last_sync"
        d.set(status, forKey: "\(prefix)_status")
        d.set(message?.nonBlank.map { String($0.prefix(400)) }, forKey: "\(prefix)_message")
    }

    /// Stable device identity reused for every login/OTP/browser URL/refresh (never blanked on logout).
    static var deviceId: String { get { d.string(forKey: "device_id") ?? "" } set { if !newValue.isBlank { d.set(newValue, forKey: "device_id") } } }
    static func ensureDeviceId() -> String {
        if !deviceId.isBlank { return deviceId }
        deviceId = PassportAuthUtils.generateDeviceId()
        return deviceId
    }

    static var sessionRefreshedAt: Int64? { d.object(forKey: "session_refreshed_at") as? Int64 }

    /// Persist after a fresh login or passport refresh (the moment Xiaomi last rotated passToken).
    static func saveCredentials(_ c: MiCredentials) {
        d.set(Int64(Date().timeIntervalSince1970), forKey: "session_refreshed_at")
        if !c.deviceId.isBlank { deviceId = c.deviceId }
        let login = MiRegion.normalize(c.region)
        d.set(login, forKey: "login_region")
        if d.string(forKey: "region")?.nonBlank == nil { d.set(login, forKey: "region") }
        CredentialVault.save(c)
    }

    /// Stored credentials with the effective (discovered) region applied.
    static func loadCredentials() -> MiCredentials? {
        guard var c = CredentialVault.load() else { return nil }
        c.region = MiRegion.normalize(d.string(forKey: "region") ?? d.string(forKey: "login_region"))
        if c.deviceId.isBlank { c.deviceId = deviceId }
        return c
    }

    static func setDiscoveredRegion(_ r: MiRegion.DiscoveryResult) {
        d.set(MiRegion.normalize(r.region), forKey: "region")
        d.set(r.source.rawValue, forKey: "region_discovery_source")
        d.set(r.latestEpochSec, forKey: "region_latest_epoch")
    }

    /// Logout: wipe everything but the trusted device id (next sign-in stays the same install, no repeat OTP).
    static func clearAll() {
        let keep = ensureDeviceId()
        if let bundle = Bundle.main.bundleIdentifier { d.removePersistentDomain(forName: bundle) }
        deviceId = keep
        CredentialVault.clear()
    }
}

enum SessionRefreshResult: Equatable {
    case success
    case needsReLogin(String)
    case needsVerification(String, notificationUrl: String?)
    case transientFailure(String)

    var userMessage: String {
        switch self {
        case .success: return "Session renewed"
        case .needsReLogin(let r): return r.nonBlank ?? "Session expired — sign in again"
        case .needsVerification(let r, _): return r.nonBlank ?? "Xiaomi requires re-verification — sign in again"
        case .transientFailure(let r): return r.nonBlank ?? "Could not renew session — try again"
        }
    }
}

/// Current Mi API session; refreshes are single-flight so concurrent failures don't stampede passport.
actor MiSession {
    static let shared = MiSession()
    /// Roll the passport session forward at least daily (Xiaomi retires superseded passTokens).
    static let proactiveRefreshAfter: Int64 = 86_400

    private(set) var api: MiDirectApi?
    private var refreshTask: Task<SessionRefreshResult, Never>?
    private let auth = MiAuth()

    var isActive: Bool { api != nil }

    func activate(_ c: MiCredentials) { api = MiDirectApi(client: MiDataClient(credentials: c)) }
    func clear() { api = nil }

    /// Loads persisted credentials into memory. False when not signed in.
    func ensureActive() -> Bool {
        if api != nil { return true }
        guard let c = Prefs.loadCredentials(), !c.serviceToken.isBlank, !c.userId.isBlank, !c.ssecurity.isBlank else { return false }
        activate(c)
        return true
    }

    func reloadFromStore() {
        if let c = Prefs.loadCredentials() { activate(c) }
    }

    func refresh() async -> SessionRefreshResult {
        if let t = refreshTask { return await t.value }
        let t = Task { await doRefresh() }
        refreshTask = t
        let r = await t.value
        refreshTask = nil
        return r
    }

    private func doRefresh() async -> SessionRefreshResult {
        guard let current = Prefs.loadCredentials() else { return .needsReLogin("No saved credentials") }
        #if DEBUG
        if DemoAccount.isDemo(current) { return .success }
        #endif
        if current.passToken.isBlank { return .needsReLogin("No passToken saved — sign in again to stay connected across days") }
        if current.deviceId.isBlank { return .needsReLogin("No deviceId saved — sign in again") }
        do {
            let refreshed = try await auth.refreshWithPassToken(current)
            Prefs.saveCredentials(refreshed)
            activate(Prefs.loadCredentials() ?? refreshed)
            return .success
        } catch let e as MiAuthError {
            switch e.kind {
            case .missingPassToken, .missingDeviceId, .invalidCredential: return .needsReLogin(e.message)
            case .needsVerification: return .needsVerification(e.message, notificationUrl: e.notificationUrl)
            case .stsFailed, .generic: return .transientFailure(e.message)
            }
        } catch {
            return .transientFailure(error.localizedDescription)
        }
    }

    /// A missing stamp or one in the future (clock moved back) counts as stale.
    static func isStale(lastRefresh: Int64?, now: Int64, maxAge: Int64 = proactiveRefreshAfter) -> Bool {
        guard let last = lastRefresh else { return true }
        let age = now - last
        return age < 0 || age >= maxAge
    }

    /// Opportunistic keepalive; failures are swallowed (the lazy 401 path reports real problems).
    func refreshIfStale() async {
        guard Self.isStale(lastRefresh: Prefs.sessionRefreshedAt, now: HealthTimePolicy.now()),
              let c = Prefs.loadCredentials(), !c.passToken.isBlank, !c.deviceId.isBlank else { return }
        _ = await refresh()
    }
}
