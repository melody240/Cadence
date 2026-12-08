import EventKit
import Foundation
import UIKit

enum EventKitServiceError: LocalizedError {
    case permissionDenied(String)
    case notFound(String)
    case noWritableCalendar(String)
    case invalidDateRange

    var errorDescription: String? {
        switch self {
        case let .permissionDenied(msg): msg
        case let .notFound(msg): msg
        case let .noWritableCalendar(msg): msg
        case .invalidDateRange: "结束时间需要晚于开始时间"
        }
    }
}

// MARK: - Local Metadata & Preferences Persistence

@MainActor
final class ScheduleMetadataStore {
    static let shared = ScheduleMetadataStore()

    private let metadataURL: URL
    private let preferencesURL: URL
    private var metadataMap: [String: ScheduleItemMetadata] = [:]
    private(set) var preferences: SchedulePreferences

    init(storageDirectory: URL? = nil) {
        let root = storageDirectory ?? URL.applicationSupportDirectory.appendingPathComponent("Cadence", isDirectory: true)
        self.metadataURL = root.appendingPathComponent("cadence-schedule-meta-v1.json")
        self.preferencesURL = root.appendingPathComponent("cadence-schedule-prefs-v1.json")
        self.metadataMap = Self.loadMetadata(from: metadataURL)
        self.preferences = Self.loadPreferences(from: preferencesURL)
    }

    private func eventKey(_ id: String) -> String { "evt:\(id)" }
    private func reminderKey(_ id: String) -> String { "rem:\(id)" }

    func metadata(forEvent id: String) -> ScheduleItemMetadata? {
        metadataMap[eventKey(id)]
    }

    func metadata(forReminder id: String) -> ScheduleItemMetadata? {
        metadataMap[reminderKey(id)]
    }

    private func nextReminderOrder() -> Int {
        let currentMax = metadataMap
            .filter { $0.key.hasPrefix("rem:") }
            .values
            .map(\.createdOrder)
            .max() ?? 0
        return currentMax + 1
    }

    func upsertEventMetadata(
        id: String,
        priority: SchedulePriority? = nil,
        alertOffsets: [Int]? = nil,
        snoozedUntil: Date?? = nil
    ) {
        var entry = metadataMap[eventKey(id)] ?? ScheduleItemMetadata()
        if let priority { entry.priority = priority }
        if let alertOffsets { entry.alertOffsetsMinutes = ScheduleAlertPresets.normalizedOffsets(alertOffsets) }
        if let snoozedUntil { entry.snoozedUntil = snoozedUntil }
        entry.updatedAt = Date()
        metadataMap[eventKey(id)] = entry
        persistMetadata()
    }

    func upsertReminderMetadata(
        id: String,
        priority: SchedulePriority? = nil,
        alertOffsets: [Int]? = nil,
        snoozedUntil: Date?? = nil,
        assignOrderIfMissing: Bool = false
    ) {
        var entry = metadataMap[reminderKey(id)] ?? ScheduleItemMetadata()
        if assignOrderIfMissing && entry.createdOrder == 0 {
            entry.createdOrder = nextReminderOrder()
        }
        if let priority { entry.priority = priority }
        if let alertOffsets { entry.alertOffsetsMinutes = ScheduleAlertPresets.normalizedOffsets(alertOffsets) }
        if let snoozedUntil { entry.snoozedUntil = snoozedUntil }
        entry.updatedAt = Date()
        metadataMap[reminderKey(id)] = entry
        persistMetadata()
    }

    func removeEventMetadata(id: String) {
        metadataMap.removeValue(forKey: eventKey(id))
        persistMetadata()
    }

    func removeReminderMetadata(id: String) {
        metadataMap.removeValue(forKey: reminderKey(id))
        persistMetadata()
    }

    func savePreferences(_ next: SchedulePreferences) {
        var normalized = next
        normalized.defaultEventAlertOffsets = ScheduleAlertPresets.normalizedOffsets(next.defaultEventAlertOffsets)
        normalized.defaultReminderAlertOffsets = ScheduleAlertPresets.normalizedOffsets(next.defaultReminderAlertOffsets)
        normalized.defaultSnoozeMinutes = max(5, min(180, next.defaultSnoozeMinutes))
        preferences = normalized
        persistPreferences()
    }

    func clearAll() {
        metadataMap = [:]
        preferences = SchedulePreferences()
        try? FileManager.default.removeItem(at: metadataURL)
        try? FileManager.default.removeItem(at: preferencesURL)
    }

