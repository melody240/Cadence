import Foundation

enum ScheduleSubTab: String, CaseIterable, Identifiable, Hashable, Sendable {
    case agenda
    case reminders

    var id: String { rawValue }

    var title: String {
        switch self {
        case .agenda: "日程"
        case .reminders: "提醒"
        }
    }

    var systemImage: String {
        switch self {
        case .agenda: "calendar.day.timeline.left"
        case .reminders: "checklist.checked"
        }
    }
}

enum SchedulePermissionState: Equatable, Sendable {
    case notDetermined
    case authorized
    case writeOnly
    case denied
    case restricted

    var label: String {
        switch self {
        case .notDetermined: "未开启"
        case .authorized: "已开启"
        case .writeOnly: "仅写入"
        case .denied: "已关闭"
        case .restricted: "受限制"
        }
    }

    var canRead: Bool { self == .authorized }
    var canWrite: Bool { self == .authorized || self == .writeOnly }
}

enum ScheduleCreateKind: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case event, reminder
    var id: String { rawValue }

    var title: String {
        switch self {
        case .event: "日程"
        case .reminder: "提醒"
        }
    }

    var systemImage: String {
        switch self {
        case .event: "calendar"
        case .reminder: "checklist"
        }
    }
}

// MARK: - Priority, Recurrence, Multi-Offset Alerts & Filters

enum SchedulePriority: Int, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case none = 0
    case low = 1
    case medium = 2
    case high = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .none: "无"
        case .low: "低"
        case .medium: "中"
        case .high: "高"
        }
    }

    var shortBadge: String? {
        switch self {
        case .none: nil
        case .low: "低"
        case .medium: "中"
        case .high: "高"
        }
    }

    var sortRank: Int { rawValue }

    init(eventKitPriority: Int) {
        switch eventKitPriority {
        case 1...4: self = .high
        case 5: self = .medium
        case 6...9: self = .low
        default: self = .none
        }
    }

    var eventKitPriority: Int {
        switch self {
        case .none: 0
        case .low: 9
        case .medium: 5
        case .high: 1
        }
    }
}

enum ScheduleRecurrenceFrequency: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case none
    case daily
    case weekdays
    case weekly
    case biweekly
    case monthly
    case yearly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: "不重复"
        case .daily: "每天"
        case .weekdays: "工作日"
        case .weekly: "每周"
        case .biweekly: "每两周"
        case .monthly: "每月"
        case .yearly: "每年"
        }
    }

    var compactBadge: String? {
        switch self {
        case .none: nil
        case .daily: "每天"
        case .weekdays: "工作日"
        case .weekly: "每周"
        case .biweekly: "每2周"
        case .monthly: "每月"
        case .yearly: "每年"
        }
    }
}

struct ScheduleRecurrenceRule: Codable, Equatable, Hashable, Sendable {
    var frequency: ScheduleRecurrenceFrequency = .none
    /// Calendar weekday integers: 1 = Sunday, 2 = Monday, ..., 7 = Saturday.
    var weekdays: [Int] = []
    var endDate: Date? = nil

    static let none = ScheduleRecurrenceRule()

    var isRepeating: Bool { frequency != .none }

    var normalizedWeekdays: [Int] {
        Array(Set(weekdays.filter { (1...7).contains($0) })).sorted()
    }

    var displayLabel: String {
        switch frequency {
        case .none:
            return "不重复"
        case .daily:
            return "每天"
        case .weekdays:
            return "工作日"
        case .weekly:
            return weekdaySummary(prefix: "每周", fallback: "每周")
        case .biweekly:
            return weekdaySummary(prefix: "每两周", fallback: "每两周")
        case .monthly:
            return "每月"
        case .yearly:
            return "每年"
        }
    }

    var compactBadge: String? {
        switch frequency {
        case .none:
            return nil
        case .weekly where !normalizedWeekdays.isEmpty && normalizedWeekdays.count <= 3:
            return weekdaySummary(prefix: "周", fallback: "每周")
        default:
            return frequency.compactBadge
        }
    }

