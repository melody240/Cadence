import EventKit
import Foundation
import Observation
import UIKit

@MainActor @Observable
final class ScheduleStore {
    // Schedule (Calendar Events)
    var selectedDate: Date = Date()
    var events: [TimelineEvent] = []
    var writableCalendars: [ScheduleCalendarInfo] = []
    var calendarPermission: SchedulePermissionState = .notDetermined
    var scanTrigger = 0

    // Reminders
    var reminderBuckets = ScheduleReminderBuckets()
    var allReminderLists: [ScheduleCalendarInfo] = []
    var writableReminderLists: [ScheduleCalendarInfo] = []
    var listFilter: ScheduleReminderListFilter
    var reminderPermission: SchedulePermissionState = .notDetermined
    var notificationPermission: SchedulePermissionState = .notDetermined
    var preferences: SchedulePreferences

    var isLoading = false
    var isSaving = false
    var receipt: ScheduleReceipt?

    @ObservationIgnored private let eventKit: EventKitService
    @ObservationIgnored private let notifications: NotificationService
    @ObservationIgnored private let metadataStore: ScheduleMetadataStore
    @ObservationIgnored private let aiService = ScheduleAIService()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var receiptDismissTask: Task<Void, Never>?
    @ObservationIgnored private var refreshGeneration = 0
    @ObservationIgnored private var lastRefreshAt: ContinuousClock.Instant?

    private static let listFilterStorageKey = "cadence.schedule.reminderListFilter.v1"

    init(
        eventKit: EventKitService? = nil,
        notifications: NotificationService? = nil,
        metadataStore: ScheduleMetadataStore? = nil
    ) {
        let resolvedEventKit = eventKit ?? .shared
        let resolvedNotifications = notifications ?? .shared
        let resolvedMeta = metadataStore ?? .shared
        self.eventKit = resolvedEventKit
        self.notifications = resolvedNotifications
        self.metadataStore = resolvedMeta
        self.preferences = resolvedMeta.preferences
        self.calendarPermission = resolvedEventKit.calendarPermission
        self.reminderPermission = resolvedEventKit.reminderPermission
        if let data = UserDefaults.standard.data(forKey: Self.listFilterStorageKey),
           let decoded = try? JSONDecoder().decode(ScheduleReminderListFilter.self, from: data) {
            self.listFilter = decoded
        } else {
            self.listFilter = ScheduleReminderListFilter()
        }
        registerSystemObservers()
        registerNotificationActionHandler()
    }

    // MARK: - Schedule Derived State

    var allDayEvents: [TimelineEvent] {
        events.filter(\.isAllDay)
    }

    var timedEvents: [TimelineEvent] {
        events.filter { !$0.isAllDay }
    }

    var hourlyPillarLoads: [ScheduleHourPillarLoad] {
        TimelineLayoutEngine.hourlyPillarLoads(timedEvents, on: selectedDate)
    }

    var totalScheduledHours: Double {
        let mins = hourlyPillarLoads.reduce(0.0) { $0 + $1.occupiedMinutes }
        return mins / 60.0
    }

    // MARK: - Reminder Derived State

    /// Active reminders strictly ordered by time ascending, then user-added order for undated items.
    var orderedActiveReminders: [TimelineReminder] {
        let hidden = listFilter.hiddenReminderListIDs
        let items = reminderBuckets.orderedForDeck
        guard !hidden.isEmpty else { return items }
        return items.filter { !hidden.contains($0.listIdentifier) }
    }

    var completedReminders: [TimelineReminder] {
        let hidden = listFilter.hiddenReminderListIDs
        guard !hidden.isEmpty else { return reminderBuckets.completed }
        return reminderBuckets.completed.filter { !hidden.contains($0.listIdentifier) }
    }

    func updateListFilter(_ next: ScheduleReminderListFilter) {
        listFilter = next
        if let data = try? JSONEncoder().encode(next) {
            UserDefaults.standard.set(data, forKey: Self.listFilterStorageKey)
        }
    }

    // MARK: - Draft Factories

    func makeDefaultEventDraft(startDate: Date) -> EventDraft {
        let preferredCal = preferences.defaultCalendarIdentifier.flatMap { id in
            writableCalendars.contains(where: { $0.id == id }) ? id : nil
        } ?? writableCalendars.first?.id

        return EventDraft(
            startDate: startDate,
            endDate: startDate.addingTimeInterval(3600),
            calendarIdentifier: preferredCal,
            priority: .none,
            recurrence: .none,
            alertOffsetsMinutes: preferences.defaultEventAlertOffsets,
            useSystemCalendarAlert: preferences.defaultEventUseSystemAlert
        )
    }

