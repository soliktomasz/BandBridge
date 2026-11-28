import Foundation

enum MetricState: Equatable {
    case idle, inProgress, success(Int), error(String)
}

enum SyncOutcome: Equatable {
    case success, partialSuccess(summary: String), skipped, notLoggedIn, healthUnavailable, alreadyRunning, cancelled
    case failed(String?, retryable: Bool)

    static let statusSuccess = "success", statusPartial = "partial_success", statusSkipped = "skipped",
               statusNotLoggedIn = "not_logged_in", statusHealthUnavailable = "health_unavailable",
               statusCancelled = "cancelled", statusFailed = "failed", statusAlreadyRunning = "already_running"

    var statusCode: String {
        switch self {
        case .success: return Self.statusSuccess
        case .partialSuccess: return Self.statusPartial
        case .skipped: return Self.statusSkipped
        case .notLoggedIn: return Self.statusNotLoggedIn
        case .healthUnavailable: return Self.statusHealthUnavailable
        case .alreadyRunning: return Self.statusAlreadyRunning
        case .cancelled: return Self.statusCancelled
        case .failed: return Self.statusFailed
        }
    }

    var userMessage: String {
        switch self {
        case .success: return L10n.outcomeSuccessDetail
        case .partialSuccess(let s): return s
        case .skipped: return L10n.outcomeNothingNeeded
        case .notLoggedIn: return L10n.outcomeSignInAgain
        case .healthUnavailable: return L10n.outcomeHealthUnavailable
        case .alreadyRunning: return L10n.outcomeRunningDetail
        case .cancelled: return L10n.outcomeStopped
        case .failed(let m, _): return m ?? L10n.outcomeCouldNotFinish
        }
    }
}

/// Labels for persisted outcome status codes.
enum SyncOutcomeLabels {
    static func title(_ status: String?) -> String {
        switch status {
        case SyncOutcome.statusSuccess: return L10n.outcomeUpToDate
        case SyncOutcome.statusPartial: return L10n.outcomeAlmostDone
        case SyncOutcome.statusFailed: return L10n.outcomeCouldNotFinish
        case SyncOutcome.statusNotLoggedIn: return L10n.outcomePleaseSignIn
        case SyncOutcome.statusHealthUnavailable: return L10n.outcomeHealthNeeded
        case SyncOutcome.statusSkipped: return L10n.outcomeNothingToDo
        case SyncOutcome.statusCancelled: return L10n.outcomeStopped
        case SyncOutcome.statusAlreadyRunning: return L10n.outcomeInProgress
        case nil, "": return L10n.outcomeNotSynced
        case let s?: return s.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    static func detail(_ status: String?, _ message: String?) -> String {
        if status?.isEmpty ?? true { return L10n.outcomeIdleDetail }
        if let m = message?.nonBlank { return m }
        switch status {
        case SyncOutcome.statusSuccess: return L10n.outcomeSuccessDetail
        case SyncOutcome.statusPartial: return L10n.outcomePartialDetail
        case SyncOutcome.statusFailed: return L10n.outcomeFailedDetail
        case SyncOutcome.statusNotLoggedIn: return L10n.outcomeLoginDetail
        case SyncOutcome.statusHealthUnavailable: return L10n.outcomeHealthDetail
        case SyncOutcome.statusSkipped: return L10n.outcomeSkippedDetail
        case SyncOutcome.statusCancelled: return L10n.outcomeCancelledDetail
        case SyncOutcome.statusAlreadyRunning: return L10n.outcomeRunningDetail
        default: return title(status)
        }
    }

    static func isWarning(_ s: String?) -> Bool { s == SyncOutcome.statusPartial }
    static func isError(_ s: String?) -> Bool {
        [SyncOutcome.statusFailed, SyncOutcome.statusNotLoggedIn, SyncOutcome.statusHealthUnavailable, SyncOutcome.statusCancelled].contains(s)
    }
}

enum RelativeTime {
    static func format(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return L10n.homeNever }
        let sec = Int(now.timeIntervalSince(date))
        switch sec {
        case ..<60: return L10n.timeJustNow
        case ..<3600: return L10n.timeMinuteAgo(sec / 60)
        case ..<86_400: return sec / 3600 == 1 ? L10n.timeHourOneAgo : L10n.timeHourManyAgo(sec / 3600)
        case ..<172_800: return L10n.timeYesterday
        default: return L10n.timeDayManyAgo(sec / 86_400)
        }
    }
}

/// App-wide sync state + policy for UI, background tasks and Shortcuts. Single-flight.
@MainActor
final class SyncEngine: ObservableObject {
    static let shared = SyncEngine()
    let health = HealthKitWriter()