    private func persistMetadata() {
        try? FileManager.default.createDirectory(at: metadataURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(metadataMap).write(to: metadataURL, options: [.atomic, .completeFileProtection])
    }

    private func persistPreferences() {
        try? FileManager.default.createDirectory(at: preferencesURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(preferences).write(to: preferencesURL, options: [.atomic, .completeFileProtection])
    }

    private static func loadMetadata(from url: URL) -> [String: ScheduleItemMetadata] {
        guard let data = try? Data(contentsOf: url),
              let map = try? JSONDecoder().decode([String: ScheduleItemMetadata].self, from: data) else {
            return [:]
        }
        return map
    }

    private static func loadPreferences(from url: URL) -> SchedulePreferences {
        guard let data = try? Data(contentsOf: url),
              let prefs = try? JSONDecoder().decode(SchedulePreferences.self, from: data) else {
            return SchedulePreferences()
        }
        return prefs
    }
}

// MARK: - EventKit Recurrence Bridging

extension ScheduleRecurrenceRule {
    func toEKRecurrenceRule(anchorDate: Date, calendar: Calendar = .current) -> EKRecurrenceRule? {
        let end: EKRecurrenceEnd? = endDate.map { date in
            let endOfDay = calendar.date(bySettingHour: 23, minute: 59, second: 59, of: date) ?? date
            return EKRecurrenceEnd(end: endOfDay)
        }

        switch frequency {
        case .none:
            return nil
        case .daily:
            return EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: end)
        case .weekdays:
            let days = Self.ekWeekdays(from: [2, 3, 4, 5, 6])
            return EKRecurrenceRule(
                recurrenceWith: .weekly,
                interval: 1,
                daysOfTheWeek: days,
                daysOfTheMonth: nil,
                monthsOfTheYear: nil,
                weeksOfTheYear: nil,
                daysOfTheYear: nil,
                setPositions: nil,
                end: end
            )
        case .weekly:
            let selected = normalizedWeekdays.isEmpty ? [calendar.component(.weekday, from: anchorDate)] : normalizedWeekdays
            let days = Self.ekWeekdays(from: selected)
            return EKRecurrenceRule(
                recurrenceWith: .weekly,
                interval: 1,
                daysOfTheWeek: days,
                daysOfTheMonth: nil,
                monthsOfTheYear: nil,
                weeksOfTheYear: nil,
                daysOfTheYear: nil,
                setPositions: nil,
                end: end
            )
        case .biweekly:
            let selected = normalizedWeekdays.isEmpty ? [calendar.component(.weekday, from: anchorDate)] : normalizedWeekdays
            let days = Self.ekWeekdays(from: selected)
            return EKRecurrenceRule(
                recurrenceWith: .weekly,
                interval: 2,
                daysOfTheWeek: days,
                daysOfTheMonth: nil,
                monthsOfTheYear: nil,
                weeksOfTheYear: nil,
                daysOfTheYear: nil,
                setPositions: nil,
                end: end
            )
        case .monthly:
            return EKRecurrenceRule(recurrenceWith: .monthly, interval: 1, end: end)
        case .yearly:
            return EKRecurrenceRule(recurrenceWith: .yearly, interval: 1, end: end)
        }
    }

    static func from(_ rules: [EKRecurrenceRule]?) -> ScheduleRecurrenceRule {
        guard let rule = rules?.first else { return .none }
        let days = (rule.daysOfTheWeek ?? []).map { $0.dayOfTheWeek.rawValue }.sorted()
        let endDate = rule.recurrenceEnd?.endDate

        switch rule.frequency {
        case .daily:
            return ScheduleRecurrenceRule(frequency: .daily, weekdays: [], endDate: endDate)
        case .weekly:
            if rule.interval >= 2 {
                return ScheduleRecurrenceRule(frequency: .biweekly, weekdays: days, endDate: endDate)
            }
            if days == [2, 3, 4, 5, 6] {
                return ScheduleRecurrenceRule(frequency: .weekdays, weekdays: days, endDate: endDate)
            }
            return ScheduleRecurrenceRule(frequency: .weekly, weekdays: days, endDate: endDate)
        case .monthly:
            return ScheduleRecurrenceRule(frequency: .monthly, weekdays: [], endDate: endDate)
        case .yearly:
            return ScheduleRecurrenceRule(frequency: .yearly, weekdays: [], endDate: endDate)
        @unknown default:
            return .none
        }
    }

    private static func ekWeekdays(from integers: [Int]) -> [EKRecurrenceDayOfWeek] {
        integers.compactMap { EKWeekday(rawValue: $0).map { EKRecurrenceDayOfWeek($0) } }
    }
}

// MARK: - EventKit Service (Calendar Events & Reminders)

@MainActor
final class EventKitService {
    static let shared = EventKitService()
    let store = EKEventStore()

    var calendarPermission: SchedulePermissionState {
        mapStatus(EKEventStore.authorizationStatus(for: .event))
    }

    var reminderPermission: SchedulePermissionState {
        mapStatus(EKEventStore.authorizationStatus(for: .reminder))
    }