    private func weekdaySummary(prefix: String, fallback: String) -> String {
        let sorted = normalizedWeekdays
        guard !sorted.isEmpty else { return fallback }
        if sorted == [1, 2, 3, 4, 5, 6, 7] { return frequency == .biweekly ? "每两周" : "每天" }
        if sorted == [2, 3, 4, 5, 6] && frequency == .weekly { return "工作日" }
        if sorted == [1, 7] && frequency == .weekly { return "周末" }
        let names = [1: "日", 2: "一", 3: "二", 4: "三", 5: "四", 6: "五", 7: "六"]
        let ordered = [2, 3, 4, 5, 6, 7, 1].filter { sorted.contains($0) }
        return prefix + ordered.compactMap { names[$0] }.joined(separator: "、")
    }
}

enum ScheduleRecurrenceSpan: String, CaseIterable, Identifiable, Hashable, Sendable {
    case thisEvent
    case futureEvents

    var id: String { rawValue }

    var title: String {
        switch self {
        case .thisEvent: "仅这一次"
        case .futureEvents: "这次及之后所有"
        }
    }
}

enum ScheduleAlertPresets {
    static let standardOffsets: [Int] = [0, 5, 15, 30, 60, 120, 1440]
    static let maxOffsetsPerItem = 3

    static func normalizedOffsets(_ offsets: [Int], maxCount: Int = maxOffsetsPerItem) -> [Int] {
        let cleaned = Array(Set(offsets.filter { $0 >= 0 })).sorted()
        if cleaned.count <= maxCount { return cleaned }
        return Array(cleaned.prefix(maxCount))
    }

    static func label(for minutes: Int) -> String {
        if minutes <= 0 { return "准时" }
        if minutes < 60 { return "提前 \(minutes) 分" }
        if minutes % 1440 == 0 { return "提前 \(minutes / 1440) 天" }
        if minutes % 60 == 0 { return "提前 \(minutes / 60) 小时" }
        let h = minutes / 60
        let m = minutes % 60
        return "提前 \(h)小时\(m)分"
    }

    static func compactLabel(for minutes: Int) -> String {
        if minutes <= 0 { return "准时" }
        if minutes < 60 { return "-\(minutes)m" }
        if minutes % 1440 == 0 { return "-\(minutes / 1440)d" }
        if minutes % 60 == 0 { return "-\(minutes / 60)h" }
        return "-\(minutes)m"
    }

    static func summaryText(for offsets: [Int]) -> String? {
        let normalized = normalizedOffsets(offsets, maxCount: 6)
        guard !normalized.isEmpty else { return nil }
        if normalized.count == 1 {
            return label(for: normalized[0])
        }
        return normalized.prefix(3).map(compactLabel(for:)).joined(separator: " · ")
    }
}

enum ScheduleReminderFilter: String, CaseIterable, Identifiable, Hashable, Sendable {
    case all
    case overdue
    case highPriority
    case upcoming

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "全部"
        case .overdue: "已逾期"
        case .highPriority: "重要"
        case .upcoming: "即将"
        }
    }
}

enum ScheduleReminderSort: String, CaseIterable, Identifiable, Hashable, Sendable {
    case time
    case priority

    var id: String { rawValue }

    var title: String {
        switch self {
        case .time: "按时间"
        case .priority: "按重要"
        }
    }
}

// MARK: - Local Metadata & Preferences

struct ScheduleItemMetadata: Codable, Equatable, Hashable, Sendable {
    var priority: SchedulePriority = .none
    var alertOffsetsMinutes: [Int] = []
    var snoozedUntil: Date? = nil
    var createdOrder: Int = 0
    var updatedAt: Date = Date()
}

struct SchedulePreferences: Codable, Equatable, Sendable {
    var defaultEventAlertOffsets: [Int] = [15]
    var defaultEventUseSystemAlert: Bool = true
    var defaultReminderAlertOffsets: [Int] = [0]
    var defaultReminderUseSystemAlert: Bool = false
    var defaultCalendarIdentifier: String? = nil
    var defaultReminderListIdentifier: String? = nil
    var defaultSnoozeMinutes: Int = 15
}

// MARK: - Core Calendar Event & Reminder Models

