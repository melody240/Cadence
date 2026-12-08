import Foundation
import UserNotifications

enum CadenceNotificationAction: Sendable {
    case completeReminder(id: String)
    case snoozeReminder(id: String, title: String, minutes: Int)
}

@MainActor
final class CadenceNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = CadenceNotificationDelegate()

    var onAction: (@MainActor (CadenceNotificationAction) async -> Void)?

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let actionID = response.actionIdentifier
        let content = response.notification.request.content
        let title = content.title
        let reminderID = content.userInfo["reminderIdentifier"] as? String

        let parsed: CadenceNotificationAction? = {
            switch actionID {
            case NotificationDeduplicationPolicy.actionCompleteID:
                if let reminderID { return .completeReminder(id: reminderID) }
                return nil
            case NotificationDeduplicationPolicy.actionSnooze15ID:
                if let reminderID { return .snoozeReminder(id: reminderID, title: title, minutes: 15) }
                return nil
            case NotificationDeduplicationPolicy.actionSnooze60ID:
                if let reminderID { return .snoozeReminder(id: reminderID, title: title, minutes: 60) }
                return nil
            default:
                return nil
            }
        }()

        guard let parsed else { return }
        await MainActor.run {
            guard let handler = CadenceNotificationDelegate.shared.onAction else { return }
            Task { @MainActor in
                await handler(parsed)
            }
        }
    }
}

@MainActor
final class NotificationService {
    static let shared = NotificationService()
    private let center = UNUserNotificationCenter.current()

    init() {
        center.delegate = CadenceNotificationDelegate.shared
        registerCategories()
    }

    private func registerCategories() {
        let completeAction = UNNotificationAction(
            identifier: NotificationDeduplicationPolicy.actionCompleteID,
            title: "完成",
            options: []
        )
        let snooze15Action = UNNotificationAction(
            identifier: NotificationDeduplicationPolicy.actionSnooze15ID,
            title: "15 分钟后提醒",
            options: []
        )
        let snooze60Action = UNNotificationAction(
            identifier: NotificationDeduplicationPolicy.actionSnooze60ID,
            title: "1 小时后提醒",
            options: []
        )

        let reminderCategory = UNNotificationCategory(
            identifier: NotificationDeduplicationPolicy.reminderCategoryID,
            actions: [completeAction, snooze15Action, snooze60Action],
            intentIdentifiers: [],
            options: []
        )
        let eventCategory = UNNotificationCategory(
            identifier: NotificationDeduplicationPolicy.eventCategoryID,
            actions: [snooze15Action, snooze60Action],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([reminderCategory, eventCategory])
    }

    func authorizationState() async -> SchedulePermissionState {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: return .notDetermined
        case .authorized, .provisional, .ephemeral: return .authorized
        case .denied: return .denied
        @unknown default: return .denied
        }
    }

    func requestAuthorization() async throws -> SchedulePermissionState {
        let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
        return granted ? .authorized : await authorizationState()
    }

    func ensureAuthorized() async throws -> Bool {
        let current = await authorizationState()
        if current == .authorized { return true }
        if current == .denied { return false }
        let updated = try await requestAuthorization()
        return updated == .authorized
    }

    func pendingRequestMap() async -> [String: UNNotificationRequest] {
        let pending = await center.pendingNotificationRequests()
        var map: [String: UNNotificationRequest] = [:]
        for req in pending {
            map[req.identifier] = req
        }
        return map
    }

    func pendingOffsets(
        basePrefix: String,
        pendingNotifications: [String: UNNotificationRequest]
    ) -> [Int] {
        var offsets: [Int] = []
        for (id, req) in pendingNotifications {
            if let parsed = NotificationDeduplicationPolicy.parseOffsetMinutes(from: id, basePrefix: basePrefix) {
                if id == basePrefix, let stored = req.content.userInfo["offsetMinutes"] as? Int {
                    offsets.append(max(0, stored))
                } else {
                    offsets.append(parsed)
                }
            }
        }
        return ScheduleAlertPresets.normalizedOffsets(offsets)
    }