    func makeDefaultReminderDraft(
        dueDate: Date = Date(),
        hasDueDate: Bool = true,
        hasSpecificTime: Bool = true
    ) -> ReminderDraft {
        let preferredList = preferences.defaultReminderListIdentifier.flatMap { id in
            writableReminderLists.contains(where: { $0.id == id }) ? id : nil
        } ?? writableReminderLists.first?.id

        return ReminderDraft(
            hasDueDate: hasDueDate,
            hasSpecificTime: hasSpecificTime,
            dueDate: dueDate,
            listIdentifier: preferredList,
            priority: .none,
            recurrence: .none,
            alertOffsetsMinutes: preferences.defaultReminderAlertOffsets,
            useSystemReminderAlert: preferences.defaultReminderUseSystemAlert
        )
    }

    // MARK: - Refresh & Date Navigation

    func refreshIfStale(minInterval: Duration = .seconds(12)) async {
        if let last = lastRefreshAt, last.duration(to: .now) < minInterval {
            return
        }
        await refresh()
    }

    func refresh() async {
        lastRefreshAt = .now
        refreshGeneration &+= 1
        let gen = refreshGeneration
        let hadLoaded = !events.isEmpty || !orderedActiveReminders.isEmpty || !completedReminders.isEmpty
        if !hadLoaded {
            isLoading = true
        }
        defer { if refreshGeneration == gen { isLoading = false } }

        calendarPermission = eventKit.calendarPermission
        reminderPermission = eventKit.reminderPermission
        notificationPermission = await notifications.authorizationState()

        writableCalendars = eventKit.writableEventCalendars()
        allReminderLists = eventKit.allReminderLists()
        writableReminderLists = allReminderLists.filter(\.allowsContentModifications)

        let pendingMap = await notifications.pendingRequestMap()
        guard refreshGeneration == gen else { return }

        let targetDay = selectedDate
        let fetchedEvents = eventKit.fetchEvents(
            for: targetDay,
            pendingNotifications: pendingMap,
            notifications: notifications,
            metadataStore: metadataStore
        )
        let fetchedBuckets = await eventKit.fetchReminderBuckets(
            for: Date(),
            pendingNotifications: pendingMap,
            notifications: notifications,
            metadataStore: metadataStore,
            sort: .time
        )
        guard refreshGeneration == gen else { return }

        events = fetchedEvents
        reminderBuckets = fetchedBuckets
    }

    func selectDate(_ date: Date) {
        let wasToday = Calendar.current.isDateInToday(selectedDate)
        selectedDate = date
        if Calendar.current.isDateInToday(date) && !wasToday {
            scanTrigger &+= 1
        }
        Task { await refresh() }
    }

    func shiftDay(by delta: Int) {
        guard let next = Calendar.current.date(byAdding: .day, value: delta, to: selectedDate) else { return }
        selectDate(next)
    }

    func jumpToToday() {
        selectedDate = Date()
        scanTrigger &+= 1
        Task { await refresh() }
    }

    // MARK: - Preferences & Permissions

    func updatePreferences(_ next: SchedulePreferences) {
        metadataStore.savePreferences(next)
        preferences = metadataStore.preferences
    }

    func requestCalendarAccess() async -> Bool {
        do {
            calendarPermission = try await eventKit.requestCalendarAccess()
            if calendarPermission.canRead {
                showReceipt("已开启日历", tone: .success)
                await refresh()
                return true
            } else {
                showReceipt("请在设置中开启日历权限", tone: .warning)
                return false
            }
        } catch {
            showReceipt(error.localizedDescription, tone: .error)
            return false
        }
    }

    func requestReminderAccess() async -> Bool {
        do {
            reminderPermission = try await eventKit.requestReminderAccess()
            if reminderPermission.canRead {
                showReceipt("已开启提醒", tone: .success)
                await refresh()
                return true
            } else {
                showReceipt("请在设置中开启提醒权限", tone: .warning)
                return false
            }
        } catch {
            showReceipt(error.localizedDescription, tone: .error)
            return false
        }
    }

    func requestNotificationAccess() async -> Bool {
        do {
            notificationPermission = try await notifications.requestAuthorization()
            if notificationPermission == .authorized {
                showReceipt("已开启通知", tone: .success)
                await refresh()
                return true
            } else {
                showReceipt("请在设置中开启通知权限", tone: .warning)
                return false
            }
        } catch {
            showReceipt(error.localizedDescription, tone: .error)
            return false
        }
    }