struct TimelineEvent: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let eventIdentifier: String
    let title: String
    let startDate: Date
    let endDate: Date
    let isAllDay: Bool
    let location: String
    let notes: String
    let calendarIdentifier: String
    let calendarTitle: String
    let calendarColorHex: String?
    let priority: SchedulePriority
    let recurrence: ScheduleRecurrenceRule
    let hasSystemAlarm: Bool
    let systemAlarmOffsetsMinutes: [Int]
    let usesCadenceNotification: Bool
    let cadenceNotificationOffsetsMinutes: [Int]

    var isRecurring: Bool { recurrence.isRepeating }

    var durationMinutes: Int {
        max(15, Int((endDate.timeIntervalSince(startDate) / 60.0).rounded()))
    }

    var effectiveAlertOffsetsMinutes: [Int] {
        ScheduleAlertPresets.normalizedOffsets(systemAlarmOffsetsMinutes + cadenceNotificationOffsetsMinutes)
    }

    var alertSummaryText: String? {
        ScheduleAlertPresets.summaryText(for: effectiveAlertOffsetsMinutes)
    }
}

struct ScheduleHourPillarLoad: Identifiable, Equatable, Sendable {
    var id: Int { hour }
    let hour: Int // 0...23
    let occupiedMinutes: Double // 0...60
    let eventCount: Int
    let leadEventTitle: String?
    let accentHex: String?

    /// Normalized height ratio in [0, 1] for radial polar pillar elevation.
    var loadRatio: Double {
        min(1.0, max(0.0, occupiedMinutes / 60.0))
    }

    /// Number of lit stacked pillar tiers (0...5), inspired by RunningDotMatrixRing.
    var litTiers: Int {
        guard occupiedMinutes > 1 else { return 0 }
        return min(5, max(1, Int(ceil(loadRatio * 5.0))))
    }
}

struct TimelineReminder: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let title: String
    let dueDate: Date?
    let hasSpecificTime: Bool
    let isCompleted: Bool
    let completionDate: Date?
    let notes: String
    let listIdentifier: String
    let listTitle: String
    let priority: Int
    let recurrence: ScheduleRecurrenceRule
    let hasSystemAlarm: Bool
    let systemAlarmOffsetsMinutes: [Int]
    let usesCadenceNotification: Bool
    let cadenceNotificationOffsetsMinutes: [Int]
    let snoozedUntil: Date?
    let createdOrder: Int

    init(
        id: String,
        title: String,
        dueDate: Date?,
        hasSpecificTime: Bool,
        isCompleted: Bool,
        completionDate: Date?,
        notes: String,
        listIdentifier: String,
        listTitle: String,
        priority: Int,
        recurrence: ScheduleRecurrenceRule,
        hasSystemAlarm: Bool,
        systemAlarmOffsetsMinutes: [Int],
        usesCadenceNotification: Bool,
        cadenceNotificationOffsetsMinutes: [Int],
        snoozedUntil: Date?,
        createdOrder: Int = 0
    ) {
        self.id = id
        self.title = title
        self.dueDate = dueDate
        self.hasSpecificTime = hasSpecificTime
        self.isCompleted = isCompleted
        self.completionDate = completionDate
        self.notes = notes
        self.listIdentifier = listIdentifier
        self.listTitle = listTitle
        self.priority = priority
        self.recurrence = recurrence
        self.hasSystemAlarm = hasSystemAlarm
        self.systemAlarmOffsetsMinutes = systemAlarmOffsetsMinutes
        self.usesCadenceNotification = usesCadenceNotification
        self.cadenceNotificationOffsetsMinutes = cadenceNotificationOffsetsMinutes
        self.snoozedUntil = snoozedUntil
        self.createdOrder = createdOrder
    }

    var schedulePriority: SchedulePriority {
        SchedulePriority(eventKitPriority: priority)
    }

    var isRecurring: Bool { recurrence.isRepeating }

    var effectiveAlertOffsetsMinutes: [Int] {
        ScheduleAlertPresets.normalizedOffsets(systemAlarmOffsetsMinutes + cadenceNotificationOffsetsMinutes)
    }

    var alertSummaryText: String? {
        guard !isCompleted else { return nil }
        return ScheduleAlertPresets.summaryText(for: effectiveAlertOffsetsMinutes)
    }

    func isOverdue(relativeTo now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard !isCompleted, let dueDate else { return false }
        if hasSpecificTime {
            return dueDate < now
        }
        return calendar.startOfDay(for: dueDate) < calendar.startOfDay(for: now)
    }

    func overdueBadgeText(relativeTo now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard isOverdue(relativeTo: now, calendar: calendar), let dueDate else { return nil }
        let startOfDueDay = calendar.startOfDay(for: dueDate)
        let startOfToday = calendar.startOfDay(for: now)
        let dayDiff = calendar.dateComponents([.day], from: startOfDueDay, to: startOfToday).day ?? 0
        if dayDiff >= 1 {
            return "已过 \(dayDiff) 天"
        }
        let minutes = max(1, Int(now.timeIntervalSince(dueDate) / 60))
        if minutes >= 60 {
            return "已过 \(minutes / 60) 小时"
        }
        return "已过 \(minutes) 分钟"
    }

    func activeSnoozeDate(relativeTo now: Date = Date()) -> Date? {
        guard !isCompleted, let snoozedUntil, snoozedUntil > now else { return nil }
        return snoozedUntil
    }
}