    @discardableResult
    func scheduleOneShot(
        identifier: String,
        title: String,
        body: String,
        fireDate: Date,
        categoryIdentifier: String? = nil,
        userInfo: [AnyHashable: Any] = [:],
        calendar: Calendar = .current
    ) async throws -> Bool {
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard fireDate > Date() else { return false }

        let content = UNMutableNotificationContent()
        content.title = title.isEmpty ? "提醒事项" : title
        content.body = body
        content.sound = .default
        if let categoryIdentifier {
            content.categoryIdentifier = categoryIdentifier
        }
        content.userInfo = userInfo

        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        try await center.add(request)
        return true
    }

    @discardableResult
    func scheduleSnooze(
        itemIdentifier: String,
        title: String,
        body: String,
        delayMinutes: Int,
        categoryIdentifier: String,
        userInfo: [AnyHashable: Any]
    ) async throws -> Date? {
        guard try await ensureAuthorized() else { return nil }
        let clampedMinutes = max(1, delayMinutes)
        let fireDate = Date().addingTimeInterval(TimeInterval(clampedMinutes * 60))
        let identifier = NotificationDeduplicationPolicy.snoozeNotificationID(for: itemIdentifier)
        let scheduled = try await scheduleOneShot(
            identifier: identifier,
            title: title,
            body: body,
            fireDate: fireDate,
            categoryIdentifier: categoryIdentifier,
            userInfo: userInfo
        )
        return scheduled ? fireDate : nil
    }

    func scheduleFallbackAlarm(_ record: CadenceAlarmRecord, calendar: Calendar = .current) async throws -> String {
        cancelAlarmNotifications(for: record.id)
        guard record.isEnabled else { return "已关闭定时通知" }
        guard try await ensureAuthorized() else {
            throw NSError(
                domain: "cn.cadence.notifications",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "通知权限未开启，请在系统设置中允许 Cadence 发送通知。"]
            )
        }

        let cleanTitle = record.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle = cleanTitle.isEmpty ? "闹钟" : cleanTitle