    private func mapStatus(_ status: EKAuthorizationStatus) -> SchedulePermissionState {
        switch status {
        case .notDetermined: return .notDetermined
        case .fullAccess: return .authorized
        case .writeOnly: return .writeOnly
        case .denied: return .denied
        case .restricted: return .restricted
        @unknown default: return .denied
        }
    }

    func requestCalendarAccess() async throws -> SchedulePermissionState {
        let granted = try await store.requestFullAccessToEvents()
        if granted {
            store.reset()
        }
        return calendarPermission
    }

    func requestReminderAccess() async throws -> SchedulePermissionState {
        let granted = try await store.requestFullAccessToReminders()
        if granted {
            store.reset()
        }
        return reminderPermission
    }

    func allEventCalendars() -> [ScheduleCalendarInfo] {
        guard calendarPermission.canRead || calendarPermission.canWrite else { return [] }
        return store.calendars(for: .event)
            .map { cal in
                ScheduleCalendarInfo(
                    id: cal.calendarIdentifier,
                    title: cal.title,
                    colorHex: hexString(from: cal.cgColor),
                    allowsContentModifications: cal.allowsContentModifications
                )
            }
            .sorted { $0.title < $1.title }
    }

    func writableEventCalendars() -> [ScheduleCalendarInfo] {
        allEventCalendars().filter(\.allowsContentModifications)
    }

    func allReminderLists() -> [ScheduleCalendarInfo] {
        guard reminderPermission.canRead else { return [] }
        return store.calendars(for: .reminder)
            .map { cal in
                ScheduleCalendarInfo(
                    id: cal.calendarIdentifier,
                    title: cal.title,
                    colorHex: hexString(from: cal.cgColor),
                    allowsContentModifications: cal.allowsContentModifications
                )
            }
            .sorted { $0.title < $1.title }
    }

    func writableReminderLists() -> [ScheduleCalendarInfo] {
        allReminderLists().filter(\.allowsContentModifications)
    }

    // MARK: - Calendar Events

    func fetchEvents(
        for day: Date,
        pendingNotifications: [String: UNNotificationRequest],
        notifications: NotificationService,
        metadataStore: ScheduleMetadataStore,
        calendar: Calendar = .current
    ) -> [TimelineEvent] {
        let bounds = TimelineLayoutEngine.dayBounds(for: day, calendar: calendar)
        return fetchEvents(
            from: bounds.start,
            to: bounds.end,
            pendingNotifications: pendingNotifications,
            notifications: notifications,
            metadataStore: metadataStore
        )
    }

    func fetchEvents(
        from startDate: Date,
        to endDate: Date,
        pendingNotifications: [String: UNNotificationRequest],
        notifications: NotificationService,
        metadataStore: ScheduleMetadataStore
    ) -> [TimelineEvent] {
        guard calendarPermission.canRead, endDate > startDate else { return [] }
        let predicate = store.predicateForEvents(withStart: startDate, end: endDate, calendars: nil)
        let ekEvents = store.events(matching: predicate)

        return ekEvents.map { ek in
            let eventID = ek.eventIdentifier ?? UUID().uuidString
            let basePrefix = NotificationDeduplicationPolicy.eventNotificationID(for: eventID)
            let systemOffsets = ScheduleAlertPresets.normalizedOffsets(
                (ek.alarms ?? []).compactMap { alarm -> Int? in
                    if let abs = alarm.absoluteDate {
                        return max(0, Int((ek.startDate.timeIntervalSince(abs) / 60.0).rounded()))
                    }
                    return max(0, Int((-alarm.relativeOffset / 60.0).rounded()))
                }
            )
            let cadenceOffsets = notifications.pendingOffsets(basePrefix: basePrefix, pendingNotifications: pendingNotifications)
            let hasSystemAlarm = !systemOffsets.isEmpty
            let metadata = metadataStore.metadata(forEvent: eventID)
            let recurrence = ScheduleRecurrenceRule.from(ek.recurrenceRules)
            let occurrenceKey = "\(eventID)_\(Int(ek.startDate.timeIntervalSince1970))"

            return TimelineEvent(
                id: occurrenceKey,
                eventIdentifier: eventID,
                title: ek.title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? ek.title : "无标题",
                startDate: ek.startDate,
                endDate: ek.endDate,
                isAllDay: ek.isAllDay,
                location: ek.location ?? "",
                notes: ek.notes ?? "",
                calendarIdentifier: ek.calendar.calendarIdentifier,
                calendarTitle: ek.calendar.title,
                calendarColorHex: hexString(from: ek.calendar.cgColor),
                priority: metadata?.priority ?? .none,
                recurrence: recurrence,
                hasSystemAlarm: hasSystemAlarm,
                systemAlarmOffsetsMinutes: systemOffsets,
                usesCadenceNotification: !cadenceOffsets.isEmpty,
                cadenceNotificationOffsetsMinutes: cadenceOffsets
            )
        }
        .sorted { a, b in
            if a.isAllDay != b.isAllDay { return a.isAllDay }
            if a.startDate != b.startDate { return a.startDate < b.startDate }
            return a.title < b.title
        }
    }

