import SwiftUI
import UIKit

// MARK: - Cached Chinese Date Formatters (Zero Per-Frame Allocation)

@MainActor
private enum ScheduleViewFormatters {
    static let monthDayWeekdayCN: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        return f
    }()
}

// MARK: - Main Schedule & Reminders Container View (Only Two Sub-Modules: 日程 & 提醒)

struct ScheduleView: View {
    @Environment(Store.self) private var store
    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @State private var activeSubTab: ScheduleSubTab = .agenda
    @State private var selectedRingHour: Int? = nil
    @State private var ringEntranceToken = 0
    @State private var scrollToHourRequest: (hour: Int, token: Int)? = nil

    // Reminders sub-module state (default expanded into scrollable strips; tap 收起 to stack)
    @State private var isRemindersExpanded = true
    @State private var activeDeckIndex = 0
    @State private var voice = ScheduleVoiceRecognizer()
    @State private var voiceStage: VoiceDistillStage = .idle
    @State private var voiceInterruptToken = 0

    // Modal editors & search
    @State private var editingEventDraft: EventDraft?
    @State private var editingReminderDraft: ReminderDraft?
    @State private var showSearchSheet = false

    private var dark: Bool { colorScheme == .dark }

    private var isAgendaClockActive: Bool {
        activeSubTab == .agenda && scenePhase == .active
    }

    private var voiceSizeMode: VoiceStageSizeMode {
        if scheduleStore.orderedActiveReminders.isEmpty {
            return .expandedEmpty
        }
        return isRemindersExpanded ? .compact : .balanced
    }

    private var voiceStageBottomOffset: CGFloat {
        let activeReminders = scheduleStore.orderedActiveReminders
        if activeReminders.isEmpty {
            return -14
        }
        if voiceStage != .idle {
            return 34
        }
        return isRemindersExpanded ? 84 : 60
    }

