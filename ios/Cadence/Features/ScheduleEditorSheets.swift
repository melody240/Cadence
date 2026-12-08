import SwiftUI

// MARK: - Quick Create Sheet (Event + Reminder Switcher)

struct ScheduleQuickCreateSheet: View {
    @Environment(Store.self) private var store
    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss

    @State private var kind: ScheduleCreateKind
    let initialDate: Date

    init(initialKind: ScheduleCreateKind = .reminder, initialDate: Date) {
        _kind = State(initialValue: initialKind)
        self.initialDate = initialDate
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                CadenceStudioTopSwitcher(
                    options: ScheduleCreateKind.allCases,
                    selection: $kind,
                    title: \.title,
                    systemImage: \.systemImage,
                    identifierPrefix: "schedule.quickCreate"
                )

                switch kind {
                case .event:
                    EventEditorForm(
                        initialDraft: scheduleStore.makeDefaultEventDraft(startDate: initialDate),
                        onFinish: { dismiss() }
                    )
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.99)))

                case .reminder:
                    ReminderEditorForm(
                        initialDraft: scheduleStore.makeDefaultReminderDraft(dueDate: initialDate),
                        isEmbedded: true,
                        onFinish: { dismiss() }
                    )
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.99)))
                }
            }
            .background(CadenceStudioPalette.canvas.ignoresSafeArea())
            .navigationTitle(kind == .event ? "新建日程" : "新建提醒")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        store.playHaptic(.soft)
                        dismiss()
                    }
                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }
            }
        }
    }
}

// MARK: - Shared Controls (Priority, Recurrence, Multi-Offset Alerts)

struct SchedulePriorityPickerRow: View {
    @Environment(Store.self) private var store
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Binding var selection: SchedulePriority