    // MARK: - Voice Distillation & Search

    func parseVoiceReminder(_ rawText: String, model: ModelConnection?) async -> [ScheduleAIItemDraft] {
        let outcome = await aiService.parse(
            text: rawText,
            model: model,
            preferRemindersOnly: true,
            referenceDate: Date(),
            calendar: .current
        )
        return outcome.items
    }

    @discardableResult
    func commitDistilledReminders(_ drafts: [ScheduleAIItemDraft]) async -> Int {
        let selected = drafts.filter(\.isSelected)
        guard !selected.isEmpty, !isSaving else { return 0 }
        isSaving = true
        defer { isSaving = false }

        var successCount = 0
        var lastError: String?

        for item in selected {
            var draft = makeDefaultReminderDraft(
                dueDate: item.dueDate ?? Date(),
                hasDueDate: item.dueDate != nil,
                hasSpecificTime: item.hasSpecificTime
            )
            draft.title = item.title
            draft.notes = item.notes
            draft.priority = item.priority
            draft.recurrence = item.recurrence
            draft.alertOffsetsMinutes = item.dueDate != nil ? item.alertOffsetsMinutes : []
            do {
                _ = try await eventKit.saveReminder(draft, notifications: notifications, metadataStore: metadataStore)
                successCount += 1
            } catch {
                lastError = error.localizedDescription
            }
        }

        if successCount > 0 {
            showReceipt(successCount == 1 ? "已记下" : "已记下 \(successCount) 条", tone: .success)
        } else if let lastError {
            showReceipt(lastError, tone: .error)
        }
        await refresh()
        return successCount
    }

    func search(query rawQuery: String) async -> [ScheduleSearchResult] {
        let q = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }

        let now = Date()
        let cal = Calendar.current
        let start = cal.date(byAdding: .day, value: -180, to: now) ?? now.addingTimeInterval(-180 * 86_400)
        let end = cal.date(byAdding: .day, value: 365, to: now) ?? now.addingTimeInterval(365 * 86_400)
        let pendingMap = await notifications.pendingRequestMap()
        var results: [ScheduleSearchResult] = []

        let matchedEvents = eventKit.fetchEvents(
            from: start,
            to: end,
            pendingNotifications: pendingMap,
            notifications: notifications,
            metadataStore: metadataStore
        )
        for ev in matchedEvents {
            if ev.title.lowercased().contains(q)
                || ev.location.lowercased().contains(q)
                || ev.notes.lowercased().contains(q) {
                results.append(ScheduleSearchResult(
                    id: "ev.\(ev.id)",
                    title: ev.title,
                    subtitle: ev.location.isEmpty ? ev.calendarTitle : ev.location,
                    date: ev.startDate,
                    payload: .event(ev)
                ))
            }
        }

        let allRems = await eventKit.fetchAllRemindersForSearch(
            pendingNotifications: pendingMap,
            notifications: notifications,
            metadataStore: metadataStore
        )
        for rem in allRems {
            if rem.title.lowercased().contains(q)
                || rem.notes.lowercased().contains(q)
                || rem.listTitle.lowercased().contains(q) {
                results.append(ScheduleSearchResult(
                    id: "rem.\(rem.id)",
                    title: rem.title,
                    subtitle: rem.listTitle,
                    date: rem.dueDate,
                    payload: .reminder(rem)
                ))
            }
        }

