import Foundation
import os
import UserNotifications

/// 就寝前リマインダー通知を管理するサービス
@MainActor
final class NotificationService: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published var shouldOpenMonitorTab = false

    @Published var isReminderEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isReminderEnabled, forKey: Self.enabledKey)
        }
    }

    @Published var reminderHour: Int {
        didSet {
            UserDefaults.standard.set(reminderHour, forKey: Self.hourKey)
        }
    }

    @Published var reminderMinute: Int {
        didSet {
            UserDefaults.standard.set(reminderMinute, forKey: Self.minuteKey)
        }
    }

    private static let enabledKey = "sleep_reminder_enabled"
    private static let hourKey = "sleep_reminder_hour"
    private static let minuteKey = "sleep_reminder_minute"
    private static let notificationIdentifier = "daily_sleep_check_reminder"
    private static let analysisReadyCategoryIdentifier = "analysis_ready_category"
    private static let recordTonightActionIdentifier = "record_tonight_action"

    private let logger = Logger(subsystem: "com.sleepapneacheck.app", category: "NotificationService")

    override init() {
        let defaults = UserDefaults.standard
        self.isReminderEnabled = defaults.bool(forKey: Self.enabledKey)
        let savedHour = defaults.object(forKey: Self.hourKey) as? Int
        let savedMinute = defaults.object(forKey: Self.minuteKey) as? Int
        self.reminderHour = savedHour ?? 22
        self.reminderMinute = savedMinute ?? 30
        super.init()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let recordTonightAction = UNNotificationAction(
            identifier: Self.recordTonightActionIdentifier,
            title: String(localized: "notification.action.record_tonight"),
            options: [.foreground]
        )
        let category = UNNotificationCategory(
            identifier: Self.analysisReadyCategoryIdentifier,
            actions: [recordTonightAction],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        Task { @MainActor [weak self] in
            self?.shouldOpenMonitorTab = true
        }
        completionHandler()
    }

    /// 通知権限を要求し、毎日のリマインダーをスケジュールする
    func updateSchedule(enabled: Bool, hour: Int, minute: Int) async -> Bool {
        reminderHour = hour
        reminderMinute = minute

        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.notificationIdentifier])

        guard enabled else {
            isReminderEnabled = false
            return true
        }

        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            guard granted else {
                isReminderEnabled = false
                return false
            }

            let content = UNMutableNotificationContent()
            content.title = String(localized: "notification.reminder.title")
            content.body = String(localized: "notification.reminder.body")
            content.sound = .default

            var dateComponents = DateComponents()
            dateComponents.hour = hour
            dateComponents.minute = minute

            let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
            let request = UNNotificationRequest(
                identifier: Self.notificationIdentifier,
                content: content,
                trigger: trigger
            )
            try await center.add(request)
            isReminderEnabled = true
            return true
        } catch {
            logger.error("リマインダー通知設定失敗: \(error.localizedDescription)")
            isReminderEnabled = false
            return false
        }
    }

    /// 自動停止後の解析完了を知らせるローカル通知を送信する（診断・販促文言は含めない）
    func postAnalysisReady(progress: Int? = nil, snoringMinutes: Int? = nil) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            return
        }
        let content = UNMutableNotificationContent()
        if let progress, let snoringMinutes {
            content.title = String(localized: "program.morning.title \(progress) \(ScreeningProgram.targetNights)")
            content.body = String(localized: "program.morning.body \(snoringMinutes)")
        } else {
            content.title = String(localized: "notification.analysis_ready.title")
            content.body = String(localized: "notification.analysis_ready.body")
        }
        content.sound = nil
        content.categoryIdentifier = Self.analysisReadyCategoryIdentifier
        let request = UNNotificationRequest(
            identifier: "analysis_ready",
            content: content,
            trigger: nil
        )
        do {
            try await center.add(request)
        } catch {
            logger.warning("解析完了通知の送信失敗: \(error.localizedDescription)")
        }
    }

    /// 起床予定時刻の設定から最大録音時間（秒）を算出する（下限30分・上限12時間）
    nonisolated static func calculateAutoStopDuration(
        enabled: Bool,
        hour: Int,
        minute: Int,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> TimeInterval {
        let maxLimit: TimeInterval = 12 * 3600
        let minLimit: TimeInterval = 1800
        guard enabled else { return maxLimit }

        var components = calendar.dateComponents([.year, .month, .day], from: now)
        components.hour = hour
        components.minute = minute
        components.second = 0

        guard var target = calendar.date(from: components) else { return maxLimit }
        if target <= now {
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: target) else { return maxLimit }
            target = nextDay
        }
        let interval = target.timeIntervalSince(now)
        return min(maxLimit, max(minLimit, interval))
    }
}