    var body: some View {
        HStack(spacing: 8) {
            ForEach(SchedulePriority.allCases) { level in
                let active = selection == level
                let isNone = level == .none
                Button {
                    store.playHaptic(.selection)
                    CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                        selection = level
                    }
                } label: {
                    HStack(spacing: 5) {
                        if !isNone {
                            Circle()
                                .fill(active ? Color.white : colorForPriority(level))
                                .frame(width: 6, height: 6)
                        }
                        Text(level.title)
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(
                        active
                            ? (isNone ? CadenceStudioPalette.ctaInk : Color.white)
                            : CadenceStudioPalette.ink
                    )
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background(
                        active ? colorForPriority(level) : CadenceStudioPalette.secondaryPill,
                        in: Capsule()
                    )
                }
                .buttonStyle(CadencePressStyle(scale: 0.95))
                .accessibilityLabel("优先级 \(level.title)")
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }

    private func colorForPriority(_ priority: SchedulePriority) -> Color {
        switch priority {
        case .none: CadenceStudioPalette.ctaFill
        case .low: CadenceStudioPalette.skyBalance
        case .medium: CadenceStudioPalette.tangerine
        case .high: CadenceStudioPalette.coralOverload
        }
    }
}

struct ScheduleRecurrenceEditorSection: View {
    @Environment(Store.self) private var store
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Binding var rule: ScheduleRecurrenceRule
    let anchorDate: Date

    private let weekdayOrder: [(Int, String)] = [
        (2, "一"), (3, "二"), (4, "三"), (5, "四"), (6, "五"), (7, "六"), (1, "日")
    ]

    private let columns = [GridItem(.adaptive(minimum: 68), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                ForEach(ScheduleRecurrenceFrequency.allCases) { freq in
                    let selected = rule.frequency == freq
                    Button {
                        store.playHaptic(.selection)
                        CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                            applyFrequency(freq)
                        }
                    } label: {
                        Text(freq.title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(selected ? CadenceStudioPalette.ctaInk : CadenceStudioPalette.ink)
                            .frame(maxWidth: .infinity, minHeight: 33)
                            .background(
                                selected ? CadenceStudioPalette.ctaFill : CadenceStudioPalette.secondaryPill,
                                in: Capsule()
                            )
                    }
                    .buttonStyle(CadencePressStyle(scale: 0.95))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }

            if rule.frequency == .weekly || rule.frequency == .biweekly {
                HStack(spacing: 6) {
                    ForEach(weekdayOrder, id: \.0) { dayNum, label in
                        let active = rule.weekdays.contains(dayNum)
                        Button {
                            store.playHaptic(.selection)
                            var set = Set(rule.weekdays)
                            if active {
                                if set.count > 1 { set.remove(dayNum) }
                            } else {
                                set.insert(dayNum)
                            }
                            rule.weekdays = Array(set).sorted()
                        } label: {
                            Text(label)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(active ? Color.white : CadenceStudioPalette.ink)
                                .frame(maxWidth: .infinity, minHeight: 34)
                                .background(
                                    active ? CadenceStudioPalette.electricViolet : CadenceStudioPalette.secondaryPill,
                                    in: Circle()
                                )
                        }
                        .buttonStyle(CadencePressStyle(scale: 0.92))
                        .accessibilityLabel("星期\(label)")
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
            }

            if rule.isRepeating {
                Rectangle()
                    .fill(CadenceStudioPalette.hairline)
                    .frame(height: 0.65)

                Toggle(isOn: Binding(
                    get: { rule.endDate != nil },
                    set: { enabled in
                        store.playHaptic(.toggle(enabled))
                        if enabled {
                            rule.endDate = Calendar.current.date(byAdding: .month, value: 3, to: anchorDate) ?? anchorDate.addingTimeInterval(90 * 86_400)
                        } else {
                            rule.endDate = nil
                        }
                    }
                )) {
                    Text("结束重复")
                        .font(.subheadline)
                        .foregroundStyle(CadenceStudioPalette.ink)
                }
                .tint(CadenceStudioPalette.electricViolet)

                if rule.endDate != nil {
                    DatePicker(
                        "结束日期",
                        selection: Binding(
                            get: { rule.endDate ?? anchorDate },
                            set: { rule.endDate = $0 }
                        ),
                        in: anchorDate...,
                        displayedComponents: [.date]
                    )
                    .font(.subheadline)
                    .foregroundStyle(CadenceStudioPalette.ink)
                }
            }
        }
    }

    private func applyFrequency(_ next: ScheduleRecurrenceFrequency) {
        rule.frequency = next
        if next == .weekdays {
            rule.weekdays = [2, 3, 4, 5, 6]
        } else if (next == .weekly || next == .biweekly) && rule.weekdays.isEmpty {
            let wd = Calendar.current.component(.weekday, from: anchorDate)
            rule.weekdays = [wd]
        } else if next == .none || next == .daily || next == .monthly || next == .yearly {
            rule.weekdays = []
        }
        if next == .none {
            rule.endDate = nil
        }
    }
}

struct ScheduleMultiAlertSelector: View {
    @Environment(Store.self) private var store
    @Binding var offsetsMinutes: [Int]

    private let columns = [GridItem(.adaptive(minimum: 74), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("提醒")
                    .font(.subheadline)
                    .foregroundStyle(CadenceStudioPalette.ink)
                Spacer()
                Text(ScheduleAlertPresets.summaryText(for: offsetsMinutes) ?? "无")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(offsetsMinutes.isEmpty ? CadenceStudioPalette.secondaryInk : CadenceStudioPalette.violetAdaptive)
            }

            LazyVGrid(columns: columns, spacing: 8) {
                chip(title: "无", active: offsetsMinutes.isEmpty) {
                    offsetsMinutes = []
                }

                ForEach(ScheduleAlertPresets.standardOffsets, id: \.self) { offset in
                    let active = offsetsMinutes.contains(offset)
                    chip(title: ScheduleAlertPresets.label(for: offset).replacingOccurrences(of: "提前 ", with: ""), active: active) {
                        var next = Set(offsetsMinutes)
                        if active {
                            next.remove(offset)
                        } else if next.count < ScheduleAlertPresets.maxOffsetsPerItem {
                            next.insert(offset)
                        } else {
                            if let furthest = next.max() { next.remove(furthest) }
                            next.insert(offset)
                        }
                        offsetsMinutes = ScheduleAlertPresets.normalizedOffsets(Array(next))
                    }
                }
            }
        }
    }

    private func chip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            store.playHaptic(.selection)
            action()
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(active ? Color.white : CadenceStudioPalette.ink)
                .frame(maxWidth: .infinity, minHeight: 32)
                .padding(.horizontal, 6)
                .background(
                    active ? CadenceStudioPalette.electricViolet : CadenceStudioPalette.secondaryPill,
                    in: Capsule()
                )
        }
        .buttonStyle(CadencePressStyle(scale: 0.95))
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

// MARK: - Event Editor (新建日程 / 编辑日程)

struct EventEditorSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let draft: EventDraft

    var body: some View {
        NavigationStack {
            EventEditorForm(initialDraft: draft, onFinish: { dismiss() })
                .navigationTitle(draft.eventIdentifier == nil ? "新建日程" : "编辑日程")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") {
                            store.playHaptic(.soft)
                            dismiss()
                        }
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    }
                }
        }
    }
}

