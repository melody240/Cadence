import Foundation

// MARK: - Reminder List Filter, Search & Natural Language Models

struct ScheduleReminderListFilter: Codable, Equatable, Sendable {
    var hiddenReminderListIDs: Set<String> = []

    var activeCount: Int {
        hiddenReminderListIDs.count
    }
}

struct ScheduleSearchResult: Identifiable, Equatable, Hashable, Sendable {
    enum Payload: Equatable, Hashable, Sendable {
        case event(TimelineEvent)
        case reminder(TimelineReminder)
    }

    let id: String
    let title: String
    let subtitle: String
    let date: Date?
    let payload: Payload
}

struct ScheduleAIItemDraft: Identifiable, Equatable, Sendable {
    let id: UUID
    var kind: ScheduleCreateKind
    var isSelected: Bool
    var title: String
    var dueDate: Date?
    var hasSpecificTime: Bool
    var notes: String
    var alertOffsetsMinutes: [Int]
    var recurrence: ScheduleRecurrenceRule
    var priority: SchedulePriority
    /// Exact key substrings in the raw spoken sentence that stay visible while redundant words dissolve away.
    var keyFragments: [String]
    /// Natural concise summary shown at the end of the morph animation (e.g. "今天 14:00 参加会议").
    var distilledDisplayText: String

    init(
        id: UUID = UUID(),
        kind: ScheduleCreateKind = .reminder,
        isSelected: Bool = true,
        title: String,
        dueDate: Date? = nil,
        hasSpecificTime: Bool = true,
        notes: String = "",
        alertOffsetsMinutes: [Int] = [0],
        recurrence: ScheduleRecurrenceRule = .none,
        priority: SchedulePriority = .none,
        keyFragments: [String] = [],
        distilledDisplayText: String = ""
    ) {
        self.id = id
        self.kind = kind
        self.isSelected = isSelected
        self.title = title
        self.dueDate = dueDate
        self.hasSpecificTime = hasSpecificTime
        self.notes = notes
        self.alertOffsetsMinutes = alertOffsetsMinutes
        self.recurrence = recurrence
        self.priority = priority
        self.keyFragments = keyFragments
        self.distilledDisplayText = distilledDisplayText
    }
}

// MARK: - Pure Foundation Natural Language Parser (Reminders & Voice)

