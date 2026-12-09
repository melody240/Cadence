import Foundation

/// Executable domain checks for Cadence Schedule & Reminders:
/// 1) 24-hour polar pillar load aggregation (overlapping clamp <= 60m)
/// 2) Chronological + insertion-order reminder deck sorting (`orderedForDeck`)
/// 3) Rescheduling & multi-offset notification deduplication
/// 4) Natural-language voice distillation, key fragment keep mask & summary formatting
@main
struct SchedulePipelineChecks {
    static func main() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!

        func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
            var c = DateComponents()
            c.year = year
            c.month = month
            c.day = day
            c.hour = hour
            c.minute = minute
            c.timeZone = calendar.timeZone
            return calendar.date(from: c)!
        }

        let today = makeDate(2026, 12, 5, 8, 10) // Saturday

        // 1. Hourly Polar Pillar Loads (overlapping events clamped cleanly to <= 60 mins)
        let ev1 = TimelineEvent(
            id: "e1", eventIdentifier: "e1", title: "产品评审",
            startDate: makeDate(2026, 12, 5, 14, 0), endDate: makeDate(2026, 12, 5, 15, 0),
            isAllDay: false, location: "3F", notes: "",
            calendarIdentifier: "c1", calendarTitle: "工作", calendarColorHex: "#4F46E5",
            priority: .high, recurrence: .none,
            hasSystemAlarm: true, systemAlarmOffsetsMinutes: [15],
            usesCadenceNotification: false, cadenceNotificationOffsetsMinutes: []
        )
        let ev2 = TimelineEvent(
            id: "e2", eventIdentifier: "e2", title: "重叠同步",
            startDate: makeDate(2026, 12, 5, 14, 30), endDate: makeDate(2026, 12, 5, 15, 30),
            isAllDay: false, location: "", notes: "",
            calendarIdentifier: "c1", calendarTitle: "工作", calendarColorHex: "#2F86F6",
            priority: .none, recurrence: .none,
            hasSystemAlarm: false, systemAlarmOffsetsMinutes: [],
            usesCadenceNotification: false, cadenceNotificationOffsetsMinutes: []
        )
        let loads = TimelineLayoutEngine.hourlyPillarLoads([ev1, ev2], on: today, calendar: calendar)
        precondition(loads.count == 24)
        precondition(abs(loads[14].occupiedMinutes - 60.0) < 0.01, "14:00 overlapping hour must clamp to 60m")
        precondition(loads[14].eventCount == 2 && loads[14].litTiers == 5)
        precondition(abs(loads[15].occupiedMinutes - 30.0) < 0.01, "15:00 should have 30m")
        precondition(loads[10].occupiedMinutes == 0 && loads[10].litTiers == 0)

        // 2. Chronological + User-Added Insertion Order (`orderedForDeck`)
        let remLater = TimelineReminder(
            id: "r_later", title: "晚间复盘", dueDate: makeDate(2026, 12, 5, 20, 0),
            hasSpecificTime: true, isCompleted: false, completionDate: nil,
            notes: "", listIdentifier: "l1", listTitle: "默认", priority: 0,
            recurrence: .none, hasSystemAlarm: false, systemAlarmOffsetsMinutes: [],
            usesCadenceNotification: false, cadenceNotificationOffsetsMinutes: [],
            snoozedUntil: nil, createdOrder: 1
        )
        let remEarlier = TimelineReminder(
            id: "r_earlier", title: "下午开会", dueDate: makeDate(2026, 12, 5, 14, 0),
            hasSpecificTime: true, isCompleted: false, completionDate: nil,
            notes: "", listIdentifier: "l1", listTitle: "默认", priority: 1,
            recurrence: .none, hasSystemAlarm: false, systemAlarmOffsetsMinutes: [],
            usesCadenceNotification: true, cadenceNotificationOffsetsMinutes: [0],
            snoozedUntil: nil, createdOrder: 2
        )
        let remUndatedSecond = TimelineReminder(
            id: "r_u2", title: "买咖啡豆", dueDate: nil,
            hasSpecificTime: false, isCompleted: false, completionDate: nil,
            notes: "", listIdentifier: "l1", listTitle: "默认", priority: 0,
            recurrence: .none, hasSystemAlarm: false, systemAlarmOffsetsMinutes: [],
            usesCadenceNotification: false, cadenceNotificationOffsetsMinutes: [],
            snoozedUntil: nil, createdOrder: 5
        )
        let remUndatedFirst = TimelineReminder(
            id: "r_u1", title: "整理桌面", dueDate: nil,
            hasSpecificTime: false, isCompleted: false, completionDate: nil,
            notes: "", listIdentifier: "l1", listTitle: "默认", priority: 0,
            recurrence: .none, hasSystemAlarm: false, systemAlarmOffsetsMinutes: [],
            usesCadenceNotification: false, cadenceNotificationOffsetsMinutes: [],
            snoozedUntil: nil, createdOrder: 3
        )

        let buckets = ScheduleReminderLifecycle.bucket(
            reminders: [remLater, remUndatedSecond, remEarlier, remUndatedFirst],
            selectedDate: today,
            now: today,
            calendar: calendar
        )
        precondition(
            buckets.orderedForDeck.map(\.id) == ["r_earlier", "r_later", "r_u1", "r_u2"],
            "Expected chronological timed reminders then undated in createdOrder, got \(buckets.orderedForDeck.map(\.id))"
        )

        // 3. Rescheduled Date & Multi-Offset Notification Deduplication
        let rescheduled = ScheduleReminderLifecycle.rescheduledDate(
            originalDueDate: makeDate(2026, 12, 4, 18, 30),
            hasSpecificTime: true,
            targetDay: today,
            now: today,
            calendar: calendar
        )
        precondition(rescheduled == makeDate(2026, 12, 5, 18, 30))

        let localTriggers = NotificationDeduplicationPolicy.offsetsToScheduleLocally(
            requestedOffsets: [0, 15, 30],
            systemAlarmOffsets: [15],
            useSystemAlerts: false,
            isCompleted: false,
            referenceDate: makeDate(2026, 12, 5, 10, 0),
            now: today
        )
        precondition(localTriggers.map(\.offsetMinutes) == [0, 30])

        // 4. Voice Distillation Showcase Example ("今天下午有一个会议，在今天下午2:00的时候提醒我")
        let showcaseSentence = "今天下午有一个会议，在今天下午2:00的时候提醒我"
        let distilled = SchedulePlannerEngine.parseVoiceRemindersOffline(
            showcaseSentence,
            referenceDate: today,
            calendar: calendar
        )
        precondition(distilled.count == 1, "Expected 1 distilled reminder, got \(distilled.count)")
        let meeting = distilled[0]
        precondition(meeting.kind == .reminder)
        precondition(meeting.dueDate == makeDate(2026, 12, 5, 14, 0) && meeting.hasSpecificTime)
        precondition(meeting.title == "参加会议", "Expected title 参加会议, got \(meeting.title)")
        precondition(meeting.keyFragments == ["会议", "2:00"], "Expected keyFragments [会议, 2:00], got \(meeting.keyFragments)")
        precondition(meeting.distilledDisplayText == "今天 14:00 参加会议", "Got distilled: \(meeting.distilledDisplayText)")

        let mask = SchedulePlannerEngine.computeKeepMask(
            rawText: showcaseSentence,
            keyFragments: meeting.keyFragments,
            title: meeting.title
        )
        precondition(mask.count == Array(showcaseSentence).count)
        precondition(mask.contains(true) && mask.contains(false), "Keep mask must preserve key chars and dissolve filler chars")

        // 5. Additional Spoken Natural Language Clauses
        let voice1 = SchedulePlannerEngine.parseVoiceRemindersOffline(
            "明天下午三点半高优先提醒我开评审会，提前一刻钟",
            referenceDate: today,
            calendar: calendar
        )
        precondition(voice1.count == 1)
        precondition(voice1[0].title == "开评审会", "Got unexpected title: \(voice1[0].title)")
        precondition(voice1[0].dueDate == makeDate(2026, 12, 6, 15, 30) && voice1[0].hasSpecificTime)
        precondition(voice1[0].priority == .high)
        precondition(voice1[0].alertOffsetsMinutes == [15])

        let voice2 = SchedulePlannerEngine.parseVoiceRemindersOffline(
            "半小时后提醒我取快递",
            referenceDate: today,
            calendar: calendar
        )
        precondition(voice2.count == 1 && voice2[0].title == "取快递")
        precondition(voice2[0].dueDate == makeDate(2026, 12, 5, 8, 40))

        let voice3 = SchedulePlannerEngine.parseVoiceRemindersOffline(
            "每天早上七点半叫我起床",
            referenceDate: today,
            calendar: calendar
        )
        precondition(voice3.count == 1 && voice3[0].recurrence.frequency == .daily)
        precondition(calendar.component(.hour, from: voice3[0].dueDate!) == 7 && calendar.component(.minute, from: voice3[0].dueDate!) == 30)

        print("Cadence Schedule & Reminders PipelineChecks passed all assertions!")
    }
}