struct EventEditorForm: View {
    @Environment(Store.self) private var store
    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    @State private var draft: EventDraft
    @State private var showSaveSpanConfirm = false
    @State private var showDeleteConfirm = false
    @FocusState private var titleFocused: Bool

    let onFinish: () -> Void

    init(initialDraft: EventDraft, onFinish: @escaping () -> Void) {
        _draft = State(initialValue: initialDraft)
        self.onFinish = onFinish
    }

    private var canSave: Bool {
        !scheduleStore.isSaving && !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var activeCalendarTitle: String {
        let cals = scheduleStore.writableCalendars
        if let id = draft.calendarIdentifier, let match = cals.first(where: { $0.id == id }) {
            return match.title
        }
        return cals.first?.title ?? "日历"
    }

    var body: some View {
        let dark = colorScheme == .dark

        VStack(spacing: 0) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    // Card 1: Title, Location, All-Day, Start & End, Calendar
                    VStack(alignment: .leading, spacing: 0) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("标题")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)

                            TextField("日程名称", text: $draft.title)
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(CadenceStudioPalette.ink)
                                .focused($titleFocused)
                                .submitLabel(.done)
                        }
                        .padding(.horizontal, 18)
                        .padding(.top, 16)
                        .padding(.bottom, 12)

                        dividerLine

                        HStack(spacing: 10) {
                            Image(systemName: "mappin.and.ellipse")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                .frame(width: 24)
                            TextField("地点", text: $draft.location)
                                .font(.subheadline)
                                .foregroundStyle(CadenceStudioPalette.ink)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        dividerLine

                        Toggle(isOn: $draft.isAllDay) {
                            Text("全天")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(CadenceStudioPalette.ink)
                        }
                        .tint(CadenceStudioPalette.electricViolet)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)

                        dividerLine

