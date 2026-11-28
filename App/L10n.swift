import Foundation

/// Localizable.strings catalog (converted from the original moko-resources XML).
enum L10n {
    static func s(_ key: String) -> String { NSLocalizedString(key, comment: "") }
    static func f(_ key: String, _ args: [CVarArg]) -> String { String(format: s(key), arguments: args) }

    static func metric(_ key: String) -> String { s("metric_\(key)") }

    // Used by stores / sync policy
    static var healthNotAvailable: String { s("health_not_available") }
    static var healthPermissionsIncomplete: String { s("health_permissions_incomplete") }
    static var healthStatusCheckFailed: String { s("health_status_check_failed") }
    static var loginBrowserRequired: String { s("login_browser_required") }
    static var loginSendCodeFailed: String { s("login_send_code_failed") }
    static var loginFailed: String { s("login_failed") }
    static var loginVerificationFailed: String { s("login_verification_failed") }
    static var loginCodeResent: String { s("login_code_resent") }
    static func loginResendFailed(_ m: String) -> String { f("login_resend_failed", [m]) }
    static var loginCaptchaWrong: String { s("login_captcha_wrong") }
    static var loginCaptchaEmpty: String { s("login_captcha_empty") }
    static var loginCaptchaLoadFailed: String { s("login_captcha_load_failed") }
    static var syncFailed: String { s("sync_failed") }
    static var syncNotLoggedIn: String { s("sync_not_logged_in") }
    static var syncNothingToSync: String { s("sync_nothing_to_sync") }
    static var syncAllMetricsSynced: String { s("sync_all_metrics_synced") }
    static func syncHealthUnavailable(_ h: String) -> String { f("sync_health_unavailable", [h]) }
    static var outcomeUpToDate: String { s("outcome_up_to_date") }
    static var outcomeAlmostDone: String { s("outcome_almost_done") }
    static var outcomePartialLabel: String { s("outcome_partial_label") }
    static var outcomeHealthNeeded: String { s("outcome_health_needed") }
    static var outcomeInProgress: String { s("outcome_in_progress") }
    static var outcomeFailedDetail: String { s("outcome_failed_detail") }
    static var outcomeLoginDetail: String { s("outcome_login_detail") }
    static var outcomeHealthDetail: String { s("outcome_health_detail") }
    static var outcomeSkippedDetail: String { s("outcome_skipped_detail") }
    static var outcomeCancelledDetail: String { s("outcome_cancelled_detail") }
    static var outcomeRunningDetail: String { s("outcome_running_detail") }
    static var outcomeNothingNeeded: String { s("outcome_nothing_needed") }
    static var outcomeSignInAgain: String { s("outcome_sign_in_again") }
    static var settingsRunningRefresh: String { s("settings_running_refresh") }
    static var settingsTestOk: String { s("settings_test_ok") }
    static var settingsPartialOk: String { s("settings_partial_ok") }
    static var settingsSkipped: String { s("settings_skipped") }
    static var settingsNotSignedIn: String { s("settings_not_signed_in") }
    static var settingsCancelled: String { s("settings_cancelled") }
    static func settingsFailedStatus(_ st: String) -> String { f("settings_failed_status", [st]) }
    static var timeJustNow: String { s("time_just_now") }
    static func timeMinuteAgo(_ n: Int) -> String { f("time_minute_ago", [n]) }
    static var timeHourOneAgo: String { s("time_hour_one_ago") }
    static func timeHourManyAgo(_ n: Int) -> String { f("time_hour_many_ago", [n]) }
    static var timeYesterday: String { s("time_yesterday") }
    static var timeDayOneAgo: String { s("time_day_one_ago") }
    static func timeDayManyAgo(_ n: Int) -> String { f("time_day_many_ago", [n]) }

    // Common
    static var appName: String { s("app_name") }
    static var back: String { s("back") }
    static var healthFallback: String { s("health_fallback") }
    static var healthAllowAccess: String { s("health_allow_access") }
    static var healthReady: String { s("health_ready") }
    static var healthChecking: String { s("health_checking") }
    static func openHealth(_ service: String) -> String { f("open_health", [service]) }