        return Array(results.sorted { a, b in
            let da = a.date ?? .distantFuture
            let db = b.date ?? .distantFuture
            return abs(da.timeIntervalSince(now)) < abs(db.timeIntervalSince(now))
        }.prefix(60))
    }

    // MARK: - Event CRUD

    @discardableResult
    func saveEvent(_ draft: EventDraft) async -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            let result = try await eventKit.saveEvent(draft, notifications: notifications, metadataStore: metadataStore)
            showReceipt(result.receipt, tone: .success)
            await refresh()
            return true
        } catch {
            showReceipt(error.localizedDescription, tone: .error)
            await refresh()
            return false
        }
    }

    @discardableResult
    func deleteEvent(identifier: String, span: ScheduleRecurrenceSpan = .thisEvent) async -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            let msg = try await eventKit.deleteEvent(
                identifier: identifier,
                span: span,
                notifications: notifications,
                metadataStore: metadataStore
            )
            showReceipt(msg, tone: .info)
            await refresh()
            return true
        } catch {
            showReceipt(error.localizedDescription, tone: .error)
            await refresh()
            return false
        }
    }

    // MARK: - Reminder CRUD

    @discardableResult
    func saveReminder(_ draft: ReminderDraft) async -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            let result = try await eventKit.saveReminder(draft, notifications: notifications, metadataStore: metadataStore)
            showReceipt(result.receipt, tone: .success)
            await refresh()
            return true
        } catch {
            showReceipt(error.localizedDescription, tone: .error)
            await refresh()
            return false
        }
    }

    func toggleReminderCompletion(_ reminder: TimelineReminder) async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            let result = try await eventKit.toggleReminderCompletion(
                identifier: reminder.id,
                notifications: notifications,
                metadataStore: metadataStore
            )
            showReceipt(result.receipt, tone: result.completed ? .success : .info)
            await refresh()
        } catch {
            showReceipt(error.localizedDescription, tone: .error)
            await refresh()
        }
    }

    func rescheduleReminder(_ reminder: TimelineReminder, to targetDay: Date, hasSpecificTime: Bool? = nil) async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        let keepTime = hasSpecificTime ?? reminder.hasSpecificTime
        let resolvedDate = ScheduleReminderLifecycle.rescheduledDate(
            originalDueDate: reminder.dueDate,
            hasSpecificTime: keepTime,
            targetDay: targetDay
        )
        do {
            let msg = try await eventKit.rescheduleReminder(
                identifier: reminder.id,
                to: resolvedDate,
                hasSpecificTime: keepTime,
                notifications: notifications,
                metadataStore: metadataStore
            )
            showReceipt(msg, tone: .success)
            await refresh()
        } catch {
            showReceipt(error.localizedDescription, tone: .error)
            await refresh()
        }
    }

    func snoozeReminder(_ reminder: TimelineReminder, minutes: Int? = nil) async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        let delay = minutes ?? preferences.defaultSnoozeMinutes
        do {
            let fireDate = try await eventKit.snoozeReminder(
                identifier: reminder.id,
                title: reminder.title,
                delayMinutes: delay,
                notifications: notifications,
                metadataStore: metadataStore
            )
            let timeText = StudioDateFormatters.hourMinute.string(from: fireDate)
            showReceipt("稍后 \(timeText) 提醒", tone: .info)
            await refresh()
        } catch {
            showReceipt(error.localizedDescription, tone: .error)
        }
    }

    @discardableResult
    func deleteReminder(identifier: String) async -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            let msg = try await eventKit.deleteReminder(
                identifier: identifier,
                notifications: notifications,
                metadataStore: metadataStore
            )
            showReceipt(msg, tone: .info)
            await refresh()
            return true
        } catch {
            showReceipt(error.localizedDescription, tone: .error)
            await refresh()
            return false
        }
    }

    // MARK: - Receipts & Cleanup

    func clearReceipt() {
        receiptDismissTask?.cancel()
        receipt = nil
    }

    func clearLocalData() {
        clearReceipt()
        metadataStore.clearAll()
        preferences = metadataStore.preferences
    }

    func showReceipt(_ message: String, tone: ScheduleReceipt.Tone) {
        receiptDismissTask?.cancel()
        receipt = ScheduleReceipt(message: message, tone: tone)
        receiptDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.2))
            guard !Task.isCancelled else { return }
            self?.receipt = nil
        }
    }

    // MARK: - System Observers & Notification Actions

    private func registerNotificationActionHandler() {
        CadenceNotificationDelegate.shared.onAction = { [weak self] action in
            guard let self else { return }
            switch action {
            case let .completeReminder(id):
                if let res = try? await self.eventKit.toggleReminderCompletion(
                    identifier: id,
                    notifications: self.notifications,
                    metadataStore: self.metadataStore
                ) {
                    self.showReceipt(res.receipt, tone: .success)
                    await self.refresh()
                }
            case let .snoozeReminder(id, title, minutes):
                if let fire = try? await self.eventKit.snoozeReminder(
                    identifier: id,
                    title: title,
                    delayMinutes: minutes,
                    notifications: self.notifications,
                    metadataStore: self.metadataStore
                ) {
                    let t = StudioDateFormatters.hourMinute.string(from: fire)
                    self.showReceipt("稍后 \(t) 提醒", tone: .info)
                    await self.refresh()
                }
            }
        }
    }

    private func registerSystemObservers() {
        let nc = NotificationCenter.default
        let names: [Notification.Name] = [
            .EKEventStoreChanged,
            .NSCalendarDayChanged,
            UIApplication.significantTimeChangeNotification,
            .NSSystemTimeZoneDidChange,
        ]
        for name in names {
            let token = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.refresh()
                }
            }
            observers.append(token)
        }
    }
}