    func saveEvent(
        _ draft: EventDraft,
        notifications: NotificationService,
        metadataStore: ScheduleMetadataStore,
        calendar: Calendar = .current
    ) async throws -> (eventIdentifier: String, receipt: String) {
        if calendarPermission == .notDetermined {
            _ = try await requestCalendarAccess()
        }
        guard calendarPermission.canWrite else {
            throw EventKitServiceError.permissionDenied("未开启日历权限")
        }
        if !draft.isAllDay && draft.endDate <= draft.startDate {
            throw EventKitServiceError.invalidDateRange
        }

        let ekEvent: EKEvent
        let isEditing: Bool
        if let id = draft.eventIdentifier, let existing = store.event(withIdentifier: id) {
            ekEvent = existing
            isEditing = true
        } else {
            ekEvent = EKEvent(eventStore: store)
            isEditing = false
        }

        let cleanTitle = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        ekEvent.title = cleanTitle.isEmpty ? "新日程" : cleanTitle
        ekEvent.isAllDay = draft.isAllDay
        ekEvent.startDate = draft.startDate
        ekEvent.endDate = draft.isAllDay ? max(draft.startDate, draft.endDate) : draft.endDate
        ekEvent.location = draft.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : draft.location.trimmingCharacters(in: .whitespacesAndNewlines)
        ekEvent.notes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)

        if let calID = draft.calendarIdentifier,
           let targetCal = store.calendar(withIdentifier: calID),
           targetCal.allowsContentModifications {
            ekEvent.calendar = targetCal
        } else if ekEvent.calendar == nil {
            guard let fallback = store.defaultCalendarForNewEvents ?? store.calendars(for: .event).first(where: \.allowsContentModifications) else {
                throw EventKitServiceError.noWritableCalendar("没有可写入的日历")
            }
            ekEvent.calendar = fallback
        }

        if !isEditing || draft.applySpan == .futureEvents || !ekEvent.hasRecurrenceRules {
            if let ekRule = draft.recurrence.toEKRecurrenceRule(anchorDate: draft.startDate, calendar: calendar) {
                ekEvent.recurrenceRules = [ekRule]
            } else {
                ekEvent.recurrenceRules = nil
            }
        }

        let normalizedOffsets = draft.isAllDay ? [] : ScheduleAlertPresets.normalizedOffsets(draft.alertOffsetsMinutes)
        if draft.useSystemCalendarAlert && !draft.isAllDay && !normalizedOffsets.isEmpty {
            ekEvent.alarms = normalizedOffsets.map { EKAlarm(relativeOffset: TimeInterval(-$0 * 60)) }
        } else {
            ekEvent.alarms = []
        }

        let ekSpan: EKSpan = draft.applySpan == .futureEvents ? .futureEvents : .thisEvent
        try store.save(ekEvent, span: ekSpan, commit: true)
        guard let savedID = ekEvent.eventIdentifier else {
            throw EventKitServiceError.notFound("保存后未获取到日程")
        }

        await notifications.cancelAllEventNotifications(eventIdentifier: savedID)
        metadataStore.upsertEventMetadata(id: savedID, priority: draft.priority, alertOffsets: normalizedOffsets, snoozedUntil: .some(nil))

        let systemOffsets = draft.useSystemCalendarAlert ? normalizedOffsets : []
        let localTriggers = NotificationDeduplicationPolicy.offsetsToScheduleLocally(
            requestedOffsets: normalizedOffsets,
            systemAlarmOffsets: systemOffsets,
            useSystemAlerts: draft.useSystemCalendarAlert,
            isCompleted: false,
            referenceDate: draft.isAllDay ? nil : ekEvent.startDate
        )
        if !localTriggers.isEmpty, try await notifications.ensureAuthorized() {
            for trigger in localTriggers {
                let body = trigger.offsetMinutes == 0 ? "日程即将开始" : "还有 \(trigger.offsetMinutes) 分钟开始"
                _ = try? await notifications.scheduleOneShot(
                    identifier: NotificationDeduplicationPolicy.eventNotificationID(for: savedID, offsetMinutes: trigger.offsetMinutes),
                    title: ekEvent.title ?? "日程",
                    body: body,
                    fireDate: trigger.fireDate,
                    categoryIdentifier: NotificationDeduplicationPolicy.eventCategoryID,
                    userInfo: ["eventIdentifier": savedID, "offsetMinutes": trigger.offsetMinutes],
                    calendar: calendar
                )
            }
        }

        return (savedID, isEditing ? "已更新" : "已添加")
    }

