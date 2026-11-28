import SwiftUI

/// Home: one calm answer to "did my data reach Apple Health?", or the problem and its fix,
/// with Sync now floating above the tab bar. No health values; the data lives in Apple Health.
struct HomeView: View {
    @StateObject private var store = HomeStore()
    @ScaledMetric(relativeTo: .title3) private var badgeSize: CGFloat = 52
    var onSync: () -> Void
    var onSettings: () -> Void
    var onLogout: () -> Void

    /// Metric groups for the Apple Health card tiles; together they cover `Prefs.allMetricKeys`.
    private static let groups: [(title: () -> String, keys: [String])] = [
        ({ L10n.homeGroupHeartSleep }, ["heart_rate", "resting_heart_rate", "hrv", "sleep", "spo2"]),
        ({ L10n.homeGroupActivity }, ["steps", "distance", "active_calories", "workouts", "vo2_max"]),
        ({ L10n.homeGroupBody }, ["weight", "blood_pressure", "temperature"]),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.homeLede(store.state.healthServiceName))
                    .font(.body)
                    .foregroundStyle(Brand.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                    .padding(.bottom, 4)
                statusCard
                healthCard
                accountCard
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .refreshable { store.refresh() }
        .safeAreaInset(edge: .bottom) { syncBar }
        .background(Brand.pageBackground.ignoresSafeArea())
        .navigationTitle(greeting)
        .onAppear { store.refresh() }
        .onChange(of: store.state.loggedOut) { loggedOut in
            if loggedOut {
                store.consumeLoggedOut()
                onLogout()
            }
        }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return L10n.homeGreetingMorning
        case 12..<18: return L10n.homeGreetingAfternoon
        default: return L10n.homeGreetingEvening
        }
    }

    // MARK: - Status card: the one verdict, amber with the fix when something blocks syncing

    private enum Tone { case ok, warn, neutral, busy }

    private struct Verdict {
        var tone: Tone
        var title: String
        var detail: String
        var action: () -> Void
    }

    private var verdict: Verdict {
        let s = store.state
        if s.isSyncing {
            return Verdict(tone: .busy, title: L10n.homeSyncing, detail: L10n.outcomeRunningDetail, action: onSync)
        }
        if s.healthNeedsAction {
            return Verdict(tone: .warn, title: L10n.homeHealthOff(s.healthServiceName),
                           detail: L10n.homeAllowAccessDetail(s.healthServiceName), action: { store.openHealth() })
        }
        if s.enabledMetricsCount == 0 {
            return Verdict(tone: .warn, title: L10n.homeNothingSelectedTitle,
                           detail: L10n.homeNothingSelectedFix, action: onSettings)
        }
        if s.lastSyncIsWarning {
            // Partial: name what failed in plain words; the raw Mi error stays on the Sync tab.
            let failed = Prefs.allMetricKeys.filter(s.failedMetrics.contains).map(L10n.metric)
            let detail = failed.isEmpty ? L10n.outcomePartialDetail
                : "\(failed.joined(separator: ", ")) · \(L10n.outcomePartialDetail)"
            return Verdict(tone: .warn, title: s.lastSyncStatusTitle, detail: detail, action: onSync)
        }
        if s.lastSyncIsError {
            return Verdict(tone: .warn, title: s.lastSyncStatusTitle, detail: s.lastSyncDetail, action: onSync)
        }
        if s.lastSyncLabel == L10n.homeNever {
            return Verdict(tone: .neutral, title: s.lastSyncStatusTitle, detail: s.lastSyncDetail, action: onSync)
        }
        return Verdict(tone: .ok, title: s.lastSyncStatusTitle,
                       detail: "\(L10n.homeSyncedTo(s.healthServiceName)) · \(s.lastSyncLabel)", action: onSync)
    }

    private var statusCard: some View {
        let v = verdict
        return Button(action: v.action) {
            HStack(spacing: 14) {
                badge(v.tone)
                VStack(alignment: .leading, spacing: 3) {
                    Text(v.title)
                        .font(Brand.rounded(.title3, .bold))
                        .foregroundStyle(v.tone == .warn ? Brand.caution : Brand.label)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(v.detail)
                        .font(.subheadline)
                        .foregroundStyle(Brand.secondaryLabel)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .brandCard(fill: v.tone == .warn ? Brand.cautionWell : Brand.cardBackground)
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(PressableStyle())
    }

    private func badge(_ tone: Tone) -> some View {
        Group {
            switch tone {
            case .busy: ProgressView().tint(Brand.primary)
            case .ok: Image(systemName: "checkmark").foregroundStyle(Brand.success)
            case .warn: Image(systemName: "exclamationmark").foregroundStyle(Brand.caution)
            case .neutral: Image(systemName: "clock").foregroundStyle(Brand.secondaryLabel)
            }
        }
        .font(.title3.weight(.bold))
        .frame(width: min(badgeSize, 64), height: min(badgeSize, 64))
        .background(tone == .ok ? Brand.successWell : tone == .warn ? Brand.cardBackground : Brand.inset,
                    in: RoundedRectangle(cornerRadius: Brand.tileRadius, style: .continuous))
        .accessibilityHidden(true)
    }

    // MARK: - Apple Health card + metric-group tiles (signature move)

    private var healthCard: some View {
        let s = store.state
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "heart.fill").foregroundStyle(Brand.health).iconWell(Brand.healthWell)
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.healthServiceName)
                        .font(Brand.rounded(.headline))
                        .foregroundStyle(Brand.label)
                    Text(healthValue)
                        .font(.subheadline)
                        .foregroundStyle(s.healthNeedsAction ? Brand.caution : Brand.secondaryLabel)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { groupTiles }.fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 10) { groupTiles }
            }
        }
        .brandCard()
    }

    /// "Ready · 13 kinds of data" gives the tile numbers below their unit.
    private var healthValue: String {
        let s = store.state
        if s.healthNeedsAction { return L10n.homeHealthStatusOff }
        let n = Int(s.enabledMetricsCount)
        if s.healthReady { return n == 0 ? L10n.healthReady : "\(L10n.healthReady) · \(n == 1 ? L10n.homeKindOne : L10n.homeKindMany(n))" }
        return s.healthStatusTitle.nonBlank ?? L10n.healthChecking
    }

    @ViewBuilder private var groupTiles: some View {
        ForEach(Self.groups.indices, id: \.self) { i in groupTile(Self.groups[i]) }
    }

    /// Enabled count per group; a failed metric turns the tile amber with "ok/enabled".
    private func groupTile(_ group: (title: () -> String, keys: [String])) -> some View {
        let enabled = group.keys.filter(store.state.enabledMetrics.contains)
        let failed = enabled.filter(store.state.failedMetrics.contains).count
        let value = failed > 0 ? "\(enabled.count - failed)/\(enabled.count)" : "\(enabled.count)"
        return Button(action: onSettings) {
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(Brand.rounded(.title2, .bold))
                    .monospacedDigit()
                    .foregroundStyle(failed > 0 ? Brand.caution : enabled.isEmpty ? Brand.tertiaryLabel : Brand.label)
                Text(group.title())
                    .font(.footnote)
                    .foregroundStyle(failed > 0 ? Brand.caution : Brand.secondaryLabel)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(12)
            .background(failed > 0 ? Brand.cautionWell : Brand.inset,
                        in: RoundedRectangle(cornerRadius: Brand.tileRadius, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("\(group.title()), \(value)")
        .accessibilityHint(L10n.homeSettingsHint)
    }

    // MARK: - Account + background sync (quiet, below the status)

    private var accountCard: some View {
        let s = store.state
        return VStack(spacing: 0) {
            row(L10n.homeAccount, s.profileError?.nonBlank ?? s.profileName, warn: s.profileError != nil)
            Divider().overlay(Brand.separator)
            row(L10n.homeBackgroundSync,
                s.lastBackgroundIsError ? L10n.homeFailed(s.lastBackgroundLabel) : s.lastBackgroundLabel,
                warn: s.lastBackgroundIsError)
        }
        .brandCard(padding: 4)
        .padding(.top, 8)
    }

    private func row(_ title: String, _ value: String, warn: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).foregroundStyle(Brand.label)
            Spacer(minLength: 8)
            Text(value)
                .foregroundStyle(warn ? Brand.caution : Brand.secondaryLabel)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
        }
        .font(.subheadline)
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Sync now (the screen's one action-coloured thing)

    private var syncBar: some View {
        StickyPrimaryBar(primaryEnabled: primaryEnabled, primaryAction: performPrimaryAction) {
            if store.state.isSyncing {
                SyncingPrimaryLabel()
            } else if store.state.healthNeedsAction {
                Text(L10n.healthAllowAccess)
            } else if store.state.enabledMetricsCount == 0 {
                Text(L10n.homeOpenSettings)
            } else {
                Text(L10n.homeSyncNow)
            }
        }
    }

    /// Stays tappable while syncing so it can open the Sync tab.
    private var primaryEnabled: Bool {
        let s = store.state
        return s.isSyncing || s.healthNeedsAction || s.enabledMetricsCount == 0 || s.canSync
    }

    private func performPrimaryAction() {
        let s = store.state
        if s.healthNeedsAction { return store.openHealth() }
        if s.enabledMetricsCount == 0 { return onSettings() }
        if s.canSync && !s.isSyncing {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            store.startSyncIfIdle()
        }
        onSync()
    }
}