    // Login
    static var loginTitle: String { s("login_title") }
    static var loginSubtitle: String { s("login_subtitle") }
    static var loginEmailOrPhone: String { s("login_email_or_phone") }
    static var loginPassword: String { s("login_password") }
    static var loginSignIn: String { s("login_sign_in") }
    static var loginPrivacy: String { s("login_privacy") }
    static var loginDisclaimer: String { s("login_disclaimer") }
    static var loginVerifyIdentity: String { s("login_verify_identity") }
    static var loginCheckEmail: String { s("login_check_email") }
    static var loginCodeSent: String { s("login_code_sent") }
    static func loginCodeSentTo(_ target: String) -> String { f("login_code_sent_to", [target]) }
    static var loginVerify: String { s("login_verify") }
    static var loginDidntGet: String { s("login_didnt_get") }
    static var loginResend: String { s("login_resend") }
    static var loginBrowserTrouble: String { s("login_browser_trouble") }
    static var loginBrowserTitle: String { s("login_browser_title") }
    static var loginComplete: String { s("login_complete") }
    static var loginStepOne: String { s("login_step_one") }
    static var loginStepOneDetail: String { s("login_step_one_detail") }
    static var loginOpenXiaomi: String { s("login_open_xiaomi") }
    static var loginLinkCopied: String { s("login_link_copied") }
    static var loginCopyLink: String { s("login_copy_link") }
    static var loginStepTwo: String { s("login_step_two") }
    static var loginStepTwoDetail: String { s("login_step_two_detail") }
    static var loginLinkPasted: String { s("login_link_pasted") }
    static var loginPasteDifferent: String { s("login_paste_different") }
    static var loginRemoveLink: String { s("login_remove_link") }
    static var loginTapPaste: String { s("login_tap_paste") }
    static var loginCopyFromBrowser: String { s("login_copy_from_browser") }
    static var loginReady: String { s("login_ready") }
    static var loginTip: String { s("login_tip") }
    static var loginNothingToPaste: String { s("login_nothing_to_paste") }
    static var loginInvalidLink: String { s("login_invalid_link") }
    static var loginNotWebLink: String { s("login_not_web_link") }
    static var loginVerificationCode: String { s("login_verification_code") }
    static var loginEmpty: String { s("login_empty") }
    static func loginDigits(_ count: Int, _ total: Int) -> String { f("login_digits", [count, total]) }
    static var loginCaptchaTitle: String { s("login_captcha_title") }
    static var loginCaptchaDetail: String { s("login_captcha_detail") }
    static var loginCaptchaCode: String { s("login_captcha_code") }
    static var loginCaptchaContinue: String { s("login_captcha_continue") }
    static var loginCaptchaRefresh: String { s("login_captcha_refresh") }
    static var loginCaptchaLoading: String { s("login_captcha_loading") }

    // Home
    static var homeAccount: String { s("home_account") }
    static var homeSignedIn: String { s("home_signed_in") }
    static var homeConnected: String { s("home_connected") }
    static var homeLoadingProfile: String { s("home_loading_profile") }
    static var homeSetup: String { s("home_setup") }
    static var homeSettingsAccessibility: String { s("home_settings_accessibility") }
    static func homeHealthAccessibility(_ service: String) -> String { f("home_health_accessibility", [service]) }
    static var homeHealthReadyAccessibility: String { s("home_health_ready_accessibility") }
    static var homeSettingsHint: String { s("home_settings_hint") }
    static var tabHome: String { s("tab_home") }
    static func homeLede(_ service: String) -> String { f("home_lede", [service]) }
    static func homeHealthOff(_ service: String) -> String { f("home_health_off", [service]) }
    static func homeSyncedTo(_ service: String) -> String { f("home_synced_to", [service]) }
    static var homeNothingSelectedFix: String { s("home_nothing_selected_fix") }
    static var homeKindOne: String { s("home_kind_one") }
    static var homeHealthStatusOff: String { s("home_health_status_off") }
    static func homeKindMany(_ n: Int) -> String { f("home_kind_many", [n]) }
    static var homeGreetingMorning: String { s("home_greeting_morning") }
    static var homeGreetingAfternoon: String { s("home_greeting_afternoon") }
    static var homeGreetingEvening: String { s("home_greeting_evening") }
    static var homeGroupHeartSleep: String { s("home_group_heart_sleep") }
    static var homeGroupActivity: String { s("home_group_activity") }
    static var homeGroupBody: String { s("home_group_body") }
    static var homeActivity: String { s("home_activity") }
    static var homeSyncOptions: String { s("home_sync_options") }
    static var homeNoneSelected: String { s("home_none_selected") }
    static var homeMetricOne: String { s("home_metric_one") }
    static func homeMetricMany(_ n: Int) -> String { f("home_metric_many", [n]) }
    static var homeDayOne: String { s("home_day_one") }
    static func homeDayMany(_ n: Int) -> String { f("home_day_many", [n]) }
    static var homeAutoOn: String { s("home_auto_on") }
    static var homeManual: String { s("home_manual") }
    static var homeNothingSelectedTitle: String { s("home_nothing_selected_title") }
    static func homeNothingSelectedDetail(_ health: String) -> String { f("home_nothing_selected_detail", [health]) }
    static func homeAllowAccessDetail(_ health: String) -> String { f("home_allow_access_detail", [health]) }
    static var homeLastSync: String { s("home_last_sync") }
    static var homeBackgroundSync: String { s("home_background_sync") }
    static var homeNever: String { s("home_never") }
    static var homeSyncing: String { s("home_syncing") }
    static var homeSyncNow: String { s("home_sync_now") }
    static var homeOpenSettings: String { s("home_open_settings") }
    static func homeFailed(_ value: String) -> String { f("home_failed_suffix", [value]) }
    static func homePartial(_ value: String) -> String { f("home_partial_suffix", [value]) }