    func deleteEvent(
        identifier: String,
        span: ScheduleRecurrenceSpan = .thisEvent,
        notifications: NotificationService,
        metadataStore: ScheduleMetadataStore
    ) async throws -> String {
        guard calendarPermission.canRead else {
            throw EventKitServiceError.permissionDenied("未开启日历权限")
        }
        guard let existing = store.event(withIdentifier: identifier) else {
            await notifications.cancelAllEventNotifications(eventIdentifier: identifier)
            metadataStore.removeEventMetadata(id: identifier)
            throw EventKitServiceError.notFound("日程不存在")
        }
        let ekSpan: EKSpan = span == .futureEvents ? .futureEvents : .thisEvent
        try store.remove(existing, span: ekSpan, commit: true)
        await notifications.cancelAllEventNotifications(eventIdentifier: identifier)
        metadataStore.removeEventMetadata(id: identifier)
        return "已删除"
    }

    // MARK: - Reminders

    func fetchReminderBuckets(
        for day: Date,
        pendingNotifications: [String: UNNotificationRequest],
        notifications: NotificationService,
        metadataStore: ScheduleMetadataStore,
        now: Date = Date(),
        sort: ScheduleReminderSort = .time,
        calendar: Calendar = .current
    ) async -> ScheduleReminderBuckets {
        guard reminderPermission.canRead else { return ScheduleReminderBuckets() }
        let predicate = store.predicateForReminders(in: nil)
        let ekReminders: [EKReminder] = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { list in
                continuation.resume(returning: list ?? [])
            }
        }

        var models: [TimelineReminder] = []
        models.reserveCapacity(ekReminders.count)

        for (fallbackIdx, ek) in ekReminders.enumerated() {
            let id = ek.calendarItemIdentifier
            let hasSpecificTime = ek.dueDateComponents?.hour != nil
            let dueDate: Date? = ek.dueDateComponents.flatMap { comps in
                var resolved = comps
                if resolved.hour == nil {
                    resolved.hour = 9
                    resolved.minute = 0
                }
                return calendar.date(from: resolved)
            }

            if ek.isCompleted {
                let dueOnSelected = dueDate.map { calendar.isDate($0, inSameDayAs: day) } ?? false
                let completedOnSelected = ek.completionDate.map { calendar.isDate($0, inSameDayAs: day) } ?? false
                if !dueOnSelected && !completedOnSelected { continue }
            }

            let basePrefix = NotificationDeduplicationPolicy.reminderNotificationID(for: id)
            let systemOffsets = ScheduleAlertPresets.normalizedOffsets(
                (ek.alarms ?? []).compactMap { alarm -> Int? in
                    if let abs = alarm.absoluteDate, let dueDate {
                        return max(0, Int((dueDate.timeIntervalSince(abs) / 60.0).rounded()))
                    }
                    return max(0, Int((-alarm.relativeOffset / 60.0).rounded()))
                }
            )
            let cadenceOffsets = ek.isCompleted
                ? []
                : notifications.pendingOffsets(basePrefix: basePrefix, pendingNotifications: pendingNotifications)
            let meta = metadataStore.metadata(forReminder: id)
            let recurrence = ScheduleRecurrenceRule.from(ek.recurrenceRules)
            let order: Int = {
                if let m = meta, m.createdOrder > 0 { return m.createdOrder }
                if let created = ek.creationDate { return Int(created.timeIntervalSince1970) }
                return fallbackIdx
            }()

            models.append(TimelineReminder(
                id: id,
                title: ek.title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? ek.title : "无标题",
                dueDate: dueDate,
                hasSpecificTime: hasSpecificTime,
                isCompleted: ek.isCompleted,
                completionDate: ek.completionDate,
                notes: ek.notes ?? "",
                listIdentifier: ek.calendar.calendarIdentifier,
                listTitle: ek.calendar.title,
                priority: ek.priority,
                recurrence: recurrence,
                hasSystemAlarm: !systemOffsets.isEmpty,
                systemAlarmOffsetsMinutes: systemOffsets,
                usesCadenceNotification: !cadenceOffsets.isEmpty,
                cadenceNotificationOffsetsMinutes: cadenceOffsets,
                snoozedUntil: meta?.snoozedUntil,
                createdOrder: order
            ))
        }

