import SwiftUI

// MARK: - Natural Time Formatting For Reminders (Zero Formatter Allocations)

@MainActor
enum ReminderTimeCopy {
    static func label(for reminder: TimelineReminder, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let dueDate = reminder.dueDate else {
            return "未设时间"
        }
        let dayPart = relativeDayLabel(for: dueDate, now: now, calendar: calendar)
        if reminder.hasSpecificTime {
            let timePart = StudioDateFormatters.hourMinute.string(from: dueDate)
            return "\(dayPart) \(timePart)"
        }
        return dayPart
    }

    static func relativeDayLabel(for date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "今天" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return "明天"
        }
        if let dayAfter = calendar.date(byAdding: .day, value: 2, to: now),
           calendar.isDate(date, inSameDayAs: dayAfter) {
            return "后天"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "昨天"
        }
        return StudioDateFormatters.monthDayCN.string(from: date)
    }

    static func accentColor(for reminder: TimelineReminder, now: Date = Date(), calendar: Calendar = .current) -> Color {
        if reminder.isOverdue(relativeTo: now, calendar: calendar) {
            return CadenceStudioPalette.coralOverload
        }
        guard let dueDate = reminder.dueDate else {
            return CadenceStudioPalette.secondaryInk
        }
        if calendar.isDate(dueDate, inSameDayAs: now) {
            return CadenceStudioPalette.violetAdaptive
        }
        return CadenceStudioPalette.skyBalance
    }

    static func priorityColor(_ priority: SchedulePriority) -> Color? {
        switch priority {
        case .none: nil
        case .low: CadenceStudioPalette.skyBalance
        case .medium: CadenceStudioPalette.tangerine
        case .high: CadenceStudioPalette.coralOverload
        }
    }
}

// MARK: - Single-Spring Unified Reminder Deck (Default Expanded <-> 3D Layered Stack)
//
// Animation & Light-Mode Craft:
// 1. ONE synchronized spring curve drives outer card frame, corner radius, surface tone, shadow,
//    and inner persistent typography — zero two-speed `.animation` desync, zero `if/else` subview swap.
// 2. Vertical fan fold on 收起 / 展开: cards fold/unfold purely along the vertical depth axis without
//    sideways off-screen jumps.
// 3. Light-Mode architectural depth: pure #FFFFFF front card with crisp cool-slate border & dual shadow,
//    stepping cleanly back through frosted cool-porcelain tones (#EDF1F8 -> #E1E7F2 -> #D4DDEC) with
//    top inter-card occlusion shadows so every stacked layer reads unmistakably in bright daylight.

struct ReminderDynamicDeckView: View {
    @Environment(Store.self) private var store
    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let reminders: [TimelineReminder]
    let completedReminders: [TimelineReminder]
    let bottomScrollClearance: CGFloat
    @Binding var isExpanded: Bool
    @Binding var activeIndex: Int
    let onEdit: (TimelineReminder) -> Void
    let onToggleComplete: (TimelineReminder) -> Void
    let onReschedule: (TimelineReminder, Date) -> Void
    let onSnooze: (TimelineReminder, Int) -> Void
    let onDelete: (TimelineReminder) -> Void

    @State private var dragOffsetX: CGFloat = 0
    @State private var isDraggingDeck = false
    @State private var isSwipeModeSettled = false
    @State private var showCompleted = false
    @State private var pulseCompletedID: String?
    @State private var pulseTrigger = 0

    private let expandedRowHeight: CGFloat = 74
    private let expandedRowSpacing: CGFloat = 10
    private let stackedCardHeight: CGFloat = 198
    private let stackedTopInset: CGFloat = 10

    private var dark: Bool { colorScheme == .dark }

    private var safeIndex: Int {
        guard !reminders.isEmpty else { return 0 }
        return min(max(0, activeIndex), reminders.count - 1)
    }

    private var focusedReminder: TimelineReminder? {
        guard !reminders.isEmpty else { return nil }
        return reminders[safeIndex]
    }