// MARK: - Reminder Lifecycle Bucketing & Deck Ordering Engine

struct ScheduleReminderBuckets: Equatable, Sendable {
    var overdue: [TimelineReminder] = []
    var selectedDayTimed: [TimelineReminder] = []
    var selectedDayActive: [TimelineReminder] = []
    var upcoming: [TimelineReminder] = []
    var undated: [TimelineReminder] = []
    var completed: [TimelineReminder] = []

    var totalIncompleteCount: Int {
        overdue.count + selectedDayActive.count + upcoming.count + undated.count
    }

    /// Chronologically ordered active reminders for the floating stacked deck & scrollable list:
    /// 1. Reminders with a due date sorted chronologically ascending (earliest / overdue first)
    /// 2. Reminders without a due date sorted strictly in user-added order (`createdOrder` ascending).
    var orderedForDeck: [TimelineReminder] {
        var seen = Set<String>()
        var combined: [TimelineReminder] = []
        for item in overdue + selectedDayActive + upcoming + undated where !item.isCompleted {
            if seen.insert(item.id).inserted {
                combined.append(item)
            }
        }
        return combined.sorted { a, b in
            switch (a.dueDate, b.dueDate) {
            case let (da?, db?):
                if da != db { return da < db }
                if a.createdOrder != b.createdOrder { return a.createdOrder < b.createdOrder }
                return a.title.localizedStandardCompare(b.title) == .orderedAscending
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                if a.createdOrder != b.createdOrder { return a.createdOrder < b.createdOrder }
                return a.title.localizedStandardCompare(b.title) == .orderedAscending
            }
        }
    }
}

