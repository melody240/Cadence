import Foundation
import SwiftUI
#if canImport(AlarmKit)
import AlarmKit
#endif

#if canImport(AlarmKit)
@available(iOS 26.0, *)
struct CadenceAlarmMetadata: AlarmMetadata {
    var title: String
    var managedByCadence: Bool = true
}
#endif

enum AlarmServiceError: LocalizedError {
    case permissionDenied
    case limitReached
    case scheduleFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            if #available(iOS 26.0, *) {
                return "闹钟权限未授权，请在系统设置中允许 Cadence 使用系统闹钟。"
            } else {
                return "通知权限未授权，请在系统设置中允许 Cadence 发送定时通知。"
            }
        case .limitReached:
            return "系统闹钟数量已达上限，请先取消不再需要的闹钟后重试。"
        case let .scheduleFailed(detail):
            return detail
        }
    }
}

@MainActor
final class AlarmService {
    static let shared = AlarmService()

    private let fileURL: URL
    private let legacyFileURL: URL
    private let notifications: NotificationService

    init(storageDirectory: URL? = nil, notifications: NotificationService? = nil) {
        self.notifications = notifications ?? .shared
        let root = storageDirectory ?? URL.applicationSupportDirectory.appendingPathComponent("Cadence", isDirectory: true)
        self.fileURL = root.appendingPathComponent("cadence-alarms-v1.json")
        let legacyRoot = storageDirectory ?? URL.applicationSupportDirectory.appendingPathComponent("Clause", isDirectory: true)
        self.legacyFileURL = legacyRoot.appendingPathComponent("clause-alarms-v1.json")
    }