    var body: some View {
        let activeIdx = activeSubTab == .agenda ? 0 : 1

        VStack(spacing: 0) {
            CadenceStudioTopSwitcher(
                options: ScheduleSubTab.allCases,
                selection: $activeSubTab,
                title: \.title,
                systemImage: \.systemImage,
                identifierPrefix: "schedule.subtab"
            )

            ZStack {
                agendaContent
                    .studioWarmLayer(isActive: activeSubTab == .agenda, index: 0, activeIndex: activeIdx, reduced: reduceMotion)

                remindersContent
                    .studioWarmLayer(isActive: activeSubTab == .reminders, index: 1, activeIndex: activeIdx, reduced: reduceMotion)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(CadenceStudioPalette.canvas.ignoresSafeArea())
        .overlay(alignment: .top) {
            if let receipt = scheduleStore.receipt {
                receiptBanner(receipt)
                    .padding(.top, 54)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.84), value: scheduleStore.receipt?.id)
        .navigationTitle(activeSubTab.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    store.playHaptic(.selection)
                    if activeSubTab == .agenda {
                        let start = defaultNewEventStartDate()
                        editingEventDraft = scheduleStore.makeDefaultEventDraft(startDate: start)
                    } else {
                        editingReminderDraft = scheduleStore.makeDefaultReminderDraft(dueDate: Date(), hasDueDate: true, hasSpecificTime: true)
                    }
                } label: {
                    CadenceMorphIcon(.plus, size: 15, strokeWidth: 2.2, spring: .snappy)
                        .foregroundStyle(CadenceStudioPalette.ink)
                        .frame(width: 30, height: 30)
                }
                .accessibilityLabel(activeSubTab == .agenda ? "新建日程" : "新建提醒")
            }

            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    store.playHaptic(.selection)
                    showSearchSheet = true
                } label: {
                    CadenceMorphIcon(.search, size: 15, strokeWidth: 2.0, spring: .snappy)
                        .foregroundStyle(CadenceStudioPalette.ink)
                        .frame(width: 30, height: 30)
                }
                .accessibilityLabel("搜索")
            }
        }
        .task {
            SiriMetalPipelineCache.prewarm()
            await scheduleStore.refreshIfStale()
            ringEntranceToken &+= 1
        }
        .onChange(of: activeSubTab) { _, next in
            if next == .agenda {
                ringEntranceToken &+= 1
                if voice.isListening {
                    voice.cancel()
                    voiceStage = .idle
                }
            }
            Task { await scheduleStore.refreshIfStale() }
        }
        .sheet(item: eventDraftBinding) { box in
            EventEditorSheet(draft: box.draft)
        }
        .sheet(item: reminderDraftBinding) { box in
            ReminderEditorSheet(draft: box.draft)
        }
        .sheet(isPresented: $showSearchSheet) {
            ScheduleSearchSheet(
                onSelectEvent: { event in
                    showSearchSheet = false
                    scheduleStore.selectDate(event.startDate)
                    activeSubTab = .agenda
                    editingEventDraft = makeEditDraft(from: event)
                },
                onSelectReminder: { reminder in
                    showSearchSheet = false
                    activeSubTab = .reminders
                    editingReminderDraft = makeEditDraft(from: reminder)
                }
            )
        }
    }

    // MARK: - Sub-Module 1: 日程 (Floating Polar Pillar Ring + Downward Time-Bar Scan)

    private var agendaContent: some View {
        TimelineView(.animation(minimumInterval: 30, paused: !isAgendaClockActive)) { context in
            let now = context.date
            let isToday = Calendar.current.isDate(scheduleStore.selectedDate, inSameDayAs: now)
            let positioned = TimelineLayoutEngine.layoutEvents(scheduleStore.timedEvents, on: scheduleStore.selectedDate)

            VStack(spacing: 0) {
                // 1. Open-Stage Floating Polar Pillar Ring Hero (Zero enclosing card)
                SchedulePolarPillarRing(
                    selectedDate: scheduleStore.selectedDate,
                    now: now,
                    events: scheduleStore.events,
                    loads: scheduleStore.hourlyPillarLoads,
                    selectedHour: selectedRingHour,
                    isActive: isAgendaClockActive,
                    entranceToken: ringEntranceToken,
                    onSelectHour: { hour in
                        selectedRingHour = hour
                        if let hour {
                            store.playHaptic(.selection)
                            scrollToHourRequest = (hour, (scrollToHourRequest?.token ?? 0) + 1)
                        }
                    },
                    onShiftDay: { delta in
                        store.playHaptic(.selection)
                        selectedRingHour = nil
                        scheduleStore.shiftDay(by: delta)
                    },
                    onTapToday: {
                        store.playHaptic(.selection)
                        selectedRingHour = nil
                        scheduleStore.jumpToToday()
                        let focusH = TimelineViewportGeometry.targetScrollHour(for: now)
                        scrollToHourRequest = (focusH, (scrollToHourRequest?.token ?? 0) + 1)
                    }
                )
                .frame(height: 238)
                .padding(.horizontal, 12)
                .padding(.top, 2)

                if !scheduleStore.calendarPermission.canRead {
                    permissionStrip(
                        text: "开启日历以查看日程",
                        state: scheduleStore.calendarPermission,
                        action: {
                            Task { _ = await scheduleStore.requestCalendarAccess() }
                        }
                    )
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }

                if !scheduleStore.allDayEvents.isEmpty {
                    allDayStrip
                        .padding(.bottom, 6)
                }

                // 2. Time-Bar Scan Header + 24h Vertical Timeline
                HStack(spacing: 10) {
                    Text(ScheduleViewFormatters.monthDayWeekdayCN.string(from: scheduleStore.selectedDate))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)

                    Spacer()

                    Button {
                        store.playHaptic(.selection)
                        selectedRingHour = nil
                        scheduleStore.jumpToToday()
                        let focusH = TimelineViewportGeometry.targetScrollHour(for: Date())
                        scrollToHourRequest = (focusH, (scrollToHourRequest?.token ?? 0) + 1)
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(CadenceStudioPalette.electricViolet)
                                .frame(width: 6, height: 6)
                            Text(isToday ? "现在" : "今天")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(CadenceStudioPalette.violetAdaptive.opacity(dark ? 0.16 : 0.10), in: Capsule())
                    }
                    .buttonStyle(CadencePressStyle(scale: 0.94))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 6)

                ScheduleTimeBarScanView(
                    selectedDate: scheduleStore.selectedDate,
                    now: now,
                    isToday: isToday,
                    positionedEvents: positioned,
                    selectedHour: selectedRingHour,
                    scanTrigger: scheduleStore.scanTrigger,
                    scrollToHourRequest: scrollToHourRequest,
                    dark: dark,
                    reduced: reduceMotion,
                    onTapEvent: { event in
                        store.playHaptic(.selection)
                        editingEventDraft = makeEditDraft(from: event)
                    },
                    onTapEmptySlot: { date in
                        store.playHaptic(.selection)
                        editingEventDraft = scheduleStore.makeDefaultEventDraft(startDate: date)
                    }
                )
                .overlay(alignment: .top) {
                    LinearGradient(
                        colors: [
                            CadenceStudioPalette.canvas,
                            CadenceStudioPalette.canvas.opacity(0.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 14)
                    .allowsHitTesting(false)
                }
            }
        }
    }

    private var allDayStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(scheduleStore.allDayEvents) { ev in
                    let color = ScheduleHexColor.color(hex: ev.calendarColorHex, dark: dark)
                    Button {
                        store.playHaptic(.selection)
                        editingEventDraft = makeEditDraft(from: ev)
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(color)
                                .frame(width: 6, height: 6)
                            Text("全天")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(color)
                            Text(ev.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(CadenceStudioPalette.ink)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(color.opacity(dark ? 0.16 : 0.10), in: Capsule())
                    }
                    .buttonStyle(CadencePressStyle(scale: 0.95))
                }
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: - Sub-Module 2: 提醒 (Full-Height Smooth Deck + Floating Translucent Liquid-Glass Siri Vessel)

    private var remindersContent: some View {
        let activeReminders = scheduleStore.orderedActiveReminders
        let completedReminders = scheduleStore.completedReminders
        let isEmpty = activeReminders.isEmpty
        let isVesselFocused = voiceStage != .idle

        return ZStack(alignment: .bottom) {
            // 1. Primary Reminder Stage (Never jumps up/down when Siri vessel morphs!)
            VStack(spacing: 0) {
                if !scheduleStore.reminderPermission.canRead {
                    permissionStrip(
                        text: "开启提醒事项以同步",
                        state: scheduleStore.reminderPermission,
                        action: {
                            Task { _ = await scheduleStore.requestReminderAccess() }
                        }
                    )
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                }

                ReminderDynamicDeckView(
                    reminders: activeReminders,
                    completedReminders: completedReminders,
                    bottomScrollClearance: 168,
                    isExpanded: $isRemindersExpanded,
                    activeIndex: $activeDeckIndex,
                    onEdit: { editingReminderDraft = makeEditDraft(from: $0) },
                    onToggleComplete: { item in
                        Task { await scheduleStore.toggleReminderCompletion(item) }
                    },
                    onReschedule: { item, day in
                        Task { await scheduleStore.rescheduleReminder(item, to: day) }
                    },
                    onSnooze: { item, mins in
                        Task { await scheduleStore.snoozeReminder(item, minutes: mins) }
                    },
                    onDelete: { item in
                        Task { _ = await scheduleStore.deleteReminder(identifier: item.id) }
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .scaleEffect(isVesselFocused && !reduceMotion ? 0.985 : 1.0)
                .opacity(isVesselFocused ? (dark ? 0.36 : 0.44) : 1.0)
                .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.86), value: isVesselFocused)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            // 2. Silky Multi-Stop Horizon Feather (Extends seamlessly through iOS floating TabBar safe area — zero bottom underflow!)
            if !isEmpty {
                VStack(spacing: 0) {
                    LinearGradient(
                        stops: [
                            .init(color: CadenceStudioPalette.canvas.opacity(0.0), location: 0.0),
                            .init(color: CadenceStudioPalette.canvas.opacity(0.36), location: 0.28),
                            .init(color: CadenceStudioPalette.canvas.opacity(dark ? 0.88 : 0.90), location: 0.56),
                            .init(color: CadenceStudioPalette.canvas.opacity(0.985), location: 0.74),
                            .init(color: CadenceStudioPalette.canvas, location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 146)

                    CadenceStudioPalette.canvas
                        .frame(height: 104)
                }
                .padding(.bottom, -92)
                .allowsHitTesting(false)
            }

            // 3. Full-Screen Tap-to-Interrupt / Dismiss Backdrop When Listening or Typing
            if voiceStage == .listening || voiceStage == .keyboardInput {
                Color.black.opacity(dark ? 0.14 : 0.05)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        voiceInterruptToken &+= 1
                    }
                    .transition(.opacity)
            }

            // 4. Single Unified Floating Soft-Boundary Siri Cloud (Nests in bottom horizon when list is active)
            ReminderVoiceStageView(
                voice: voice,
                sizeMode: voiceSizeMode,
                isVisible: activeSubTab == .reminders && scenePhase == .active,
                stage: $voiceStage,
                interruptToken: voiceInterruptToken,
                onCommitted: { drafts in
                    if let leadTitle = drafts.first?.title,
                       let matchIdx = scheduleStore.orderedActiveReminders.firstIndex(where: { $0.title == leadTitle }) {
                        activeDeckIndex = matchIdx
                    } else {
                        activeDeckIndex = 0
                    }
                }
            )
            .offset(y: voiceStageBottomOffset)
            .animation(reduceMotion ? nil : .spring(response: 0.46, dampingFraction: 0.86), value: voiceStageBottomOffset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Shared Clean Subcomponents

    private func permissionStrip(
        text: String,
        state: SchedulePermissionState,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Text(text)
                .font(.caption.weight(.medium))
                .foregroundStyle(CadenceStudioPalette.secondaryInk)

            Spacer()

            Button(state == .denied ? "去设置" : "开启") {
                store.playHaptic(.selection)
                if state == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                } else {
                    action()
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(CadenceStudioPalette.violetAdaptive)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(CadenceStudioPalette.violetAdaptive.opacity(dark ? 0.18 : 0.10), in: Capsule())
            .buttonStyle(CadencePressStyle(scale: 0.94))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
    }

    private func receiptBanner(_ receipt: ScheduleReceipt) -> some View {
        let dotColor: Color = {
            switch receipt.tone {
            case .success: CadenceStudioPalette.mintCalm
            case .info: CadenceStudioPalette.skyBalance
            case .warning: CadenceStudioPalette.tangerine
            case .error: CadenceStudioPalette.coralOverload
            }
        }()

        return HStack(spacing: 8) {
            Circle()
                .fill(dotColor)
                .frame(width: 7, height: 7)
            Text(receipt.message)
                .font(.caption.weight(.semibold))
                .foregroundStyle(CadenceStudioPalette.ink)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(CadenceStudioPalette.stageWell, in: Capsule())
        .overlay {
            Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.85)
        }
        .shadow(color: Color.black.opacity(dark ? 0.36 : 0.08), radius: 10, x: 0, y: 4)
        .allowsHitTesting(false)
    }

    // MARK: - Draft Helpers

    private struct IdentifiableEventDraft: Identifiable {
        let id = UUID()
        let draft: EventDraft
    }

    private struct IdentifiableReminderDraft: Identifiable {
        let id = UUID()
        let draft: ReminderDraft
    }

    private var eventDraftBinding: Binding<IdentifiableEventDraft?> {
        Binding(
            get: { editingEventDraft.map { IdentifiableEventDraft(draft: $0) } },
            set: { if $0 == nil { editingEventDraft = nil } }
        )
    }

    private var reminderDraftBinding: Binding<IdentifiableReminderDraft?> {
        Binding(
            get: { editingReminderDraft.map { IdentifiableReminderDraft(draft: $0) } },
            set: { if $0 == nil { editingReminderDraft = nil } }
        )
    }

    private func defaultNewEventStartDate() -> Date {
        let cal = Calendar.current
        if let hour = selectedRingHour {
            var comps = cal.dateComponents([.year, .month, .day], from: scheduleStore.selectedDate)
            comps.hour = hour
            comps.minute = 0
            return cal.date(from: comps) ?? scheduleStore.selectedDate
        }
        if cal.isDateInToday(scheduleStore.selectedDate) {
            let now = Date()
            let next = cal.date(byAdding: .hour, value: 1, to: now) ?? now.addingTimeInterval(3600)
            let comps = cal.dateComponents([.year, .month, .day, .hour], from: next)
            return cal.date(from: comps) ?? next
        }
        var comps = cal.dateComponents([.year, .month, .day], from: scheduleStore.selectedDate)
        comps.hour = 9
        comps.minute = 0
        return cal.date(from: comps) ?? scheduleStore.selectedDate
    }

    private func makeEditDraft(from event: TimelineEvent) -> EventDraft {
        EventDraft(
            eventIdentifier: event.eventIdentifier,
            title: event.title,
            isAllDay: event.isAllDay,
            startDate: event.startDate,
            endDate: event.endDate,
            location: event.location,
            notes: event.notes,
            calendarIdentifier: event.calendarIdentifier,
            priority: event.priority,
            recurrence: event.recurrence,
            alertOffsetsMinutes: event.effectiveAlertOffsetsMinutes,
            useSystemCalendarAlert: event.hasSystemAlarm || !event.usesCadenceNotification,
            applySpan: .thisEvent,
            isExistingRecurring: event.isRecurring
        )
    }

    private func makeEditDraft(from reminder: TimelineReminder) -> ReminderDraft {
        ReminderDraft(
            reminderIdentifier: reminder.id,
            title: reminder.title,
            hasDueDate: reminder.dueDate != nil,
            hasSpecificTime: reminder.hasSpecificTime,
            dueDate: reminder.dueDate ?? Date(),
            isCompleted: reminder.isCompleted,
            notes: reminder.notes,
            listIdentifier: reminder.listIdentifier,
            priority: reminder.schedulePriority,
            recurrence: reminder.recurrence,
            alertOffsetsMinutes: reminder.effectiveAlertOffsetsMinutes,
            useSystemReminderAlert: reminder.hasSystemAlarm && !reminder.usesCadenceNotification,
            hasExistingSystemAlarm: reminder.hasSystemAlarm
        )
    }
}

// MARK: - 24h Vertical Time-Bar Scan View (时间条扫描)

private struct ScheduleTimeBarScanView: View {
    let selectedDate: Date
    let now: Date
    let isToday: Bool
    let positionedEvents: [TimelineLayoutEngine.PositionedEvent]
    let selectedHour: Int?
    let scanTrigger: Int
    let scrollToHourRequest: (hour: Int, token: Int)?
    let dark: Bool
    let reduced: Bool
    let onTapEvent: (TimelineEvent) -> Void
    let onTapEmptySlot: (Date) -> Void

    private let hourHeight: CGFloat = 52
    private let gutterWidth: CGFloat = 52

    @State private var scanProgress: CGFloat = 0
    @State private var scanOpacity: Double = 0
    @State private var scanTask: Task<Void, Never>?
    @State private var didInitialScroll = false

    private var totalHeight: CGFloat {
        hourHeight * 24.0
    }

    var body: some View {
        let nowFraction = TimelineLayoutEngine.fractionOfDay(for: now, on: selectedDate)
        let nowY = CGFloat(nowFraction) * totalHeight

        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                ZStack(alignment: .topLeading) {
                    // 1. 24-Hour Grid Slots & Time Labels
                    VStack(spacing: 0) {
                        ForEach(0..<24, id: \.self) { hour in
                            let focused = selectedHour == hour
                            HStack(alignment: .top, spacing: 8) {
                                Text(String(format: "%02d:00", hour))
                                    .font(.system(size: 11, weight: focused ? .bold : .medium, design: .rounded).monospacedDigit())
                                    .foregroundStyle(focused ? CadenceStudioPalette.violetAdaptive : CadenceStudioPalette.secondaryInk.opacity(0.72))
                                    .frame(width: gutterWidth - 8, alignment: .trailing)
                                    .offset(y: -6)

                                Rectangle()
                                    .fill(focused ? CadenceStudioPalette.violetAdaptive.opacity(0.38) : CadenceStudioPalette.hairline.opacity(0.75))
                                    .frame(height: focused ? 1.0 : 0.6)
                            }
                            .frame(height: hourHeight, alignment: .top)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                let fraction = (Double(hour) + 0.0) / 24.0
                                let date = TimelineLayoutEngine.date(atFraction: fraction, on: selectedDate, snapMinutes: 15)
                                onTapEmptySlot(date)
                            }
                            .id("hour-\(hour)")
                        }
                    }

                    // 2. Positioned Event Time Bars
                    GeometryReader { geo in
                        let trackLeft = gutterWidth + 6
                        let trackWidth = max(40, geo.size.width - trackLeft - 14)

                        ForEach(positionedEvents) { item in
                            let y = CGFloat(item.startFraction) * totalHeight + 1.5
                            let rawH = CGFloat(item.endFraction - item.startFraction) * totalHeight - 3.0
                            let barH = max(28, rawH)
                            let colW = (trackWidth - CGFloat(max(0, item.columnCount - 1)) * 5) / CGFloat(max(1, item.columnCount))
                            let x = trackLeft + CGFloat(item.column) * (colW + 5)
                            let accent = ScheduleHexColor.color(hex: item.event.calendarColorHex, dark: dark)
                            let eventHour = Calendar.current.component(.hour, from: item.event.startDate)
                            let isHighlighted = selectedHour == eventHour

                            eventTimeBar(event: item.event, accent: accent, compact: barH < 42, highlighted: isHighlighted)
                                .frame(width: colW, height: barH)
                                .position(x: x + colW * 0.5, y: y + barH * 0.5)
                                .onTapGesture {
                                    onTapEvent(item.event)
                                }
                        }

                        // 3. Downward Time-Bar Scan Beam (Sweeps cleanly to current time)
                        if isToday && scanOpacity > 0.001 {
                            let startY = max(0, nowY - 240)
                            let currentBeamY = startY + (nowY - startY) * scanProgress
                            let trailH: CGFloat = 68

                            ZStack(alignment: .bottom) {
                                Rectangle()
                                    .fill(
                                        LinearGradient(
                                            stops: [
                                                .init(color: .clear, location: 0.0),
                                                .init(color: CadenceStudioPalette.skyBalance.opacity(dark ? 0.14 : 0.09), location: 0.45),
                                                .init(color: CadenceStudioPalette.electricViolet.opacity(dark ? 0.34 : 0.22), location: 1.0),
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .frame(width: trackWidth, height: trailH)

                                Rectangle()
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                CadenceStudioPalette.electricViolet,
                                                CadenceStudioPalette.skyBalance,
                                                CadenceStudioPalette.electricViolet.opacity(0.6),
                                            ],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(width: trackWidth, height: 2.0)
                            }
                            .opacity(scanOpacity)
                            .position(x: trackLeft + trackWidth * 0.5, y: currentBeamY - trailH * 0.5)
                            .allowsHitTesting(false)
                        }

                        // 4. Crisp Live Current-Time Line
                        if isToday {
                            HStack(spacing: 4) {
                                Text(StudioDateFormatters.hourMinute.string(from: now))
                                    .font(.system(size: 10, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(Color.white)
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 2)
                                    .background(CadenceStudioPalette.electricViolet, in: Capsule())

                                Circle()
                                    .fill(CadenceStudioPalette.electricViolet)
                                    .frame(width: 6.5, height: 6.5)

                                Rectangle()
                                    .fill(CadenceStudioPalette.electricViolet)
                                    .frame(height: 1.4)
                            }
                            .frame(width: geo.size.width - 14)
                            .position(x: (geo.size.width - 14) * 0.5 + 4, y: nowY)
                            .allowsHitTesting(false)
                        }
                    }
                    .frame(height: totalHeight)
                }
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .onAppear {
                if !didInitialScroll {
                    didInitialScroll = true
                    let targetHour = isToday ? TimelineViewportGeometry.targetScrollHour(for: now) : 8
                    DispatchQueue.main.async {
                        proxy.scrollTo("hour-\(targetHour)", anchor: .top)
                        if isToday {
                            playScanBeam()
                        }
                    }
                }
            }
            .onChange(of: scanTrigger) { _, _ in
                let targetHour = TimelineViewportGeometry.targetScrollHour(for: Date())
                withAnimation(reduced ? nil : .spring(response: 0.45, dampingFraction: 0.86)) {
                    proxy.scrollTo("hour-\(targetHour)", anchor: .top)
                }
                playScanBeam()
            }
            .onChange(of: scrollToHourRequest?.token) { _, _ in
                if let req = scrollToHourRequest {
                    withAnimation(reduced ? nil : .spring(response: 0.42, dampingFraction: 0.86)) {
                        proxy.scrollTo("hour-\(req.hour)", anchor: .center)
                    }
                }
            }
            .onDisappear {
                scanTask?.cancel()
            }
        }
    }

    private func eventTimeBar(event: TimelineEvent, accent: Color, compact: Bool, highlighted: Bool) -> some View {
        let timeRange = "\(StudioDateFormatters.hourMinute.string(from: event.startDate))–\(StudioDateFormatters.hourMinute.string(from: event.endDate))"

        return HStack(spacing: 0) {
            Capsule()
                .fill(accent)
                .frame(width: 3.5)
                .padding(.vertical, 5)
                .padding(.leading, 5)

            VStack(alignment: .leading, spacing: compact ? 0 : 2) {
                HStack(spacing: 6) {
                    Text(event.title)
                        .font(.system(size: compact ? 12.5 : 13.5, weight: .bold))
                        .foregroundStyle(CadenceStudioPalette.ink)
                        .lineLimit(1)

                    if compact {
                        Spacer(minLength: 4)
                        Text(StudioDateFormatters.hourMinute.string(from: event.startDate))
                            .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                            .foregroundStyle(accent)
                    }
                }

                if !compact {
                    HStack(spacing: 6) {
                        Text(timeRange)
                            .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(accent)

                        if !event.location.isEmpty {
                            Text(event.location)
                                .font(.caption2)
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, compact ? 4 : 6)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(accent.opacity(dark ? (highlighted ? 0.28 : 0.18) : (highlighted ? 0.18 : 0.11)))
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(accent.opacity(highlighted ? 0.65 : (dark ? 0.30 : 0.22)), lineWidth: highlighted ? 1.15 : 0.75)
        }
    }

    private func playScanBeam() {
        guard !reduced else { return }
        scanTask?.cancel()
        scanProgress = 0
        scanOpacity = 0.95
        scanTask = Task { @MainActor in
            withAnimation(.timingCurve(0.18, 0.92, 0.28, 1.0, duration: 0.78)) {
                scanProgress = 1.0
            }
            try? await Task.sleep(for: .milliseconds(620))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.34)) {
                scanOpacity = 0
            }
        }
    }
}