enum ScheduleReminderLifecycle {
    static func bucket(
        reminders: [TimelineReminder],
        selectedDate: Date,
        now: Date = Date(),
        upcomingHorizonDays: Int = 30,
        sort: ScheduleReminderSort = .time,
        calendar: Calendar = .current
    ) -> ScheduleReminderBuckets {
        let startOfSelected = calendar.startOfDay(for: selectedDate)
        let startOfToday = calendar.startOfDay(for: now)
        let upcomingAnchor = max(startOfSelected, startOfToday)
        let upcomingEnd = calendar.date(byAdding: .day, value: max(1, upcomingHorizonDays) + 1, to: upcomingAnchor)
            ?? upcomingAnchor.addingTimeInterval(Double(upcomingHorizonDays + 1) * 86_400)

        var overdue: [TimelineReminder] = []
        var selectedDayTimed: [TimelineReminder] = []
        var selectedDayActive: [TimelineReminder] = []
        var upcoming: [TimelineReminder] = []
        var undated: [TimelineReminder] = []
        var completed: [TimelineReminder] = []

        for item in reminders {
            if item.isCompleted {
                let dueOnSelected = item.dueDate.map { calendar.isDate($0, inSameDayAs: selectedDate) } ?? false
                let completedOnSelected = item.completionDate.map { calendar.isDate($0, inSameDayAs: selectedDate) } ?? false
                if dueOnSelected && item.hasSpecificTime {
                    selectedDayTimed.append(item)
                }
                if dueOnSelected || completedOnSelected {
                    completed.append(item)
                }
                continue
            }

            guard let dueDate = item.dueDate else {
                undated.append(item)
                continue
            }

            if calendar.isDate(dueDate, inSameDayAs: selectedDate) && item.hasSpecificTime {
                selectedDayTimed.append(item)
            }

            if item.isOverdue(relativeTo: now, calendar: calendar) {
                overdue.append(item)
            } else if calendar.isDate(dueDate, inSameDayAs: selectedDate) {
                selectedDayActive.append(item)
            } else {
                let dueDay = calendar.startOfDay(for: dueDate)
                if dueDay > upcomingAnchor && dueDay < upcomingEnd {
                    upcoming.append(item)
                }
            }
        }

        let comparator = makeComparator(sort: sort)
        overdue.sort { ($0.dueDate ?? .distantPast) < ($1.dueDate ?? .distantPast) }
        selectedDayTimed.sort { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
        selectedDayActive.sort(by: comparator)
        upcoming.sort(by: comparator)
        undated.sort { a, b in
            if a.createdOrder != b.createdOrder { return a.createdOrder < b.createdOrder }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
        completed.sort { ($0.completionDate ?? $0.dueDate ?? .distantPast) > ($1.completionDate ?? $1.dueDate ?? .distantPast) }

        return ScheduleReminderBuckets(
            overdue: overdue,
            selectedDayTimed: selectedDayTimed,
            selectedDayActive: selectedDayActive,
            upcoming: upcoming,
            undated: undated,
            completed: completed
        )
    }

    private static func makeComparator(sort: ScheduleReminderSort) -> (TimelineReminder, TimelineReminder) -> Bool {
        { a, b in
            if sort == .priority && a.schedulePriority != b.schedulePriority {
                return a.schedulePriority.sortRank > b.schedulePriority.sortRank
            }
            switch (a.dueDate, b.dueDate) {
            case let (da?, db?) where da != db:
                return da < db
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            default:
                if a.createdOrder != b.createdOrder { return a.createdOrder < b.createdOrder }
                return a.title.localizedStandardCompare(b.title) == .orderedAscending
            }
        }
    }

    static func rescheduledDate(
        originalDueDate: Date?,
        hasSpecificTime: Bool,
        targetDay: Date,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Date {
        var dayComps = calendar.dateComponents([.year, .month, .day], from: targetDay)
        guard hasSpecificTime else {
            return calendar.date(from: dayComps) ?? calendar.startOfDay(for: targetDay)
        }
        if let originalDueDate {
            let timeComps = calendar.dateComponents([.hour, .minute], from: originalDueDate)
            dayComps.hour = timeComps.hour
            dayComps.minute = timeComps.minute
        } else {
            dayComps.hour = 9
            dayComps.minute = 0
        }
        let candidate = calendar.date(from: dayComps) ?? targetDay
        if candidate > now || !calendar.isDate(targetDay, inSameDayAs: now) {
            return candidate
        }
        let nextHour = calendar.date(byAdding: .hour, value: 1, to: now) ?? now.addingTimeInterval(3600)
        let nextComps = calendar.dateComponents([.year, .month, .day, .hour], from: nextHour)
        let rounded = calendar.date(from: nextComps) ?? nextHour
        if calendar.isDate(rounded, inSameDayAs: targetDay) {
            return rounded
        }
        var endOfDay = calendar.dateComponents([.year, .month, .day], from: targetDay)
        endOfDay.hour = 23
        endOfDay.minute = 30
        return calendar.date(from: endOfDay) ?? rounded
    }
}

// MARK: - Alarms (Internal Persistence Compatibility)

enum AlarmBackend: String, Codable, Hashable, Sendable {
    case alarmKit
    case localNotification

    var displayLabel: String {
        switch self {
        case .alarmKit: "系统闹钟"
        case .localNotification: "定时通知"
        }
    }
}

enum AlarmSystemStatus: String, Codable, Hashable, Sendable {
    case scheduled, alerting, countdown, paused, disabled, cancelled, failed

    var label: String {
        switch self {
        case .scheduled: "已开启"
        case .alerting: "响铃中"
        case .countdown: "倒计时"
        case .paused: "已暂停"
        case .disabled: "已关闭"
        case .cancelled: "已取消"
        case .failed: "未生效"
        }
    }
}

struct CadenceAlarmRecord: Codable, Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    var title: String
    var hour: Int
    var minute: Int
    var oneShotDate: Date?
    var weekdays: [Int]
    var isEnabled: Bool
    var backend: AlarmBackend
    var systemStatus: AlarmSystemStatus
    var statusDetail: String
    var updatedAt: Date

    var isRepeating: Bool { !weekdays.isEmpty }

    var timeString: String {
        String(format: "%02d:%02d", hour, minute)
    }

    var repeatDescription: String {
        let sorted = Array(Set(weekdays)).sorted()
        guard !sorted.isEmpty else { return "单次" }
        if sorted == [1, 2, 3, 4, 5, 6, 7] { return "每天" }
        if sorted == [2, 3, 4, 5, 6] { return "工作日" }
        if sorted == [1, 7] { return "周末" }
        let names = [1: "日", 2: "一", 3: "二", 4: "三", 5: "四", 6: "五", 7: "六"]
        let ordered = [2, 3, 4, 5, 6, 7, 1].filter { sorted.contains($0) }
        return "每周" + ordered.compactMap { names[$0] }.joined(separator: "、")
    }

    static func nextOneShotDate(hour: Int, minute: Int, on preferredDay: Date, now: Date = Date(), calendar: Calendar = .current) -> Date {
        var comps = calendar.dateComponents([.year, .month, .day], from: preferredDay)
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        let candidate = calendar.date(from: comps) ?? preferredDay
        guard candidate <= now else { return candidate }

        var nextComps = calendar.dateComponents([.year, .month, .day], from: now)
        nextComps.hour = hour
        nextComps.minute = minute
        nextComps.second = 0
        let nextCandidate = calendar.date(from: nextComps) ?? candidate
        guard nextCandidate <= now else { return nextCandidate }
        return calendar.date(byAdding: .day, value: 1, to: nextCandidate) ?? nextCandidate.addingTimeInterval(86_400)
    }
}

struct ScheduleCalendarInfo: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let colorHex: String?
    let allowsContentModifications: Bool
}

struct ScheduleReceipt: Equatable, Sendable {
    enum Tone: Equatable, Sendable {
        case success, info, warning, error
    }
    let id = UUID()
    let message: String
    let tone: Tone