                        DatePicker(
                            "开始",
                            selection: $draft.startDate,
                            displayedComponents: draft.isAllDay ? [.date] : [.date, .hourAndMinute]
                        )
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(CadenceStudioPalette.ink)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)

                        dividerLine

                        DatePicker(
                            "结束",
                            selection: $draft.endDate,
                            in: draft.startDate...,
                            displayedComponents: draft.isAllDay ? [.date] : [.date, .hourAndMinute]
                        )
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(CadenceStudioPalette.ink)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)

                        if !scheduleStore.writableCalendars.isEmpty {
                            dividerLine

                            Menu {
                                ForEach(scheduleStore.writableCalendars) { cal in
                                    Button {
                                        store.playHaptic(.selection)
                                        draft.calendarIdentifier = cal.id
                                    } label: {
                                        HStack {
                                            Text(cal.title)
                                            if cal.id == (draft.calendarIdentifier ?? scheduleStore.writableCalendars.first?.id) {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            } label: {
                                HStack {
                                    Text("日历")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(CadenceStudioPalette.ink)
                                    Spacer()
                                    Text(activeCalendarTitle)
                                        .font(.subheadline)
                                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                    CadenceMorphIcon(.chevronRight, size: 11, strokeWidth: 2.0, spring: .snappy)
                                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                    }

                    // Card 2: Recurrence, Alerts, Priority
                    VStack(alignment: .leading, spacing: 14) {
                        Text("重复")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)

                        ScheduleRecurrenceEditorSection(rule: $draft.recurrence, anchorDate: draft.startDate)

                        Rectangle()
                            .fill(CadenceStudioPalette.hairline)
                            .frame(height: 0.65)

                        ScheduleMultiAlertSelector(offsetsMinutes: $draft.alertOffsetsMinutes)

                        Rectangle()
                            .fill(CadenceStudioPalette.hairline)
                            .frame(height: 0.65)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("优先级")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                            SchedulePriorityPickerRow(selection: $draft.priority)
                        }
                    }
                    .padding(16)
                    .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                    }

                    // Card 3: Notes
                    VStack(alignment: .leading, spacing: 8) {
                        Text("备注")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)

                        TextField("写点补充", text: $draft.notes, axis: .vertical)
                            .font(.subheadline)
                            .foregroundStyle(CadenceStudioPalette.ink)
                            .lineLimit(2...5)
                    }
                    .padding(16)
                    .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                    }

                    if draft.eventIdentifier != nil {
                        Button {
                            store.playHaptic(.warning)
                            showDeleteConfirm = true
                        } label: {
                            Text("删除日程")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(CadenceStudioPalette.coralOverload)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(
                                    CadenceStudioPalette.coralOverload.opacity(dark ? 0.14 : 0.08),
                                    in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                                )
                        }
                        .buttonStyle(CadencePressStyle(scale: 0.98))
                        .disabled(scheduleStore.isSaving)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)

            Button {
                handleSaveTap()
            } label: {
                Text(scheduleStore.isSaving ? "保存中…" : "保存日程")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(CadenceStudioPalette.ctaInk)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(
                        canSave ? CadenceStudioPalette.ctaFill : CadenceStudioPalette.secondaryInk.opacity(0.35),
                        in: Capsule()
                    )
            }
            .buttonStyle(CadencePressStyle(scale: 0.97))
            .disabled(!canSave)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 14)
        }
        .background(CadenceStudioPalette.canvas.ignoresSafeArea())
        .onAppear {
            if draft.eventIdentifier == nil && draft.title.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                    titleFocused = true
                }
            }
        }
        .onChange(of: draft.startDate) { _, newStart in
            if draft.endDate <= newStart {
                draft.endDate = newStart.addingTimeInterval(3600)
            }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    handleSaveTap()
                }
                .fontWeight(.semibold)
                .disabled(!canSave)
            }
        }
        .confirmationDialog("保存重复日程", isPresented: $showSaveSpanConfirm, titleVisibility: .visible) {
            Button(ScheduleRecurrenceSpan.thisEvent.title) {
                draft.applySpan = .thisEvent
                commitSave()
            }
            Button(ScheduleRecurrenceSpan.futureEvents.title) {
                draft.applySpan = .futureEvents
                commitSave()
            }
        }
        .confirmationDialog("删除这条日程？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            if draft.isExistingRecurring {
                Button("仅删除这一次", role: .destructive) {
                    commitDelete(span: .thisEvent)
                }
                Button("删除这次及之后所有", role: .destructive) {
                    commitDelete(span: .futureEvents)
                }
            } else {
                Button("删除日程", role: .destructive) {
                    commitDelete(span: .thisEvent)
                }
            }
        }
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(CadenceStudioPalette.hairline)
            .frame(height: 0.65)
            .padding(.leading, 16)
    }

    private func handleSaveTap() {
        guard canSave else { return }
        if draft.eventIdentifier != nil && draft.isExistingRecurring {
            showSaveSpanConfirm = true
        } else {
            commitSave()
        }
    }

    private func commitSave() {
        store.playHaptic(.submit)
        Task {
            if await scheduleStore.saveEvent(draft) {
                store.playHaptic(.success)
                onFinish()
            }
        }
    }

    private func commitDelete(span: ScheduleRecurrenceSpan) {
        guard let id = draft.eventIdentifier else { return }
        Task {
            if await scheduleStore.deleteEvent(identifier: id, span: span) {
                store.playHaptic(.delete)
                onFinish()
            }
        }
    }
}

// MARK: - Reminder Editor (新建提醒 / 编辑提醒)