    @Published private(set) var isRunning = false
    @Published private(set) var progress: [String: MetricState] = [:]
    private var current: Task<SyncOutcome, Never>?

    func cancel() { current?.cancel() }

    /// Joins an in-flight run instead of starting a second one (background + Shortcuts + foreground).
    func runJoining(rangeDaysOverride: Int = 0, requireAutoSync: Bool, requestPermissions: Bool,
                    recordAsBackground: Bool, userInitiated: Bool) async -> SyncOutcome {
        if let current { return await current.value }
        return await run(rangeDaysOverride: rangeDaysOverride, requireAutoSync: requireAutoSync, requestPermissions: requestPermissions,
                         recordAsBackground: recordAsBackground, resetProgress: false, userInitiated: userInitiated)
    }

    /// - Parameters:
    ///   - rangeDaysOverride: > 0 overrides the user range (1-day background refresh)
    ///   - userInitiated: missing login → `.notLoggedIn` instead of `.skipped`
    func run(rangeDaysOverride: Int = 0, requireAutoSync: Bool = false, requestPermissions: Bool = true,
             recordAsBackground: Bool = false, resetProgress: Bool = false, userInitiated: Bool = true) async -> SyncOutcome {
        guard current == nil else { return .alreadyRunning }
        isRunning = true
        let task = Task { () -> SyncOutcome in
            let outcome = await runInternal(rangeDaysOverride, requireAutoSync, requestPermissions, recordAsBackground, resetProgress, userInitiated)
            return Task.isCancelled ? .cancelled : outcome
        }
        current = task
        let outcome = await task.value
        // Skipped = no work ran; keep the last real result.
        if outcome != .skipped {
            Prefs.setOutcome(background: recordAsBackground, status: outcome.statusCode, message: outcome.userMessage)
            if recordAsBackground { Prefs.lastBackgroundSync = Date() }
        }
        current = nil
        isRunning = false
        return outcome
    }

    private func runInternal(_ rangeOverride: Int, _ requireAutoSync: Bool, _ requestPermissions: Bool,
                             _ recordAsBackground: Bool, _ resetProgress: Bool, _ userInitiated: Bool) async -> SyncOutcome {
        let notLoggedIn: SyncOutcome = userInitiated && !requireAutoSync ? .notLoggedIn : .skipped
        guard await MiSession.shared.ensureActive() else { return notLoggedIn }
        // Keep the passToken rotation chain alive even when the run ends up skipped.
        await MiSession.shared.refreshIfStale()
        if requireAutoSync && !Prefs.autoSync { return .skipped }
        guard health.isAvailable else { return .healthUnavailable }
        if requestPermissions {
            do { try await health.requestPermissions() } catch {
                return .failed(error.localizedDescription, retryable: false)
            }
        }
        let enabled = Prefs.enabledMetrics
        if enabled.isEmpty { return .skipped }
        let days = rangeOverride > 0 ? rangeOverride : Prefs.syncRangeDays
        if resetProgress { progress = [:] }

        let now = Int64(Date().timeIntervalSince1970)
        let repo = SyncRepository(health: health) { [weak self] key, state in
            await MainActor.run { self?.progress[key] = state }
        }
        let result = await repo.syncAll(from: now - Int64(days) * 86_400, to: now, enabled: enabled)
        if Task.isCancelled { return .cancelled }
        if result.attempted == 0 { return .skipped }
        if result.succeeded > 0 {
            Prefs.lastSync = Date()
            if recordAsBackground { Prefs.lastBackgroundSync = Date() }
        }
        if result.failed == 0 { return .success }
        if result.succeeded > 0 { return .partialSuccess(summary: result.summary) }
        if result.hadAuthFailure && userInitiated && !requireAutoSync { return .notLoggedIn }
        return .failed(result.summary, retryable: !result.hadAuthFailure && result.hadRetryableFailure)
    }
}

struct SyncRunResult {
    var attempted = 0, succeeded = 0, failed = 0, totalRecords = 0
    var hadRetryableFailure = false, hadAuthFailure = false
    var errors: [String] = []