    init(message: String, tone: Tone) {
        self.message = message
        self.tone = tone
    }
}

// MARK: - Drafts

struct EventDraft: Equatable {
    var eventIdentifier: String?
    var title = ""
    var isAllDay = false
    var startDate: Date
    var endDate: Date
    var location = ""
    var notes = ""
    var calendarIdentifier: String?
    var priority: SchedulePriority = .none
    var recurrence: ScheduleRecurrenceRule = .none
    var alertOffsetsMinutes: [Int] = [15]
    var useSystemCalendarAlert = true
    var applySpan: ScheduleRecurrenceSpan = .thisEvent
    var isExistingRecurring = false
}

struct ReminderDraft: Equatable {
    var reminderIdentifier: String?
    var title = ""
    var hasDueDate = true
    var hasSpecificTime = true
    var dueDate: Date
    var isCompleted = false
    var notes = ""
    var listIdentifier: String?
    var priority: SchedulePriority = .none
    var recurrence: ScheduleRecurrenceRule = .none
    var alertOffsetsMinutes: [Int] = [0]
    var useSystemReminderAlert = false
    var hasExistingSystemAlarm = false
}

struct AlarmDraft: Equatable {
    var id: UUID?
    var title = ""
    var hour: Int
    var minute: Int
    var targetDate: Date
    var weekdays: Set<Int> = []
    var isEnabled = true
}

// MARK: - Pure Timeline Layout, Hourly Pillar Loads & Viewport Geometry

enum TimelineLayoutEngine {
    struct PositionedEvent: Identifiable, Equatable, Sendable {
        var id: String { event.id }
        let event: TimelineEvent
        let startFraction: Double
        let endFraction: Double
        let column: Int
        let columnCount: Int
    }

    static func dayBounds(for day: Date, calendar: Calendar = .current) -> (start: Date, end: Date, duration: TimeInterval) {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        return (start, end, max(1, end.timeIntervalSince(start)))
    }

    static func fractionOfDay(for date: Date, on day: Date, calendar: Calendar = .current) -> Double {
        let bounds = dayBounds(for: day, calendar: calendar)
        let offset = date.timeIntervalSince(bounds.start)
        return min(1.0, max(0.0, offset / bounds.duration))
    }