struct ReminderEditorSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let draft: ReminderDraft

    var body: some View {
        NavigationStack {
            ReminderEditorForm(initialDraft: draft, isEmbedded: false, onFinish: { dismiss() })
                .navigationTitle(draft.reminderIdentifier == nil ? "新建提醒" : "编辑提醒")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") {
                            store.playHaptic(.soft)
                            dismiss()
                        }
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    }
                }
        }
    }
}

struct ReminderEditorForm: View {
    @Environment(Store.self) private var store
    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    @State private var draft: ReminderDraft
    @State private var expandedPicker: ExpandedField? = nil
    @State private var showDeleteConfirm = false
    @FocusState private var titleFocused: Bool

    let isEmbedded: Bool
    let onFinish: () -> Void

    private enum ExpandedField: Equatable {
        case date
        case time
    }

    init(initialDraft: ReminderDraft, isEmbedded: Bool, onFinish: @escaping () -> Void) {
        _draft = State(initialValue: initialDraft)
        self.isEmbedded = isEmbedded
        self.onFinish = onFinish
    }

    private var canSave: Bool {
        !scheduleStore.isSaving && !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var activeListTitle: String {
        let lists = scheduleStore.writableReminderLists
        if let id = draft.listIdentifier, let match = lists.first(where: { $0.id == id }) {
            return match.title
        }
        return lists.first?.title ?? "提醒事项"
    }

    var body: some View {
        let dark = colorScheme == .dark

        VStack(spacing: 0) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    // Card 1: Title + Date, Time, List
                    VStack(alignment: .leading, spacing: 0) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("内容")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)

                            TextField("要记住什么", text: $draft.title)
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(CadenceStudioPalette.ink)
                                .focused($titleFocused)
                                .submitLabel(.done)
                        }
                        .padding(.horizontal, 18)
                        .padding(.top, 16)
                        .padding(.bottom, 14)

                        rowDivider