        if record.weekdays.isEmpty {
            let fireDate = record.oneShotDate ?? CadenceAlarmRecord.nextOneShotDate(
                hour: record.hour,
                minute: record.minute,
                on: Date(),
                calendar: calendar
            )
            let effectiveDate = fireDate > Date() ? fireDate : CadenceAlarmRecord.nextOneShotDate(
                hour: record.hour,
                minute: record.minute,
                on: fireDate,
                calendar: calendar
            )
            let scheduled = try await scheduleOneShot(
                identifier: "cadence.alarm.\(record.id.uuidString).once",
                title: displayTitle,
                body: record.timeString,
                fireDate: effectiveDate,
                userInfo: ["cadenceAlarmID": record.id.uuidString],
                calendar: calendar
            )
            guard scheduled else {
                throw AlarmServiceError.scheduleFailed("所选时间已过，请重新选择。")
            }
            return "已设闹钟 \(record.timeString)"
        } else {
            let uniqueDays = Array(Set(record.weekdays)).sorted()
            var scheduledIdentifiers: [String] = []
            do {
                for weekday in uniqueDays {
                    let content = UNMutableNotificationContent()
                    content.title = displayTitle
                    content.body = "\(record.timeString) · \(record.repeatDescription)"
                    content.sound = .default
                    content.userInfo = ["cadenceAlarmID": record.id.uuidString]

                    var comps = DateComponents()
                    comps.weekday = weekday
                    comps.hour = record.hour
                    comps.minute = record.minute
                    let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                    let req = UNNotificationRequest(
                        identifier: "cadence.alarm.\(record.id.uuidString).w\(weekday)",
                        content: content,
                        trigger: trigger
                    )
                    try await center.add(req)
                    scheduledIdentifiers.append(req.identifier)
                }
            } catch {
                center.removePendingNotificationRequests(withIdentifiers: scheduledIdentifiers)
                throw error
            }
            return "已设闹钟 · \(record.repeatDescription) \(record.timeString)"
        }
    }

    func cancel(identifiers: [String]) {
        guard !identifiers.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    func cancelMatching(prefix: String, extraIdentifiers: [String] = []) async {
        let pending = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0 == prefix || $0.hasPrefix(prefix + ".m") }
        let delivered = await center.deliveredNotifications()
            .map(\.request.identifier)
            .filter { $0 == prefix || $0.hasPrefix(prefix + ".m") }
        cancel(identifiers: Array(Set(pending + delivered + extraIdentifiers)))
    }

    func sendStressAlert(at measuredAt: Date, score: Int, grade: StressGrade, estimated: Bool = false) async throws -> String {
        let identifier = "cadence.stress.\(Int(measuredAt.timeIntervalSince1970))"
        let content = UNMutableNotificationContent()
        content.title = "压力持续偏高"
        content.body = "最近压力得分 \(score)%（\(grade.label)），不妨停下来深呼吸几分钟。"
        content.sound = .default
        content.interruptionLevel = .active
        content.userInfo = ["cadenceStressMeasuredAt": measuredAt.timeIntervalSince1970]
        let request = UNNotificationRequest(identifier: identifier, content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false))
        try await center.add(request)
        return identifier
    }

    func cancelAllStressAlerts() async {
        let prefixes = ["cadence.stress.", "clause.stress."]
        let pending = await center.pendingNotificationRequests().map(\.identifier)
            .filter { id in prefixes.contains { id.hasPrefix($0) } }
        let delivered = await center.deliveredNotifications().map(\.request.identifier)
            .filter { id in prefixes.contains { id.hasPrefix($0) } }
        cancel(identifiers: Array(Set(pending + delivered)))
    }

    func cancelEventNotification(eventIdentifier: String) {
        let legacy = NotificationDeduplicationPolicy.eventNotificationID(for: eventIdentifier)
        let presets = ScheduleAlertPresets.standardOffsets.map {
            NotificationDeduplicationPolicy.eventNotificationID(for: eventIdentifier, offsetMinutes: $0)
        }
        let snooze = NotificationDeduplicationPolicy.snoozeNotificationID(for: eventIdentifier)
        cancel(identifiers: [legacy, snooze] + presets)
    }

    func cancelAllEventNotifications(eventIdentifier: String) async {
        let base = NotificationDeduplicationPolicy.eventNotificationID(for: eventIdentifier)
        let snooze = NotificationDeduplicationPolicy.snoozeNotificationID(for: eventIdentifier)
        await cancelMatching(prefix: base, extraIdentifiers: [snooze])
    }

    func cancelReminderNotification(reminderIdentifier: String) {
        let legacy = NotificationDeduplicationPolicy.reminderNotificationID(for: reminderIdentifier)
        let presets = ScheduleAlertPresets.standardOffsets.map {
            NotificationDeduplicationPolicy.reminderNotificationID(for: reminderIdentifier, offsetMinutes: $0)
        }
        let snooze = NotificationDeduplicationPolicy.snoozeNotificationID(for: reminderIdentifier)
        cancel(identifiers: [legacy, snooze] + presets)
    }

    func cancelAllReminderNotifications(reminderIdentifier: String) async {
        let base = NotificationDeduplicationPolicy.reminderNotificationID(for: reminderIdentifier)
        let snooze = NotificationDeduplicationPolicy.snoozeNotificationID(for: reminderIdentifier)
        await cancelMatching(prefix: base, extraIdentifiers: [snooze])
    }

    func cancelAlarmNotifications(for alarmID: UUID) {
        cancel(identifiers: NotificationDeduplicationPolicy.alarmNotificationIDs(for: alarmID))
    }

    func hasPendingAlarmNotification(for alarmID: UUID) async -> Bool {
        let ids = Set(NotificationDeduplicationPolicy.alarmNotificationIDs(for: alarmID))
        let pending = await center.pendingNotificationRequests()
        return pending.contains { ids.contains($0.identifier) }
    }
}