    var summary: String {
        if attempted == 0 { return L10n.outcomeNothingToDo }
        if failed == 0 { return L10n.outcomeSuccessDetail }
        if succeeded > 0 { return L10n.outcomePartialLabel + (errors.first.map { " — \($0)" } ?? "") }
        return errors.first ?? L10n.outcomeCouldNotFinish
    }
}

/// Mi fetch → parse → HealthKit write. Metrics fail independently; one auth refresh heals the whole run.
actor SyncRepository {
    private let health: HealthKitWriter
    private let report: (String, MetricState) async -> Void
    private var refreshFlight: Task<SessionRefreshResult, Never>?
    private var refreshMessage: String?
    private var refreshRetryable = false
    private var sawAuthFailure = false
    private var retryable: [Bool] = []
    private var states: [String: MetricState] = [:]
    // shortcut: no request semaphore (Kotlin capped Mi calls at 3 concurrent); metrics run in small waves instead.

    init(health: HealthKitWriter, report: @escaping (String, MetricState) async -> Void) {
        self.health = health
        self.report = report
    }

    private func api() async throws -> MiDirectApi {
        guard let api = await MiSession.shared.api else { throw MiApiError.authExpired("Not logged in") }
        return api
    }

    func syncAll(from: Int64, to: Int64, enabled: Set<String>) async -> SyncRunResult {
        func on(_ k: String) -> Bool { enabled.contains(k) }
        let wantsOverlap = on("workouts") && (on("steps") || on("distance") || on("active_calories"))

        // Shared rows, fetched once. Failures surface inside the metrics that need them.
        async let sleepRows: Result<[RawFitnessEntry], Error> = on("sleep") || on("hrv")
            ? catching { try await self.api().latest("sleep,watch_night_sleep,watch_daytime_sleep", limit: 30) } : .success([])
        async let stepsRows: Result<[RawFitnessEntry], Error> = on("steps") || on("distance")
            ? catching { try await self.api().fetchAll("steps", from: from, to: to) } : .success([])
        async let hrRows: [RawFitnessEntry] = on("heart_rate") || on("workouts")
            ? ((try? await self.api().fetchAll("heart_rate", from: from, to: to)) ?? [])
              + ((try? await self.api().fetchAll("single_heart_rate", from: from, to: to)) ?? []) : []
        async let overlap: [WorkoutSession] = wantsOverlap
            ? ((try? await MiFitnessParsers.parseWorkouts(self.api().sportRecords(from: from, to: to))) ?? []) : []

        let sleep = await sleepRows, steps = await stepsRows, hr = await hrRows, workoutsForOverlap = await overlap
        let hrSamples = MiFitnessParsers.parseHeartRateSamples(hr)

        await withTaskGroup(of: Void.self) { g in
            if on("resting_heart_rate") {
                g.addTask { await self.metric("resting_heart_rate") {
                    let s = MiFitnessParsers.parseRestingHeartRateSamples(try await self.api().latest("resting_heart_rate", limit: 30))
                    try await self.health.writeHeartRate(s, resting: true)
                    return s.count
                } }
            }
            if on("heart_rate") {
                g.addTask { await self.metric("heart_rate") {
                    let latest = (try? await self.api().latest("single_heart_rate", limit: 30)) ?? []
                    let s = MiFitnessParsers.parseHeartRateSamples(hr + latest)
                    try await self.health.writeHeartRate(s)
                    return s.count
                } }
            }
            if on("sleep") {
                g.addTask { await self.metric("sleep") {
                    let s = MiFitnessParsers.parseSleepSessions(try sleep.get())
                    try await self.health.writeSleep(s)
                    return s.count
                } }
            }
            if on("hrv") {
                g.addTask { await self.metric("hrv") {
                    let s = MiFitnessParsers.parseHrvSamples(try sleep.get())
                    try await self.health.writeHrv(s)
                    return s.count
                } }
            }
            if on("steps") {
                g.addTask { await self.metric("steps") {
                    let r = HealthDataNormalizer.subtractWorkoutSteps(MiFitnessParsers.parseHourlySteps(try steps.get()), workoutsForOverlap)
                    try await self.health.writeSteps(r)
                    return r.count
                } }
            }
            if on("distance") {
                g.addTask { await self.metric("distance") {
                    let r = HealthDataNormalizer.subtractWorkoutDistance(MiFitnessParsers.parseHourlyDistanceFromSteps(try steps.get()), workoutsForOverlap)
                    try await self.health.writeDistance(r)
                    return r.count
                } }
            }
            if on("active_calories") {
                g.addTask { await self.metric("active_calories") {
                    let raw = try await self.api().fetchAll("calories", from: from, to: to)
                    let r = HealthDataNormalizer.subtractWorkoutCalories(MiFitnessParsers.parseHourlyActiveCalories(raw), workoutsForOverlap)
                    try await self.health.writeActiveCalories(r)
                    return r.count
                } }
            }
            if on("spo2") {
                g.addTask { await self.metric("spo2") {
                    let api = try await self.api()
                    let rows = try await api.fetchAll("spo2", from: from, to: to)
                        + ((try? await api.fetchAll("single_spo2", from: from, to: to)) ?? [])
                        + ((try? await api.latest("single_spo2", limit: 30)) ?? [])
                    let s = MiFitnessParsers.parseSpO2Samples(rows)
                    try await self.health.writeSpO2(s)
                    return s.count
                } }
            }
            if on("weight") { g.addTask { await self.metric("weight") { try await self.syncWeight() } } }
            if on("workouts") {
                g.addTask { await self.metric("workouts") {
                    let api = try await self.api()
                    let parsed = MiFitnessParsers.parseWorkouts(try await api.sportRecords(from: from, to: to))
                    var sessions: [WorkoutSession] = []
                    for w in parsed { sessions.append(await self.enrich(w, hrSamples, api)) }
                    await self.health.writeWorkouts(sessions)
                    return sessions.count
                } }
            }
            if on("blood_pressure") {
                g.addTask { await self.metric("blood_pressure") {
                    let api = try await self.api()
                    // Fitness key + medical key (medical endpoints may 404 for some regions).
                    let rows = try await api.fetchAll("blood_pressure", from: from, to: to)
                        + ((try? await api.fetchAll("mc_blood_pressure", from: from, to: to, medical: true)) ?? [])
                        + ((try? await api.latest("mc_blood_pressure", limit: 30, medical: true)) ?? [])
                    let s = MiFitnessParsers.parseBloodPressureSamples(rows)
                    try await self.health.writeBloodPressure(s)
                    return s.count
                } }
            }
            if on("temperature") {
                g.addTask { await self.metric("temperature") {
                    let api = try await self.api()
                    let rows = try await api.fetchAll("temperature_characteristic", from: from, to: to)
                        + ((try? await api.latest("single_temperature", limit: 30)) ?? [])
                    let s = MiFitnessParsers.parseTemperatureSamples(rows)
                    try await self.health.writeTemperature(s)
                    return s.count
                } }
            }
            if on("vo2_max") {
                g.addTask { await self.metric("vo2_max") {
                    let api = try await self.api()
                    let rows = try await api.fetchAll("vo2_max", from: from, to: to) + ((try? await api.latest("vo2_max", limit: 30)) ?? [])
                    let s = MiFitnessParsers.parseVo2MaxSamples(rows)
                    try await self.health.writeVo2Max(s)
                    return s.count
                } }
            }
        }

        var r = SyncRunResult(hadRetryableFailure: retryable.contains(true), hadAuthFailure: sawAuthFailure)
        for key in enabled {
            switch states[key] {
            case .success(let n)?: r.succeeded += 1; r.totalRecords += n
            case .error(let m)?: r.failed += 1; r.errors.append(m)
            default: break
            }
        }
        r.attempted = r.succeeded + r.failed
        return r
    }

    private func catching<T>(_ f: () async throws -> T) async -> Result<T, Error> {
        do { return .success(try await f()) } catch { return .failure(error) }
    }

    /// Bidirectional latest-only weight: newest side wins (Mi ⇄ Apple Health).
    private func syncWeight() async throws -> Int {
        let api = try await api()
        var mi = (try? HealthDataNormalizer.normalizeWeight(MiFitnessParsers.parseWeightMeasurements(await api.latest("weight", limit: 5))))?
            .max { $0.timestamp < $1.timestamp }
        if mi == nil {
            mi = (try? HealthDataNormalizer.normalizeWeight(MiFitnessParsers.parseWeightMeasurements(
                await api.fetchAll("weight", from: 0, to: HealthTimePolicy.now()))))?.max { $0.timestamp < $1.timestamp }
        }
        let hk = await health.readLatestWeight()
        func upload(_ m: WeightMeasurement) async throws -> Int {
            guard try await api.uploadWeight(m) else { throw MiApiError.unexpected("Mi weight upload failed") }
            return 1
        }
        switch (mi, hk) {
        case (nil, nil): return 0
        case (nil, let h?): return try await upload(h)
        case (let m?, nil): try await health.writeWeight([m]); return 1
        case (let m?, let h?):
            let delta = h.timestamp - m.timestamp
            if abs(delta) < 60 && abs(h.weightKg - m.weightKg) < 0.05 { return 0 }
            if delta > 0 { return try await upload(h) }
            if delta < 0 { try await health.writeWeight([m]); return 1 }
            return 0
        }
    }

    /// Cloud HR overlap + FDS GPS/record/recover; failures keep partial detail.
    private func enrich(_ w: WorkoutSession, _ hr: [HeartRateSample], _ api: MiDirectApi) async -> WorkoutSession {
        var out = w
        let fromCloud = MiFitnessParsers.heartRateInWindow(hr, start: w.startTime, end: w.endTime)
        if fromCloud.count > out.heartRateSeries.count { out.heartRateSeries = fromCloud }
        if !(w.gpsDeviceSid?.isBlank ?? true) { out = await api.enrichWorkoutDetails(out) }
        if fromCloud.count > out.heartRateSeries.count { out.heartRateSeries = fromCloud }
        return out
    }

    private func set(_ key: String, _ s: MetricState) async {
        states[key] = s
        await report(key, s)
    }

    private func metric(_ key: String, _ block: @escaping () async throws -> Int) async {
        await set(key, .inProgress)
        do {
            await set(key, .success(try await withAuthRetry(block)))
        } catch {
            switch error {
            case MiApiError.authExpired: sawAuthFailure = true; retryable.append(refreshRetryable)
            case let e as MiApiError: retryable.append(e.isRetryable)
            default: retryable.append(true)
            }
            await set(key, .error(friendly(error)))
        }
    }

    /// Every metric hitting AuthExpired joins one shared refresh, then retries once.
    private func withAuthRetry(_ block: () async throws -> Int) async throws -> Int {
        do { return try await block() } catch MiApiError.authExpired {
            sawAuthFailure = true
            let flight = refreshFlight ?? Task { await MiSession.shared.refresh() }
            refreshFlight = flight
            let r = await flight.value
            if r == .success {
                refreshMessage = nil
                refreshRetryable = false
                return try await block()
            }
            if case .needsVerification(let reason, let url?) = r, !url.isBlank {
                refreshMessage = "\(reason) — Verify at: \(url)"
            } else {
                refreshMessage = r.userMessage
            }
            if case .transientFailure = r { refreshRetryable = true } else { refreshRetryable = false }
            throw MiApiError.authExpired(refreshMessage ?? "Session expired — sign in again")
        }
    }

    private func friendly(_ e: Error) -> String {
        switch e {
        case MiApiError.authExpired(let m): return refreshMessage ?? m.nonBlank ?? "Session expired — sign in again"
        case MiApiError.rateLimited: return "Mi cloud rate limited — try again later"
        case let m as MiApiError: return m.errorDescription ?? "Unexpected Mi API error"
        default: return e.localizedDescription
        }
    }
}