    // Sync
    static var syncTitle: String { s("sync_title") }
    static var syncNow: String { s("sync_now") }
    static func syncLast(_ days: Int) -> String { days == 1 ? s("sync_last_one_day") : f("sync_last_n_days", [days]) }
    static var syncNoMetrics: String { s("sync_no_metrics") }
    static var syncPreparing: String { s("sync_preparing") }
    static var syncStatusSyncing: String { s("sync_status_syncing") }
    static var syncStatusDone: String { s("sync_status_done") }
    static var outcomeNotSynced: String { s("outcome_not_synced") }
    static var outcomeSuccessDetail: String { s("outcome_success_detail") }
    static var outcomeCouldNotFinish: String { s("outcome_could_not_finish") }
    static var outcomeIdleDetail: String { s("outcome_idle_detail") }
    static var syncStatusFailed: String { s("sync_status_failed") }
    static var syncStatusWaiting: String { s("sync_status_waiting") }
    static func syncRecords(_ n: Int) -> String { f("sync_records", [n]) }

    // Settings
    static var settingsTitle: String { s("settings_title") }
    static var outcomePartialDetail: String { s("outcome_partial_detail") }
    static var outcomeNothingToDo: String { s("outcome_nothing_to_do") }
    static var outcomePleaseSignIn: String { s("outcome_please_sign_in") }
    static var outcomeHealthUnavailable: String { s("outcome_health_unavailable") }
    static var outcomeStopped: String { s("outcome_stopped") }
    static var settingsSyncOptionsLoading: String { s("settings_sync_options_loading") }
    static var settingsSectionSyncRange: String { s("settings_section_sync_range") }
    static var settingsSectionAutoSync: String { s("settings_section_auto_sync") }
    static var settingsSectionMetrics: String { s("settings_section_metrics") }
    static var settingsSectionStatus: String { s("settings_section_status") }
    static var settingsSectionShortcuts: String { s("settings_section_shortcuts") }
    static var settingsSectionAccount: String { s("settings_section_account") }
    static var settingsSectionAbout: String { s("settings_section_about") }
    static var settingsDaysPicker: String { s("settings_days_picker") }
    static var settingsRange1Day: String { s("settings_range_1_day") }
    static func settingsRangeNDays(_ n: Int) -> String { f("settings_range_n_days", [n]) }
    static var settingsBackgroundAutoSync: String { s("settings_background_auto_sync") }
    static var settingsTestBackgroundRefresh: String { s("settings_test_background_refresh") }
    static var settingsLastSync: String { s("settings_last_sync") }
    static var settingsLastBackgroundSync: String { s("settings_last_background_sync") }
    static var settingsShortcutsHelp: String { s("settings_shortcuts_help") }
    static var settingsLogOut: String { s("settings_log_out") }
    static var settingsVersion: String { s("settings_version") }
    static var backgroundSimulator: String { s("background_simulator_status") }
    static var backgroundOn: String { s("background_on") }
    static var backgroundOff: String { s("background_off") }
    static var backgroundRestricted: String { s("background_restricted") }
    static var backgroundUnknown: String { s("background_unknown") }
}