enum SchedulePlannerEngine {
    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func resolveStructuredTime(
        dateString: String?,
        relativeDayOffset: Int?,
        hour: Int?,
        minute: Int?,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> (date: Date, hasSpecificTime: Bool)? {
        let baseDay: Date? = {
            if let offset = relativeDayOffset {
                return calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: referenceDate))
            }
            if let raw = dateString?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
                let parts = raw.split(separator: "-").compactMap { Int($0) }
                if parts.count == 3 {
                    var c = DateComponents()
                    c.year = parts[0]
                    c.month = parts[1]
                    c.day = parts[2]
                    c.timeZone = calendar.timeZone
                    return calendar.date(from: c)
                }
            }
            return nil
        }()

        guard let h = hour, (0...23).contains(h) else {
            if let baseDay {
                var c = calendar.dateComponents([.year, .month, .day], from: baseDay)
                c.hour = 9
                c.minute = 0
                if let resolved = calendar.date(from: c) {
                    return (resolved, false)
                }
            }
            return nil
        }

        let resolvedDay = baseDay ?? calendar.startOfDay(for: referenceDate)
        var comps = calendar.dateComponents([.year, .month, .day], from: resolvedDay)
        comps.hour = h
        comps.minute = min(59, max(0, minute ?? 0))
        comps.second = 0
        guard let date = calendar.date(from: comps) else { return nil }
        return (date, true)
    }

    /// Offline deterministic Chinese/English natural-language parser for Reminders and Alarms.
    static func parseNaturalLanguageOffline(
        _ rawText: String,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [ScheduleAIItemDraft] {
        let normalized = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return [] }

        return splitNaturalLanguageClauses(normalized).compactMap { segment in
            parseSingleClauseOffline(segment, referenceDate: referenceDate, calendar: calendar)
        }
    }

    /// Voice-first convenience parser that guarantees every parsed clause maps cleanly to a `.reminder` item.
    static func parseVoiceRemindersOffline(
        _ rawText: String,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [ScheduleAIItemDraft] {
        parseNaturalLanguageOffline(rawText, referenceDate: referenceDate, calendar: calendar).map { item in
            var copy = item
            copy.kind = .reminder
            if copy.dueDate != nil && copy.alertOffsetsMinutes.isEmpty {
                copy.alertOffsetsMinutes = [0]
            }
            return copy
        }
    }

    /// Computes a per-character mask indicating which characters of `rawText` are key information
    /// and should survive while redundant filler characters dissolve away.
    static func computeKeepMask(rawText: String, keyFragments: [String], title: String) -> [Bool] {
        let chars = Array(rawText)
        guard !chars.isEmpty else { return [] }
        var keep = Array(repeating: false, count: chars.count)
        let lowerRaw = rawText.lowercased()

        func markMatches(of fragment: String) {
            let trimmed = fragment.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            let lowerFrag = trimmed.lowercased()
            var searchStart = lowerRaw.startIndex
            while let range = lowerRaw.range(of: lowerFrag, range: searchStart..<lowerRaw.endIndex) {
                let startOffset = lowerRaw.distance(from: lowerRaw.startIndex, to: range.lowerBound)
                let endOffset = lowerRaw.distance(from: lowerRaw.startIndex, to: range.upperBound)
                if startOffset >= 0 && endOffset <= keep.count {
                    for idx in startOffset..<endOffset { keep[idx] = true }
                }
                searchStart = range.upperBound
            }
        }

        for frag in keyFragments {
            markMatches(of: frag)
        }
        if !keep.contains(true) {
            markMatches(of: title)
            // Fallback: keep digits/colons and the core noun characters of title
            if !keep.contains(true) {
                let titleChars = Set(title)
                for (idx, ch) in chars.enumerated() {
                    if titleChars.contains(ch) || ch.isNumber || ch == ":" || ch == "：" {
                        keep[idx] = true
                    }
                }
            }
        }
        // Guarantee at least one character stays visible if rawText is non-empty
        if !keep.contains(true) {
            for idx in 0..<min(chars.count, 6) { keep[idx] = true }
        }
        return keep
    }

    /// Formats a natural concise display string combining day/time + action (e.g. "今天 14:00 参加会议").
    static func formatDistilledSummary(
        title: String,
        dueDate: Date?,
        hasSpecificTime: Bool,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let dueDate else { return cleanTitle }

        let dayPrefix: String = {
            if calendar.isDate(dueDate, inSameDayAs: referenceDate) { return "今天" }
            if let tomorrow = calendar.date(byAdding: .day, value: 1, to: referenceDate),
               calendar.isDate(dueDate, inSameDayAs: tomorrow) { return "明天" }
            if let dayAfter = calendar.date(byAdding: .day, value: 2, to: referenceDate),
               calendar.isDate(dueDate, inSameDayAs: dayAfter) { return "后天" }
            let m = calendar.component(.month, from: dueDate)
            let d = calendar.component(.day, from: dueDate)
            return "\(m)月\(d)日"
        }()

        if hasSpecificTime {
            let h = calendar.component(.hour, from: dueDate)
            let m = calendar.component(.minute, from: dueDate)
            let timeStr = String(format: "%02d:%02d", h, m)
            return "\(dayPrefix) \(timeStr) \(cleanTitle)"
        }
        return "\(dayPrefix) \(cleanTitle)"
    }

    private static func splitNaturalLanguageClauses(_ text: String) -> [String] {
        var prepared = text
        for sep in ["；", ";", "\n", "另外", "还有", "顺便", "以及"] {
            prepared = prepared.replacingOccurrences(of: sep, with: "\u{001F}")
        }
        return prepared
            .components(separatedBy: "\u{001F}")
            .map { $0.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "，,。."))) }
            .filter { !$0.isEmpty }
    }

    private static func parseSingleClauseOffline(
        _ clause: String,
        referenceDate: Date,
        calendar: Calendar
    ) -> ScheduleAIItemDraft? {
        var working = clause
        let todayStart = calendar.startOfDay(for: referenceDate)

        let recurrence = extractRecurrence(from: &working)
        let relativeOffsetDate = extractRelativeDuration(from: &working, referenceDate: referenceDate, calendar: calendar)
        var resolvedDay: Date? = relativeOffsetDate == nil
            ? extractDate(from: &working, todayStart: todayStart, calendar: calendar)
            : nil
        let alertMinutes = extractAlertOffset(from: &working)
        let parsedTime = relativeOffsetDate == nil ? extractTime(from: &working) : nil
        let fallbackPeriodTime = (relativeOffsetDate == nil && parsedTime == nil)
            ? extractStandalonePeriodTime(from: &working)
            : nil
        let priority = extractPriority(from: &working, originalClause: clause)
        let kind: ScheduleCreateKind = .reminder

        // Strip repeated temporal phrases (e.g. "今天下午有一个会议，在今天下午2:00的时候提醒我")
        var stripped = working
        for redundant in [
            #"(?:在)?(?:今天|明天|后天|大后天|今晚|明早|明晚)?(?:早上|上午|中午|下午|晚上|傍晚|凌晨)?(?:的)?时候"#,
            #"在?(?:今天|明天|后天|今晚|明早|明晚)(?:早上|上午|中午|下午|晚上)?"#,
            #"^(?:帮我提醒我|麻烦提醒我|请提醒我|语音提醒|提醒我一下|提醒我|帮我记一下|帮我记|记一下|记得|别忘了|别忘|给我加个提醒|加个提醒|设个提醒|定个提醒|设个|定个|安排一个|安排|加个|创建|新建)\s*"#,
            #"^(?:在)?(?:早上|早晨|清晨|上午|中午|下午|午后|晚上|傍晚|夜里|凌晨)\s*"#,
            #"(?:提醒我|提醒一下|提醒吧|提醒|一下|吧|哦|啊|呢)$"#,
            #"^[，,、\s：:在]+|[，,、\s：:。\.！!？?在]+$"#,
        ] {
            stripped = stripped.replacingOccurrences(of: redundant, with: "", options: .regularExpression)
        }
        var coreNoun = stripped
            .replacingOccurrences(of: #"^(?:有一个|有个|有一场|有场|有一节|有节|有)\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"^(?:在)?(?:早上|早晨|清晨|上午|中午|下午|午后|晚上|傍晚|夜里|凌晨)\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"^(?:有一个|有个|有一场|有场|有一节|有节|有)\s*"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "，,。.")))

        var title = coreNoun
        if ["会议", "组会", "例会", "周会", "晨会", "评审会", "研讨会", "面试", "活动"].contains(title) {
            title = "参加\(title)"
        }
        if title.isEmpty {
            title = clause.count > 24 ? String(clause.prefix(24)) : clause
            coreNoun = title
        }

        if resolvedDay == nil, relativeOffsetDate == nil,
           recurrence.frequency == .weekly,
           let firstWeekday = recurrence.normalizedWeekdays.first {
            resolvedDay = nextDate(forWeekday: firstWeekday, nextWeek: false, from: todayStart, calendar: calendar)
        }

        let resolvedTime: (date: Date, hasSpecificTime: Bool)? = {
            if let relativeOffsetDate {
                return relativeOffsetDate
            }
            if let time = parsedTime ?? fallbackPeriodTime {
                let targetDay = resolvedDay ?? todayStart
                var comps = calendar.dateComponents([.year, .month, .day], from: targetDay)
                comps.hour = time.hour
                comps.minute = time.minute
                guard var date = calendar.date(from: comps) else { return nil }
                if resolvedDay == nil && !recurrence.isRepeating && date <= referenceDate {
                    date = calendar.date(byAdding: .day, value: 1, to: date) ?? date.addingTimeInterval(86_400)
                }
                return (date, true)
            }
            if let targetDay = resolvedDay {
                var comps = calendar.dateComponents([.year, .month, .day], from: targetDay)
                comps.hour = 9
                comps.minute = 0
                if let date = calendar.date(from: comps) {
                    return (date, false)
                }
            }
            return nil
        }()

        let offsets: [Int] = {
            if let alertMinutes { return [alertMinutes] }
            if resolvedTime != nil { return [0] }
            return []
        }()

        // Extract key fragments present in original utterance for character dissolve effect
        var keyFragments: [String] = []
        if !coreNoun.isEmpty {
            keyFragments.append(coreNoun)
        }
        if let timeMatch = clause.range(of: #"\d{1,2}:\d{2}|\d{1,2}点(?:半|\d{1,2}分?)?|[一二两三四五六七八九十]+点(?:半|[一二三四五六七八九十]+分?)?"#, options: .regularExpression) {
            keyFragments.append(String(clause[timeMatch]))
        }

        let summary = formatDistilledSummary(
            title: title,
            dueDate: resolvedTime?.date,
            hasSpecificTime: resolvedTime?.hasSpecificTime ?? false,
            referenceDate: referenceDate,
            calendar: calendar
        )

        return ScheduleAIItemDraft(
            kind: kind,
            isSelected: true,
            title: title,
            dueDate: resolvedTime?.date,
            hasSpecificTime: resolvedTime?.hasSpecificTime ?? false,
            notes: "",
            alertOffsetsMinutes: offsets,
            recurrence: recurrence,
            priority: priority,
            keyFragments: keyFragments,
            distilledDisplayText: summary
        )
    }

    private struct ParsedTime {
        let hour: Int
        let minute: Int
    }

    private static func extractPriority(from text: inout String, originalClause: String) -> SchedulePriority {
        let removableHigh = [#"高优先级"#, #"高优先"#, #"加急"#]
        for pattern in removableHigh {
            if let range = text.range(of: pattern, options: .regularExpression) {
                text.removeSubrange(range)
                return .high
            }
        }
        if let range = text.range(of: #"中优先级|中优先"#, options: .regularExpression) {
            text.removeSubrange(range)
            return .medium
        }
        if let range = text.range(of: #"低优先级|低优先|不急"#, options: .regularExpression) {
            text.removeSubrange(range)
            return .low
        }
        if originalClause.contains("紧急") || originalClause.contains("重要") || originalClause.contains("必须") || originalClause.contains("务必") || originalClause.contains("截止") {
            return .high
        }
        return .none
    }

    private static func extractRelativeDuration(
        from text: inout String,
        referenceDate: Date,
        calendar: Calendar
    ) -> (date: Date, hasSpecificTime: Bool)? {
        if let range = text.range(of: #"一个半小时(?:之|以)?后"#, options: .regularExpression) {
            text.removeSubrange(range)
            return (referenceDate.addingTimeInterval(90 * 60), true)
        }
        if let range = text.range(of: #"半个?小时(?:之|以)?后"#, options: .regularExpression) {
            text.removeSubrange(range)
            return (referenceDate.addingTimeInterval(30 * 60), true)
        }
        if let range = text.range(of: #"一刻钟(?:之|以)?后"#, options: .regularExpression) {
            text.removeSubrange(range)
            return (referenceDate.addingTimeInterval(15 * 60), true)
        }
        if let regex = try? NSRegularExpression(pattern: #"(\d+|[一二两三四五六七八九十]+)\s*(分钟|分|个?小时)(?:之|以)?后"#),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let fullRange = Range(match.range, in: text),
           let nRange = Range(match.range(at: 1), in: text),
           let uRange = Range(match.range(at: 2), in: text),
           let num = parseSpokenNumber(String(text[nRange])), num > 0 {
            let unit = String(text[uRange])
            text.removeSubrange(fullRange)
            let minutes = unit.contains("小时") ? num * 60 : num
            return (referenceDate.addingTimeInterval(TimeInterval(minutes * 60)), true)
        }
        return nil
    }

    private static func extractRecurrence(from text: inout String) -> ScheduleRecurrenceRule {
        if let range = text.range(of: #"每天|每日"#, options: .regularExpression) {
            text.removeSubrange(range)
            return ScheduleRecurrenceRule(frequency: .daily)
        }
        if let range = text.range(of: #"每个?工作日|工作日"#, options: .regularExpression) {
            text.removeSubrange(range)
            return ScheduleRecurrenceRule(frequency: .weekdays, weekdays: [2, 3, 4, 5, 6])
        }
        if let range = text.range(of: #"每两周|隔周"#, options: .regularExpression) {
            text.removeSubrange(range)
            return ScheduleRecurrenceRule(frequency: .biweekly)
        }
        if let range = text.range(of: #"每个?月"#, options: .regularExpression) {
            text.removeSubrange(range)
            return ScheduleRecurrenceRule(frequency: .monthly)
        }
        if let range = text.range(of: #"每年"#, options: .regularExpression) {
            text.removeSubrange(range)
            return ScheduleRecurrenceRule(frequency: .yearly)
        }
        if let range = text.range(of: #"每周末"#, options: .regularExpression) {
            text.removeSubrange(range)
            return ScheduleRecurrenceRule(frequency: .weekly, weekdays: [1, 7])
        }
        if let regex = try? NSRegularExpression(pattern: #"每(?:周|星期|礼拜)([一二三四五六日天、,，和]+)"#),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let fullRange = Range(match.range, in: text),
           let daysRange = Range(match.range(at: 1), in: text) {
            let days = parseChineseWeekdays(String(text[daysRange]))
            text.removeSubrange(fullRange)
            if !days.isEmpty {
                return ScheduleRecurrenceRule(frequency: .weekly, weekdays: days)
            }
        }
        return .none
    }

    private static func extractDate(from text: inout String, todayStart: Date, calendar: Calendar) -> Date? {
        if let regex = try? NSRegularExpression(pattern: #"(\d+|[一二两三四五六七八九十]+)\s*天(?:之|以)?后"#),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let fullRange = Range(match.range, in: text),
           let nRange = Range(match.range(at: 1), in: text),
           let days = parseSpokenNumber(String(text[nRange])), days > 0, days <= 365 {
            text.removeSubrange(fullRange)
            return calendar.date(byAdding: .day, value: days, to: todayStart)
        }

        if let regex = try? NSRegularExpression(pattern: #"(\d{1,2})\s*[月/]\s*(\d{1,2})\s*[日号]?"#),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let fullRange = Range(match.range, in: text),
           let mRange = Range(match.range(at: 1), in: text),
           let dRange = Range(match.range(at: 2), in: text),
           let month = Int(text[mRange]), let day = Int(text[dRange]),
           (1...12).contains(month), (1...31).contains(day) {
            text.removeSubrange(fullRange)
            let year = calendar.component(.year, from: todayStart)
            var comps = DateComponents(year: year, month: month, day: day)
            comps.timeZone = calendar.timeZone
            if var candidate = calendar.date(from: comps) {
                if candidate < calendar.date(byAdding: .day, value: -1, to: todayStart) ?? todayStart {
                    comps.year = year + 1
                    candidate = calendar.date(from: comps) ?? candidate
                }
                return candidate
            }
        }

        let relativeTokens: [(String, Int, String?)] = [
            ("大后天", 3, nil),
            ("后天", 2, nil),
            ("明早", 1, "早上"),
            ("明晚", 1, "晚上"),
            ("明天", 1, nil),
            ("今早", 0, "早上"),
            ("今晚", 0, "晚上"),
            ("今天", 0, nil),
        ]
        for (token, offset, replacement) in relativeTokens {
            if let range = text.range(of: token) {
                text.replaceSubrange(range, with: replacement ?? "")
                return calendar.date(byAdding: .day, value: offset, to: todayStart)
            }
        }

        if let regex = try? NSRegularExpression(pattern: #"(下个?周|下星期|下礼拜|这周|本周|周|星期|礼拜)([一二三四五六日天])(前)?"#),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let fullRange = Range(match.range, in: text),
           let prefixRange = Range(match.range(at: 1), in: text),
           let dayRange = Range(match.range(at: 2), in: text) {
            let prefix = String(text[prefixRange])
            let dayChar = String(text[dayRange])
            if let weekday = parseChineseWeekdays(dayChar).first {
                text.removeSubrange(fullRange)
                return nextDate(forWeekday: weekday, nextWeek: prefix.contains("下"), from: todayStart, calendar: calendar)
            }
        }
        return nil
    }

    private static func extractAlertOffset(from text: inout String) -> Int? {
        if let range = text.range(of: #"提前一刻钟(?:提醒)?"#, options: .regularExpression) {
            text.removeSubrange(range)
            return 15
        }
        if let range = text.range(of: #"提前半个?小时(?:提醒)?"#, options: .regularExpression) {
            text.removeSubrange(range)
            return 30
        }
        if let regex = try? NSRegularExpression(pattern: #"提前\s*(\d+|[一二两三四五六七八九十]+)\s*(分钟|分|个?小时|天)(?:提醒)?"#),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let fullRange = Range(match.range, in: text),
           let nRange = Range(match.range(at: 1), in: text),
           let unitRange = Range(match.range(at: 2), in: text),
           let num = parseSpokenNumber(String(text[nRange])) {
            let unit = String(text[unitRange])
            text.removeSubrange(fullRange)
            if unit.contains("天") { return num * 1440 }
            if unit.contains("小时") { return num * 60 }
            return num
        }
        return nil
    }

    private static func extractTime(from text: inout String) -> ParsedTime? {
        if let regex = try? NSRegularExpression(pattern: #"(上午|早上|早晨|清晨|中午|下午|午后|晚上|傍晚|夜里|凌晨)?\s*(\d{1,2}):(\d{2})"#),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let fullRange = Range(match.range, in: text),
           let hRange = Range(match.range(at: 2), in: text),
           let mRange = Range(match.range(at: 3), in: text),
           var h = Int(text[hRange]), let m = Int(text[mRange]), (0...23).contains(h), (0...59).contains(m) {
            let period = Range(match.range(at: 1), in: text).map { String(text[$0]) }
            h = adjustHourForPeriod(h, period: period)
            text.removeSubrange(fullRange)
            return ParsedTime(hour: h, minute: m)
        }

        if let regex = try? NSRegularExpression(pattern: #"(上午|早上|早晨|清晨|中午|下午|午后|晚上|傍晚|夜里|凌晨)?\s*(\d{1,2}|二十[一二三]|十[一二三四五六七八九]|[零一二两三四五六七八九十])点(半|一刻|三刻|(\d{1,2})分?|零?([一二三四五六七八九十]+)分?)?"#),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let fullRange = Range(match.range, in: text),
           let hRange = Range(match.range(at: 2), in: text),
           var h = parseSpokenNumber(String(text[hRange])), (0...23).contains(h) {
            let period = Range(match.range(at: 1), in: text).map { String(text[$0]) }
            h = adjustHourForPeriod(h, period: period)
            let m = parseChineseMinute(
                in: text,
                halfOrMinRange: match.range(at: 3),
                arabicNumRange: match.range(at: 4),
                chineseNumRange: match.range(at: 5)
            )
            text.removeSubrange(fullRange)
            return ParsedTime(hour: h, minute: m)
        }
        return nil
    }

    private static func extractStandalonePeriodTime(from text: inout String) -> ParsedTime? {
        let map: [(String, Int, Int)] = [
            ("清晨", 7, 0), ("早上", 8, 0), ("早晨", 8, 0), ("上午", 9, 0),
            ("中午", 12, 0), ("下午", 14, 0), ("午后", 14, 0),
            ("傍晚", 18, 0), ("晚上", 20, 0), ("夜里", 21, 0),
        ]
        for (token, h, m) in map {
            if let range = text.range(of: token) {
                text.removeSubrange(range)
                return ParsedTime(hour: h, minute: m)
            }
        }
        return nil
    }

    private static func adjustHourForPeriod(_ rawHour: Int, period: String?) -> Int {
        guard let period else { return min(23, max(0, rawHour)) }
        switch period {
        case "下午", "午后", "晚上", "傍晚", "夜里":
            if rawHour >= 1 && rawHour <= 11 { return rawHour + 12 }
            return min(23, max(0, rawHour))
        case "中午":
            if rawHour >= 1 && rawHour <= 5 { return rawHour + 12 }
            return min(23, max(0, rawHour))
        case "凌晨":
            return rawHour == 12 ? 0 : min(23, max(0, rawHour))
        default:
            return min(23, max(0, rawHour))
        }
    }

    private static func parseChineseMinute(
        in text: String,
        halfOrMinRange: NSRange,
        arabicNumRange: NSRange,
        chineseNumRange: NSRange
    ) -> Int {
        if let nRange = Range(arabicNumRange, in: text), let m = Int(text[nRange]) {
            return min(59, max(0, m))
        }
        if let cRange = Range(chineseNumRange, in: text), let m = parseSpokenNumber(String(text[cRange])) {
            return min(59, max(0, m))
        }
        if let hRange = Range(halfOrMinRange, in: text) {
            let token = text[hRange]
            if token.contains("三刻") { return 45 }
            if token.contains("一刻") { return 15 }
            if token.contains("半") { return 30 }
        }
        return 0
    }

    static func parseSpokenNumber(_ raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let direct = Int(trimmed) { return direct }
        let digits: [Character: Int] = [
            "零": 0, "〇": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4,
            "五": 5, "六": 6, "七": 7, "八": 8, "九": 9,
        ]
        if trimmed == "十" { return 10 }
        if trimmed.count == 1, let single = digits[trimmed.first!] { return single }
        if trimmed.contains("十") {
            let parts = trimmed.split(separator: "十", maxSplits: 1, omittingEmptySubsequences: false)
            let tens: Int = {
                if parts[0].isEmpty { return 1 }
                if parts[0].count == 1, let v = digits[parts[0].first!] { return v }
                return -1
            }()
            guard tens >= 1 else { return nil }
            let ones: Int = {
                if parts.count < 2 || parts[1].isEmpty { return 0 }
                if parts[1].count == 1, let v = digits[parts[1].first!] { return v }
                return -1
            }()
            guard ones >= 0 else { return nil }
            return tens * 10 + ones
        }
        return nil
    }

    private static func parseChineseWeekdays(_ raw: String) -> [Int] {
        let map: [Character: Int] = ["日": 1, "天": 1, "一": 2, "二": 3, "三": 4, "四": 5, "五": 6, "六": 7]
        var days: [Int] = []
        for ch in raw {
            if let v = map[ch], !days.contains(v) {
                days.append(v)
            }
        }
        return days.sorted()
    }

    private static func nextDate(forWeekday targetWeekday: Int, nextWeek: Bool, from todayStart: Date, calendar: Calendar) -> Date {
        let currentWeekday = calendar.component(.weekday, from: todayStart)
        let currentMonIdx = (currentWeekday + 5) % 7
        let targetMonIdx = (targetWeekday + 5) % 7
        var delta = targetMonIdx - currentMonIdx
        if nextWeek {
            delta += 7
        } else if delta < 0 {
            delta += 7
        }
        return calendar.date(byAdding: .day, value: delta, to: todayStart) ?? todayStart
    }
}