    static func date(atFraction fraction: Double, on day: Date, snapMinutes: Int = 15, calendar: Calendar = .current) -> Date {
        let bounds = dayBounds(for: day, calendar: calendar)
        let clamped = min(0.999, max(0.0, fraction))
        let rawSeconds = clamped * bounds.duration
        let stepSeconds = Double(max(1, snapMinutes) * 60)
        let snapped = (rawSeconds / stepSeconds).rounded() * stepSeconds
        let maxSeconds = max(0, bounds.duration - stepSeconds)
        return bounds.start.addingTimeInterval(min(maxSeconds, max(0, snapped)))
    }

    /// Computes 24 hourly load pillars (00:00–23:00) for the floating polar pillar ring hero.
    static func hourlyPillarLoads(_ events: [TimelineEvent], on day: Date, calendar: Calendar = .current) -> [ScheduleHourPillarLoad] {
        let bounds = dayBounds(for: day, calendar: calendar)
        let timed = events.filter { !$0.isAllDay }

        return (0..<24).map { hour in
            let slotStart = bounds.start.addingTimeInterval(TimeInterval(hour * 3600))
            let slotEnd = slotStart.addingTimeInterval(3600)
            var intervals: [(Date, Date)] = []
            var count = 0
            var leadTitle: String?
            var leadHex: String?

            for ev in timed {
                let s = max(slotStart, ev.startDate)
                let e = min(slotEnd, max(ev.endDate, ev.startDate.addingTimeInterval(15 * 60)))
                if e > s {
                    intervals.append((s, e))
                    count += 1
                    if leadTitle == nil {
                        leadTitle = ev.title
                        leadHex = ev.calendarColorHex
                    }
                }
            }

            // Merge overlapping intervals inside the hour so occupiedMinutes never exceeds 60.
            let sorted = intervals.sorted { $0.0 < $1.0 }
            var merged: [(Date, Date)] = []
            for pair in sorted {
                if let last = merged.last, pair.0 <= last.1 {
                    merged[merged.count - 1].1 = max(last.1, pair.1)
                } else {
                    merged.append(pair)
                }
            }
            let occupiedSecs = merged.reduce(0.0) { $0 + $1.1.timeIntervalSince($1.0) }
            return ScheduleHourPillarLoad(
                hour: hour,
                occupiedMinutes: min(60.0, occupiedSecs / 60.0),
                eventCount: count,
                leadEventTitle: leadTitle,
                accentHex: leadHex
            )
        }
    }

    static func layoutEvents(_ events: [TimelineEvent], on day: Date, calendar: Calendar = .current) -> [PositionedEvent] {
        let bounds = dayBounds(for: day, calendar: calendar)
        struct RawSpan {
            let event: TimelineEvent
            let startF: Double
            let endF: Double
        }

        let spans: [RawSpan] = events
            .filter { !$0.isAllDay }
            .compactMap { event in
                let clampedStart = max(bounds.start, event.startDate)
                let clampedEnd = min(bounds.end, max(event.endDate, event.startDate.addingTimeInterval(15 * 60)))
                guard clampedEnd > bounds.start && clampedStart < bounds.end else { return nil }
                let s = max(0.0, clampedStart.timeIntervalSince(bounds.start) / bounds.duration)
                let e = min(1.0, max(s + 0.018, clampedEnd.timeIntervalSince(bounds.start) / bounds.duration))
                return RawSpan(event: event, startF: s, endF: e)
            }
            .sorted { a, b in
                if abs(a.startF - b.startF) > 0.0001 { return a.startF < b.startF }
                if abs(a.endF - b.endF) > 0.0001 { return a.endF > b.endF }
                return a.event.id < b.event.id
            }

        guard !spans.isEmpty else { return [] }

        var clusters: [[RawSpan]] = []
        var currentCluster: [RawSpan] = []
        var clusterMaxEnd = -1.0

        for span in spans {
            if currentCluster.isEmpty || span.startF < clusterMaxEnd - 0.0001 {
                currentCluster.append(span)
                clusterMaxEnd = max(clusterMaxEnd, span.endF)
            } else {
                clusters.append(currentCluster)
                currentCluster = [span]
                clusterMaxEnd = span.endF
            }
        }
        if !currentCluster.isEmpty { clusters.append(currentCluster) }

        var output: [PositionedEvent] = []
        output.reserveCapacity(spans.count)

        for cluster in clusters {
            var columnEndTimes: [Double] = []
            var assigned: [(RawSpan, Int)] = []
            for span in cluster {
                if let col = columnEndTimes.firstIndex(where: { $0 <= span.startF + 0.0001 }) {
                    columnEndTimes[col] = span.endF
                    assigned.append((span, col))
                } else {
                    let col = columnEndTimes.count
                    columnEndTimes.append(span.endF)
                    assigned.append((span, col))
                }
            }
            let totalCols = max(1, columnEndTimes.count)
            for (span, col) in assigned {
                output.append(PositionedEvent(
                    event: span.event,
                    startFraction: span.startF,
                    endFraction: span.endF,
                    column: col,
                    columnCount: totalCols
                ))
            }
        }
        return output
    }
}

enum TimelineViewportGeometry {
    static func scanStartY(
        visibleStartFraction: Double,
        nowFraction: Double,
        totalTimelineHeight: CGFloat
    ) -> CGFloat {
        let targetY = CGFloat(min(1.0, max(0.0, nowFraction))) * totalTimelineHeight
        let visibleTopY = CGFloat(min(1.0, max(0.0, visibleStartFraction))) * totalTimelineHeight
        if visibleTopY >= targetY - 36 {
            return max(0, targetY - min(targetY, 220))
        }
        return visibleTopY
    }