                        // 日期 Row
                        Button {
                            titleFocused = false
                            store.playHaptic(.selection)
                            CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                                if !draft.hasDueDate {
                                    draft.hasDueDate = true
                                    expandedPicker = .date
                                } else {
                                    expandedPicker = (expandedPicker == .date) ? nil : .date
                                }
                            }
                        } label: {
                            editorIconRow(
                                icon: "calendar",
                                iconTint: CadenceStudioPalette.coralOverload,
                                label: "日期",
                                value: formattedDateRowValue,
                                expanded: expandedPicker == .date
                            )
                        }
                        .buttonStyle(.plain)

                        if expandedPicker == .date {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 7) {
                                    quickPill("今天", active: draft.hasDueDate && Calendar.current.isDateInToday(draft.dueDate)) {
                                        setDayOffset(0)
                                    }
                                    quickPill("明天", active: draft.hasDueDate && Calendar.current.isDateInTomorrow(draft.dueDate)) {
                                        setDayOffset(1)
                                    }
                                    quickPill("周末", active: false) {
                                        applyWeekendPreset()
                                    }
                                    quickPill("不设日期", active: !draft.hasDueDate) {
                                        draft.hasDueDate = false
                                        draft.hasSpecificTime = false
                                        draft.recurrence = .none
                                        expandedPicker = nil
                                    }
                                }

                                if draft.hasDueDate {
                                    DatePicker(
                                        "",
                                        selection: $draft.dueDate,
                                        displayedComponents: [.date]
                                    )
                                    .datePickerStyle(.graphical)
                                    .labelsHidden()
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                        }

                        rowDivider

                        // 时间 Row
                        Button {
                            titleFocused = false
                            store.playHaptic(.selection)
                            CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                                if !draft.hasDueDate {
                                    draft.hasDueDate = true
                                }
                                if !draft.hasSpecificTime {
                                    draft.hasSpecificTime = true
                                    expandedPicker = .time
                                } else {
                                    expandedPicker = (expandedPicker == .time) ? nil : .time
                                }
                            }
                        } label: {
                            editorIconRow(
                                icon: "clock.fill",
                                iconTint: CadenceStudioPalette.skyBalance,
                                label: "时间",
                                value: draft.hasDueDate && draft.hasSpecificTime
                                    ? StudioDateFormatters.hourMinute.string(from: draft.dueDate)
                                    : "不设",
                                expanded: expandedPicker == .time
                            )
                        }
                        .buttonStyle(.plain)

                        if expandedPicker == .time {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 7) {
                                    quickPill("09:00") { setSpecificHour(9, minute: 0) }
                                    quickPill("14:00") { setSpecificHour(14, minute: 0) }
                                    quickPill("20:00") { setSpecificHour(20, minute: 0) }
                                    quickPill("不设时间", active: !draft.hasSpecificTime) {
                                        draft.hasSpecificTime = false
                                        expandedPicker = nil
                                    }
                                }

                                if draft.hasSpecificTime {
                                    DatePicker(
                                        "",
                                        selection: $draft.dueDate,
                                        displayedComponents: [.hourAndMinute]
                                    )
                                    .datePickerStyle(.wheel)
                                    .labelsHidden()
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 140)
                                    .clipped()
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                        }

                        if !scheduleStore.writableReminderLists.isEmpty {
                            rowDivider

                            Menu {
                                ForEach(scheduleStore.writableReminderLists) { list in
                                    Button {
                                        store.playHaptic(.selection)
                                        draft.listIdentifier = list.id
                                    } label: {
                                        HStack {
                                            Text(list.title)
                                            if list.id == (draft.listIdentifier ?? scheduleStore.writableReminderLists.first?.id) {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            } label: {
                                editorIconRow(
                                    icon: "list.bullet",
                                    iconTint: CadenceStudioPalette.mintCalm,
                                    label: "列表",
                                    value: activeListTitle,
                                    expanded: false
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                    }

                    // Card 2: Recurrence, Alerts, Priority
                    VStack(alignment: .leading, spacing: 14) {
                        Text("重复")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)

                        ScheduleRecurrenceEditorSection(rule: $draft.recurrence, anchorDate: draft.dueDate)

                        if draft.hasDueDate && !draft.isCompleted {
                            Rectangle()
                                .fill(CadenceStudioPalette.hairline)
                                .frame(height: 0.65)

                            ScheduleMultiAlertSelector(offsetsMinutes: $draft.alertOffsetsMinutes)
                        }

                        Rectangle()
                            .fill(CadenceStudioPalette.hairline)
                            .frame(height: 0.65)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("优先级")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)

                            SchedulePriorityPickerRow(selection: $draft.priority)
                        }
                    }
                    .padding(16)
                    .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                    }

                    // Card 3: Notes
                    VStack(alignment: .leading, spacing: 8) {
                        Text("备注")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)

                        TextField("写点补充", text: $draft.notes, axis: .vertical)
                            .font(.subheadline)
                            .foregroundStyle(CadenceStudioPalette.ink)
                            .lineLimit(2...5)
                    }
                    .padding(16)
                    .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                    }

                    if draft.reminderIdentifier != nil {
                        Button {
                            store.playHaptic(.warning)
                            showDeleteConfirm = true
                        } label: {
                            Text("删除提醒")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(CadenceStudioPalette.coralOverload)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(
                                    CadenceStudioPalette.coralOverload.opacity(dark ? 0.14 : 0.08),
                                    in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                                )
                        }
                        .buttonStyle(CadencePressStyle(scale: 0.98))
                        .disabled(scheduleStore.isSaving)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)

            Button {
                saveAndClose()
            } label: {
                Text(scheduleStore.isSaving ? "保存中…" : "保存提醒")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(CadenceStudioPalette.ctaInk)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(
                        canSave ? CadenceStudioPalette.ctaFill : CadenceStudioPalette.secondaryInk.opacity(0.35),
                        in: Capsule()
                    )
            }
            .buttonStyle(CadencePressStyle(scale: 0.97))
            .disabled(!canSave)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 14)
        }
        .background(CadenceStudioPalette.canvas.ignoresSafeArea())
        .onAppear {
            if draft.reminderIdentifier == nil && draft.title.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                    titleFocused = true
                }
            }
        }
        .onChange(of: draft.recurrence.frequency) { _, freq in
            if freq != .none && !draft.hasDueDate {
                draft.hasDueDate = true
            }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    saveAndClose()
                }
                .fontWeight(.semibold)
                .disabled(!canSave)
            }
        }
        .confirmationDialog("删除这条提醒？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("删除提醒", role: .destructive) {
                guard let id = draft.reminderIdentifier else { return }
                Task {
                    if await scheduleStore.deleteReminder(identifier: id) {
                        store.playHaptic(.delete)
                        onFinish()
                    }
                }
            }
        }
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(CadenceStudioPalette.hairline)
            .frame(height: 0.65)
            .padding(.leading, 54)
    }

    private var formattedDateRowValue: String {
        guard draft.hasDueDate else { return "不设" }
        let cal = Calendar.current
        let md = StudioDateFormatters.monthDayCN.string(from: draft.dueDate)
        if cal.isDateInToday(draft.dueDate) { return "今天 · \(md)" }
        if cal.isDateInTomorrow(draft.dueDate) { return "明天 · \(md)" }
        return md
    }

    private func editorIconRow(
        icon: String,
        iconTint: Color,
        label: String,
        value: String,
        expanded: Bool
    ) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(iconTint.opacity(colorScheme == .dark ? 0.18 : 0.12))
                    .frame(width: 28, height: 28)
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(iconTint)
            }

            Text(label)
                .font(.system(size: 15.5, weight: .medium))
                .foregroundStyle(CadenceStudioPalette.ink)

            Spacer()

            Text(value)
                .font(.system(size: 14.5, weight: .medium).monospacedDigit())
                .foregroundStyle(expanded ? CadenceStudioPalette.violetAdaptive : CadenceStudioPalette.secondaryInk)

            CadenceMorphIcon(
                expanded ? .chevronDown : .chevronRight,
                size: 11.5,
                strokeWidth: 2.0,
                spring: .snappy
            )
            .foregroundStyle(CadenceStudioPalette.secondaryInk)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13.5)
        .contentShape(Rectangle())
    }

    private func quickPill(_ title: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            store.playHaptic(.selection)
            CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                action()
            }
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(active ? CadenceStudioPalette.ctaInk : CadenceStudioPalette.ink)
                .padding(.horizontal, 11)
                .frame(minHeight: 30)
                .background(
                    active ? CadenceStudioPalette.ctaFill : CadenceStudioPalette.secondaryPill,
                    in: Capsule()
                )
        }
        .buttonStyle(CadencePressStyle(scale: 0.95))
    }

    private func setDayOffset(_ offset: Int) {
        let cal = Calendar.current
        let target = cal.date(byAdding: .day, value: offset, to: Date()) ?? Date()
        var comps = cal.dateComponents([.year, .month, .day], from: target)
        let timeComps = cal.dateComponents([.hour, .minute], from: draft.dueDate)
        comps.hour = timeComps.hour
        comps.minute = timeComps.minute
        draft.hasDueDate = true
        draft.dueDate = cal.date(from: comps) ?? target
    }

    private func applyWeekendPreset() {
        let cal = Calendar.current
        let now = Date()
        let wd = cal.component(.weekday, from: now)
        let daysUntilSat = wd == 7 ? 7 : ((7 - wd + 7) % 7)
        let sat = cal.date(byAdding: .day, value: max(1, daysUntilSat), to: now) ?? now
        var comps = cal.dateComponents([.year, .month, .day], from: sat)
        let timeComps = cal.dateComponents([.hour, .minute], from: draft.dueDate)
        comps.hour = timeComps.hour ?? 10
        comps.minute = timeComps.minute ?? 0
        draft.hasDueDate = true
        draft.dueDate = cal.date(from: comps) ?? sat
    }

    private func setSpecificHour(_ hour: Int, minute: Int) {
        let cal = Calendar.current
        var comps = cal.dateComponents([.year, .month, .day], from: draft.dueDate)
        comps.hour = hour
        comps.minute = minute
        draft.hasDueDate = true
        draft.hasSpecificTime = true
        draft.dueDate = cal.date(from: comps) ?? draft.dueDate
    }

    private func saveAndClose() {
        guard canSave else { return }
        store.playHaptic(.submit)
        Task {
            if await scheduleStore.saveReminder(draft) {
                store.playHaptic(.success)
                onFinish()
            }
        }
    }
}