    var supportsAlarmKit: Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            return true
        }
        #endif
        return false
    }

    var featureTitle: String {
        supportsAlarmKit ? "闹钟" : "定时通知"
    }

    func authorizationState() async -> SchedulePermissionState {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            switch AlarmManager.shared.authorizationState {
            case .notDetermined: return .notDetermined
            case .authorized: return .authorized
            case .denied: return .denied
            @unknown default: return .denied
            }
        }
        #endif
        return await notifications.authorizationState()
    }

    func requestAuthorization() async throws -> SchedulePermissionState {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            let state = try await AlarmManager.shared.requestAuthorization()
            switch state {
            case .authorized: return .authorized
            case .denied: return .denied
            case .notDetermined: return .notDetermined
            @unknown default: return .denied
            }
        }
        #endif
        return try await notifications.requestAuthorization()
    }

    func loadLocalRecords() -> [CadenceAlarmRecord] {
        if let data = try? Data(contentsOf: fileURL),
           let records = try? JSONDecoder().decode([CadenceAlarmRecord].self, from: data) {
            return records
        }
        if let data = try? Data(contentsOf: legacyFileURL),
           let records = try? JSONDecoder().decode([CadenceAlarmRecord].self, from: data) {
            saveLocalRecords(records)
            return records
        }
        return []
    }

    func saveLocalRecords(_ records: [CadenceAlarmRecord]) {
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(records).write(to: fileURL, options: [.atomic, .completeFileProtection])
    }

    /// Reconciles ONLY Cadence-managed alarms against AlarmKit (iOS 26+) or pending UserNotifications (iOS 17–25).
    func reconcile(_ records: [CadenceAlarmRecord]) async -> [CadenceAlarmRecord] {
        var updated = records

        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            let systemAlarms = (try? AlarmManager.shared.alarms) ?? []
            let byID = Dictionary(uniqueKeysWithValues: systemAlarms.map { ($0.id, $0) })
            for i in updated.indices where updated[i].backend == .alarmKit {
                let rec = updated[i]
                if let sys = byID[rec.id] {
                    updated[i].systemStatus = mapAlarmKitState(sys.state)
                    updated[i].statusDetail = "AlarmKit · \(updated[i].systemStatus.label)"
                    updated[i].isEnabled = true
                } else if rec.isEnabled && rec.systemStatus != .failed {
                    // One-shot alarm already fired or was cancelled in system UI.
                    if let oneShot = rec.oneShotDate, oneShot < Date() {
                        updated[i].isEnabled = false
                        updated[i].systemStatus = .disabled
                        updated[i].statusDetail = "单次闹钟已过触发时间"
                    } else {
                        updated[i].isEnabled = false
                        updated[i].systemStatus = .cancelled
                        updated[i].statusDetail = "已在系统侧取消或未调度"
                    }
                }
            }
            saveLocalRecords(updated)
            return updated
        }
        #endif

        for i in updated.indices where updated[i].backend == .localNotification {
            let rec = updated[i]
            let hasPending = await notifications.hasPendingAlarmNotification(for: rec.id)
            if hasPending {
                updated[i].systemStatus = .scheduled
                updated[i].statusDetail = "定时通知已安排"
            } else if rec.isEnabled && rec.systemStatus != .failed {
                updated[i].isEnabled = false
                updated[i].systemStatus = .disabled
                updated[i].statusDetail = "定时通知已触发或已取消"
            }
        }
        saveLocalRecords(updated)
        return updated
    }

    /// Schedules or updates a single Cadence-owned alarm and updates state strictly from the system receipt.
    func upsert(
        draft: AlarmDraft,
        existingRecords: [CadenceAlarmRecord],
        calendar: Calendar = .current
    ) async -> (records: [CadenceAlarmRecord], saved: CadenceAlarmRecord, receipt: ScheduleReceipt) {
        let alarmID = draft.id ?? UUID()
        let cleanTitle = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = cleanTitle.isEmpty ? "闹钟" : cleanTitle
        let sortedWeekdays = Array(draft.weekdays).filter { (1...7).contains($0) }.sorted()
        let oneShot: Date? = sortedWeekdays.isEmpty
            ? CadenceAlarmRecord.nextOneShotDate(hour: draft.hour, minute: draft.minute, on: draft.targetDate, calendar: calendar)
            : nil

        var record = CadenceAlarmRecord(
            id: alarmID,
            title: title,
            hour: draft.hour,
            minute: draft.minute,
            oneShotDate: oneShot,
            weekdays: sortedWeekdays,
            isEnabled: draft.isEnabled,
            backend: supportsAlarmKit ? .alarmKit : .localNotification,
            systemStatus: draft.isEnabled ? .scheduled : .disabled,
            statusDetail: "",
            updatedAt: Date()
        )

        let receipt: ScheduleReceipt
        if !draft.isEnabled {
            cancelSystemEntry(for: record)
            record.systemStatus = .disabled
            record.statusDetail = "已关闭闹钟"
            receipt = ScheduleReceipt(message: record.statusDetail, tone: .info)
        } else {
            do {
                let outcome = try await scheduleSystemEntry(for: record, calendar: calendar)
                record.systemStatus = outcome.status
                record.statusDetail = outcome.detail
                receipt = ScheduleReceipt(message: outcome.detail, tone: .success)
            } catch {
                record.isEnabled = false
                record.systemStatus = .failed
                record.statusDetail = error.localizedDescription
                receipt = ScheduleReceipt(message: error.localizedDescription, tone: .error)
            }
        }

        var next = existingRecords
        if let idx = next.firstIndex(where: { $0.id == record.id }) {
            next[idx] = record
        } else {
            next.append(record)
        }
        next.sort { ($0.hour, $0.minute, $0.title) < ($1.hour, $1.minute, $1.title) }
        saveLocalRecords(next)
        return (next, record, receipt)
    }

    func toggle(
        alarmID: UUID,
        enabled: Bool,
        existingRecords: [CadenceAlarmRecord],
        calendar: Calendar = .current
    ) async -> (records: [CadenceAlarmRecord], receipt: ScheduleReceipt) {
        guard let existing = existingRecords.first(where: { $0.id == alarmID }) else {
            return (existingRecords, ScheduleReceipt(message: "未找到对应闹钟。", tone: .warning))
        }
        let draft = AlarmDraft(
            id: existing.id,
            title: existing.title,
            hour: existing.hour,
            minute: existing.minute,
            targetDate: existing.oneShotDate ?? Date(),
            weekdays: Set(existing.weekdays),
            isEnabled: enabled
        )
        let result = await upsert(draft: draft, existingRecords: existingRecords, calendar: calendar)
        return (result.records, result.receipt)
    }

    func delete(
        alarmID: UUID,
        existingRecords: [CadenceAlarmRecord]
    ) -> (records: [CadenceAlarmRecord], receipt: ScheduleReceipt) {
        var next = existingRecords
        if let record = next.first(where: { $0.id == alarmID }) {
            cancelSystemEntry(for: record)
        } else {
            notifications.cancelAlarmNotifications(for: alarmID)
        }
        next.removeAll { $0.id == alarmID }
        saveLocalRecords(next)
        return (next, ScheduleReceipt(message: "已删除闹钟", tone: .info))
    }

    func deleteAll(existingRecords: [CadenceAlarmRecord]) {
        for record in existingRecords {
            cancelSystemEntry(for: record)
        }
        saveLocalRecords([])
    }

    private func scheduleSystemEntry(
        for record: CadenceAlarmRecord,
        calendar: Calendar
    ) async throws -> (status: AlarmSystemStatus, detail: String) {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            var auth = AlarmManager.shared.authorizationState
            if auth == .notDetermined {
                auth = try await AlarmManager.shared.requestAuthorization()
            }
            guard auth == .authorized else {
                throw AlarmServiceError.permissionDenied
            }

            // Cancel any prior schedule with the same ID before re-scheduling.
            try? AlarmManager.shared.cancel(id: record.id)

            let schedule: Alarm.Schedule
            if record.weekdays.isEmpty {
                let target = record.oneShotDate ?? CadenceAlarmRecord.nextOneShotDate(
                    hour: record.hour,
                    minute: record.minute,
                    on: Date(),
                    calendar: calendar
                )
                schedule = .fixed(target)
            } else {
                let localeDays = record.weekdays.compactMap(Self.localeWeekday(from:))
                let time = Alarm.Schedule.Relative.Time(hour: record.hour, minute: record.minute)
                schedule = .relative(.init(time: time, repeats: .weekly(localeDays)))
            }

            let alert: AlarmPresentation.Alert
            if #available(iOS 26.1, *) {
                alert = AlarmPresentation.Alert(title: LocalizedStringResource(stringLiteral: record.title))
            } else {
                alert = AlarmPresentation.Alert(
                    title: LocalizedStringResource(stringLiteral: record.title),
                    stopButton: AlarmButton(text: "停止", textColor: .white, systemImageName: "stop.fill")
                )
            }

            let attributes = AlarmAttributes<CadenceAlarmMetadata>(
                presentation: AlarmPresentation(alert: alert),
                metadata: CadenceAlarmMetadata(title: record.title),
                tintColor: CadenceModuleTheme.schedule.solidButton
            )
            let config = AlarmManager.AlarmConfiguration<CadenceAlarmMetadata>.alarm(
                schedule: schedule,
                attributes: attributes
            )

            do {
                let systemReceipt = try await AlarmManager.shared.schedule(id: record.id, configuration: config)
                let status = mapAlarmKitState(systemReceipt.state)
                let label = record.isRepeating
                    ? "已设闹钟 · \(record.repeatDescription) \(record.timeString)"
                    : "已设闹钟 \(record.timeString)"
                return (status, label)
            } catch let error as AlarmManager.AlarmError {
                switch error {
                case .maximumLimitReached:
                    throw AlarmServiceError.limitReached
                @unknown default:
                    throw AlarmServiceError.scheduleFailed("系统闹钟调度失败：\(error.localizedDescription)")
                }
            } catch {
                throw AlarmServiceError.scheduleFailed("系统闹钟调度失败：\(error.localizedDescription)")
            }
        }
        #endif

        let detail = try await notifications.scheduleFallbackAlarm(record, calendar: calendar)
        return (.scheduled, detail)
    }

    private func cancelSystemEntry(for record: CadenceAlarmRecord) {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *), record.backend == .alarmKit {
            try? AlarmManager.shared.cancel(id: record.id)
        }
        #endif
        notifications.cancelAlarmNotifications(for: record.id)
    }

    #if canImport(AlarmKit)
    @available(iOS 26.0, *)
    private func mapAlarmKitState(_ state: Alarm.State) -> AlarmSystemStatus {
        switch state {
        case .scheduled: return .scheduled
        case .countdown: return .countdown
        case .paused: return .paused
        case .alerting: return .alerting
        @unknown default: return .scheduled
        }
    }

    private static func localeWeekday(from calendarWeekday: Int) -> Locale.Weekday? {
        switch calendarWeekday {
        case 1: return .sunday
        case 2: return .monday
        case 3: return .tuesday
        case 4: return .wednesday
        case 5: return .thursday
        case 6: return .friday
        case 7: return .saturday
        default: return nil
        }
    }
    #endif
}