    private var deckMorphSpring: Animation {
        .spring(response: 0.48, dampingFraction: 0.85)
    }

    private var swipeSnapSpring: Animation {
        .spring(response: 0.38, dampingFraction: 0.85)
    }

    var body: some View {
        let now = Date()

        VStack(spacing: 0) {
            if reminders.isEmpty {
                if !completedReminders.isEmpty {
                    completedCollapsedBar(now: now)
                        .padding(.horizontal, 18)
                        .padding(.top, 10)
                }
            } else {
                deckHeaderBar(now: now)

                GeometryReader { geo in
                    let stageWidth = max(240, geo.size.width)
                    let cardWidth = max(200, stageWidth - 36)
                    let expandedTotalHeight = CGFloat(reminders.count) * (expandedRowHeight + expandedRowSpacing) + 8
                    let visibleBackCount = min(3, max(0, reminders.count - safeIndex - 1))
                    let stackedTotalHeight = stackedTopInset + stackedCardHeight + CGFloat(visibleBackCount) * 20 + 24

                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(spacing: 0) {
                                Color.clear
                                    .frame(height: 0)
                                    .id("reminder-deck-top")

                                ZStack(alignment: .top) {
                                    ForEach(Array(reminders.enumerated()), id: \.element.id) { index, item in
                                        let metrics = cardMetrics(
                                            index: index,
                                            stageWidth: stageWidth
                                        )

                                        persistentReminderCard(
                                            item: item,
                                            index: index,
                                            metrics: metrics,
                                            now: now
                                        )
                                        .frame(width: cardWidth, height: metrics.height)
                                        .scaleEffect(metrics.scale, anchor: .bottom)
                                        .rotation3DEffect(
                                            .degrees(metrics.pitch3D),
                                            axis: (x: 1, y: 0, z: 0),
                                            anchor: .top,
                                            perspective: 0.52
                                        )
                                        .rotationEffect(.degrees(metrics.tiltZ))
                                        .offset(x: metrics.offsetX, y: metrics.offsetY)
                                        .opacity(metrics.opacity)
                                        .zIndex(metrics.zIndex)
                                        .allowsHitTesting(metrics.isInteractive)
                                    }
                                }
                                .frame(
                                    width: stageWidth,
                                    height: isExpanded ? expandedTotalHeight : stackedTotalHeight,
                                    alignment: .top
                                )

                                if !isExpanded && reminders.count > 1 {
                                    chronologicalDots
                                        .padding(.top, 4)
                                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                                }

                                if isExpanded && !completedReminders.isEmpty {
                                    completedCollapsedBar(now: now)
                                        .padding(.horizontal, 18)
                                        .padding(.top, 8)
                                        .transition(.opacity)
                                }

                                // Smooth bottom scroll clearance so the floating Liquid-Glass Siri orb never occludes items
                                Color.clear
                                    .frame(height: isExpanded ? bottomScrollClearance : 16)
                            }
                        }
                        .scrollDisabled(!isExpanded)
                        .simultaneousGesture(horizontalSwipeGesture(stageWidth: stageWidth), including: isExpanded ? .none : .all)
                        .onChange(of: isExpanded) { _, expanded in
                            dragOffsetX = 0
                            isDraggingDeck = false
                            if !expanded {
                                // Clean vertical fold from top: reset to earliest active reminder so all cards tuck straight up underneath Card 1!
                                activeIndex = 0
                                isSwipeModeSettled = false
                                withAnimation(reduceMotion ? nil : deckMorphSpring) {
                                    proxy.scrollTo("reminder-deck-top", anchor: .top)
                                }
                                Task { @MainActor in
                                    try? await Task.sleep(for: .milliseconds(320))
                                    if !isExpanded {
                                        isSwipeModeSettled = true
                                    }
                                }
                            } else {
                                isSwipeModeSettled = false
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .animation(
            reduceMotion ? nil : (isDraggingDeck ? .interactiveSpring(response: 0.16, dampingFraction: 0.92) : deckMorphSpring),
            value: isExpanded
        )
        .animation(
            reduceMotion ? nil : (isDraggingDeck ? .interactiveSpring(response: 0.16, dampingFraction: 0.92) : swipeSnapSpring),
            value: activeIndex
        )
        .animation(
            reduceMotion ? nil : (isDraggingDeck ? .interactiveSpring(response: 0.14, dampingFraction: 0.94) : swipeSnapSpring),
            value: dragOffsetX
        )
        .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.85), value: reminders.map(\.id))
        .onAppear {
            isSwipeModeSettled = !isExpanded
        }
        .onChange(of: reminders.count) { _, newCount in
            if newCount == 0 {
                activeIndex = 0
            } else if activeIndex >= newCount {
                activeIndex = newCount - 1
            }
        }
    }

    // MARK: - 1. Persistent Header Bar

    private func deckHeaderBar(now: Date) -> some View {
        let count = reminders.count
        let idx = safeIndex

        return HStack(spacing: 10) {
            if isExpanded {
                Text("\(count) 条提醒")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(CadenceStudioPalette.ink)
                    .contentTransition(.numericText())
            } else if let focused = focusedReminder {
                HStack(spacing: 8) {
                    Text(ReminderTimeCopy.label(for: focused, now: now))
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(ReminderTimeCopy.accentColor(for: focused, now: now))
                        .contentTransition(.numericText())

                    Text("\(idx + 1)/\(count)")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                        .contentTransition(.numericText())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill(dark ? CadenceStudioPalette.stageWell : Color.white)
                        )
                        .overlay {
                            Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                        }
                }
            }

            Spacer()

            Button {
                store.playHaptic(.selection)
                withAnimation(reduceMotion ? nil : deckMorphSpring) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Text(isExpanded ? "收起" : "展开")
                        .font(.caption.weight(.semibold))
                    CadenceMorphIcon(isExpanded ? .chevronUp : .chevronDown, size: 10, strokeWidth: 2.2, spring: .snappy)
                }
                .foregroundStyle(CadenceStudioPalette.ink)
                .padding(.horizontal, 13)
                .frame(height: 31)
                .background(
                    Capsule()
                        .fill(dark ? CadenceStudioPalette.stageWell : Color.white)
                )
                .overlay {
                    Capsule()
                        .strokeBorder(
                            dark ? CadenceStudioPalette.hairline : Color.black.opacity(0.07),
                            lineWidth: 0.8
                        )
                }
                .shadow(color: Color.black.opacity(dark ? 0.20 : 0.04), radius: 5, x: 0, y: 2)
            }
            .buttonStyle(CadencePressStyle(scale: 0.94))
            .accessibilityLabel(isExpanded ? "收起为卡片叠加" : "展开全部提醒")
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    // MARK: - 2. Per-Card Continuous Spatial & Depth Metrics

    private struct CardVisualMetrics {
        let height: CGFloat
        let offsetX: CGFloat
        let offsetY: CGFloat
        let scale: CGFloat
        let tiltZ: Double
        let pitch3D: Double
        let opacity: Double
        let contentOpacity: Double
        let depthLevel: Double // 0 = front/expanded, 1..3 = stacked back depth
        let zIndex: Double
        let isInteractive: Bool
    }

    private func cardMetrics(index: Int, stageWidth: CGFloat) -> CardVisualMetrics {
        let count = reminders.count
        let idx = safeIndex

        // Mode A: Default Expanded Scrollable Strip List
        if isExpanded {
            let y = CGFloat(index) * (expandedRowHeight + expandedRowSpacing) + 2
            return CardVisualMetrics(
                height: expandedRowHeight,
                offsetX: 0,
                offsetY: y,
                scale: 1.0,
                tiltZ: 0,
                pitch3D: 0,
                opacity: 1.0,
                contentOpacity: 1.0,
                depthLevel: 0,
                zIndex: Double(count - index),
                isInteractive: true
            )
        }

        // Mode B: 3D Overlapping Stacked Deck
        let rel = index - idx
        let dragTravel = max(136.0, stageWidth * 0.42)
        let advanceProgress = dragOffsetX < 0 ? min(1.0, Double(-dragOffsetX) / Double(dragTravel)) : 0.0
        let retreatProgress = (dragOffsetX > 0 && idx > 0) ? min(1.0, Double(dragOffsetX) / Double(dragTravel)) : 0.0

        // Cards before `activeIndex`:
        // When settled in stacked swipe mode, rest off-left ready to glide back in 1:1 on right-drag;
        // during expand/collapse vertical fan, keep offsetX = 0 so cards never fly sideways across the screen!
        if rel < 0 {
            if !isSwipeModeSettled {
                return CardVisualMetrics(
                    height: stackedCardHeight,
                    offsetX: 0,
                    offsetY: max(0, stackedTopInset - 8),
                    scale: 0.96,
                    tiltZ: 0,
                    pitch3D: 0,
                    opacity: 0,
                    contentOpacity: 0,
                    depthLevel: 0,
                    zIndex: Double(count + 10 + rel),
                    isInteractive: false
                )
            }

            if rel == -1 {
                let baseOffX = -(stageWidth + 24)
                let liveX = retreatProgress > 0 ? (baseOffX * CGFloat(1.0 - retreatProgress)) : baseOffX
                let liveOpacity = retreatProgress > 0 ? min(1.0, 0.22 + retreatProgress * 0.96) : 0.0
                let liveScale = CGFloat(0.94 + 0.06 * retreatProgress)
                let liveTilt = Double(-7.0 * (1.0 - retreatProgress))
                return CardVisualMetrics(
                    height: stackedCardHeight,
                    offsetX: liveX,
                    offsetY: stackedTopInset,
                    scale: liveScale,
                    tiltZ: liveTilt,
                    pitch3D: 0,
                    opacity: liveOpacity,
                    contentOpacity: liveOpacity,
                    depthLevel: 0,
                    zIndex: Double(count + 20),
                    isInteractive: false
                )
            }

            return CardVisualMetrics(
                height: stackedCardHeight,
                offsetX: -(stageWidth + 36),
                offsetY: stackedTopInset,
                scale: 0.90,
                tiltZ: -9,
                pitch3D: 0,
                opacity: 0,
                contentOpacity: 0,
                depthLevel: 0,
                zIndex: Double(count + 10 + rel),
                isInteractive: false
            )
        }

        // Front active card (rel == 0)
        if rel == 0 {
            if retreatProgress > 0 {
                let depth = retreatProgress
                return CardVisualMetrics(
                    height: stackedCardHeight,
                    offsetX: 0,
                    offsetY: stackedTopInset + CGFloat(depth) * 20.0,
                    scale: CGFloat(1.0 - depth * 0.065),
                    tiltZ: 0,
                    pitch3D: -depth * 2.6,
                    opacity: 1.0 - depth * 0.06,
                    contentOpacity: 1.0 - depth * 0.45,
                    depthLevel: depth,
                    zIndex: Double(count),
                    isInteractive: true
                )
            }

            let tilt = Double(dragOffsetX / 26.0)
            let liftY = -min(6.0, abs(dragOffsetX) * 0.035)
            return CardVisualMetrics(
                height: stackedCardHeight,
                offsetX: dragOffsetX,
                offsetY: stackedTopInset + liftY,
                scale: 1.0,
                tiltZ: tilt,
                pitch3D: 0,
                opacity: 1.0,
                contentOpacity: 1.0,
                depthLevel: 0,
                zIndex: Double(count),
                isInteractive: true
            )
        }

        // Back cards (rel >= 1): distinct 20pt stepped cascade + scale recession + 3D perspective
        let rawDepth = Double(rel) - advanceProgress + retreatProgress
        let clampedDepth = max(0.0, rawDepth)
        let isVisible = clampedDepth <= 3.6

        let yStep: CGFloat = {
            let d = CGFloat(min(clampedDepth, 4.0))
            return d * 20.5 - d * d * 1.25
        }()
        let scale = CGFloat(max(0.75, 1.0 - clampedDepth * 0.065))
        let pitch3D = -min(8.0, clampedDepth * 2.6)
        let cardOpacity: Double = {
            if !isVisible { return 0 }
            if clampedDepth > 2.65 {
                return max(0.0, 1.0 - (clampedDepth - 2.65) / 0.85) * 0.80
            }
            return max(0.76, 1.0 - clampedDepth * 0.07)
        }()
        let innerOpacity = max(0.14, 1.0 - clampedDepth * 0.42)

        return CardVisualMetrics(
            height: stackedCardHeight,
            offsetX: 0,
            offsetY: stackedTopInset + yStep,
            scale: scale,
            tiltZ: 0,
            pitch3D: pitch3D,
            opacity: cardOpacity,
            contentOpacity: innerOpacity,
            depthLevel: clampedDepth,
            zIndex: Double(count - rel),
            isInteractive: false
        )
    }

    // MARK: - 3. Single Persistent Card View (Zero Inner Subview Swap, Crisp Light Mode Layering)

    private func persistentReminderCard(
        item: TimelineReminder,
        index: Int,
        metrics: CardVisualMetrics,
        now: Date
    ) -> some View {
        let accent = ReminderTimeCopy.accentColor(for: item, now: now)
        let priorityTint = ReminderTimeCopy.priorityColor(item.schedulePriority)
        let overdueText = item.overdueBadgeText(relativeTo: now)
        let isOverdue = item.isOverdue(relativeTo: now)
        let depth = min(3.0, max(0.0, metrics.depthLevel))
        let cornerRadius: CGFloat = isExpanded ? 19 : 26

        // Architectural Light & Dark Mode surface stepping (`前后关系`)
        let surfaceFill: Color = {
            if isExpanded {
                return dark
                    ? Color(red: 0.098, green: 0.106, blue: 0.140)
                    : Color.white
            }
            if dark {
                let lift = max(0.0, 1.0 - depth * 0.28)
                return Color(
                    red: 0.062 + 0.076 * lift,
                    green: 0.068 + 0.082 * lift,
                    blue: 0.092 + 0.102 * lift
                )
            } else {
                // Light Mode: Front #FFFFFF -> Depth 1 #EDF1F8 -> Depth 2 #E0E7F3 -> Depth 3 #D3DCEB
                let t = min(1.0, depth / 3.0)
                return Color(
                    red: 1.0 - t * 0.176,
                    green: 1.0 - t * 0.138,
                    blue: 1.0 - t * 0.078
                )
            }
        }()

        let borderStroke: Color = {
            if isExpanded {
                return dark ? CadenceStudioPalette.hairline : Color(red: 0.10, green: 0.14, blue: 0.24).opacity(0.07)
            }
            if dark {
                return depth < 0.35 ? Color.white.opacity(0.18) : Color.white.opacity(max(0.06, 0.12 - depth * 0.02))
            } else {
                return depth < 0.35
                    ? Color(red: 0.08, green: 0.12, blue: 0.22).opacity(0.085)
                    : Color(red: 0.08, green: 0.12, blue: 0.22).opacity(0.095)
            }
        }()

        let isShadowVisible = metrics.opacity > 0.02
        let primaryShadowOpacity: Double = {
            guard isShadowVisible else { return 0 }
            if isExpanded {
                return dark ? 0.18 : 0.045
            }
            return dark
                ? max(0.20, 0.54 - depth * 0.12)
                : max(0.04, 0.115 - depth * 0.022)
        }()

        let shadowRadius: CGFloat = isShadowVisible ? (isExpanded ? 7 : max(7, 20 - CGFloat(depth) * 4.2)) : 0
        let shadowY: CGFloat = isShadowVisible ? (isExpanded ? 3 : max(3, 10 - CGFloat(depth) * 2.2)) : 0

        return VStack(alignment: .leading, spacing: isExpanded ? 0 : 11) {
            // Persistent Top / Main Row (Checkbox + Title + Time stay mounted across both modes!)
            if !isExpanded {
                // Stacked top metadata header
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(accent)
                            .frame(width: 6.5, height: 6.5)
                        Text(ReminderTimeCopy.label(for: item, now: now))
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(accent)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(accent.opacity(dark ? 0.18 : 0.11), in: Capsule())

                    if let overdueText {
                        Text(overdueText)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(CadenceStudioPalette.coralOverload)
                    } else if let repeatBadge = item.recurrence.compactBadge {
                        Text(repeatBadge)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(CadenceStudioPalette.secondaryPill, in: Capsule())
                    }

                    Spacer()

                    if let priorityTint {
                        Circle()
                            .fill(priorityTint)
                            .frame(width: 8, height: 8)
                    }
                }
            }

            // Persistent Core Row: Check Circle (in expanded) + Persistent Title
            HStack(alignment: .center, spacing: isExpanded ? 12 : 0) {
                if isExpanded {
                    Button {
                        triggerComplete(item)
                    } label: {
                        ZStack {
                            Circle()
                                .fill(accent.opacity(dark ? 0.12 : 0.07))
                                .frame(width: 24, height: 24)
                            Circle()
                                .strokeBorder(accent.opacity(0.88), lineWidth: 1.85)
                                .frame(width: 24, height: 24)
                            if pulseCompletedID == item.id {
                                KineticPulseRing(trigger: pulseTrigger, color: CadenceStudioPalette.mintCalm, baseSize: 24)
                            }
                        }
                        .frame(width: 34, height: 34)
                        .contentShape(Circle())
                    }
                    .buttonStyle(CadencePressStyle(scale: 0.88))
                    .accessibilityLabel("标记完成 \(item.title)")
                }

                VStack(alignment: .leading, spacing: isExpanded ? 3 : 5) {
                    HStack(spacing: 6) {
                        Text(item.title)
                            .font(.system(size: isExpanded ? 16.5 : 21, weight: isExpanded ? .semibold : .bold, design: .rounded))
                            .foregroundStyle(CadenceStudioPalette.ink)
                            .lineLimit(isExpanded ? 1 : 3)

                        if isExpanded, let priorityTint {
                            Circle()
                                .fill(priorityTint)
                                .frame(width: 6.5, height: 6.5)
                        }
                    }

                    if isExpanded {
                        HStack(spacing: 7) {
                            Text(ReminderTimeCopy.label(for: item, now: now))
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .foregroundStyle(accent)

                            if let overdueText {
                                Text(overdueText)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(CadenceStudioPalette.coralOverload)
                            }

                            if let repeatBadge = item.recurrence.compactBadge {
                                Text(repeatBadge)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                            }
                        }
                    } else if !item.notes.isEmpty {
                        Text(item.notes)
                            .font(.subheadline)
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                if isExpanded {
                    CadenceMorphIcon(.chevronRight, size: 11, strokeWidth: 2.0, spring: .snappy)
                        .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.45))
                }
            }

            if !isExpanded {
                Spacer(minLength: 0)

                HStack(spacing: 10) {
                    Button {
                        triggerComplete(item)
                    } label: {
                        HStack(spacing: 6) {
                            ZStack {
                                Circle()
                                    .strokeBorder(isOverdue ? CadenceStudioPalette.coralOverload : CadenceStudioPalette.violetAdaptive, lineWidth: 1.8)
                                    .frame(width: 18, height: 18)
                                if pulseCompletedID == item.id {
                                    KineticPulseRing(trigger: pulseTrigger, color: CadenceStudioPalette.mintCalm, baseSize: 20)
                                }
                            }
                            Text("完成")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(CadenceStudioPalette.ink)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(CadenceStudioPalette.secondaryPill, in: Capsule())
                    }
                    .buttonStyle(CadencePressStyle(scale: 0.94))

                    if item.dueDate != nil && item.hasSpecificTime {
                        Button {
                            store.playHaptic(.selection)
                            onSnooze(item, scheduleStore.preferences.defaultSnoozeMinutes)
                        } label: {
                            Text("稍后 \(scheduleStore.preferences.defaultSnoozeMinutes) 分")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                .padding(.horizontal, 11)
                                .frame(height: 32)
                                .background(CadenceStudioPalette.secondaryPill, in: Capsule())
                        }
                        .buttonStyle(CadencePressStyle(scale: 0.94))
                    }

                    Spacer()

                    if !item.listTitle.isEmpty {
                        Text(item.listTitle)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.8))
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(.horizontal, isExpanded ? 14 : 18)
        .padding(.vertical, isExpanded ? 11 : 17)
        .opacity(isExpanded ? 1.0 : metrics.contentOpacity)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isExpanded ? .center : .topLeading)
        .background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(surfaceFill)
        )
        .overlay(alignment: .top) {
            // Inter-card top occlusion veil on recessed stacked cards so overlapping depth is unmistakable in Light Mode
            if !isExpanded && depth > 0.25 {
                LinearGradient(
                    colors: [
                        Color.black.opacity(dark ? 0.26 : 0.055 * min(1.5, depth)),
                        Color.clear,
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 36)
                .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            if !isExpanded && depth > 0.25 {
                Capsule()
                    .fill(accent.opacity(dark ? 0.34 : 0.28))
                    .frame(width: 42, height: 2.5)
                    .padding(.bottom, 6)
                    .opacity(min(1.0, depth * 0.9))
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(borderStroke, lineWidth: (!isExpanded && depth < 0.35) ? 1.0 : 0.8)
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .shadow(
            color: Color(red: 0.05, green: 0.08, blue: 0.16).opacity(primaryShadowOpacity),
            radius: shadowRadius,
            x: 0,
            y: shadowY
        )
        .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .onTapGesture {
            guard metrics.isInteractive else { return }
            activeIndex = index
            store.playHaptic(.selection)
            onEdit(item)
        }
        .contextMenu {
            reminderContextMenu(item)
        }
    }

    // MARK: - 4. Bidirectional 1:1 Horizontal Swipe Gesture

    private func horizontalSwipeGesture(stageWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                let count = reminders.count
                let idx = safeIndex
                isDraggingDeck = true
                isSwipeModeSettled = true
                guard count > 1 else {
                    dragOffsetX = value.translation.width * 0.22
                    return
                }
                let tx = value.translation.width
                let pushingPastStart = idx == 0 && tx > 0
                let pushingPastEnd = idx == count - 1 && tx < 0
                if pushingPastStart || pushingPastEnd {
                    let sign: CGFloat = tx >= 0 ? 1 : -1
                    dragOffsetX = sign * min(60, abs(tx) * 0.25)
                } else {
                    dragOffsetX = tx
                }
            }
            .onEnded { value in
                let count = reminders.count
                let idx = safeIndex
                let tx = value.translation.width
                let predicted = value.predictedEndTranslation.width
                let threshold = min(68, stageWidth * 0.18)

                isDraggingDeck = false

                if (tx < -threshold || predicted < -140), idx < count - 1 {
                    store.playHaptic(.selection)
                    withAnimation(reduceMotion ? nil : swipeSnapSpring) {
                        activeIndex = idx + 1
                        dragOffsetX = 0
                    }
                } else if (tx > threshold || predicted > 140), idx > 0 {
                    store.playHaptic(.selection)
                    withAnimation(reduceMotion ? nil : swipeSnapSpring) {
                        activeIndex = idx - 1
                        dragOffsetX = 0
                    }
                } else {
                    withAnimation(reduceMotion ? nil : swipeSnapSpring) {
                        dragOffsetX = 0
                    }
                }
            }
    }

    // MARK: - Chronological Indicator Dots

    private var chronologicalDots: some View {
        let count = reminders.count
        let idx = safeIndex

        return HStack(spacing: 6) {
            ForEach(0..<min(count, 9), id: \.self) { dotIdx in
                let mappedIdx = count <= 9
                    ? dotIdx
                    : Int((Double(dotIdx) / 8.0 * Double(count - 1)).rounded())
                let selected = count <= 9 ? (dotIdx == idx) : (abs(mappedIdx - idx) == 0)
                Capsule()
                    .fill(selected ? CadenceStudioPalette.violetAdaptive : (dark ? CadenceStudioPalette.hairline : Color.black.opacity(0.14)))
                    .frame(width: selected ? 16 : 5, height: 5)
                    .onTapGesture {
                        store.playHaptic(.selection)
                        isSwipeModeSettled = true
                        withAnimation(reduceMotion ? nil : swipeSnapSpring) {
                            activeIndex = mappedIdx
                        }
                    }
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: idx)
    }

    // MARK: - Completed Disclosure Bar

    private func completedCollapsedBar(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                store.playHaptic(.selection)
                withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.84)) {
                    showCompleted.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Text("已完成 \(completedReminders.count)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    CadenceMorphIcon(showCompleted ? .chevronUp : .chevronDown, size: 9, strokeWidth: 2.0, spring: .snappy)
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    Spacer()
                }
                .padding(.vertical, 4)
            }
            .buttonStyle(.plain)

            if showCompleted {
                VStack(spacing: 6) {
                    ForEach(completedReminders) { item in
                        HStack(spacing: 10) {
                            Button {
                                store.playHaptic(.soft)
                                onToggleComplete(item)
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(CadenceStudioPalette.mintCalm.opacity(dark ? 0.24 : 0.15))
                                        .frame(width: 20, height: 20)
                                    CadenceMorphIcon(.check, size: 10, strokeWidth: 2.3, spring: .snappy)
                                        .foregroundStyle(CadenceStudioPalette.mintCalm)
                                }
                            }
                            .buttonStyle(.plain)

                            Text(item.title)
                                .font(.subheadline)
                                .strikethrough()
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                .lineLimit(1)

                            Spacer()

                            if let due = item.dueDate {
                                Text(ReminderTimeCopy.relativeDayLabel(for: due, now: now))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.75))
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(dark ? CadenceStudioPalette.stageWell.opacity(0.72) : Color.white.opacity(0.82))
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.7)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func triggerComplete(_ item: TimelineReminder) {
        store.playHaptic(.success)
        pulseCompletedID = item.id
        pulseTrigger &+= 1
        onToggleComplete(item)
    }

    @ViewBuilder
    private func reminderContextMenu(_ item: TimelineReminder) -> some View {
        Button {
            onToggleComplete(item)
        } label: {
            Label("标记完成", systemImage: "checkmark.circle")
        }

        Button {
            onEdit(item)
        } label: {
            Label("编辑", systemImage: "pencil")
        }

        Button {
            onReschedule(item, Date())
        } label: {
            Label("移到今天", systemImage: "sun.max")
        }

        Button {
            let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date().addingTimeInterval(86_400)
            onReschedule(item, tomorrow)
        } label: {
            Label("移到明天", systemImage: "sunrise")
        }

        if item.dueDate != nil && item.hasSpecificTime {
            Button {
                onSnooze(item, scheduleStore.preferences.defaultSnoozeMinutes)
            } label: {
                Label("\(scheduleStore.preferences.defaultSnoozeMinutes) 分钟后再提醒", systemImage: "clock.arrow.circlepath")
            }
        }

        Button(role: .destructive) {
            onDelete(item)
        } label: {
            Label("删除", systemImage: "trash")
        }
    }
}