    static func targetScrollHour(for now: Date, calendar: Calendar = .current) -> Int {
        let hour = calendar.component(.hour, from: now)
        return max(0, min(20, hour - 2))
    }
}

// MARK: - Notification Deduplication Policies

enum NotificationDeduplicationPolicy {
    static let reminderCategoryID = "cadence.reminder.category"
    static let eventCategoryID = "cadence.event.category"
    static let actionCompleteID = "cadence.action.complete"
    static let actionSnooze15ID = "cadence.action.snooze15"
    static let actionSnooze60ID = "cadence.action.snooze60"

    static func eventNotificationID(for eventIdentifier: String) -> String {
        "cadence.event.\(eventIdentifier)"
    }

    static func eventNotificationID(for eventIdentifier: String, offsetMinutes: Int) -> String {
        "cadence.event.\(eventIdentifier).m\(max(0, offsetMinutes))"
    }

    static func reminderNotificationID(for reminderIdentifier: String) -> String {
        "cadence.reminder.\(reminderIdentifier)"
    }

    static func reminderNotificationID(for reminderIdentifier: String, offsetMinutes: Int) -> String {
        "cadence.reminder.\(reminderIdentifier).m\(max(0, offsetMinutes))"
    }

    static func snoozeNotificationID(for itemIdentifier: String) -> String {
        "cadence.snooze.\(itemIdentifier)"
    }

    static func alarmNotificationIDs(for alarmID: UUID) -> [String] {
        ["cadence.alarm.\(alarmID.uuidString).once"] + (1...7).map { "cadence.alarm.\(alarmID.uuidString).w\($0)" }
    }

    static func parseOffsetMinutes(from identifier: String, basePrefix: String) -> Int? {
        if identifier == basePrefix { return 0 }
        let suffixPrefix = basePrefix + ".m"
        guard identifier.hasPrefix(suffixPrefix) else { return nil }
        return Int(identifier.dropFirst(suffixPrefix.count))
    }

    static func offsetsToScheduleLocally(
        requestedOffsets: [Int],
        systemAlarmOffsets: [Int],
        useSystemAlerts: Bool,
        isCompleted: Bool,
        referenceDate: Date?,
        now: Date = Date()
    ) -> [(offsetMinutes: Int, fireDate: Date)] {
        guard !useSystemAlerts, !isCompleted, let referenceDate else { return [] }
        let systemSet = Set(systemAlarmOffsets)
        let normalized = ScheduleAlertPresets.normalizedOffsets(requestedOffsets)
        return normalized.compactMap { offset in
            guard !systemSet.contains(offset) else { return nil }
            let fire = referenceDate.addingTimeInterval(TimeInterval(-offset * 60))
            guard fire > now else { return nil }
            return (offset, fire)
        }
    }
}