        return ScheduleReminderLifecycle.bucket(
            reminders: models,
            selectedDate: day,
            now: now,
            sort: sort,
            calendar: calendar
        )
    }

    func fetchAllRemindersForSearch(
        pendingNotifications: [String: UNNotificationRequest],
        notifications: NotificationService,
        metadataStore: ScheduleMetadataStore,
        calendar: Calendar = .current
    ) async -> [TimelineReminder] {
        guard reminderPermission.canRead else { return [] }
        let predicate = store.predicateForReminders(in: nil)
        let ekReminders: [EKReminder] = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { list in
                continuation.resume(returning: list ?? [])
            }
        }
        return ekReminders.enumerated().map { idx, ek in
            let id = ek.calendarItemIdentifier
            let hasSpecificTime = ek.dueDateComponents?.hour != nil
            let dueDate: Date? = ek.dueDateComponents.flatMap { comps in
                var resolved = comps
                if resolved.hour == nil {
                    resolved.hour = 9
                    resolved.minute = 0
                }
                return calendar.date(from: resolved)
            }
            let basePrefix = NotificationDeduplicationPolicy.reminderNotificationID(for: id)
            let systemOffsets = ScheduleAlertPresets.normalizedOffsets(
                (ek.alarms ?? []).compactMap { alarm -> Int? in
                    if let abs = alarm.absoluteDate, let dueDate {
                        return max(0, Int((dueDate.timeIntervalSince(abs) / 60.0).rounded()))
                    }
                    return max(0, Int((-alarm.relativeOffset / 60.0).rounded()))
                }
            )
            let cadenceOffsets = notifications.pendingOffsets(basePrefix: basePrefix, pendingNotifications: pendingNotifications)
            let meta = metadataStore.metadata(forReminder: id)
            let order = (meta?.createdOrder ?? 0) > 0 ? (meta?.createdOrder ?? idx) : idx
            return TimelineReminder(
                id: id,
                title: ek.title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? ek.title : "无标题",
                dueDate: dueDate,
                hasSpecificTime: hasSpecificTime,
                isCompleted: ek.isCompleted,
                completionDate: ek.completionDate,
                notes: ek.notes ?? "",
                listIdentifier: ek.calendar.calendarIdentifier,
                listTitle: ek.calendar.title,
                priority: ek.priority,
                recurrence: ScheduleRecurrenceRule.from(ek.recurrenceRules),
                hasSystemAlarm: !systemOffsets.isEmpty,
                systemAlarmOffsetsMinutes: systemOffsets,
                usesCadenceNotification: !cadenceOffsets.isEmpty,
                cadenceNotificationOffsetsMinutes: cadenceOffsets,
                snoozedUntil: meta?.snoozedUntil,
                createdOrder: order
            )
        }
    }

    func saveReminder(
        _ draft: ReminderDraft,
        notifications: NotificationService,
        metadataStore: ScheduleMetadataStore,
        calendar: Calendar = .current
    ) async throws -> (reminderIdentifier: String, receipt: String) {
        if reminderPermission == .notDetermined {
            _ = try await requestReminderAccess()
        }
        guard reminderPermission.canRead else {
            throw EventKitServiceError.permissionDenied("未开启提醒权限")
        }

        let ekReminder: EKReminder
        let isEditing: Bool
        if let id = draft.reminderIdentifier,
           let existing = store.calendarItem(withIdentifier: id) as? EKReminder {
            ekReminder = existing
            isEditing = true
        } else {
            ekReminder = EKReminder(eventStore: store)
            isEditing = false
        }

        let cleanTitle = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        ekReminder.title = cleanTitle.isEmpty ? "新提醒" : cleanTitle
        ekReminder.notes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        ekReminder.isCompleted = draft.isCompleted
        ekReminder.completionDate = draft.isCompleted ? (ekReminder.completionDate ?? Date()) : nil
        ekReminder.priority = draft.priority.eventKitPriority

        let effectiveDueDate: Date?
        if draft.hasDueDate {
            if draft.hasSpecificTime {
                let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: draft.dueDate)
                ekReminder.dueDateComponents = comps
                effectiveDueDate = calendar.date(from: comps) ?? draft.dueDate
            } else {
                let comps = calendar.dateComponents([.year, .month, .day], from: draft.dueDate)
                ekReminder.dueDateComponents = comps
                var morning = comps
                morning.hour = 9
                morning.minute = 0
                effectiveDueDate = calendar.date(from: morning)
            }
        } else {
            ekReminder.dueDateComponents = nil
            effectiveDueDate = nil
        }

        if let listID = draft.listIdentifier,
           let list = store.calendar(withIdentifier: listID),
           list.allowsContentModifications {
            ekReminder.calendar = list
        } else if ekReminder.calendar == nil {
            guard let fallback = store.defaultCalendarForNewReminders() ?? store.calendars(for: .reminder).first(where: \.allowsContentModifications) else {
                throw EventKitServiceError.noWritableCalendar("没有可写入的提醒列表")
            }
            ekReminder.calendar = fallback
        }

        if draft.hasDueDate, let due = effectiveDueDate, let ekRule = draft.recurrence.toEKRecurrenceRule(anchorDate: due, calendar: calendar) {
            ekReminder.recurrenceRules = [ekRule]
        } else {
            ekReminder.recurrenceRules = nil
        }

        let normalizedOffsets = draft.hasDueDate ? ScheduleAlertPresets.normalizedOffsets(draft.alertOffsetsMinutes) : []
        if draft.useSystemReminderAlert, let due = effectiveDueDate, !draft.isCompleted, !normalizedOffsets.isEmpty {
            ekReminder.alarms = normalizedOffsets.map { offset in
                EKAlarm(absoluteDate: due.addingTimeInterval(TimeInterval(-offset * 60)))
            }
        } else {
            ekReminder.alarms = []
        }

        try store.save(ekReminder, commit: true)
        let savedID = ekReminder.calendarItemIdentifier
        await notifications.cancelAllReminderNotifications(reminderIdentifier: savedID)

        metadataStore.upsertReminderMetadata(
            id: savedID,
            priority: draft.priority,
            alertOffsets: normalizedOffsets,
            snoozedUntil: .some(nil),
            assignOrderIfMissing: !isEditing
        )

        let systemOffsets = draft.useSystemReminderAlert ? normalizedOffsets : []
        let localTriggers = NotificationDeduplicationPolicy.offsetsToScheduleLocally(
            requestedOffsets: normalizedOffsets,
            systemAlarmOffsets: systemOffsets,
            useSystemAlerts: draft.useSystemReminderAlert,
            isCompleted: draft.isCompleted,
            referenceDate: effectiveDueDate
        )

        if !localTriggers.isEmpty, try await notifications.ensureAuthorized() {
            for trigger in localTriggers {
                let body = trigger.offsetMinutes == 0 ? "时间到了" : "还有 \(trigger.offsetMinutes) 分钟"
                _ = try? await notifications.scheduleOneShot(
                    identifier: NotificationDeduplicationPolicy.reminderNotificationID(for: savedID, offsetMinutes: trigger.offsetMinutes),
                    title: ekReminder.title ?? "提醒",
                    body: body,
                    fireDate: trigger.fireDate,
                    categoryIdentifier: NotificationDeduplicationPolicy.reminderCategoryID,
                    userInfo: ["reminderIdentifier": savedID, "offsetMinutes": trigger.offsetMinutes],
                    calendar: calendar
                )
            }
        }

        return (savedID, isEditing ? "已更新" : "已记下")
    }

    func toggleReminderCompletion(
        identifier: String,
        notifications: NotificationService,
        metadataStore: ScheduleMetadataStore,
        calendar: Calendar = .current
    ) async throws -> (completed: Bool, receipt: String) {
        guard reminderPermission.canRead else {
            throw EventKitServiceError.permissionDenied("未开启提醒权限")
        }
        guard let existing = store.calendarItem(withIdentifier: identifier) as? EKReminder else {
            await notifications.cancelAllReminderNotifications(reminderIdentifier: identifier)
            metadataStore.removeReminderMetadata(id: identifier)
            throw EventKitServiceError.notFound("提醒不存在")
        }
        let next = !existing.isCompleted
        existing.isCompleted = next
        existing.completionDate = next ? Date() : nil
        try store.save(existing, commit: true)

        if next {
            await notifications.cancelAllReminderNotifications(reminderIdentifier: identifier)
            metadataStore.upsertReminderMetadata(id: identifier, snoozedUntil: .some(nil))
            return (true, "已完成")
        } else {
            let hasSystemAlarm = !(existing.alarms ?? []).isEmpty
            let savedOffsets = metadataStore.metadata(forReminder: identifier)?.alertOffsetsMinutes ?? [0]
            if let dueComps = existing.dueDateComponents,
               dueComps.hour != nil,
               let dueDate = calendar.date(from: dueComps),
               await notifications.authorizationState() == .authorized {
                let triggers = NotificationDeduplicationPolicy.offsetsToScheduleLocally(
                    requestedOffsets: savedOffsets.isEmpty ? [0] : savedOffsets,
                    systemAlarmOffsets: hasSystemAlarm ? savedOffsets : [],
                    useSystemAlerts: hasSystemAlarm,
                    isCompleted: false,
                    referenceDate: dueDate
                )
                for trigger in triggers {
                    _ = try? await notifications.scheduleOneShot(
                        identifier: NotificationDeduplicationPolicy.reminderNotificationID(for: identifier, offsetMinutes: trigger.offsetMinutes),
                        title: existing.title ?? "提醒",
                        body: "时间到了",
                        fireDate: trigger.fireDate,
                        categoryIdentifier: NotificationDeduplicationPolicy.reminderCategoryID,
                        userInfo: ["reminderIdentifier": identifier, "offsetMinutes": trigger.offsetMinutes],
                        calendar: calendar
                    )
                }
            }
            return (false, "已恢复")
        }
    }

    func rescheduleReminder(
        identifier: String,
        to newDueDate: Date,
        hasSpecificTime: Bool,
        notifications: NotificationService,
        metadataStore: ScheduleMetadataStore,
        calendar: Calendar = .current
    ) async throws -> String {
        guard reminderPermission.canRead else {
            throw EventKitServiceError.permissionDenied("未开启提醒权限")
        }
        guard let existing = store.calendarItem(withIdentifier: identifier) as? EKReminder else {
            throw EventKitServiceError.notFound("提醒不存在")
        }

        if hasSpecificTime {
            existing.dueDateComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: newDueDate)
        } else {
            existing.dueDateComponents = calendar.dateComponents([.year, .month, .day], from: newDueDate)
        }

        let hasSystemAlarm = !(existing.alarms ?? []).isEmpty
        let savedOffsets = metadataStore.metadata(forReminder: identifier)?.alertOffsetsMinutes ?? [0]
        let offsets = savedOffsets.isEmpty ? [0] : savedOffsets

        if hasSystemAlarm {
            existing.alarms = offsets.map { offset in
                EKAlarm(absoluteDate: newDueDate.addingTimeInterval(TimeInterval(-offset * 60)))
            }
        }

        try store.save(existing, commit: true)
        await notifications.cancelAllReminderNotifications(reminderIdentifier: identifier)
        metadataStore.upsertReminderMetadata(id: identifier, snoozedUntil: .some(nil))

        if !hasSystemAlarm, await notifications.authorizationState() == .authorized {
            let triggers = NotificationDeduplicationPolicy.offsetsToScheduleLocally(
                requestedOffsets: offsets,
                systemAlarmOffsets: [],
                useSystemAlerts: false,
                isCompleted: existing.isCompleted,
                referenceDate: newDueDate
            )
            for trigger in triggers {
                _ = try? await notifications.scheduleOneShot(
                    identifier: NotificationDeduplicationPolicy.reminderNotificationID(for: identifier, offsetMinutes: trigger.offsetMinutes),
                    title: existing.title ?? "提醒",
                    body: "时间到了",
                    fireDate: trigger.fireDate,
                    categoryIdentifier: NotificationDeduplicationPolicy.reminderCategoryID,
                    userInfo: ["reminderIdentifier": identifier, "offsetMinutes": trigger.offsetMinutes],
                    calendar: calendar
                )
            }
        }

        return "已调整时间"
    }

    func updateReminderPriority(
        identifier: String,
        priority: SchedulePriority,
        metadataStore: ScheduleMetadataStore
    ) throws -> String {
        guard reminderPermission.canRead else {
            throw EventKitServiceError.permissionDenied("未开启提醒权限")
        }
        guard let existing = store.calendarItem(withIdentifier: identifier) as? EKReminder else {
            throw EventKitServiceError.notFound("提醒不存在")
        }
        existing.priority = priority.eventKitPriority
        try store.save(existing, commit: true)
        metadataStore.upsertReminderMetadata(id: identifier, priority: priority)
        return "已更新"
    }

    func snoozeReminder(
        identifier: String,
        title: String,
        delayMinutes: Int,
        notifications: NotificationService,
        metadataStore: ScheduleMetadataStore
    ) async throws -> Date {
        guard let fireDate = try await notifications.scheduleSnooze(
            itemIdentifier: identifier,
            title: title,
            body: "\(delayMinutes) 分钟后提醒",
            delayMinutes: delayMinutes,
            categoryIdentifier: NotificationDeduplicationPolicy.reminderCategoryID,
            userInfo: ["reminderIdentifier": identifier]
        ) else {
            throw EventKitServiceError.permissionDenied("未开启通知权限")
        }
        metadataStore.upsertReminderMetadata(id: identifier, snoozedUntil: .some(fireDate))
        return fireDate
    }

    func deleteReminder(
        identifier: String,
        notifications: NotificationService,
        metadataStore: ScheduleMetadataStore
    ) async throws -> String {
        guard reminderPermission.canRead else {
            throw EventKitServiceError.permissionDenied("未开启提醒权限")
        }
        guard let existing = store.calendarItem(withIdentifier: identifier) as? EKReminder else {
            await notifications.cancelAllReminderNotifications(reminderIdentifier: identifier)
            metadataStore.removeReminderMetadata(id: identifier)
            throw EventKitServiceError.notFound("提醒不存在")
        }
        try store.remove(existing, commit: true)
        await notifications.cancelAllReminderNotifications(reminderIdentifier: identifier)
        metadataStore.removeReminderMetadata(id: identifier)
        return "已删除"
    }

    private func hexString(from cgColor: CGColor?) -> String? {
        guard let cgColor, let components = cgColor.converted(to: CGColorSpaceCreateDeviceRGB(), intent: .defaultIntent, options: nil)?.components,
              components.count >= 3 else { return nil }
        let r = Int((components[0] * 255).rounded())
        let g = Int((components[1] * 255).rounded())
        let b = Int((components[2] * 255).rounded())
        return String(format: "#%02X%02X%02X", min(255, max(0, r)), min(255, max(0, g)), min(255, max(0, b)))
    }
}
