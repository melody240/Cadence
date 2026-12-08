import SwiftUI
import Charts
import MapKit
import UIKit

struct HealthView: View {
    @Environment(Store.self) private var store
    @Environment(HealthStore.self) private var healthStore
    @Environment(\.cadenceLaunchPhase) private var launchPhase
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @State private var activeModule: HealthModule = .running
    @State private var visitedModules: Set<HealthModule> = [.running]
    @State private var runningEntrance = 1
    @State private var sleepEntrance = 0
    @State private var stressEntrance = 0
    @State private var showPermissionSheet = false

    private var activeIndex: Int {
        HealthModule.allCases.firstIndex(of: activeModule) ?? 0
    }

    private var isHealthTabVisible: Bool {
        store.state.rootTab == .health && launchPhase == .live
    }

    var body: some View {
        ZStack {
            if visitedModules.contains(.running) {
                RunningStudioTabView(
                    isActive: isHealthTabVisible && activeModule == .running,
                    entranceToken: runningEntrance,
                    onOpenPermissions: { showPermissionSheet = true }
                )
                .studioWarmLayer(
                    isActive: activeModule == .running,
                    index: 0,
                    activeIndex: activeIndex,
                    reduced: reduceMotion
                )
            }

            if visitedModules.contains(.sleep) {
                SleepStudioTabView(
                    isActive: isHealthTabVisible && activeModule == .sleep,
                    entranceToken: sleepEntrance,
                    onOpenPermissions: { showPermissionSheet = true }
                )
                .studioWarmLayer(
                    isActive: activeModule == .sleep,
                    index: 1,
                    activeIndex: activeIndex,
                    reduced: reduceMotion
                )
            }

            if visitedModules.contains(.stress) {
                StressWatchStudioTabView(
                    isActive: isHealthTabVisible && activeModule == .stress,
                    entranceToken: stressEntrance,
                    onOpenPermissions: { showPermissionSheet = true }
                )
                .studioWarmLayer(
                    isActive: activeModule == .stress,
                    index: 2,
                    activeIndex: activeIndex,
                    reduced: reduceMotion
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(CadenceStudioPalette.canvas.ignoresSafeArea())
        .safeAreaInset(edge: .top, spacing: 0) {
            CadenceStudioTopSwitcher(
                options: HealthModule.allCases,
                selection: $activeModule,
                title: \.title,
                systemImage: { module in
                    switch module {
                    case .running: "figure.run"
                    case .sleep: "moon.stars.fill"
                    case .stress: "waveform.path.ecg"
                    }
                },
                identifierPrefix: "health.entry"
            )
        }
        .navigationTitle("健康")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    store.playHaptic(.press)
                    showPermissionSheet = true
                } label: {
                    CadenceMorphIcon(.shield, size: 17, strokeWidth: 1.75, spring: .snappy)
                        .foregroundStyle(CadenceStudioPalette.ink)
                }
                .accessibilityLabel("健康权限")
            }
        }
        .onChange(of: activeModule) { _, next in
            visitedModules.insert(next)
            bumpEntrance(for: next)
            Task { await healthStore.loadModule(next, requestIfNeeded: false) }
        }
        .onChange(of: store.healthTabResetToken) { _, _ in
            showPermissionSheet = false
            if activeModule != .running {
                activeModule = .running
            } else {
                visitedModules.insert(.running)
                bumpEntrance(for: .running)
                Task { await healthStore.loadModule(.running, requestIfNeeded: false) }
            }
        }
        .onChange(of: store.state.rootTab) { _, tab in
            if tab != .health {
                showPermissionSheet = false
            }
        }
        .onChange(of: launchPhase) { oldPhase, newPhase in
            if oldPhase != .live && newPhase == .live && store.state.rootTab == .health {
                bumpEntrance(for: activeModule)
            }
        }
        .task {
            await healthStore.loadModule(activeModule, requestIfNeeded: false)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && store.state.rootTab == .health {
                Task { await healthStore.loadModule(activeModule, requestIfNeeded: false, forceRefresh: true) }
            }
        }
        .sheet(isPresented: $showPermissionSheet) {
            HealthPermissionSheet(module: activeModule)
                .tint(CadenceStudioPalette.violetAdaptive)
        }
    }

    private func bumpEntrance(for module: HealthModule) {
        switch module {
        case .running: runningEntrance &+= 1
        case .sleep: sleepEntrance &+= 1
        case .stress: stressEntrance &+= 1
        }
    }
}

// MARK: - 1. 跑步 (Sculpted Monochrome Dot-Matrix Ring + Squeeze Expand + Camera Dial Curve + Global Tiles)

/// Native Apple Health / Stocks gesture overlay:
/// - Vertical scrolling always belongs 100% to the parent `ScrollView`.
/// - Instant tap fires immediately (`onTap`).
/// - Short 0.18s hold activates smooth continuous finger scrubbing (`onScrubBegin` / `onScrubMove` / `onScrubEnd`).
private struct StudioTapOrHoldScrubOverlay: UIViewRepresentable {
    let onTap: (CGPoint) -> Void
    let onScrubBegin: (CGPoint) -> Void
    let onScrubMove: (CGPoint) -> Void
    let onScrubEnd: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onTap: onTap, onScrubBegin: onScrubBegin, onScrubMove: onScrubMove, onScrubEnd: onScrubEnd)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = context.coordinator

        let hold = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleHold(_:)))
        hold.minimumPressDuration = 0.18
        hold.allowableMovement = 14
        hold.cancelsTouchesInView = true
        hold.delegate = context.coordinator

        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(hold)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onTap = onTap
        context.coordinator.onScrubBegin = onScrubBegin
        context.coordinator.onScrubMove = onScrubMove
        context.coordinator.onScrubEnd = onScrubEnd
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onTap: (CGPoint) -> Void
        var onScrubBegin: (CGPoint) -> Void
        var onScrubMove: (CGPoint) -> Void
        var onScrubEnd: () -> Void

        init(
            onTap: @escaping (CGPoint) -> Void,
            onScrubBegin: @escaping (CGPoint) -> Void,
            onScrubMove: @escaping (CGPoint) -> Void,
            onScrubEnd: @escaping () -> Void
        ) {
            self.onTap = onTap
            self.onScrubBegin = onScrubBegin
            self.onScrubMove = onScrubMove
            self.onScrubEnd = onScrubEnd
        }

        @objc func handleTap(_ gr: UITapGestureRecognizer) {
            guard gr.state == .ended, let v = gr.view else { return }
            onTap(gr.location(in: v))
        }

        @objc func handleHold(_ gr: UILongPressGestureRecognizer) {
            guard let v = gr.view else { return }
            let pt = gr.location(in: v)
            switch gr.state {
            case .began:
                onScrubBegin(pt)
            case .changed:
                onScrubMove(pt)
            case .ended, .cancelled, .failed:
                onScrubEnd()
            default:
                break
            }
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // Allow tap to coexist cleanly; long-press takes exclusive control ONLY after 0.18s fires.
            if gestureRecognizer is UITapGestureRecognizer {
                return false
            }
            return false
        }
    }
}

/// Scroll-safe horizontal pan + tap recognizer for Apple Camera-style horizontal mode dials.
/// Rejects vertical drags immediately so parent `ScrollView` never catches or stutters.
private struct StudioHorizontalDialPanOverlay: UIViewRepresentable {
    let onTap: (CGPoint) -> Void
    let onPanChanged: (CGFloat) -> Void
    let onPanEnded: (CGFloat, CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onTap: onTap, onPanChanged: onPanChanged, onPanEnded: onPanEnded)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.delegate = context.coordinator
        pan.maximumNumberOfTouches = 1

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.require(toFail: pan)

        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onTap = onTap
        context.coordinator.onPanChanged = onPanChanged
        context.coordinator.onPanEnded = onPanEnded
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onTap: (CGPoint) -> Void
        var onPanChanged: (CGFloat) -> Void
        var onPanEnded: (CGFloat, CGFloat) -> Void

        init(
            onTap: @escaping (CGPoint) -> Void,
            onPanChanged: @escaping (CGFloat) -> Void,
            onPanEnded: @escaping (CGFloat, CGFloat) -> Void
        ) {
            self.onTap = onTap
            self.onPanChanged = onPanChanged
            self.onPanEnded = onPanEnded
        }

        @objc func handleTap(_ gr: UITapGestureRecognizer) {
            guard gr.state == .ended, let v = gr.view else { return }
            onTap(gr.location(in: v))
        }

        @objc func handlePan(_ gr: UIPanGestureRecognizer) {
            guard let v = gr.view else { return }
            let tx = gr.translation(in: v).x
            let vx = gr.velocity(in: v).x
            switch gr.state {
            case .began, .changed:
                onPanChanged(tx)
            case .ended, .cancelled, .failed:
                onPanEnded(tx, vx)
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let v = pan.view else { return true }
            let vel = pan.velocity(in: v)
            return abs(vel.x) > abs(vel.y) * 1.15
        }
    }
}

/// Apple Camera-style centered magnetic horizontal dial with edge fade, center accent indicator dot,
/// tick haptics on crossing, horizontal drag momentum, and tap-to-center support.
private struct AppleCameraModeDial<Item: Identifiable & Equatable>: View {
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let items: [Item]
    @Binding var selection: Item
    let label: (Item) -> String
    let accent: Color
    var itemWidth: CGFloat = 68
    let onTick: () -> Void

    @State private var dragTranslation: CGFloat = 0
    @State private var lastTickIndex: Int?

    private var selectedIndex: Int {
        items.firstIndex(of: selection) ?? 0
    }

    private func continuousIndex() -> CGFloat {
        let raw = CGFloat(selectedIndex) - dragTranslation / max(1, itemWidth)
        let maxIdx = CGFloat(max(0, items.count - 1))
        if raw < 0 {
            return raw * 0.28
        } else if raw > maxIdx {
            return maxIdx + (raw - maxIdx) * 0.28
        }
        return raw
    }

    var body: some View {
        let curIndex = continuousIndex()

        GeometryReader { geo in
            let midX = geo.size.width * 0.5

            ZStack {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    let delta = CGFloat(idx) - curIndex
                    let dist = abs(delta)
                    let isCenter = dist < 0.45
                    let opacity = max(0.0, 1.0 - Double(dist) * 0.32)
                    let scale = max(0.86, 1.06 - dist * 0.085)

                    Text(label(item))
                        .font(.system(size: 13.5, weight: isCenter ? .bold : .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(isCenter ? accent : CadenceStudioPalette.secondaryInk)
                        .scaleEffect(scale)
                        .opacity(opacity)
                        .frame(width: itemWidth, height: 28)
                        .position(x: midX + delta * itemWidth, y: 15)
                        .allowsHitTesting(false)
                }

                // Signature Apple Camera center indicator dot
                Circle()
                    .fill(accent)
                    .frame(width: 4.5, height: 4.5)
                    .position(x: midX, y: 31.5)
                    .allowsHitTesting(false)
            }
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .black, location: 0.16),
                        .init(color: .black, location: 0.84),
                        .init(color: .clear, location: 1.0),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
            .overlay {
                StudioHorizontalDialPanOverlay(
                    onTap: { pt in
                        let offsetFromCenter = pt.x - midX
                        let deltaSteps = Int(round(offsetFromCenter / max(1, itemWidth)))
                        let target = min(max(0, selectedIndex + deltaSteps), max(0, items.count - 1))
                        guard target != selectedIndex else { return }
                        onTick()
                        CadenceMotion.run(.spring(response: 0.30, dampingFraction: 0.80), reduced: reduceMotion) {
                            selection = items[target]
                            dragTranslation = 0
                        }
                    },
                    onPanChanged: { tx in
                        dragTranslation = tx
                        let nearest = min(max(0, Int(round(CGFloat(selectedIndex) - tx / max(1, itemWidth)))), max(0, items.count - 1))
                        if lastTickIndex == nil {
                            lastTickIndex = selectedIndex
                        }
                        if nearest != lastTickIndex {
                            lastTickIndex = nearest
                            onTick()
                        }
                    },
                    onPanEnded: { tx, vx in
                        let projectedTx = tx + vx * 0.11
                        let target = min(max(0, Int(round(CGFloat(selectedIndex) - projectedTx / max(1, itemWidth)))), max(0, items.count - 1))
                        let changed = target != selectedIndex
                        lastTickIndex = nil
                        if changed {
                            onTick()
                        }
                        CadenceMotion.run(.spring(response: 0.30, dampingFraction: 0.80), reduced: reduceMotion) {
                            selection = items[target]
                            dragTranslation = 0
                        }
                    }
                )
            }
        }
        .frame(height: 36)
    }
}

/// Unified Cadence global minimalist metric tile:
/// - Top-left: subtle tinted icon/dot
/// - Top-right: bold prominent value + unit
/// - Bottom-left: enlarged, confident metric title ("步频", "步幅", "深睡", "心率"...)
/// - Bottom-right: optional ultra-clean sparkline or compact badge (zero micro-text clutter)
private struct CadenceGlobalMetricTile<TrailingVisual: View>: View {
    let title: String
    let value: String
    let unit: String
    let accent: Color
    let systemImage: String?
    let numericTrigger: Int
    let reducedMotion: Bool
    @ViewBuilder let trailingVisual: () -> TrailingVisual

    init(
        title: String,
        value: String,
        unit: String = "",
        accent: Color,
        systemImage: String? = nil,
        numericTrigger: Int = 0,
        reducedMotion: Bool = false,
        @ViewBuilder trailingVisual: @escaping () -> TrailingVisual = { EmptyView() }
    ) {
        self.title = title
        self.value = value
        self.unit = unit
        self.accent = accent
        self.systemImage = systemImage
        self.numericTrigger = numericTrigger
        self.reducedMotion = reducedMotion
        self.trailingVisual = trailingVisual
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(accent)
                } else {
                    Circle()
                        .fill(accent)
                        .frame(width: 8, height: 8)
                }

                Spacer(minLength: 4)

                HStack(alignment: .firstTextBaseline, spacing: 2.5) {
                    Text(value)
                        .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(value == "—" ? CadenceStudioPalette.secondaryInk : CadenceStudioPalette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .contentTransition(.numericText())
                        .studioNumericBlur(trigger: numericTrigger, reduced: reducedMotion)

                    if !unit.isEmpty {
                        Text(unit)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.84))
                            .lineLimit(1)
                    }
                }
            }

            HStack(alignment: .bottom, spacing: 8) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(CadenceStudioPalette.ink.opacity(0.84))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Spacer(minLength: 4)

                trailingVisual()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
    }
}

private struct RunningStudioTabView: View {
    @Environment(Store.self) private var store
    @Environment(HealthStore.self) private var healthStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let isActive: Bool
    let entranceToken: Int
    let onOpenPermissions: () -> Void

    @State private var displayedMonthStart: Date = MonthlyRunningHeatmap.startOfMonth(for: Date())
    /// `nil` means Monthly Overview; non-nil previews that day; second tap sets `isRingExpanded = true`.
    @State private var selectedDay: Int? = nil
    @State private var isRingExpanded = false
    @State private var monthForward = true
    @State private var localRingPulse = 0
    @State private var prevMonthImpulse = 0
    @State private var nextMonthImpulse = 0

    // Middle smooth curve + Apple Health biomechanics controls
    @State private var selectedMetric: RunningTrendMetric = .distance
    @State private var selectedRange: RunningTrendRange = .days30
    @State private var curveAnimToken = 0

    // Single workout detail sheet & biomechanics metric detail sheet
    @State private var inspectedWorkout: RunningWorkoutRecord?
    @State private var inspectedRunningMetric: RunningMetricCardData?

    private var loadedWorkouts: [RunningWorkoutRecord] {
        if case let .loaded(list) = healthStore.runningState { return list }
        return []
    }

    private var isHealthReadable: Bool {
        if case .loaded = healthStore.runningState { return true }
        return false
    }

    private var isCurrentMonthDisplayed: Bool {
        Calendar.current.isDate(displayedMonthStart, equalTo: Date(), toGranularity: .month)
    }

    private var monthSummary: MonthlyRunningSummary {
        MonthlyRunningHeatmap.summarizeMonth(
            monthAnchor: displayedMonthStart,
            workouts: loadedWorkouts,
            checkIns: []
        )
    }

    private var monthWorkouts: [RunningWorkoutRecord] {
        let cal = Calendar.current
        return loadedWorkouts.filter {
            cal.isDate($0.startDate, equalTo: displayedMonthStart, toGranularity: .month)
        }
    }

    private var analytics: RunningAnalyticsSummary {
        RunningAnalyticsEngine.analyze(
            allWorkouts: loadedWorkouts,
            metric: selectedMetric,
            range: selectedRange
        )
    }

    private func firstWorkout(onDay day: Int) -> RunningWorkoutRecord? {
        let cal = Calendar.current
        return monthWorkouts.first { cal.component(.day, from: $0.startDate) == day }
    }

    private func resetTemporaryState(scrollProxy: ScrollViewProxy) {
        displayedMonthStart = MonthlyRunningHeatmap.startOfMonth(for: Date())
        selectedDay = nil
        isRingExpanded = false
        selectedMetric = .distance
        selectedRange = .days30
        inspectedWorkout = nil
        inspectedRunningMetric = nil
        curveAnimToken &+= 1
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) {
            scrollProxy.scrollTo("running.scroll.top", anchor: .top)
        }
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    Color.clear
                        .frame(height: 0)
                        .id("running.scroll.top")

                    VStack(alignment: .leading, spacing: 16) {
                        monthlyDotMatrixCard
                            .zIndex(0)

                        if isHealthReadable {
                            RunningSmoothTrendCard(
                                analytics: analytics,
                                selectedMetric: $selectedMetric,
                                selectedRange: $selectedRange,
                                needsExpandedAuth: healthStore.runningNeedsExpandedAuthorization,
                                isActive: isActive,
                                animationToken: entranceToken &+ curveAnimToken,
                                onAuthorizeExpanded: {
                                    store.playHaptic(.submit)
                                    Task {
                                        await healthStore.authorizeExpandedRunningMetrics()
                                        curveAnimToken &+= 1
                                    }
                                },
                                onInspectWorkoutID: { wid in
                                    if let match = loadedWorkouts.first(where: { $0.id == wid }) {
                                        store.playHaptic(.selection)
                                        inspectedWorkout = match
                                    }
                                }
                            )
                            .studioScrollReveal(reduced: reduceMotion)

                            runningBiomechanicsSection
                                .studioScrollReveal(reduced: reduceMotion)
                        }

                        runningWorkoutsOrEmptySection
                            .zIndex(1)

                        StudioHealthFAQSection(
                            title: "常见问题",
                            items: StudioHealthEditorial.runningFAQs,
                            accent: CadenceStudioPalette.violetAdaptive,
                            resetToken: entranceToken,
                            onToggleHaptic: { store.playHaptic(.selection) }
                        )
                        .studioScrollReveal(reduced: reduceMotion)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 92)
                }
            }
            .onChange(of: entranceToken) { _, _ in
                resetTemporaryState(scrollProxy: scrollProxy)
            }
            .onChange(of: isActive) { _, active in
                guard active else { return }
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    scrollProxy.scrollTo("running.scroll.top", anchor: .top)
                }
            }
            .refreshable {
                await healthStore.loadModule(.running, requestIfNeeded: false, forceRefresh: true)
                localRingPulse &+= 1
                curveAnimToken &+= 1
            }
            .sheet(item: $inspectedWorkout) { workout in
                RunningWorkoutDetailSheet(workout: workout)
            }
            .sheet(item: $inspectedRunningMetric) { card in
                RunningMetricDetailSheet(
                    card: card,
                    workouts: loadedWorkouts,
                    onHaptic: { store.playHaptic(.selection) }
                )
                .tint(CadenceStudioPalette.violetAdaptive)
            }
        }
    }

    // MARK: Top Hero Stage — Unboxed Open-Canvas Radial Dot-Matrix Chart + Diffused Blurred Aura

    private var monthlyDotMatrixCard: some View {
        let dark = colorScheme == .dark
        let summary = monthSummary

        return VStack(alignment: .leading, spacing: 6) {
            // Clean Floating Month Switcher directly on the main canvas
            HStack(spacing: 8) {
                Button {
                    prevMonthImpulse &+= 1
                    switchMonth(by: -1)
                } label: {
                    CadenceImpulseMorphIcon(
                        rest: .chevronLeft,
                        active: .chevronLeftNudge,
                        trigger: prevMonthImpulse,
                        size: 13,
                        strokeWidth: 2.1,
                        spring: .snappy
                    )
                    .foregroundStyle(CadenceStudioPalette.ink)
                    .frame(width: 34, height: 34)
                    .background(CadenceStudioPalette.stageWell, in: Circle())
                    .overlay {
                        Circle().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                    }
                }
                .buttonStyle(CadencePressStyle(scale: 0.92))
                .accessibilityLabel("上个月")
                .accessibilityIdentifier("health.running.prevMonth")

                Spacer(minLength: 4)

                HStack(spacing: 6) {
                    Text(String(format: "%d年%d月", summary.year, summary.month))
                        .font(.headline.monospacedDigit().weight(.bold))
                        .foregroundStyle(CadenceStudioPalette.ink)
                    if !isCurrentMonthDisplayed {
                        Button("本月") {
                            jumpToCurrentMonth()
                        }
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(CadenceStudioPalette.electricViolet, in: Capsule())
                        .buttonStyle(CadencePressStyle(scale: 0.94))
                    }
                }

                Spacer(minLength: 4)

                Button {
                    nextMonthImpulse &+= 1
                    switchMonth(by: 1)
                } label: {
                    CadenceImpulseMorphIcon(
                        rest: .chevronRight,
                        active: .chevronRightNudge,
                        trigger: nextMonthImpulse,
                        size: 13,
                        strokeWidth: 2.1,
                        spring: .snappy
                    )
                    .foregroundStyle(isCurrentMonthDisplayed ? CadenceStudioPalette.secondaryInk.opacity(0.32) : CadenceStudioPalette.ink)
                    .frame(width: 34, height: 34)
                    .background(CadenceStudioPalette.stageWell, in: Circle())
                    .overlay {
                        Circle().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                    }
                }
                .buttonStyle(CadencePressStyle(scale: 0.92))
                .disabled(isCurrentMonthDisplayed)
                .accessibilityLabel("下个月")
                .accessibilityIdentifier("health.running.nextMonth")
            }

            // Full-Bleed Unboxed Living Polar Dot-Matrix Field (Persistent across months — zero hard cuts!)
            RunningDotMatrixRing(
                summary: summary,
                selectedDay: selectedDay,
                isExpanded: isRingExpanded,
                monthForward: monthForward,
                healthReadable: isHealthReadable,
                dark: dark,
                isActive: isActive,
                animationToken: entranceToken &+ localRingPulse,
                onTapDay: { day in
                    if selectedDay == day {
                        store.playHaptic(isRingExpanded ? .selection : .press)
                        CadenceMotion.run(.spring(response: 0.52, dampingFraction: 0.76), reduced: reduceMotion) {
                            isRingExpanded.toggle()
                        }
                    } else {
                        store.playHaptic(.selection)
                        CadenceMotion.run(.spring(response: 0.44, dampingFraction: 0.78), reduced: reduceMotion) {
                            selectedDay = day
                        }
                    }
                },
                onScrubDay: { day in
                    guard day != selectedDay else { return }
                    store.playHaptic(.selection)
                    CadenceMotion.run(.spring(response: 0.30, dampingFraction: 0.82), reduced: reduceMotion) {
                        selectedDay = day
                        isRingExpanded = false
                    }
                },
                onTapCenter: {
                    if selectedDay != nil {
                        store.playHaptic(isRingExpanded ? .selection : .press)
                        CadenceMotion.run(.spring(response: 0.52, dampingFraction: 0.76), reduced: reduceMotion) {
                            if isRingExpanded {
                                isRingExpanded = false
                                selectedDay = nil
                            } else {
                                isRingExpanded = true
                            }
                        }
                    }
                },
                onInspectDayWorkout: { day in
                    if let workout = firstWorkout(onDay: day) {
                        store.playHaptic(.selection)
                        inspectedWorkout = workout
                    }
                },
                onScrubBeginHaptic: {
                    store.playHaptic(.press)
                }
            )
            .frame(maxWidth: .infinity)
            .frame(height: 350)
        }
        .padding(.bottom, 4)
    }

    // MARK: Lower Section — Global Minimalist Biomechanics Modules

    @ViewBuilder
    private var runningBiomechanicsSection: some View {
        let cards = analytics.biomechanicsCards
        if !cards.isEmpty || healthStore.runningNeedsExpandedAuthorization {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("跑步数据")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(CadenceStudioPalette.ink)

                    Spacer()

                    if healthStore.runningNeedsExpandedAuthorization {
                        Button {
                            store.playHaptic(.submit)
                            Task {
                                await healthStore.authorizeExpandedRunningMetrics()
                                curveAnimToken &+= 1
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "heart.text.square.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("补全权限")
                                    .font(.caption.weight(.bold))
                            }
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(CadenceStudioPalette.electricViolet, in: Capsule())
                        }
                        .buttonStyle(CadencePressStyle(scale: 0.95))
                    }
                }
                .padding(.horizontal, 2)

                if !cards.isEmpty {
                    let columns = [
                        GridItem(.flexible(), spacing: 12),
                        GridItem(.flexible(), spacing: 12),
                    ]
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(cards) { card in
                            Button {
                                store.playHaptic(.selection)
                                inspectedRunningMetric = card
                            } label: {
                                RunningSquareChartTile(
                                    card: card,
                                    dark: colorScheme == .dark
                                )
                            }
                            .buttonStyle(CadencePressStyle(scale: 0.96))
                        }
                    }
                } else if healthStore.runningNeedsExpandedAuthorization {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(CadenceStudioPalette.violetAdaptive.opacity(colorScheme == .dark ? 0.18 : 0.10))
                                .frame(width: 40, height: 40)
                            Image(systemName: "figure.run.circle.fill")
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                        }

                        Text("授权读取步频、步幅与心率")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(CadenceStudioPalette.ink)

                        Spacer(minLength: 4)
                    }
                    .padding(14)
                    .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                    }
                    .onTapGesture {
                        store.playHaptic(.submit)
                        Task {
                            await healthStore.authorizeExpandedRunningMetrics()
                            curveAnimToken &+= 1
                        }
                    }
                }
            }
        }
    }

    // MARK: Bottom Section — Monthly Running Records List

    @ViewBuilder
    private var runningWorkoutsOrEmptySection: some View {
        switch healthStore.runningState {
        case .idle, .loading:
            StudioLoadingStrip(title: "读取中")
        case .needsAuthorization:
            StudioHealthAuthorizeCard(module: .running) {
                Task { await healthStore.authorizeAndLoad(.running) }
            }
            .studioScrollReveal(reduced: reduceMotion)
        case .unsupported:
            StudioHealthEmptyCard(
                title: "不支持 Apple 健康",
                showPermissionCheck: false,
                onCheckPermission: {}
            )
            .studioScrollReveal(reduced: reduceMotion)
        case .failed:
            StudioHealthEmptyCard(
                title: "读取失败",
                showPermissionCheck: true,
                onCheckPermission: onOpenPermissions,
                onRetry: { Task { await healthStore.loadModule(.running, requestIfNeeded: false, forceRefresh: true) } }
            )
            .studioScrollReveal(reduced: reduceMotion)
        case let .loaded(allWorkouts):
            if allWorkouts.isEmpty {
                StudioHealthEmptyCard(
                    title: "暂无跑步记录",
                    showPermissionCheck: true,
                    onCheckPermission: onOpenPermissions,
                    onRetry: { Task { await healthStore.loadModule(.running, requestIfNeeded: false, forceRefresh: true) } }
                )
                .studioScrollReveal(reduced: reduceMotion)
            } else if monthWorkouts.isEmpty {
                HStack {
                    Text("\(monthSummary.month)月暂无记录")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    Spacer()
                }
                .padding(16)
                .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                }
                .studioScrollReveal(reduced: reduceMotion)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(monthSummary.month)月记录")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(CadenceStudioPalette.ink)
                        .padding(.horizontal, 2)

                    VStack(spacing: 0) {
                        ForEach(Array(monthWorkouts.prefix(25).enumerated()), id: \.element.id) { idx, workout in
                            let wDay = Calendar.current.component(.day, from: workout.startDate)
                            let isSel = selectedDay == wDay

                            HStack(spacing: 10) {
                                Button {
                                    store.playHaptic(.selection)
                                    CadenceMotion.run(.spring(response: 0.44, dampingFraction: 0.76), reduced: reduceMotion) {
                                        if selectedDay == wDay {
                                            isRingExpanded.toggle()
                                        } else {
                                            selectedDay = wDay
                                            isRingExpanded = false
                                        }
                                    }
                                } label: {
                                    ZStack {
                                        Circle()
                                            .fill(CadenceStudioPalette.violetAdaptive.opacity(isSel ? (colorScheme == .dark ? 0.24 : 0.16) : (colorScheme == .dark ? 0.12 : 0.08)))
                                            .frame(width: 30, height: 30)
                                        Circle()
                                            .fill(isSel ? CadenceStudioPalette.violetAdaptive : CadenceStudioPalette.violetAdaptive.opacity(0.65))
                                            .frame(width: 8.5, height: 8.5)
                                    }
                                }
                                .buttonStyle(CadencePressStyle(scale: 0.90))
                                .accessibilityLabel("在顶部圆环高亮此日")

                                Button {
                                    store.playHaptic(.selection)
                                    inspectedWorkout = workout
                                } label: {
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(StudioDateFormatters.monthDayTime.string(from: workout.startDate))
                                                .font(.subheadline.monospacedDigit().weight(.bold))
                                                .foregroundStyle(CadenceStudioPalette.ink)

                                            HStack(spacing: 6) {
                                                Text("\(workout.formattedDuration) · \(workout.formattedPace)")
                                                    .font(.caption.monospacedDigit())
                                                    .foregroundStyle(CadenceStudioPalette.secondaryInk)

                                                if let hr = workout.averageHeartRate, hr > 0 {
                                                    Text("· \(Int(hr.rounded())) bpm")
                                                        .font(.caption.monospacedDigit().weight(.medium))
                                                        .foregroundStyle(CadenceStudioPalette.coralOverload)
                                                }
                                            }
                                        }

                                        Spacer(minLength: 4)

                                        HStack(spacing: 6) {
                                            Text(workout.formattedDistanceShort)
                                                .font(.system(.headline, design: .rounded).monospacedDigit().weight(.bold))
                                                .foregroundStyle(isSel ? CadenceStudioPalette.violetAdaptive : CadenceStudioPalette.ink)
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.45))
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 12)
                            .background(isSel ? CadenceStudioPalette.violetAdaptive.opacity(colorScheme == .dark ? 0.10 : 0.05) : Color.clear)

                            if idx < min(monthWorkouts.count, 25) - 1 {
                                Rectangle()
                                    .fill(CadenceStudioPalette.hairline)
                                    .frame(height: 0.75)
                                    .padding(.leading, 52)
                            }
                        }
                    }
                    .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                    }
                    .studioScrollReveal(reduced: reduceMotion)
                }
            }
        }
    }

    private func switchMonth(by delta: Int) {
        let nextMonth = MonthlyRunningHeatmap.shiftMonth(displayedMonthStart, by: delta)
        if delta > 0 && nextMonth > MonthlyRunningHeatmap.startOfMonth(for: Date()) { return }
        monthForward = delta > 0
        store.playHaptic(.selection)
        CadenceMotion.run(StudioTransitions.moduleSwitch, reduced: reduceMotion) {
            displayedMonthStart = nextMonth
            selectedDay = nil
            isRingExpanded = false
        }
        localRingPulse &+= 1
    }

    private func jumpToCurrentMonth() {
        monthForward = true
        store.playHaptic(.locate)
        CadenceMotion.run(StudioTransitions.moduleSwitch, reduced: reduceMotion) {
            displayedMonthStart = MonthlyRunningHeatmap.startOfMonth(for: Date())
            selectedDay = nil
            isRingExpanded = false
        }
        localRingPulse &+= 1
    }
}

/// 120Hz Coupled Spring Particle Engine for the 31 × 5 Polar Dot-Matrix Field:
/// - Every single dot (155 particles) has independent polar angle, radius, scale, data-lit intensity, and color-focus springs.
/// - Switching between days sends a continuous magnetic focus wave along the shortest arc so every intermediate column
///   sympathetically swells, parts, and shimmers — zero boolean hard cuts!
/// - Taps, scrubs, and expand/collapse emit bidirectional circumferential + radial shockwaves across all 155 dots.
/// - Inner-to-outer tier stiffness gradient produces organic whip/follow-through during rotation and iris expansion.
/// - Remembers last anchor column during collapse so un-rotating & un-squeezing glides smoothly all the way home.
private final class PolarDotFieldSimulation {
    struct DotParticle {
        var theta: Double = -(.pi * 0.5)
        var vTheta: Double = 0
        var rNorm: Double = 0.5
        var vRNorm: Double = 0
        var scale: Double = 1.0
        var vScale: Double = 0
        var lit: Double = 0.0
        var vLit: Double = 0
        var focusMix: Double = 0.0
        var vFocusMix: Double = 0
        var alpha: Double = 1.0
        var vAlpha: Double = 0
    }

    struct Shockwave {
        let originCursor: Double
        let startTime: TimeInterval
        let amplitude: Double
        let speedColsPerSec: Double
    }

    static let maxCols = 31
    static let tiers = 5
    private static let magnifiedCorridorRadians: Double = 54.0 * .pi / 180.0

    var particles: [DotParticle] = Array(repeating: DotParticle(), count: maxCols * tiers)
    var ripples: [Shockwave] = []

    // Global continuous coupled field state
    private(set) var expand: Double = 0
    private var vExpand: Double = 0

    private(set) var focusPresence: Double = 0
    private var vFocusPresence: Double = 0

    /// 0-based continuous column cursor in `[0, activeTotalDays)`. Retained when `selectedDay` becomes `nil` so collapse never teleports!
    private(set) var focusCursor: Double = 0
    private var vFocusCursor: Double = 0

    private var initialized = false
    private var lastStepTime: TimeInterval = 0

    // Two-lap wave state (direction-aware for month transitions)
    private var waveStartTime: TimeInterval = -100
    private var waveForward: Bool = true
    private let lap1Duration: TimeInterval = 0.54
    private let lap2SweepDuration: TimeInterval = 0.52
    let totalWaveDuration: TimeInterval = 1.32

    @inline(__always)
    private static func springStep(
        value: inout Double,
        velocity: inout Double,
        target: Double,
        omega: Double,
        zeta: Double,
        dt: Double
    ) {
        let force = omega * omega * (target - value) - 2.0 * zeta * omega * velocity
        velocity += force * dt
        value += velocity * dt
    }

    @inline(__always)
    private static func springAngleStep(
        angle: inout Double,
        velocity: inout Double,
        target: Double,
        omega: Double,
        zeta: Double,
        dt: Double
    ) {
        let delta = atan2(sin(target - angle), cos(target - angle))
        let force = omega * omega * delta - 2.0 * zeta * omega * velocity
        velocity += force * dt
        angle += velocity * dt
    }

    @inline(__always)
    static func circularDelta(from a: Double, to b: Double, period: Double) -> Double {
        guard period > 0 else { return 0 }
        var d = (b - a).truncatingRemainder(dividingBy: period)
        if d > period * 0.5 { d -= period }
        if d < -period * 0.5 { d += period }
        return d
    }

    func resetClock() {
        lastStepTime = 0
    }

    var lastWaveStartTime: TimeInterval { waveStartTime }

    func triggerWave(at now: TimeInterval, forward: Bool) {
        waveStartTime = now
        waveForward = forward
    }

    func emitRipple(day: Int, totalDays: Int, at now: TimeInterval, amplitude: Double = 1.0, speed: Double = 30.0) {
        let cursor = Double(max(0, min(totalDays - 1, day - 1)))
        ripples.append(Shockwave(originCursor: cursor, startTime: now, amplitude: amplitude, speedColsPerSec: speed))
        if ripples.count > 5 {
            ripples.removeFirst(ripples.count - 5)
        }
    }

    func snapToTarget(summary: MonthlyRunningSummary, selectedDay: Int?, isExpanded: Bool) {
        let totalDays = max(1, summary.days.count)
        let n = Double(totalDays)
        expand = (isExpanded && selectedDay != nil) ? 1.0 : 0.0
        vExpand = 0
        if let sel = selectedDay {
            focusCursor = Double(max(0, min(totalDays - 1, sel - 1)))
            focusPresence = 1.0
        } else {
            focusPresence = 0.0
        }
        vFocusCursor = 0
        vFocusPresence = 0

        for col in 0..<Self.maxCols {
            let active = col < totalDays
            let clampedCol = min(col, totalDays - 1)
            let targetAngle = computeTargetAngle(col: clampedCol, totalDays: totalDays, cursor: focusCursor, presence: focusPresence, expandP: expand)
            let dayTargetLit = active ? Double(MonthlyRunningHeatmap.dotMatrixCount(for: summary.days[col], maxTiers: Self.tiers)) : 0
            let dAbs = abs(Self.circularDelta(from: focusCursor, to: Double(clampedCol), period: n))
            let bell = exp(-pow(dAbs / 0.72, 2.0)) * focusPresence

            for tier in 0..<Self.tiers {
                let idx = col * Self.tiers + tier
                let frac = Double(tier) / Double(Self.tiers - 1)
                let baseIn = 0.41 + 0.23 * expand
                let baseOut = 0.88 + 0.06 * expand
                let selIn = 0.41 + 0.16 * expand
                let selOut = 0.88 + 0.095 * expand
                let colIn = baseIn + (selIn - baseIn) * bell
                let colOut = baseOut + (selOut - baseOut) * bell

                particles[idx].theta = targetAngle
                particles[idx].vTheta = 0
                particles[idx].rNorm = colIn + frac * (colOut - colIn)
                particles[idx].vRNorm = 0
                particles[idx].scale = 1.0 + 0.18 * bell + 0.24 * bell * expand
                particles[idx].vScale = 0
                particles[idx].lit = min(1.0, max(0.0, dayTargetLit - Double(tier)))
                particles[idx].vLit = 0
                particles[idx].focusMix = bell
                particles[idx].vFocusMix = 0
                particles[idx].alpha = active ? 1.0 : 0.0
                particles[idx].vAlpha = 0
            }
        }
        initialized = true
    }

    private func waveTargetLevel(col: Int, totalDays: Int, realTarget: Double, elapsed: TimeInterval) -> Double {
        guard elapsed >= 0 && elapsed < totalWaveDuration else { return realTarget }
        let n = Double(max(1, totalDays))
        let orderedIdx = waveForward ? Double(col) : Double((totalDays - 1) - col)
        let tailSpan = n * 0.48

        // Continuous clockwise/counter-clockwise sweep head: 0 -> n (Lap 1), n -> 2n (Lap 2)
        let head: Double
        if elapsed < lap1Duration {
            head = (elapsed / lap1Duration) * n
        } else {
            let lap2U = (elapsed - lap1Duration) / lap2SweepDuration
            head = n + lap2U * n
        }

        // Lap 1 monotonic high-to-low comet tail (leading front = full 5 tiers, tapering smoothly 5 -> 4 -> 3 -> 2 -> 1 -> 0 behind)
        let b1 = head - orderedIdx
        let lap1Val: Double
        if b1 > 0 && b1 < tailSpan {
            let frontRamp = min(1.0, b1 / 0.45)
            let highToLow = pow(max(0.0, 1.0 - b1 / tailSpan), 1.45)
            lap1Val = frontRamp * highToLow * Double(Self.tiers)
        } else {
            lap1Val = 0
        }

        // Lap 2 sequential data reveal: strictly reveals real running data — empty days stay quiet
        let b2 = head - (orderedIdx + n)
        if b2 < 0 {
            return lap1Val
        } else if realTarget > 0 {
            return max(lap1Val, realTarget)
        } else {
            return lap1Val
        }
    }

    private func computeTargetAngle(
        col: Int,
        totalDays: Int,
        cursor: Double,
        presence: Double,
        expandP: Double
    ) -> Double {
        let n = Double(max(1, totalDays))
        let baseStep = (.pi * 2.0) / n
        let restAngle = -(.pi * 0.5) + (Double(col) + 0.5) * baseStep
        guard totalDays > 1, presence > 0.0005 else { return restAngle }

        // Continuous signed index offset in `[-n/2, +n/2]` relative to `cursor`
        let diff = Self.circularDelta(from: cursor, to: Double(col), period: n)
        let dAbs = abs(diff)
        let sign = diff >= 0 ? 1.0 : -1.0

        // 1) Preview-mode gentle magnetic parting: neighboring columns lean slightly away from the active column
        let previewPart = sign * 0.052 * exp(-dAbs / 1.9) * (1.0 - exp(-dAbs * 2.4)) * presence * max(0.0, 1.0 - expandP)

        // 2) Expanded fisheye rotation + neighbor squeeze
        let restCursorAngle = -(.pi * 0.5) + (cursor + 0.5) * baseStep
        let rotToTop = atan2(sin(-(.pi * 0.5) - restCursorAngle), cos(-(.pi * 0.5) - restCursorAngle))
        let effExpand = expandP * presence

        if effExpand <= 0.0005 {
            return restAngle + previewPart
        }

        let anchorTop = restCursorAngle + rotToTop * effExpand
        let restOffset = diff * baseStep
        let squeezedStep = (.pi * 2.0 - Self.magnifiedCorridorRadians) / max(1.0, n - 1.0)
        // Smooth continuous transition around `dAbs == 0` so crossing `cursor` mid-rotation never snaps!
        let corridorBlend = min(1.0, dAbs)
        let squeezedMag = corridorBlend * (Self.magnifiedCorridorRadians * 0.5 + max(0.0, dAbs - 0.5) * squeezedStep)
        let squeezedOffset = sign * squeezedMag

        return anchorTop + restOffset + (squeezedOffset - restOffset) * effExpand + previewPart
    }

    func advance(
        to now: TimeInterval,
        summary: MonthlyRunningSummary,
        selectedDay: Int?,
        isExpanded: Bool,
        reducedMotion: Bool
    ) {
        if reducedMotion || !initialized {
            snapToTarget(summary: summary, selectedDay: selectedDay, isExpanded: isExpanded)
            lastStepTime = now
            return
        }

        let rawDt = lastStepTime > 0 ? (now - lastStepTime) : (1.0 / 120.0)
        lastStepTime = now
        let dt = min(1.0 / 30.0, max(0.0005, rawDt))

        let totalDays = max(1, summary.days.count)
        let n = Double(totalDays)

        // Prune expired shockwaves
        ripples.removeAll { (now - $0.startTime) > 0.95 }

        // 1. Advance global continuous field springs
        let targetExpand = (isExpanded && selectedDay != nil) ? 1.0 : 0.0
        Self.springStep(value: &expand, velocity: &vExpand, target: targetExpand, omega: 13.5, zeta: 0.70, dt: dt)

        let targetPresence: Double = selectedDay != nil ? 1.0 : 0.0
        Self.springStep(value: &focusPresence, velocity: &vFocusPresence, target: targetPresence, omega: 15.5, zeta: 0.78, dt: dt)

        if let sel = selectedDay {
            let targetCursor = Double(max(0, min(totalDays - 1, sel - 1)))
            if focusPresence < 0.08 && abs(vFocusPresence) < 0.5 {
                // Coming fresh from Overview: snap cursor immediately to tapped day before presence rises
                focusCursor = targetCursor
                vFocusCursor = 0
            } else {
                // Travelling smoothly from Day A -> Day B along shortest circular arc!
                let delta = Self.circularDelta(from: focusCursor, to: targetCursor, period: n)
                let force = (16.2 * 16.2) * delta - 2.0 * 0.76 * 16.2 * vFocusCursor
                vFocusCursor += force * dt
                focusCursor = (focusCursor + vFocusCursor * dt).truncatingRemainder(dividingBy: n)
                if focusCursor < 0 { focusCursor += n }
            }
        }

        let clampedExpand = max(0.0, min(1.15, expand))
        let clampedPresence = max(0.0, min(1.0, focusPresence))
        let waveElapsed = now - waveStartTime
        let cursorSpeedBoost = min(1.0, abs(vFocusCursor) / 14.0)

        // 2. Advance all 155 coupled dot particles
        for col in 0..<Self.maxCols {
            let active = col < totalDays
            let clampedCol = min(col, totalDays - 1)
            let dSigned = Self.circularDelta(from: focusCursor, to: Double(clampedCol), period: n)
            let dAbs = abs(dSigned)

            // Continuous focus bell (lights up the active column AND gently brushes intermediate columns as focus travels!)
            let bellWidth = 0.68 + 0.55 * cursorSpeedBoost
            let focusBell = active ? (exp(-pow(dAbs / bellWidth, 2.0)) * clampedPresence) : 0.0
            let neighborSympathy = active ? (exp(-pow(dAbs / 2.2, 2.0)) * (1.0 - exp(-dAbs * 2.0)) * clampedPresence) : 0.0
            let squeezeProx = active ? (exp(-dAbs / 4.8) * (1.0 - focusBell) * clampedExpand * clampedPresence) : 0.0

            let targetTheta = computeTargetAngle(
                col: clampedCol,
                totalDays: totalDays,
                cursor: focusCursor,
                presence: clampedPresence,
                expandP: expand
            )

            let realDataTiers = active
                ? Double(MonthlyRunningHeatmap.dotMatrixCount(for: summary.days[col], maxTiers: Self.tiers))
                : 0.0
            let colTargetLevel = waveTargetLevel(col: clampedCol, totalDays: totalDays, realTarget: realDataTiers, elapsed: waveElapsed)

            let effEx = clampedExpand * clampedPresence
            let baseIn = 0.41 + 0.23 * effEx
            let baseOut = 0.88 + 0.06 * effEx
            let selIn = 0.40 + 0.16 * effEx
            let selOut = 0.90 + 0.075 * effEx
            let colIn = baseIn + (selIn - baseIn) * focusBell
            let colOut = baseOut + (selOut - baseOut) * focusBell + 0.014 * neighborSympathy * (1.0 - effEx)

            for tier in 0..<Self.tiers {
                let idx = col * Self.tiers + tier
                let frac = Double(tier) / Double(Self.tiers - 1)

                // Sum circumferential + radial shockwaves at this exact dot
                var rippleWave = 0.0
                for rw in ripples {
                    let rDist = abs(Self.circularDelta(from: rw.originCursor, to: Double(clampedCol), period: n))
                    let arrival = rDist / rw.speedColsPerSec + Double(tier) * 0.020
                    let tau = (now - rw.startTime) - arrival
                    if tau > 0 && tau < 0.42 {
                        let env = exp(-tau * 6.2) * exp(-rDist / 17.0)
                        rippleWave += sin((tau / 0.42) * .pi * 2.0) * env * rw.amplitude
                    }
                }

                let targetRNorm = colIn + frac * (colOut - colIn) + 0.020 * rippleWave
                let squeezeScale = 1.0 - 0.19 * effEx * (1.0 - focusBell) - 0.06 * squeezeProx
                let focusScale = 1.0 + 0.20 * focusBell + 0.24 * focusBell * effEx + 0.07 * neighborSympathy
                let targetScale = max(0.55, squeezeScale * focusScale + 0.28 * rippleWave)
                let targetLit = min(1.0, max(0.0, colTargetLevel - Double(tier)))
                let targetFocus = min(1.0, max(0.0, focusBell + max(0.0, rippleWave) * 0.32))
                let targetAlpha = active ? (1.0 - 0.20 * effEx * (1.0 - focusBell)) : 0.0

                // Per-tier stiffness gradient -> organic whip & radial cascade!
                let tierLag = Double(tier)
                let omegaTheta = 20.5 - tierLag * 1.45
                let zetaTheta = 0.76 - tierLag * 0.018
                let omegaR = 21.0 - tierLag * 1.25
                let omegaLit = 19.5 - tierLag * 1.4

                var particle = particles[idx]
                Self.springAngleStep(
                    angle: &particle.theta,
                    velocity: &particle.vTheta,
                    target: targetTheta,
                    omega: omegaTheta,
                    zeta: zetaTheta,
                    dt: dt
                )
                Self.springStep(
                    value: &particle.rNorm,
                    velocity: &particle.vRNorm,
                    target: targetRNorm,
                    omega: omegaR,
                    zeta: 0.72,
                    dt: dt
                )
                Self.springStep(
                    value: &particle.scale,
                    velocity: &particle.vScale,
                    target: targetScale,
                    omega: 22.0,
                    zeta: 0.66,
                    dt: dt
                )
                Self.springStep(
                    value: &particle.lit,
                    velocity: &particle.vLit,
                    target: targetLit,
                    omega: omegaLit,
                    zeta: 0.72,
                    dt: dt
                )
                Self.springStep(
                    value: &particle.focusMix,
                    velocity: &particle.vFocusMix,
                    target: targetFocus,
                    omega: 18.0,
                    zeta: 0.78,
                    dt: dt
                )
                Self.springStep(
                    value: &particle.alpha,
                    velocity: &particle.vAlpha,
                    target: targetAlpha,
                    omega: 16.0,
                    zeta: 0.82,
                    dt: dt
                )
                particles[idx] = particle
            }
        }
    }

    func isSettled(at now: TimeInterval, selectedDay: Int?, isExpanded: Bool, totalDays: Int) -> Bool {
        if (now - waveStartTime) < totalWaveDuration + 0.08 { return false }
        if !ripples.isEmpty { return false }
        let targetEx = (isExpanded && selectedDay != nil) ? 1.0 : 0.0
        if abs(expand - targetEx) > 0.002 || abs(vExpand) > 0.01 { return false }
        let targetPres = selectedDay != nil ? 1.0 : 0.0
        if abs(focusPresence - targetPres) > 0.002 || abs(vFocusPresence) > 0.01 { return false }
        if let sel = selectedDay {
            let tc = Double(max(0, min(totalDays - 1, sel - 1)))
            if abs(Self.circularDelta(from: focusCursor, to: tc, period: Double(max(1, totalDays)))) > 0.004 || abs(vFocusCursor) > 0.02 {
                return false
            }
        }
        var maxEnergy = 0.0
        for i in 0..<(totalDays * Self.tiers) {
            let p = particles[i]
            let e = abs(p.vTheta) + abs(p.vRNorm) * 2.0 + abs(p.vScale) + abs(p.vLit) + abs(p.vFocusMix)
            if e > maxEnergy { maxEnergy = e }
            if maxEnergy > 0.025 { return false }
        }
        return true
    }

    /// Hit-tests directly against the live physical column angles so taps mid-flight or while squeezed always match what the eye sees!
    func hitTestLiveDay(at pt: CGPoint, center: CGPoint, maxR: CGFloat, totalDays: Int) -> Int? {
        guard totalDays > 0 else { return nil }
        let dx = pt.x - center.x
        let dy = pt.y - center.y
        let dist = hypot(dx, dy)
        let effEx = max(0.0, min(1.0, expand * focusPresence))
        let minHitR = maxR * (0.33 + 0.22 * CGFloat(effEx))
        guard dist >= minHitR && dist <= maxR * 1.08 else { return nil }

        let tapAngle = Double(atan2(dy, dx))
        var bestDay: Int?
        var bestDiff = Double.greatestFiniteMagnitude
        for col in 0..<totalDays {
            // Mid-tier (tier 2) angle represents column centerline
            let colAngle = particles[col * Self.tiers + 2].theta
            let diff = abs(atan2(sin(tapAngle - colAngle), cos(tapAngle - colAngle)))
            if diff < bestDiff {
                bestDiff = diff
                bestDay = col + 1
            }
        }
        return bestDiff < 0.28 ? bestDay : nil
    }
}

/// Open-Stage Living Polar Dot-Matrix Data Chart:
/// - Unboxed full-bleed hero chart with a soft, breathing Gaussian-blurred ambient backdrop ("模糊背影")
/// - Driven by `PolarDotFieldSimulation` (155 coupled 120Hz spring particles — zero hard cuts on day, expand, or month transitions)
private struct RunningDotMatrixRing: View {
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    let summary: MonthlyRunningSummary
    let selectedDay: Int?
    let isExpanded: Bool
    let monthForward: Bool
    let healthReadable: Bool
    let dark: Bool
    let isActive: Bool
    let animationToken: Int
    let onTapDay: (Int) -> Void
    let onScrubDay: (Int) -> Void
    let onTapCenter: () -> Void
    let onInspectDayWorkout: (Int) -> Void
    let onScrubBeginHaptic: () -> Void

    @State private var sim = PolarDotFieldSimulation()
    @State private var isSimulating = false
    @State private var simWakeToken = 0

    private var currentItem: RunningDaySummary? {
        guard let selectedDay, selectedDay >= 1, selectedDay <= summary.days.count else { return nil }
        return summary.days[selectedDay - 1]
    }

    private var displayedKmValue: Double {
        if let item = currentItem {
            return item.distanceKm
        }
        return summary.totalDistanceKm
    }

    /// RGB components for smooth per-dot color blending (`tierColor -> Electric Cobalt`) without hard color cuts.
    private static func blendedDotColor(tier: Int, focusMix: Double, dark: Bool, opacity: Double) -> Color {
        let baseRGB: (Double, Double, Double) = {
            if dark {
                switch tier {
                case 0: return (45.0 / 255.0, 212.0 / 255.0, 154.0 / 255.0) // Mint
                case 1: return (45.0 / 255.0, 212.0 / 255.0, 191.0 / 255.0) // Teal
                case 2: return (92.0 / 255.0, 164.0 / 255.0, 255.0 / 255.0) // Sky
                case 3: return (110.0 / 255.0, 122.0 / 255.0, 248.0 / 255.0) // Indigo
                default: return (129.0 / 255.0, 140.0 / 255.0, 248.0 / 255.0) // Luminous Cobalt
                }
            } else {
                switch tier {
                case 0: return (24.0 / 255.0, 184.0 / 255.0, 126.0 / 255.0)
                case 1: return (20.0 / 255.0, 184.0 / 255.0, 166.0 / 255.0)
                case 2: return (47.0 / 255.0, 134.0 / 255.0, 246.0 / 255.0)
                case 3: return (79.0 / 255.0, 70.0 / 255.0, 229.0 / 255.0)
                default: return (67.0 / 255.0, 56.0 / 255.0, 202.0 / 255.0)
                }
            }
        }()
        let focusRGB: (Double, Double, Double) = dark
            ? (148.0 / 255.0, 158.0 / 255.0, 255.0 / 255.0)
            : (79.0 / 255.0, 70.0 / 255.0, 229.0 / 255.0)

        let m = min(1.0, max(0.0, focusMix))
        let r = baseRGB.0 + (focusRGB.0 - baseRGB.0) * m
        let g = baseRGB.1 + (focusRGB.1 - baseRGB.1) * m
        let b = baseRGB.2 + (focusRGB.2 - baseRGB.2) * m
        return Color(red: r, green: g, blue: b, opacity: min(1.0, max(0.0, opacity)))
    }

    private func ambientFocusUnitOffset(totalDays: Int) -> CGSize {
        if isExpanded {
            return CGSize(width: 0, height: -0.22)
        }
        if let sel = selectedDay {
            let angle = MonthlyRunningHeatmap.sectorAngles(day: sel, totalDays: totalDays).midRadians
            return CGSize(width: cos(angle) * 0.24, height: sin(angle) * 0.24)
        }
        var sumX = 0.0
        var sumY = 0.0
        var totalW = 0.0
        for d in summary.days where d.distanceMeters > 0 {
            let a = MonthlyRunningHeatmap.sectorAngles(day: d.day, totalDays: totalDays).midRadians
            sumX += cos(a) * d.distanceMeters
            sumY += sin(a) * d.distanceMeters
            totalW += d.distanceMeters
        }
        guard totalW > 0 else { return .zero }
        return CGSize(width: (sumX / totalW) * 0.18, height: (sumY / totalW) * 0.18)
    }

    var body: some View {
        let totalDays = summary.days.count
        let auraShift = ambientFocusUnitOffset(totalDays: totalDays)
        let auraAnimKey = "\(summary.year)-\(summary.month)-\(selectedDay ?? 0)-\(isExpanded)"

        TimelineView(.animation(minimumInterval: 1.0 / 120.0, paused: !isSimulating || !isActive || reduceMotion)) { context in
            let now = context.date.timeIntervalSinceReferenceDate

            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                let center = CGPoint(x: geo.size.width * 0.5, y: geo.size.height * 0.5)
                let maxR = side * 0.5
                let restInnerR = maxR * 0.41
                let expandedInnerR = maxR * 0.64
                let activeInnerR = isExpanded ? expandedInnerR : restInnerR
                let anchors = anchorDays(totalDays: totalDays)

                ZStack {
                    // 1. Breathing Diffused Aura Backdrop (Single-pass RadialGradient — zero offscreen Gaussian blur)
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    stops: [
                                        .init(color: CadenceStudioPalette.violetAdaptive.opacity(dark ? 0.25 : 0.15), location: 0.0),
                                        .init(color: CadenceStudioPalette.violetAdaptive.opacity(dark ? 0.13 : 0.08), location: 0.45),
                                        .init(color: CadenceStudioPalette.violetAdaptive.opacity(dark ? 0.04 : 0.025), location: 0.76),
                                        .init(color: .clear, location: 1.0),
                                    ],
                                    center: .center,
                                    startRadius: 0,
                                    endRadius: side * (isExpanded ? 0.50 : 0.44)
                                )
                            )
                            .frame(width: side * (isExpanded ? 1.00 : 0.88), height: side * (isExpanded ? 1.00 : 0.88))
                            .offset(x: auraShift.width * side, y: auraShift.height * side)

                        Circle()
                            .fill(
                                RadialGradient(
                                    stops: [
                                        .init(color: CadenceStudioPalette.mintCalm.opacity(dark ? 0.16 : 0.10), location: 0.0),
                                        .init(color: CadenceStudioPalette.mintCalm.opacity(dark ? 0.07 : 0.045), location: 0.50),
                                        .init(color: .clear, location: 1.0),
                                    ],
                                    center: .center,
                                    startRadius: 0,
                                    endRadius: side * 0.36
                                )
                            )
                            .frame(width: side * 0.72, height: side * 0.72)
                            .offset(x: -auraShift.width * side * 0.55, y: -auraShift.height * side * 0.55 + 10)
                    }
                    .animation(reduceMotion ? nil : .spring(response: 0.62, dampingFraction: 0.78), value: auraAnimKey)
                    .allowsHitTesting(false)

                    // 2. 120Hz Living 155-Particle Polar Dot-Matrix Canvas
                    Canvas { ctx, size in
                        sim.advance(
                            to: now,
                            summary: summary,
                            selectedDay: selectedDay,
                            isExpanded: isExpanded,
                            reducedMotion: reduceMotion
                        )

                        let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                        let labelR = maxR * 0.96
                        let effEx = max(0.0, min(1.0, sim.expand * sim.focusPresence))
                        let emptyRGB: (Double, Double, Double) = dark
                            ? (1.0, 1.0, 1.0)
                            : (18.0 / 255.0, 21.0 / 255.0, 28.0 / 255.0)
                        let emptyBaseOpacity = dark ? 0.125 : 0.108
                        let focusRGB: (Double, Double, Double) = dark
                            ? (148.0 / 255.0, 158.0 / 255.0, 255.0 / 255.0)
                            : (79.0 / 255.0, 70.0 / 255.0, 229.0 / 255.0)

                        for col in 0..<PolarDotFieldSimulation.maxCols {
                            let midP = sim.particles[col * PolarDotFieldSimulation.tiers + 2]
                            guard midP.alpha > 0.01 else { continue }

                            let dayNum = col + 1
                            if anchors.contains(dayNum) && effEx < 0.55 {
                                let labelAlpha = max(0.0, (1.0 - effEx * 1.9) * 0.54 * midP.alpha)
                                let lx = c.x + CGFloat(cos(midP.theta)) * labelR
                                let ly = c.y + CGFloat(sin(midP.theta)) * labelR
                                ctx.draw(
                                    Text("\(dayNum)")
                                        .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(labelAlpha)),
                                    at: CGPoint(x: lx, y: ly)
                                )
                            }

                            // Determine highest lit tier in this column for subtle crest halo
                            var topLitTier = -1
                            for t in 0..<PolarDotFieldSimulation.tiers {
                                if sim.particles[col * PolarDotFieldSimulation.tiers + t].lit > 0.35 {
                                    topLitTier = t
                                }
                            }

                            for tier in 0..<PolarDotFieldSimulation.tiers {
                                let p = sim.particles[col * PolarDotFieldSimulation.tiers + tier]
                                guard p.alpha > 0.01 else { continue }

                                let rPos = maxR * CGFloat(p.rNorm)
                                let x = c.x + CGFloat(cos(p.theta)) * rPos
                                let y = c.y + CGFloat(sin(p.theta)) * rPos
                                let radialScale = pow(max(0.5, p.rNorm / 0.41), 0.68)
                                let dotScale = CGFloat(max(0.4, p.scale))
                                let lit = min(1.0, max(0.0, p.lit))
                                let fMix = min(1.0, max(0.0, p.focusMix))

                                let gridR = CGFloat(1.60 * radialScale) * dotScale
                                let fullR = CGFloat(2.92 * radialScale) * dotScale
                                let dotR = max(0.9, gridR + (fullR - gridR) * CGFloat(lit))

                                if lit > 0.03 {
                                    let alpha = (0.24 + 0.76 * lit) * p.alpha
                                    let fill = Self.blendedDotColor(tier: tier, focusMix: fMix, dark: dark, opacity: alpha)

                                    if tier == topLitTier || fMix > 0.45 {
                                        let haloR = dotR + CGFloat(2.4 + 2.2 * fMix)
                                        let haloAlpha = (0.12 + 0.16 * fMix) * lit * p.alpha
                                        let haloFill = Self.blendedDotColor(tier: tier, focusMix: fMix, dark: dark, opacity: haloAlpha)
                                        ctx.fill(
                                            Path(ellipseIn: CGRect(x: x - haloR, y: y - haloR, width: haloR * 2, height: haloR * 2)),
                                            with: .color(haloFill)
                                        )
                                    }

                                    ctx.fill(
                                        Path(ellipseIn: CGRect(x: x - dotR, y: y - dotR, width: dotR * 2, height: dotR * 2)),
                                        with: .color(fill)
                                    )
                                } else {
                                    // Unlit matrix dot smoothly tints & brightens when brushed by focus or shockwaves!
                                    let r = emptyRGB.0 + (focusRGB.0 - emptyRGB.0) * fMix
                                    let g = emptyRGB.1 + (focusRGB.1 - emptyRGB.1) * fMix
                                    let b = emptyRGB.2 + (focusRGB.2 - emptyRGB.2) * fMix
                                    let a = (emptyBaseOpacity + 0.24 * fMix) * p.alpha
                                    ctx.fill(
                                        Path(ellipseIn: CGRect(x: x - gridR, y: y - gridR, width: gridR * 2, height: gridR * 2)),
                                        with: .color(Color(red: r, green: g, blue: b, opacity: a))
                                    )
                                }
                            }
                        }
                    }

                    // 3.Unified Fluid Center Readout (Smooth rolling digits & spring unfurl — zero hard cuts!)
                    fluidCenterReadout(restInnerR: restInnerR, expandedInnerR: expandedInnerR)
                }
                .overlay {
                    StudioTapOrHoldScrubOverlay(
                        onTap: { pt in
                            handleChartTap(at: pt, center: center, activeInnerR: activeInnerR, maxR: maxR, totalDays: totalDays)
                        },
                        onScrubBegin: { pt in
                            onScrubBeginHaptic()
                            if let day = sim.hitTestLiveDay(at: pt, center: center, maxR: maxR, totalDays: totalDays) {
                                sim.emitRipple(day: day, totalDays: totalDays, at: Date.timeIntervalSinceReferenceDate, amplitude: 0.75, speed: 34)
                                wakeSimulation()
                                onScrubDay(day)
                            }
                        },
                        onScrubMove: { pt in
                            if let day = sim.hitTestLiveDay(at: pt, center: center, maxR: maxR, totalDays: totalDays), day != selectedDay {
                                sim.emitRipple(day: day, totalDays: totalDays, at: Date.timeIntervalSinceReferenceDate, amplitude: 0.55, speed: 38)
                                wakeSimulation()
                                onScrubDay(day)
                            }
                        },
                        onScrubEnd: {}
                    )
                    .allowsHitTesting(!isExpanded)
                }
                .overlay {
                    if isExpanded, let item = currentItem {
                        expandedTouchLayer(item: item, center: center, expandedInnerR: expandedInnerR, maxR: maxR, totalDays: totalDays)
                    }
                }
            }
        }
        .onAppear {
            sim.snapToTarget(summary: summary, selectedDay: selectedDay, isExpanded: isExpanded)
            if !reduceMotion && isActive {
                sim.triggerWave(at: Date.timeIntervalSinceReferenceDate, forward: true)
                wakeSimulation()
            }
        }
        .onChange(of: isActive) { oldActive, newActive in
            guard newActive, !oldActive, !reduceMotion else { return }
            let now = Date.timeIntervalSinceReferenceDate
            if now - sim.lastWaveStartTime > 0.08 {
                sim.triggerWave(at: now, forward: true)
                wakeSimulation()
            }
        }
        .onChange(of: animationToken) { _, _ in
            guard !reduceMotion && isActive else { return }
            let now = Date.timeIntervalSinceReferenceDate
            if now - sim.lastWaveStartTime > 0.08 {
                sim.triggerWave(at: now, forward: monthForward)
                wakeSimulation()
            }
        }
        .onChange(of: selectedDay) { oldVal, newVal in
            let now = Date.timeIntervalSinceReferenceDate
            if let day = newVal {
                let amp: Double = oldVal == nil ? 0.95 : 0.72
                sim.emitRipple(day: day, totalDays: summary.days.count, at: now, amplitude: amp, speed: 30)
            } else if let prev = oldVal {
                sim.emitRipple(day: prev, totalDays: summary.days.count, at: now, amplitude: 0.80, speed: 28)
            }
            wakeSimulation()
        }
        .onChange(of: summary.totalDistanceMeters) { _, _ in
            wakeSimulation()
        }
        .onChange(of: isExpanded) { _, expanded in
            let now = Date.timeIntervalSinceReferenceDate
            if let day = selectedDay {
                sim.emitRipple(day: day, totalDays: summary.days.count, at: now, amplitude: expanded ? 1.30 : 0.95, speed: 25)
            }
            wakeSimulation()
        }
        .task(id: simWakeToken) {
            guard isSimulating else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(160))
                let now = Date.timeIntervalSinceReferenceDate
                if sim.isSettled(at: now, selectedDay: selectedDay, isExpanded: isExpanded, totalDays: summary.days.count) {
                    isSimulating = false
                    break
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(summary.year)年\(summary.month)月跑步极坐标点阵图")
        .accessibilityValue(
            currentItem.map { "\(summary.month)月\($0.day)日，\($0.formattedDistanceNumber) 公里" }
                ?? "本月累计 \(String(format: "%.1f", summary.totalDistanceKm)) 公里"
        )
    }

    // Unified Persistent Center Stage: Digits roll smoothly across Overview <-> Day A <-> Day B <-> Expanded!
    private func fluidCenterReadout(restInnerR: CGFloat, expandedInnerR: CGFloat) -> some View {
        let item = currentItem
        let topTitle = item.map { StudioDateFormatters.monthDayCN.string(from: $0.date) } ?? "本月"
        let kmString = item != nil
            ? (item?.formattedDistanceNumber ?? "0.00")
            : String(format: "%.1f", summary.totalDistanceKm)

        return VStack(spacing: isExpanded ? 7 : 3) {
            Text(topTitle)
                .font(.system(size: isExpanded ? 13 : 12.5, weight: item != nil ? .bold : .semibold, design: .rounded))
                .foregroundStyle(item != nil ? CadenceStudioPalette.violetAdaptive : CadenceStudioPalette.secondaryInk)
                .lineLimit(1)
                .contentTransition(.opacity)

            if healthReadable {
                HStack(alignment: .firstTextBaseline, spacing: 2.5) {
                    Text(kmString)
                        .font(.system(size: isExpanded ? 38 : (item != nil ? 33 : 36), weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(CadenceStudioPalette.ink)
                        .contentTransition(.numericText(value: displayedKmValue))
                    Text("km")
                        .font(.system(size: isExpanded ? 14 : 13, weight: .bold, design: .rounded))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }

                if isExpanded, let item {
                    if item.workoutCount > 0 || item.distanceMeters > 0 {
                        HStack(spacing: 14) {
                            VStack(spacing: 1.5) {
                                Text(item.formattedDuration)
                                    .font(.system(size: 14.5, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(CadenceStudioPalette.ink)
                                    .contentTransition(.numericText())
                                Text("时长")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                            }

                            Rectangle()
                                .fill(CadenceStudioPalette.hairline)
                                .frame(width: 1, height: 20)

                            VStack(spacing: 1.5) {
                                Text(item.formattedPace ?? "—")
                                    .font(.system(size: 14.5, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(CadenceStudioPalette.mintCalm)
                                    .contentTransition(.numericText())
                                Text("配速")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                            }

                            if let hr = item.averageHeartRate, hr > 0 {
                                Rectangle()
                                    .fill(CadenceStudioPalette.hairline)
                                    .frame(width: 1, height: 20)

                                VStack(spacing: 1.5) {
                                    Text("\(Int(hr.rounded()))")
                                        .font(.system(size: 14.5, weight: .bold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(CadenceStudioPalette.coralOverload)
                                        .contentTransition(.numericText())
                                    Text("心率")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                }
                            }
                        }
                        .padding(.top, 2)
                        .transition(.opacity.combined(with: .scale(scale: 0.88)))
                    } else {
                        Text("当日无跑步")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                            .padding(.top, 2)
                            .transition(.opacity.combined(with: .scale(scale: 0.90)))
                    }

                    if item.workoutCount > 0 {
                        Spacer().frame(height: 28)
                    }
                } else if item == nil {
                    Text("\(summary.totalWorkoutCount) 次")
                        .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                        .contentTransition(.numericText(value: Double(summary.totalWorkoutCount)))
                        .transition(.opacity.combined(with: .scale(scale: 0.90)))
                }
            } else {
                Text("—")
                    .font(.title.monospacedDigit().weight(.bold))
                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
            }
        }
        .frame(width: (isExpanded ? expandedInnerR : restInnerR) * 1.74)
        .animation(reduceMotion ? nil : .spring(response: 0.44, dampingFraction: 0.80), value: selectedDay)
        .animation(reduceMotion ? nil : .spring(response: 0.50, dampingFraction: 0.76), value: isExpanded)
        .animation(reduceMotion ? nil : .spring(response: 0.46, dampingFraction: 0.82), value: summary.monthStart)
        .allowsHitTesting(false)
    }

    private func expandedTouchLayer(
        item: RunningDaySummary,
        center: CGPoint,
        expandedInnerR: CGFloat,
        maxR: CGFloat,
        totalDays: Int
    ) -> some View {
        ZStack {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { location in
                    handleChartTap(at: location, center: center, activeInnerR: expandedInnerR, maxR: maxR, totalDays: totalDays)
                }

            if item.workoutCount > 0 {
                Button {
                    onInspectDayWorkout(item.day)
                } label: {
                    HStack(spacing: 4) {
                        Text("详情")
                            .font(.system(size: 12.5, weight: .bold))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .bold))
                    }
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 7)
                    .background(CadenceStudioPalette.electricViolet, in: Capsule())
                }
                .buttonStyle(CadencePressStyle(scale: 0.94))
                .offset(y: expandedInnerR * 0.56)
                .transition(.opacity.combined(with: .scale(scale: 0.82)))
            }
        }
    }

    private func handleChartTap(at pt: CGPoint, center: CGPoint, activeInnerR: CGFloat, maxR: CGFloat, totalDays: Int) {
        let dx = pt.x - center.x
        let dy = pt.y - center.y
        let dist = hypot(dx, dy)

        if isExpanded {
            if dist < activeInnerR * 0.88 {
                onTapCenter()
                return
            }
            if let hit = sim.hitTestLiveDay(at: pt, center: center, maxR: maxR, totalDays: totalDays) {
                onTapDay(hit)
            } else {
                onTapCenter()
            }
            return
        }

        if dist < activeInnerR * 0.82 {
            onTapCenter()
            return
        }
        if let hitDay = sim.hitTestLiveDay(at: pt, center: center, maxR: maxR, totalDays: totalDays) {
            onTapDay(hitDay)
        }
    }

    private func wakeSimulation() {
        guard !reduceMotion else { return }
        if !isSimulating {
            sim.resetClock()
        }
        isSimulating = true
        simWakeToken &+= 1
    }

    private func anchorDays(totalDays: Int) -> [Int] {
        [1, 8, 15, 22].filter { $0 <= totalDays }
    }
}

// MARK: - Cadence Smooth Running Trend Card (Apple Camera Dual Dials + Scroll-Safe Scrub)

private struct RunningSmoothTrendCard: View {
    @Environment(Store.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let analytics: RunningAnalyticsSummary
    @Binding var selectedMetric: RunningTrendMetric
    @Binding var selectedRange: RunningTrendRange
    let needsExpandedAuth: Bool
    let isActive: Bool
    let animationToken: Int
    let onAuthorizeExpanded: () -> Void
    let onInspectWorkoutID: (UUID) -> Void

    @State private var focusedPointID: String?
    @State private var revealProgress: CGFloat = 1.0

    private var dark: Bool { colorScheme == .dark }
    private var points: [RunningTrendPoint] { analytics.trendPoints }

    private var accentColor: Color {
        switch selectedMetric {
        case .distance: return CadenceStudioPalette.mintCalm
        case .pace: return CadenceStudioPalette.violetAdaptive
        case .heartRate: return CadenceStudioPalette.coralOverload
        case .cadence: return CadenceStudioPalette.skyBalance
        }
    }

    private var focusedPoint: RunningTrendPoint? {
        guard let focusedPointID else { return nil }
        return points.first(where: { $0.id == focusedPointID })
    }

    private var heroValueText: String {
        if let active = focusedPoint {
            return selectedMetric.formatValue(active.value)
        }
        switch selectedMetric {
        case .distance:
            return String(format: "%.1f km", analytics.totalDistanceKm)
        case .pace:
            return analytics.averagePaceSecPerKm.map { RunningWorkoutRecord.formatPace($0) } ?? "—"
        case .heartRate:
            return analytics.averageHeartRate.map { "\(Int($0.rounded())) bpm" } ?? "—"
        case .cadence:
            return analytics.averageCadence.map { "\(Int($0.rounded())) spm" } ?? "—"
        }
    }

    private var heroSubtitleText: String {
        if let active = focusedPoint {
            return active.label
        }
        return "近\(selectedRange.label)"
    }

    private var yBounds: (min: Double, max: Double) {
        let vals = points.map(\.value)
        guard let lo = vals.min(), let hi = vals.max() else { return (0, 10) }
        if abs(hi - lo) < 0.001 {
            let pad = max(lo * 0.15, selectedMetric == .distance ? 1.0 : 12.0)
            return (max(0, lo - pad), hi + pad)
        }
        let span = hi - lo
        let pad = span * 0.18
        let minBound = selectedMetric == .distance ? max(0, lo - pad * 0.6) : (lo - pad)
        return (minBound, hi + pad)
    }

    private var xAxisLabels: [String] {
        guard !points.isEmpty else { return [] }
        if points.count == 1 {
            return [formatAxisDate(points[0].date)]
        }
        let count = min(4, points.count)
        return (0..<count).map { idx in
            let pos = Int(round(Double(idx) * Double(points.count - 1) / Double(max(1, count - 1))))
            return formatAxisDate(points[pos].date)
        }
    }

    private func formatAxisDate(_ date: Date) -> String {
        switch selectedRange {
        case .year1:
            return StudioDateFormatters.monthShortCN.string(from: date)
        default:
            return StudioDateFormatters.monthDay.string(from: date)
        }
    }

    var body: some View {
        let chartHeight: CGFloat = 156
        let bounds = yBounds

        VStack(alignment: .leading, spacing: 10) {
            // Top Apple Camera Mode Dial: 里程 · 配速 · 心率 · 步频
            AppleCameraModeDial(
                items: RunningTrendMetric.allCases,
                selection: $selectedMetric,
                label: \.label,
                accent: accentColor,
                itemWidth: 74,
                onTick: {
                    store.playHaptic(.selection)
                    focusedPointID = nil
                    replayCurve()
                }
            )

            // Crisp Hero Readout (Top-right primary value, Top-left clean label)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(heroSubtitleText)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(CadenceStudioPalette.secondaryInk)

                Spacer(minLength: 4)

                if let active = focusedPoint, let wid = active.workoutId {
                    Button {
                        onInspectWorkoutID(wid)
                    } label: {
                        HStack(spacing: 4) {
                            Text(heroValueText)
                                .font(.system(size: 18, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(accentColor)
                                .contentTransition(.numericText())
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(accentColor.opacity(0.75))
                        }
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(heroValueText)
                        .font(.system(size: 18, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(accentColor)
                        .contentTransition(.numericText())
                }
            }
            .padding(.horizontal, 4)

            // Smooth Curve Plot OR Empty State
            if points.isEmpty {
                emptyCurvePlaceholder
                    .frame(height: chartHeight)
            } else {
                GeometryReader { geo in
                    let leftPad: CGFloat = 6
                    let rightPad: CGFloat = 38
                    let plotW = max(1, geo.size.width - leftPad - rightPad)

                    RunningSmoothCurvePlot(
                        points: points,
                        focusedID: focusedPointID,
                        yMin: bounds.min,
                        yMax: bounds.max,
                        invertedY: selectedMetric.isInvertedY,
                        formatTick: { selectedMetric.formatValue($0, compact: true) },
                        accent: accentColor,
                        dark: dark,
                        progress: revealProgress
                    )
                    .overlay {
                        StudioTapOrHoldScrubOverlay(
                            onTap: { pt in
                                guard !points.isEmpty else { return }
                                let frac = min(1, max(0, Double((pt.x - leftPad) / plotW)))
                                let hit = points[nearestIndex(for: frac)]
                                store.playHaptic(.selection)
                                focusedPointID = (focusedPointID == hit.id) ? nil : hit.id
                            },
                            onScrubBegin: { pt in
                                guard !points.isEmpty else { return }
                                store.playHaptic(.press)
                                let frac = min(1, max(0, Double((pt.x - leftPad) / plotW)))
                                focusedPointID = points[nearestIndex(for: frac)].id
                            },
                            onScrubMove: { pt in
                                guard !points.isEmpty else { return }
                                let frac = min(1, max(0, Double((pt.x - leftPad) / plotW)))
                                let hit = points[nearestIndex(for: frac)]
                                if focusedPointID != hit.id {
                                    store.playHaptic(.selection)
                                    focusedPointID = hit.id
                                }
                            },
                            onScrubEnd: {}
                        )
                    }
                }
                .frame(height: chartHeight)

                HStack {
                    ForEach(Array(xAxisLabels.enumerated()), id: \.offset) { idx, label in
                        if idx > 0 { Spacer() }
                        Text(label)
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    }
                }
                .padding(.leading, 6)
                .padding(.trailing, 38)
            }

            Rectangle()
                .fill(CadenceStudioPalette.hairline)
                .frame(height: 0.75)
                .padding(.top, 2)

            // Bottom Apple Camera Mode Dial: 7天 · 15天 · 30天 · 3个月 · 6个月 · 1年
            AppleCameraModeDial(
                items: RunningTrendRange.allCases,
                selection: $selectedRange,
                label: \.label,
                accent: CadenceStudioPalette.ink,
                itemWidth: 64,
                onTick: {
                    store.playHaptic(.selection)
                    focusedPointID = nil
                    replayCurve()
                }
            )
        }
        .padding(14)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
        .onAppear { replayCurve() }
        .onChange(of: animationToken) { _, _ in
            focusedPointID = nil
            replayCurve()
        }
        .onChange(of: isActive) { _, active in
            if !active { focusedPointID = nil }
        }
    }

    @ViewBuilder
    private var emptyCurvePlaceholder: some View {
        VStack(spacing: 10) {
            if (selectedMetric == .heartRate || selectedMetric == .cadence) && needsExpandedAuth {
                Text("需授权读取\(selectedMetric.label)")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                Button("补全健康权限") {
                    onAuthorizeExpanded()
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(CadenceStudioPalette.electricViolet, in: Capsule())
                .buttonStyle(CadencePressStyle(scale: 0.95))
            } else {
                Text("近\(selectedRange.label)暂无\(selectedMetric.label)数据")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                if selectedRange != .year1 {
                    Button("切换近 1 年") {
                        store.playHaptic(.selection)
                        focusedPointID = nil
                        CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                            selectedRange = .year1
                        }
                        replayCurve()
                    }
                    .font(.caption.weight(.bold))
                    .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(CadenceStudioPalette.canvas, in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                    }
                    .buttonStyle(CadencePressStyle(scale: 0.95))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(CadenceStudioPalette.canvas.opacity(0.65), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func nearestIndex(for frac: Double) -> Int {
        guard points.count > 1 else { return 0 }
        let raw = Int(round(frac * Double(points.count - 1)))
        return min(points.count - 1, max(0, raw))
    }

    private func replayCurve() {
        guard !reduceMotion, isActive else {
            revealProgress = 1.0
            return
        }
        revealProgress = 0.0
        withAnimation(.easeOut(duration: 0.72)) {
            revealProgress = 1.0
        }
    }
}

private struct RunningSmoothCurvePlot: View, Animatable {
    let points: [RunningTrendPoint]
    let focusedID: String?
    let yMin: Double
    let yMax: Double
    let invertedY: Bool
    let formatTick: (Double) -> String
    let accent: Color
    let dark: Bool
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { ctx, sz in
            let topPad: CGFloat = 12
            let bottomPad: CGFloat = 10
            let leftPad: CGFloat = 6
            let rightPad: CGFloat = 38
            let plotW = max(1, sz.width - leftPad - rightPad)
            let plotH = max(1, sz.height - topPad - bottomPad)
            let baselineY = topPad + plotH
            let span = max(0.0001, yMax - yMin)

            func normalizedY(_ val: Double) -> CGFloat {
                let raw = (val - yMin) / span
                let clamped = min(1.0, max(0.0, raw))
                return CGFloat(invertedY ? (1.0 - clamped) : clamped)
            }

            func coord(at idx: Int) -> CGPoint {
                let nx: CGFloat = points.count > 1 ? CGFloat(idx) / CGFloat(points.count - 1) : 0.5
                let ny = normalizedY(points[idx].value)
                return CGPoint(x: leftPad + nx * plotW, y: topPad + (1.0 - ny) * plotH)
            }

            let guideFracs: [CGFloat] = [0.0, 0.5, 1.0]
            let gridColor = dark ? Color.white.opacity(0.08) : CadenceStudioPalette.charcoal.opacity(0.07)
            for gf in guideFracs {
                let y = topPad + (1.0 - gf) * plotH
                var line = Path()
                line.move(to: CGPoint(x: leftPad, y: y))
                line.addLine(to: CGPoint(x: leftPad + plotW, y: y))
                ctx.stroke(line, with: .color(gridColor), style: StrokeStyle(lineWidth: 0.75, dash: gf == 0 ? [] : [3, 3]))

                let tickVal = invertedY
                    ? (yMin + Double(1.0 - gf) * span)
                    : (yMin + Double(gf) * span)
                ctx.draw(
                    Text(formatTick(tickVal))
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(CadenceStudioPalette.secondaryInk),
                    at: CGPoint(x: leftPad + plotW + 19, y: y)
                )
            }

            let coords = points.indices.map(coord)
            let clipRect = CGRect(x: 0, y: 0, width: leftPad + plotW * max(0, min(1, progress)) + 10, height: sz.height)

            ctx.drawLayer { layer in
                layer.clip(to: Path(clipRect))

                if coords.count >= 2 {
                    let segs = SmoothCurveGeometry.segments(through: coords)
                    let area = SmoothCurveGeometry.areaPath(segments: segs, baselineY: baselineY)
                    layer.fill(
                        area,
                        with: .linearGradient(
                            Gradient(colors: [
                                accent.opacity(dark ? 0.30 : 0.22),
                                accent.opacity(0.0),
                            ]),
                            startPoint: CGPoint(x: 0, y: topPad),
                            endPoint: CGPoint(x: 0, y: baselineY)
                        )
                    )

                    var curve = Path()
                    curve.move(to: segs[0].from)
                    for seg in segs {
                        curve.addCurve(to: seg.to, control1: seg.c1, control2: seg.c2)
                    }
                    layer.stroke(
                        curve,
                        with: .color(accent),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
                    )
                } else if let only = coords.first {
                    var ref = Path()
                    ref.move(to: CGPoint(x: leftPad, y: only.y))
                    ref.addLine(to: CGPoint(x: leftPad + plotW, y: only.y))
                    layer.stroke(ref, with: .color(accent.opacity(0.35)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                }

                for (idx, pt) in points.enumerated() {
                    let p = coords[idx]
                    let isFocused = pt.id == focusedID
                    if isFocused {
                        var vLine = Path()
                        vLine.move(to: CGPoint(x: p.x, y: topPad))
                        vLine.addLine(to: CGPoint(x: p.x, y: baselineY))
                        layer.stroke(vLine, with: .color(accent.opacity(0.38)), style: StrokeStyle(lineWidth: 1.1, dash: [3, 3]))

                        layer.fill(
                            Path(ellipseIn: CGRect(x: p.x - 10, y: p.y - 10, width: 20, height: 20)),
                            with: .color(accent.opacity(0.22))
                        )
                        layer.fill(
                            Path(ellipseIn: CGRect(x: p.x - 5.0, y: p.y - 5.0, width: 10.0, height: 10.0)),
                            with: .color(accent)
                        )
                        layer.stroke(
                            Path(ellipseIn: CGRect(x: p.x - 5.0, y: p.y - 5.0, width: 10.0, height: 10.0)),
                            with: .color(CadenceStudioPalette.stageWell),
                            lineWidth: 2.0
                        )
                    } else if points.count <= 26 || idx == points.count - 1 {
                        let r: CGFloat = idx == points.count - 1 ? 3.6 : 2.8
                        layer.fill(
                            Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                            with: .color(accent)
                        )
                        layer.fill(
                            Path(ellipseIn: CGRect(x: p.x - r * 0.44, y: p.y - r * 0.44, width: r * 0.88, height: r * 0.88)),
                            with: .color(CadenceStudioPalette.stageWell)
                        )
                    }
                }
            }
        }
    }
}

// MARK: - 1:1 Square Running Biomechanics Widget + Bespoke Physical Micro-Visuals + Detail Sheet

private struct RunningSquareChartTile: View {
    let card: RunningMetricCardData
    let dark: Bool

    private var tint: Color {
        Self.tintColor(for: card.tintKind)
    }

    static func tintColor(for kind: RunningBiomechanicsTint) -> Color {
        switch kind {
        case .indigo: return CadenceStudioPalette.violetAdaptive
        case .mint: return CadenceStudioPalette.mintCalm
        case .sky: return CadenceStudioPalette.skyBalance
        case .tangerine: return CadenceStudioPalette.tangerine
        case .coral: return CadenceStudioPalette.coralOverload
        case .teal: return CadenceStudioPalette.acidLime
        }
    }

    static func shortUnit(for card: RunningMetricCardData) -> String {
        switch card.id {
        case "cadence": return "spm"
        case "stride": return "m"
        case "gct": return "ms"
        case "vo": return "cm"
        case "power": return "W"
        case "energy": return "kcal"
        default: return card.unit
        }
    }

    private var conciseTag: (text: String, emphasized: Bool) {
        let avg = Double(card.valueText)
        switch card.id {
        case "cadence":
            guard let v = avg else { return ("", false) }
            if (170...188).contains(v) { return ("节奏好", true) }
            return v < 170 ? ("偏慢", true) : ("偏快", true)
        case "stride":
            return (card.rangeNote, false)
        case "gct":
            guard let v = avg else { return ("", false) }
            if v <= 230 { return ("轻盈", true) }
            if v <= 265 { return ("适中", false) }
            return ("偏久", true)
        case "vo":
            guard let v = avg else { return ("", false) }
            if v <= 8.5 { return ("省力", true) }
            if v <= 10.0 { return ("适中", false) }
            return ("偏大", true)
        case "power":
            return (card.rangeNote, false)
        case "energy":
            return (card.rangeNote, false)
        default:
            return (card.rangeNote, false)
        }
    }

    var body: some View {
        let tag = conciseTag
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5.5) {
                Image(systemName: card.systemImage)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)

                Text(card.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(CadenceStudioPalette.ink.opacity(0.86))
                    .lineLimit(1)

                Spacer(minLength: 2)

                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.32))
            }

            if card.id == "power" {
                ZStack {
                    RunningTileMicroChart(card: card, tint: tint, dark: dark)

                    VStack(spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(card.valueText)
                                .font(.system(size: 27, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(CadenceStudioPalette.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)

                            Text(Self.shortUnit(for: card))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.82))
                                .lineLimit(1)
                        }

                        if !tag.text.isEmpty {
                            Text(tag.text)
                                .font(.system(size: 10.5, weight: .medium, design: .rounded).monospacedDigit())
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                    .offset(y: 12)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                RunningTileMicroChart(card: card, tint: tint, dark: dark)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.vertical, 3)

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 2.5) {
                        Text(card.valueText)
                            .font(.system(size: 18.5, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(CadenceStudioPalette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.76)

                        Text(Self.shortUnit(for: card))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.82))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    if !tag.text.isEmpty {
                        Text(tag.text)
                            .font(.system(size: 10.5, weight: tag.emphasized ? .semibold : .medium, design: .rounded).monospacedDigit())
                            .foregroundStyle(tag.emphasized ? tint : CadenceStudioPalette.secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .aspectRatio(1.0, contentMode: .fit)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
    }
}

/// 6 distinct physical micro-visualizations matched 1:1 with `RunningMetricDetailSheet` inside.
private struct RunningTileMicroChart: View {
    let card: RunningMetricCardData
    let tint: Color
    let dark: Bool

    private func drawBeacon(_ ctx: inout GraphicsContext, at pt: CGPoint, color: Color) {
        ctx.fill(
            Path(ellipseIn: CGRect(x: pt.x - 6.5, y: pt.y - 6.5, width: 13, height: 13)),
            with: .color(color.opacity(dark ? 0.24 : 0.16))
        )
        let dot = CGRect(x: pt.x - 3.2, y: pt.y - 3.2, width: 6.4, height: 6.4)
        ctx.fill(Path(ellipseIn: dot), with: .color(color))
        ctx.stroke(Path(ellipseIn: dot), with: .color(CadenceStudioPalette.stageWell), lineWidth: 1.5)
    }

    var body: some View {
        Canvas { ctx, sz in
            let vals = card.sparkline
            let currentVal = Double(card.valueText) ?? vals.last ?? 0
            let series = vals.isEmpty ? [currentVal] : vals

            switch card.id {
            case "cadence":
                drawMetronomeBars(&ctx, sz: sz, values: series)
            case "stride":
                drawStrideTrajectory(&ctx, sz: sz, values: series)
            case "gct":
                drawContactCorridor(&ctx, sz: sz, values: series)
            case "vo":
                drawOscillationCorridor(&ctx, sz: sz, values: series, currentCm: currentVal)
            case "power":
                drawWattageDial(&ctx, sz: sz, norm: card.normalizedPosition ?? 0.55)
            default:
                drawEnergyCapsules(&ctx, sz: sz, values: series)
            }
        }
    }

    // 1. Cadence -> Metronome Pulse Bars + 170–185 golden rhythm band + crest beacon
    private func drawMetronomeBars(_ ctx: inout GraphicsContext, sz: CGSize, values: [Double]) {
        let padX: CGFloat = 6
        let padY: CGFloat = 7
        let w = max(1, sz.width - padX * 2)
        let h = max(1, sz.height - padY * 2)
        let lo = min(155.0, (values.min() ?? 165) - 6)
        let hi = max(195.0, (values.max() ?? 185) + 6)
        func yPos(_ v: Double) -> CGFloat {
            padY + (1.0 - CGFloat(min(1, max(0, (v - lo) / max(1, hi - lo))))) * h
        }

        let bandTop = yPos(185)
        let bandBot = yPos(170)
        ctx.fill(
            Path(roundedRect: CGRect(x: 0, y: bandTop, width: sz.width, height: max(4, bandBot - bandTop)), cornerRadius: 5),
            with: .color(tint.opacity(dark ? 0.15 : 0.10))
        )

        let series = Array(values.suffix(8))
        let count = max(1, series.count)
        let slot = w / CGFloat(count)
        let barW = min(8.5, max(3.8, slot * 0.54))
        let baseY = sz.height - 4

        for (i, v) in series.enumerated() {
            let cx = padX + (CGFloat(i) + 0.5) * slot
            let topY = yPos(v)
            let isLast = i == series.count - 1
            let rect = CGRect(x: cx - barW * 0.5, y: topY, width: barW, height: max(6, baseY - topY))
            ctx.fill(
                Path(roundedRect: rect, cornerRadius: barW * 0.5),
                with: .linearGradient(
                    Gradient(colors: [
                        tint.opacity(isLast ? 0.96 : (dark ? 0.44 : 0.34)),
                        tint.opacity(isLast ? 0.38 : (dark ? 0.16 : 0.12)),
                    ]),
                    startPoint: CGPoint(x: cx, y: topY),
                    endPoint: CGPoint(x: cx, y: baseY)
                )
            )
            if isLast {
                drawBeacon(&ctx, at: CGPoint(x: cx, y: topY), color: tint)
            }
        }
    }

    // 2. Stride Length -> Smooth Stride Trajectory + Gradient Area + Ground Ruler Ticks
    private func drawStrideTrajectory(_ ctx: inout GraphicsContext, sz: CGSize, values: [Double]) {
        let padX: CGFloat = 6
        let padTop: CGFloat = 7
        let groundY = sz.height - 8
        let w = max(1, sz.width - padX * 2)
        let h = max(12, groundY - padTop - 3)
        let series = Array(values.suffix(8))
        let lo = max(0.45, (series.min() ?? 0.95) - 0.10)
        let hi = max(lo + 0.24, (series.max() ?? 1.18) + 0.10)
        func yPos(_ m: Double) -> CGFloat {
            padTop + (1.0 - CGFloat(min(1, max(0, (m - lo) / max(0.01, hi - lo))))) * h
        }

        var ruler = Path()
        ruler.move(to: CGPoint(x: padX, y: groundY))
        ruler.addLine(to: CGPoint(x: sz.width - padX, y: groundY))
        ctx.stroke(ruler, with: .color(CadenceStudioPalette.secondaryInk.opacity(dark ? 0.30 : 0.22)), lineWidth: 0.9)
        for i in 0...5 {
            let tx = padX + CGFloat(i) / 5.0 * w
            var tick = Path()
            tick.move(to: CGPoint(x: tx, y: groundY))
            tick.addLine(to: CGPoint(x: tx, y: groundY + 3.2))
            ctx.stroke(tick, with: .color(CadenceStudioPalette.secondaryInk.opacity(0.28)), lineWidth: 0.85)
        }

        if series.count == 1 {
            let pt = CGPoint(x: sz.width * 0.5, y: yPos(series[0]))
            var ref = Path()
            ref.move(to: CGPoint(x: padX, y: pt.y))
            ref.addLine(to: CGPoint(x: sz.width - padX, y: pt.y))
            ctx.stroke(ref, with: .color(tint.opacity(0.38)), style: StrokeStyle(lineWidth: 1.4, dash: [3, 3]))
            drawBeacon(&ctx, at: pt, color: tint)
            return
        }

        let coords: [CGPoint] = series.enumerated().map { idx, v in
            CGPoint(x: padX + CGFloat(idx) / CGFloat(series.count - 1) * w, y: yPos(v))
        }
        let segs = SmoothCurveGeometry.segments(through: coords)
        let area = SmoothCurveGeometry.areaPath(segments: segs, baselineY: groundY)
        ctx.fill(
            area,
            with: .linearGradient(
                Gradient(colors: [tint.opacity(dark ? 0.26 : 0.18), .clear]),
                startPoint: CGPoint(x: 0, y: padTop),
                endPoint: CGPoint(x: 0, y: groundY)
            )
        )
        var curve = Path()
        curve.move(to: segs[0].from)
        for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
        ctx.stroke(curve, with: .color(tint.opacity(0.95)), style: StrokeStyle(lineWidth: 2.1, lineCap: .round))
        for p in coords.dropLast() {
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 1.7, y: p.y - 1.7, width: 3.4, height: 3.4)), with: .color(tint.opacity(0.45)))
        }
        if let last = coords.last {
            drawBeacon(&ctx, at: last, color: tint)
        }
    }

    // 3. Ground Contact Time -> 210–265 ms Light-Contact Corridor + Contact Capsules + Smooth Line
    private func drawContactCorridor(_ ctx: inout GraphicsContext, sz: CGSize, values: [Double]) {
        let padX: CGFloat = 6
        let padY: CGFloat = 7
        let w = max(1, sz.width - padX * 2)
        let h = max(1, sz.height - padY * 2)
        let series = Array(values.suffix(8))
        let lo = min(195.0, (series.min() ?? 225) - 12)
        let hi = max(285.0, (series.max() ?? 255) + 12)
        func yPos(_ ms: Double) -> CGFloat {
            padY + (1.0 - CGFloat(min(1, max(0, (ms - lo) / max(1, hi - lo))))) * h
        }

        let topBand = yPos(265)
        let botBand = yPos(210)
        ctx.fill(
            Path(roundedRect: CGRect(x: 0, y: topBand, width: sz.width, height: max(4, botBand - topBand)), cornerRadius: 5),
            with: .color(CadenceStudioPalette.mintCalm.opacity(dark ? 0.13 : 0.09))
        )

        let count = max(1, series.count)
        let slot = w / CGFloat(count)
        let capW = min(7.0, max(3.6, slot * 0.40))
        let baseY = sz.height - 4
        var pts: [CGPoint] = []

        for (i, ms) in series.enumerated() {
            let cx = padX + (CGFloat(i) + 0.5) * slot
            let py = yPos(ms)
            pts.append(CGPoint(x: cx, y: py))
            let isLast = i == series.count - 1
            let rect = CGRect(x: cx - capW * 0.5, y: py, width: capW, height: max(5, baseY - py))
            ctx.fill(
                Path(roundedRect: rect, cornerRadius: capW * 0.5),
                with: .color(tint.opacity(isLast ? (dark ? 0.42 : 0.30) : (dark ? 0.20 : 0.14)))
            )
        }

        if pts.count >= 2 {
            let segs = SmoothCurveGeometry.segments(through: pts)
            var curve = Path()
            curve.move(to: segs[0].from)
            for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
            ctx.stroke(curve, with: .color(tint.opacity(0.92)), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
        }
        if let last = pts.last {
            drawBeacon(&ctx, at: last, color: tint)
        }
    }

    // 4. Vertical Oscillation -> 6.0–10.0 cm Corridor + Amplitude Caliper Stems + Smooth Wave Curve
    private func drawOscillationCorridor(_ ctx: inout GraphicsContext, sz: CGSize, values: [Double], currentCm: Double) {
        let padX: CGFloat = 6
        let padY: CGFloat = 7
        let w = max(1, sz.width - padX * 2)
        let h = max(1, sz.height - padY * 2)
        let series = Array(values.suffix(8))
        let lo = min(4.8, (series.min() ?? 7.0) - 1.0)
        let hi = max(11.4, (series.max() ?? 9.5) + 1.0)
        func yPos(_ cm: Double) -> CGFloat {
            padY + (1.0 - CGFloat(min(1, max(0, (cm - lo) / max(0.5, hi - lo))))) * h
        }

        let topBand = yPos(10.0)
        let botBand = yPos(6.0)
        ctx.fill(
            Path(roundedRect: CGRect(x: 0, y: topBand, width: sz.width, height: max(4, botBand - topBand)), cornerRadius: 5),
            with: .color(tint.opacity(dark ? 0.14 : 0.09))
        )

        let refY = yPos(8.0)
        var midLine = Path()
        midLine.move(to: CGPoint(x: padX, y: refY))
        midLine.addLine(to: CGPoint(x: sz.width - padX, y: refY))
        ctx.stroke(midLine, with: .color(CadenceStudioPalette.secondaryInk.opacity(0.25)), style: StrokeStyle(lineWidth: 0.9, dash: [3, 3]))

        if series.count == 1 {
            let pt = CGPoint(x: sz.width * 0.5, y: yPos(currentCm))
            var stem = Path()
            stem.move(to: CGPoint(x: pt.x, y: sz.height - 4))
            stem.addLine(to: pt)
            ctx.stroke(stem, with: .color(tint.opacity(0.55)), style: StrokeStyle(lineWidth: 1.5, dash: [2, 2]))
            drawBeacon(&ctx, at: pt, color: tint)
            return
        }

        let pts: [CGPoint] = series.enumerated().map { idx, cm in
            CGPoint(x: padX + CGFloat(idx) / CGFloat(series.count - 1) * w, y: yPos(cm))
        }
        let baseY = sz.height - 4
        for (idx, p) in pts.enumerated() {
            var caliper = Path()
            caliper.move(to: CGPoint(x: p.x, y: baseY))
            caliper.addLine(to: p)
            ctx.stroke(
                caliper,
                with: .color(tint.opacity(idx == pts.count - 1 ? 0.52 : 0.22)),
                style: StrokeStyle(lineWidth: 1.2, dash: [2, 2])
            )
        }
        let segs = SmoothCurveGeometry.segments(through: pts)
        var curve = Path()
        curve.move(to: segs[0].from)
        for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
        ctx.stroke(curve, with: .color(tint.opacity(0.95)), style: StrokeStyle(lineWidth: 2.1, lineCap: .round))
        if let last = pts.last {
            drawBeacon(&ctx, at: last, color: tint)
        }
    }

    // 5. Running Power -> 220° Open Wattage Arc Gauge
    private func drawWattageDial(_ ctx: inout GraphicsContext, sz: CGSize, norm: Double) {
        let clamped = min(1.0, max(0.06, norm))
        let radius = min(sz.width * 0.42, sz.height * 0.48)
        let center = CGPoint(x: sz.width * 0.5, y: sz.height * 0.57)
        let startDeg: Double = 160
        let sweepDeg: Double = 220
        let endDeg = startDeg + sweepDeg
        let activeEndDeg = startDeg + sweepDeg * clamped

        var track = Path()
        track.addArc(center: center, radius: radius, startAngle: .degrees(startDeg), endAngle: .degrees(endDeg), clockwise: false)
        ctx.stroke(
            track,
            with: .color(CadenceStudioPalette.ink.opacity(dark ? 0.11 : 0.08)),
            style: StrokeStyle(lineWidth: 6.5, lineCap: .round)
        )

        var active = Path()
        active.addArc(center: center, radius: radius, startAngle: .degrees(startDeg), endAngle: .degrees(activeEndDeg), clockwise: false)
        ctx.stroke(
            active,
            with: .linearGradient(
                Gradient(colors: [tint.opacity(0.45), tint]),
                startPoint: CGPoint(x: center.x - radius, y: center.y),
                endPoint: CGPoint(x: center.x + radius, y: center.y - radius * 0.4)
            ),
            style: StrokeStyle(lineWidth: 6.5, lineCap: .round)
        )

        let rad = activeEndDeg * .pi / 180.0
        let tip = CGPoint(x: center.x + CGFloat(cos(rad)) * radius, y: center.y + CGFloat(sin(rad)) * radius)
        drawBeacon(&ctx, at: tip, color: tint)
    }

    // 6. Active Energy -> Vertical Energy Capsules + Average Line + Beacon
    private func drawEnergyCapsules(_ ctx: inout GraphicsContext, sz: CGSize, values: [Double]) {
        let padX: CGFloat = 6
        let padY: CGFloat = 7
        let w = max(1, sz.width - padX * 2)
        let h = max(1, sz.height - padY * 2)
        let series = Array(values.suffix(8))
        let maxV = max(100.0, (series.max() ?? 300) * 1.12)
        let avg = series.reduce(0, +) / Double(max(1, series.count))
        let baseY = sz.height - 4

        func yPos(_ v: Double) -> CGFloat {
            padY + (1.0 - CGFloat(min(1, max(0, v / maxV)))) * h
        }

        let ay = yPos(avg)
        var ref = Path()
        ref.move(to: CGPoint(x: 0, y: ay))
        ref.addLine(to: CGPoint(x: sz.width, y: ay))
        ctx.stroke(ref, with: .color(CadenceStudioPalette.secondaryInk.opacity(dark ? 0.30 : 0.22)), style: StrokeStyle(lineWidth: 0.9, dash: [3, 3]))

        let count = max(1, series.count)
        let slot = w / CGFloat(count)
        let barW = min(9.5, max(4.0, slot * 0.56))

        for (i, v) in series.enumerated() {
            let cx = padX + (CGFloat(i) + 0.5) * slot
            let topY = yPos(v)
            let isLast = i == series.count - 1
            let rect = CGRect(x: cx - barW * 0.5, y: topY, width: barW, height: max(5, baseY - topY))
            ctx.fill(
                Path(roundedRect: rect, cornerRadius: barW * 0.5),
                with: .linearGradient(
                    Gradient(colors: [
                        tint.opacity(isLast ? 0.98 : (dark ? 0.44 : 0.34)),
                        tint.opacity(isLast ? 0.42 : (dark ? 0.16 : 0.12)),
                    ]),
                    startPoint: CGPoint(x: cx, y: topY),
                    endPoint: CGPoint(x: cx, y: baseY)
                )
            )
            if isLast {
                drawBeacon(&ctx, at: CGPoint(x: cx, y: topY), color: tint)
            }
        }
    }
}

private struct RunningBiomechanicsCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let card: RunningMetricCardData

    private var tint: Color {
        RunningSquareChartTile.tintColor(for: card.tintKind)
    }

    var body: some View {
        CadenceGlobalMetricTile(
            title: card.title,
            value: card.valueText,
            unit: RunningSquareChartTile.shortUnit(for: card),
            accent: tint,
            systemImage: card.systemImage
        ) {
            RunningTileMicroChart(card: card, tint: tint, dark: colorScheme == .dark)
                .frame(width: 58, height: 28)
        }
    }
}

/// Shared 120Hz Animatable 220° Open Arc Dial Gauge (powers `推进功率` and `今日电量` detail sheets 1:1 with their outer tiles).
private struct StudioOpenArcDial: View, Animatable {
    var norm: Double
    var revealProgress: Double
    let valueText: String
    let unitText: String
    var unitSystemImage: String? = nil
    let badgeText: String
    let accent: Color
    let badgeColor: Color
    var optimalZoneStartNorm: Double? = nil
    let dark: Bool

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(norm, revealProgress) }
        set {
            norm = newValue.first
            revealProgress = newValue.second
        }
    }

    var body: some View {
        ZStack {
            Canvas { ctx, sz in
                let clamped = min(1.0, max(0.05, norm)) * min(1.0, max(0.0, revealProgress))
                let radius = min(sz.width * 0.36, sz.height * 0.45)
                let center = CGPoint(x: sz.width * 0.5, y: sz.height * 0.58)
                let startDeg = 160.0
                let sweepDeg = 220.0
                let endDeg = startDeg + sweepDeg
                let activeEndDeg = startDeg + sweepDeg * clamped

                var track = Path()
                track.addArc(center: center, radius: radius, startAngle: .degrees(startDeg), endAngle: .degrees(endDeg), clockwise: false)
                ctx.stroke(
                    track,
                    with: .color(CadenceStudioPalette.ink.opacity(dark ? 0.11 : 0.08)),
                    style: StrokeStyle(lineWidth: 8.5, lineCap: .round)
                )

                if let optStart = optimalZoneStartNorm {
                    var optArc = Path()
                    optArc.addArc(
                        center: center,
                        radius: radius + 7.5,
                        startAngle: .degrees(startDeg + sweepDeg * optStart),
                        endAngle: .degrees(endDeg),
                        clockwise: false
                    )
                    ctx.stroke(
                        optArc,
                        with: .color(CadenceStudioPalette.mintCalm.opacity((dark ? 0.44 : 0.35) * revealProgress)),
                        style: StrokeStyle(lineWidth: 2.4, lineCap: .round)
                    )
                }

                if clamped > 0.005 {
                    var active = Path()
                    active.addArc(center: center, radius: radius, startAngle: .degrees(startDeg), endAngle: .degrees(activeEndDeg), clockwise: false)
                    ctx.stroke(
                        active,
                        with: .linearGradient(
                            Gradient(colors: [accent.opacity(0.45), accent]),
                            startPoint: CGPoint(x: center.x - radius, y: center.y),
                            endPoint: CGPoint(x: center.x + radius, y: center.y - radius * 0.4)
                        ),
                        style: StrokeStyle(lineWidth: 8.5, lineCap: .round)
                    )

                    let rad = activeEndDeg * .pi / 180.0
                    let tip = CGPoint(x: center.x + CGFloat(cos(rad)) * radius, y: center.y + CGFloat(sin(rad)) * radius)
                    ctx.fill(Path(ellipseIn: CGRect(x: tip.x - 9, y: tip.y - 9, width: 18, height: 18)), with: .color(accent.opacity(0.24)))
                    let dot = CGRect(x: tip.x - 4.6, y: tip.y - 4.6, width: 9.2, height: 9.2)
                    ctx.fill(Path(ellipseIn: dot), with: .color(accent))
                    ctx.stroke(Path(ellipseIn: dot), with: .color(CadenceStudioPalette.stageWell), lineWidth: 2.0)
                }
            }

            VStack(spacing: 4) {
                HStack(alignment: unitSystemImage != nil ? .center : .firstTextBaseline, spacing: 3) {
                    Text(valueText)
                        .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(CadenceStudioPalette.ink)
                        .contentTransition(.numericText())

                    if let unitSystemImage {
                        Image(systemName: unitSystemImage)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(accent)
                            .offset(y: 1)
                    } else if !unitText.isEmpty {
                        Text(unitText)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    }
                }

                if !badgeText.isEmpty {
                    Text(badgeText)
                        .font(.system(size: 11.5, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(badgeColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(badgeColor.opacity(dark ? 0.16 : 0.10), in: Capsule())
                }
            }
            .offset(y: 12)
        }
        .frame(height: 138)
    }
}

private struct RunningBiomechanicsDetailCanvas: View, Animatable {
    let metricID: String
    let values: [Double]
    let focusIndex: Int
    let isScrubbing: Bool
    let avgVal: Double
    let tint: Color
    let dark: Bool
    var revealProgress: CGFloat
    let formatNumber: (Double) -> String

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    var body: some View {
        Canvas { ctx, sz in
            let leftPad: CGFloat = 4
            let rightPad: CGFloat = 34
            let topPad: CGFloat = 10
            let bottomPad: CGFloat = 10
            let pW = max(1, sz.width - leftPad - rightPad)
            let pH = max(1, sz.height - topPad - bottomPad)
            let baseY = topPad + pH
            let prog = min(1.0, max(0.0, revealProgress))

            let (lo, hi): (Double, Double) = {
                let rawLo = values.min() ?? 0
                let rawHi = values.max() ?? 1
                switch metricID {
                case "cadence":
                    return (min(155.0, rawLo - 6), max(195.0, rawHi + 6))
                case "stride":
                    let l = max(0.40, rawLo - 0.10)
                    return (l, max(l + 0.30, rawHi + 0.10))
                case "gct":
                    return (min(195.0, rawLo - 12), max(285.0, rawHi + 12))
                case "vo":
                    return (min(4.8, rawLo - 1.0), max(11.4, rawHi + 1.0))
                default:
                    let pad = max(rawHi * 0.08, (rawHi - rawLo) * 0.22, 0.2)
                    let l = max(0, rawLo - pad)
                    return (l, max(l + 1, rawHi + pad))
                }
            }()
            let span = max(0.001, hi - lo)
            func yPos(_ v: Double) -> CGFloat {
                topPad + (1.0 - CGFloat(min(1, max(0, (v - lo) / span)))) * pH
            }

            if metricID == "cadence" {
                let bTop = yPos(185.0)
                let bBot = yPos(170.0)
                ctx.fill(
                    Path(roundedRect: CGRect(x: leftPad, y: bTop, width: pW, height: max(4, bBot - bTop)), cornerRadius: 6),
                    with: .color(tint.opacity((dark ? 0.15 : 0.10) * Double(prog)))
                )
            } else if metricID == "gct" {
                let bTop = yPos(265.0)
                let bBot = yPos(210.0)
                ctx.fill(
                    Path(roundedRect: CGRect(x: leftPad, y: bTop, width: pW, height: max(4, bBot - bTop)), cornerRadius: 6),
                    with: .color(CadenceStudioPalette.mintCalm.opacity((dark ? 0.14 : 0.09) * Double(prog)))
                )
            } else if metricID == "vo" {
                let bTop = yPos(10.0)
                let bBot = yPos(6.0)
                ctx.fill(
                    Path(roundedRect: CGRect(x: leftPad, y: bTop, width: pW, height: max(4, bBot - bTop)), cornerRadius: 6),
                    with: .color(tint.opacity((dark ? 0.14 : 0.09) * Double(prog)))
                )
            }

            for tick in [lo, (lo + hi) * 0.5, hi] {
                SleepDetailChartGeometry.drawGridLine(&ctx, y: yPos(tick), leftPad: leftPad, plotW: pW, label: formatNumber(tick), dark: dark)
            }

            if metricID == "stride" {
                var ruler = Path()
                ruler.move(to: CGPoint(x: leftPad, y: baseY))
                ruler.addLine(to: CGPoint(x: leftPad + pW, y: baseY))
                ctx.stroke(ruler, with: .color(CadenceStudioPalette.secondaryInk.opacity(dark ? 0.34 : 0.24)), lineWidth: 1.0)
                for tIdx in 0...8 {
                    let tx = leftPad + CGFloat(tIdx) / 8.0 * pW
                    var tick = Path()
                    tick.move(to: CGPoint(x: tx, y: baseY))
                    tick.addLine(to: CGPoint(x: tx, y: baseY + 4))
                    ctx.stroke(tick, with: .color(CadenceStudioPalette.secondaryInk.opacity(0.30)), lineWidth: 0.9)
                }
            }

            let ay = yPos(avgVal)
            var avgLine = Path()
            avgLine.move(to: CGPoint(x: leftPad, y: ay))
            avgLine.addLine(to: CGPoint(x: leftPad + pW, y: ay))
            ctx.stroke(avgLine, with: .color(CadenceStudioPalette.secondaryInk.opacity(0.42)), style: StrokeStyle(lineWidth: 1.0, dash: [4, 3]))

            let count = values.count
            let slotW = SleepDetailChartGeometry.slotWidth(count: count, plotW: pW)
            let coords: [CGPoint] = values.enumerated().map { idx, v in
                let cx = SleepDetailChartGeometry.slotX(idx, count: count, leftPad: leftPad, plotW: pW)
                return CGPoint(x: cx, y: yPos(v))
            }

            if isScrubbing, coords.indices.contains(focusIndex) {
                SleepDetailChartGeometry.drawCursor(&ctx, x: coords[focusIndex].x, top: topPad, bottom: baseY, color: tint)
            }

            switch metricID {
            case "stride":
                ctx.drawLayer { layer in
                    layer.clip(to: Path(CGRect(x: leftPad - 6, y: 0, width: (pW + 12) * prog, height: sz.height)))
                    if coords.count >= 2 {
                        let segs = SmoothCurveGeometry.segments(through: coords)
                        let area = SmoothCurveGeometry.areaPath(segments: segs, baselineY: baseY)
                        layer.fill(
                            area,
                            with: .linearGradient(
                                Gradient(colors: [tint.opacity(dark ? 0.28 : 0.18), .clear]),
                                startPoint: CGPoint(x: leftPad, y: topPad),
                                endPoint: CGPoint(x: leftPad, y: baseY)
                            )
                        )
                        var curve = Path()
                        curve.move(to: segs[0].from)
                        for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
                        layer.stroke(curve, with: .color(tint.opacity(0.95)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    }
                    for (idx, p) in coords.enumerated() {
                        let isFocus = idx == focusIndex
                        let dimmed = isScrubbing && !isFocus
                        if isFocus {
                            layer.fill(Path(ellipseIn: CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16)), with: .color(tint.opacity(0.24)))
                        }
                        SleepDetailChartGeometry.drawDot(&layer, at: p, radius: isFocus ? 4.8 : 3.0, color: tint.opacity(dimmed ? 0.35 : 1.0), ringWidth: isFocus ? 2.0 : 1.3)
                    }
                }

            case "gct":
                let capW = min(11, max(4.5, slotW * 0.42))
                for (idx, p) in coords.enumerated() {
                    let isFocus = idx == focusIndex
                    let dimmed = isScrubbing && !isFocus
                    let animTop = baseY - (baseY - p.y) * prog
                    let rect = CGRect(x: p.x - capW * 0.5, y: animTop, width: capW, height: max(4, baseY - animTop))
                    ctx.fill(
                        Path(roundedRect: rect, cornerRadius: capW * 0.5),
                        with: .color(tint.opacity(dimmed ? 0.16 : (isFocus ? (dark ? 0.46 : 0.34) : (dark ? 0.24 : 0.16))))
                    )
                }
                ctx.drawLayer { layer in
                    layer.clip(to: Path(CGRect(x: leftPad - 6, y: 0, width: (pW + 12) * prog, height: sz.height)))
                    if coords.count >= 2 {
                        let segs = SmoothCurveGeometry.segments(through: coords)
                        var curve = Path()
                        curve.move(to: segs[0].from)
                        for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
                        layer.stroke(curve, with: .color(tint.opacity(0.92)), style: StrokeStyle(lineWidth: 2.1, lineCap: .round))
                    }
                    for (idx, p) in coords.enumerated() {
                        let isFocus = idx == focusIndex
                        let dimmed = isScrubbing && !isFocus
                        if isFocus {
                            layer.fill(Path(ellipseIn: CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16)), with: .color(tint.opacity(0.22)))
                        }
                        SleepDetailChartGeometry.drawDot(&layer, at: p, radius: isFocus ? 4.8 : 3.0, color: tint.opacity(dimmed ? 0.35 : 1.0), ringWidth: isFocus ? 2.0 : 1.3)
                    }
                }

            case "vo":
                for (idx, p) in coords.enumerated() {
                    let isFocus = idx == focusIndex
                    let animTop = baseY - (baseY - p.y) * prog
                    var caliper = Path()
                    caliper.move(to: CGPoint(x: p.x, y: baseY))
                    caliper.addLine(to: CGPoint(x: p.x, y: animTop))
                    ctx.stroke(
                        caliper,
                        with: .color(tint.opacity(isFocus ? 0.62 : 0.28)),
                        style: StrokeStyle(lineWidth: isFocus ? 1.6 : 1.2, dash: [2.5, 2.5])
                    )
                }
                ctx.drawLayer { layer in
                    layer.clip(to: Path(CGRect(x: leftPad - 6, y: 0, width: (pW + 12) * prog, height: sz.height)))
                    if coords.count >= 2 {
                        let segs = SmoothCurveGeometry.segments(through: coords)
                        var curve = Path()
                        curve.move(to: segs[0].from)
                        for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
                        layer.stroke(curve, with: .color(tint.opacity(0.95)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    }
                    for (idx, p) in coords.enumerated() {
                        let isFocus = idx == focusIndex
                        let dimmed = isScrubbing && !isFocus
                        if isFocus {
                            layer.fill(Path(ellipseIn: CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16)), with: .color(tint.opacity(0.24)))
                        }
                        SleepDetailChartGeometry.drawDot(&layer, at: p, radius: isFocus ? 4.8 : 3.0, color: tint.opacity(dimmed ? 0.35 : 1.0), ringWidth: isFocus ? 2.0 : 1.3)
                    }
                }

            default:
                let barW = min(15, max(5, slotW * 0.52))
                for (idx, p) in coords.enumerated() {
                    let isFocus = idx == focusIndex
                    let dimmed = isScrubbing && !isFocus
                    let animTop = baseY - (baseY - p.y) * prog
                    let rect = CGRect(x: p.x - barW * 0.5, y: animTop, width: barW, height: max(5, baseY - animTop))
                    ctx.fill(
                        Path(roundedRect: rect, cornerRadius: barW * 0.5),
                        with: .linearGradient(
                            Gradient(colors: [
                                tint.opacity(dimmed ? 0.28 : (isFocus ? 0.96 : 0.72)),
                                tint.opacity(dimmed ? 0.12 : (isFocus ? 0.36 : 0.22)),
                            ]),
                            startPoint: CGPoint(x: p.x, y: animTop),
                            endPoint: CGPoint(x: p.x, y: baseY)
                        )
                    )
                    if isFocus && prog > 0.25 {
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 7.5, y: animTop - 7.5, width: 15, height: 15)), with: .color(tint.opacity(0.24)))
                        SleepDetailChartGeometry.drawDot(&ctx, at: CGPoint(x: p.x, y: animTop), radius: 4.4, color: tint, ringWidth: 1.8)
                    }
                }
            }
        }
    }
}

private struct SheetPresentationSettledObserver: UIViewControllerRepresentable {
    let onSettled: @MainActor () -> Void

    func makeUIViewController(context: Context) -> ObserverController {
        ObserverController(onSettled: onSettled)
    }

    func updateUIViewController(_ uiViewController: ObserverController, context: Context) {
        uiViewController.onSettled = onSettled
    }

    final class ObserverController: UIViewController {
        var onSettled: @MainActor () -> Void
        private let createdAt = Date()
        private var hasFired = false
        private var isWaiting = false
        private var fallbackTask: Task<Void, Never>?

        init(onSettled: @escaping @MainActor () -> Void) {
            self.onSettled = onSettled
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        deinit {
            fallbackTask?.cancel()
        }

        override func loadView() {
            let v = UIView(frame: .zero)
            v.isUserInteractionEnabled = false
            v.backgroundColor = .clear
            self.view = v
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            if parent != nil {
                scheduleIfReady(didAppear: false)
            }
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            scheduleIfReady(didAppear: false)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            scheduleIfReady(didAppear: true)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            if isBeingDismissed || parent?.isBeingDismissed == true || navigationController?.isBeingDismissed == true {
                fallbackTask?.cancel()
                fallbackTask = nil
            }
        }

        private func scheduleIfReady(didAppear: Bool) {
            guard !hasFired, !isWaiting else { return }
            if let coordinator = activeTransitionCoordinator() {
                hookCoordinator(coordinator)
                return
            }
            guard didAppear else { return }

            let elapsed = Date().timeIntervalSince(createdAt)
            if elapsed < 0.15 {
                isWaiting = true
                fallbackTask = Task { @MainActor [weak self] in
                    await Task.yield()
                    guard let self, !Task.isCancelled, !self.hasFired else { return }
                    if let coordinator = self.activeTransitionCoordinator() {
                        self.isWaiting = false
                        self.hookCoordinator(coordinator)
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(360))
                    guard !Task.isCancelled else { return }
                    self.fireOnce()
                }
            } else {
                fireOnce()
            }
        }

        private func hookCoordinator(_ coordinator: UIViewControllerTransitionCoordinator) {
            isWaiting = true
            coordinator.animate(alongsideTransition: nil) { [weak self] context in
                guard !context.isCancelled else { return }
                Task { @MainActor [weak self] in
                    self?.fireOnce()
                }
            }
            // Safety watchdog in case a non-standard transition interrupts completion delivery.
            fallbackTask?.cancel()
            fallbackTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(700))
                guard let self, !Task.isCancelled, !self.hasFired, self.view.window != nil else { return }
                self.fireOnce()
            }
        }

        private func activeTransitionCoordinator() -> UIViewControllerTransitionCoordinator? {
            var cursor: UIViewController? = self
            while let vc = cursor {
                if let coord = vc.transitionCoordinator {
                    return coord
                }
                if vc.isBeingPresented, let presentingCoord = vc.presentingViewController?.transitionCoordinator {
                    return presentingCoord
                }
                cursor = vc.parent
            }
            return nil
        }

        @MainActor
        private func fireOnce() {
            guard !hasFired else { return }
            hasFired = true
            fallbackTask?.cancel()
            fallbackTask = nil
            onSettled()
        }
    }
}

private extension View {
    /// Fires `action` once after the enclosing `.sheet` presentation animation finishes settling,
    /// ensuring internal chart/card entrance animations play after the sheet rises from the bottom.
    func onSheetPresentationSettled(reduceMotion: Bool, perform action: @escaping @MainActor () -> Void) -> some View {
        self.background {
            if !reduceMotion {
                SheetPresentationSettledObserver(onSettled: action)
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .onAppear {
            if reduceMotion {
                action()
            }
        }
    }
}

private struct RunningMetricDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let card: RunningMetricCardData
    let workouts: [RunningWorkoutRecord]
    let onHaptic: () -> Void

    @State private var scrubbedIndex: Int? = nil
    @State private var revealProgress: CGFloat = 0
    @State private var contentAppeared = false

    private var dark: Bool { colorScheme == .dark }
    private var tint: Color { RunningSquareChartTile.tintColor(for: card.tintKind) }
    private var shortUnit: String { RunningSquareChartTile.shortUnit(for: card) }

    private struct RunPoint: Identifiable {
        let id: UUID
        let date: Date
        let value: Double
    }

    private var series: [RunPoint] {
        let extracted: [RunPoint] = workouts.compactMap { w in
            let v: Double?
            switch card.id {
            case "cadence": v = w.cadenceSpm
            case "stride": v = w.strideLengthMeters
            case "gct": v = w.groundContactTimeMs
            case "vo": v = w.verticalOscillationCm
            case "power": v = w.runningPowerWatts
            case "energy": v = w.activeEnergyKcal
            default: v = nil
            }
            guard let val = v, val > 0 else { return nil }
            return RunPoint(id: w.id, date: w.startDate, value: val)
        }
        return Array(extracted.sorted { $0.date < $1.date }.suffix(16))
    }

    private func formatNumber(_ v: Double) -> String {
        switch card.id {
        case "stride": return String(format: "%.2f", v)
        case "vo": return String(format: "%.1f", v)
        default: return "\(Int(v.rounded()))"
        }
    }

    private var referenceBandText: String? {
        switch card.id {
        case "cadence": "170–185 spm"
        case "gct": "210–265 ms"
        case "vo": "6.0–10.0 cm"
        default: nil
        }
    }

    var body: some View {
        let pts = series
        let focused = scrubbedIndex.flatMap { pts.indices.contains($0) ? pts[$0] : nil }
        let values = pts.map(\.value)
        let avgVal = values.isEmpty ? (Double(card.valueText) ?? 0) : values.reduce(0, +) / Double(values.count)
        let minVal = values.min()
        let maxVal = values.max()
        let latestVal = values.last
        let displayText = focused.map { formatNumber($0.value) } ?? card.valueText
        let eyebrow = focused.map { StudioDateFormatters.monthDayTime.string(from: $0.date) } ?? card.subtitle
        let powerDialNorm: Double = {
            if let f = focused, let lo = minVal, let hi = maxVal, hi > lo + 1 {
                return min(0.95, max(0.14, 0.22 + 0.68 * ((f.value - lo) / (hi - lo))))
            }
            return card.normalizedPosition ?? 0.58
        }()

        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .center, spacing: 10) {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 5) {
                                    Circle().fill(tint).frame(width: 6, height: 6)
                                    Text(eyebrow)
                                        .font(.caption.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(focused != nil ? tint : CadenceStudioPalette.secondaryInk)
                                }

                                if card.id != "power" {
                                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                                        Text(displayText)
                                            .font(.system(size: 32, weight: .bold, design: .rounded).monospacedDigit())
                                            .foregroundStyle(CadenceStudioPalette.ink)
                                            .contentTransition(.numericText())
                                        Text(shortUnit)
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                    }
                                }
                            }

                            Spacer(minLength: 4)

                            if focused != nil {
                                Button {
                                    onHaptic()
                                    CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                                        scrubbedIndex = nil
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text("还原").font(.caption2.weight(.bold))
                                        Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold))
                                    }
                                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(CadenceStudioPalette.canvas, in: Capsule())
                                    .overlay {
                                        Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                                    }
                                }
                                .buttonStyle(CadencePressStyle(scale: 0.94))
                            } else if let refBand = referenceBandText {
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("常见范围")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                    Text(refBand)
                                        .font(.caption.monospacedDigit().weight(.bold))
                                        .foregroundStyle(tint)
                                }
                            } else if let latestVal {
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("最近一次")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                    Text("\(formatNumber(latestVal)) \(shortUnit)")
                                        .font(.caption.monospacedDigit().weight(.bold))
                                        .foregroundStyle(CadenceStudioPalette.ink)
                                }
                            }
                        }

                        if card.id == "power" {
                            StudioOpenArcDial(
                                norm: powerDialNorm,
                                revealProgress: Double(revealProgress),
                                valueText: displayText,
                                unitText: shortUnit,
                                badgeText: card.rangeNote,
                                accent: tint,
                                badgeColor: tint,
                                dark: dark
                            )
                        }

                        Rectangle().fill(CadenceStudioPalette.hairline).frame(height: 0.75)

                        if !pts.isEmpty {
                            VStack(spacing: 6) {
                                GeometryReader { geo in
                                    let leftPad: CGFloat = 4
                                    let rightPad: CGFloat = 34
                                    let plotW = max(1, geo.size.width - leftPad - rightPad)

                                    RunningBiomechanicsDetailCanvas(
                                        metricID: card.id,
                                        values: values,
                                        focusIndex: scrubbedIndex ?? (pts.count - 1),
                                        isScrubbing: scrubbedIndex != nil,
                                        avgVal: avgVal,
                                        tint: tint,
                                        dark: dark,
                                        revealProgress: revealProgress,
                                        formatNumber: formatNumber
                                    )
                                    .overlay {
                                        StudioTapToInspectScrubOverlay(
                                            isInspecting: scrubbedIndex != nil,
                                            onTap: { pt in
                                                let slot = SleepDetailChartGeometry.slotWidth(count: pts.count, plotW: plotW)
                                                let idx = min(pts.count - 1, max(0, Int(floor((pt.x - leftPad) / max(1, slot)))))
                                                onHaptic()
                                                CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                                                    scrubbedIndex = (scrubbedIndex == idx) ? nil : idx
                                                }
                                            },
                                            onScrub: { pt in
                                                guard scrubbedIndex != nil else { return }
                                                let slot = SleepDetailChartGeometry.slotWidth(count: pts.count, plotW: plotW)
                                                let idx = min(pts.count - 1, max(0, Int(floor((pt.x - leftPad) / max(1, slot)))))
                                                if idx != scrubbedIndex {
                                                    scrubbedIndex = idx
                                                    onHaptic()
                                                }
                                            },
                                            onVerticalScrollExit: {}
                                        )
                                    }
                                }
                                .frame(height: card.id == "power" ? 132 : 168)

                                HStack {
                                    if let first = pts.first {
                                        Text(StudioDateFormatters.monthDay.string(from: first.date))
                                            .font(.system(size: 9.5, weight: .medium, design: .rounded).monospacedDigit())
                                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                    }
                                    Spacer()
                                    if let last = pts.last, pts.count > 1 {
                                        Text(StudioDateFormatters.monthDay.string(from: last.date))
                                            .font(.system(size: 9.5, weight: .medium, design: .rounded).monospacedDigit())
                                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                    }
                                }
                                .padding(.leading, 4)
                                .padding(.trailing, 34)
                            }
                        }
                    }
                    .padding(16)
                    .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(focused != nil ? tint.opacity(dark ? 0.50 : 0.36) : CadenceStudioPalette.hairline, lineWidth: focused != nil ? 1.15 : 0.75)
                    }

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        factTile("平均", "\(formatNumber(avgVal)) \(shortUnit)")
                        factTile("最近一次", latestVal.map { "\(formatNumber($0)) \(shortUnit)" } ?? "—")
                        factTile("最低 – 最高", (minVal != nil && maxVal != nil) ? "\(formatNumber(minVal!))–\(formatNumber(maxVal!)) \(shortUnit)" : "—")
                        factTile("记录次数", "\(pts.count) 次")
                    }
                    .opacity(contentAppeared ? 1 : 0)
                    .offset(y: contentAppeared ? 0 : 10)

                    StudioMetricGuideCard(
                        guide: StudioHealthEditorial.runningGuide(for: card.id),
                        accent: tint
                    )
                    .opacity(contentAppeared ? 1 : 0)
                    .offset(y: contentAppeared ? 0 : 14)
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 32)
            }
            .background(CadenceStudioPalette.canvas.ignoresSafeArea())
            .navigationTitle(card.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .onSheetPresentationSettled(reduceMotion: reduceMotion) {
                triggerEntrance()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(CadenceStudioPalette.canvas)
    }

    private func triggerEntrance() {
        guard !reduceMotion else {
            revealProgress = 1.0
            contentAppeared = true
            return
        }
        revealProgress = 0.0
        contentAppeared = false
        withAnimation(.spring(response: 0.68, dampingFraction: 0.84)) {
            revealProgress = 1.0
        }
        withAnimation(.spring(response: 0.54, dampingFraction: 0.86).delay(0.06)) {
            contentAppeared = true
        }
    }

    private func factTile(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(CadenceStudioPalette.secondaryInk)
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(CadenceStudioPalette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
    }
}

// MARK: - Single Workout Detail Sheet (Route Map + Scroll-Safe Curves + Global Tiles)

private struct RunningWorkoutDetailSheet: View {
    @Environment(HealthStore.self) private var healthStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let workout: RunningWorkoutRecord

    @State private var detail: RunningWorkoutDetailPayload?
    @State private var isLoadingDetail = true
    @State private var sheetSettled = false

    private var singleWorkoutBioCards: [RunningMetricCardData] {
        RunningAnalyticsEngine.buildBiomechanicsCards(from: [workout], scopeLabel: "本次")
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    if let detail, detail.routePoints.count >= 2 {
                        RunningRouteMapCard(
                            coordinates: detail.routePoints,
                            distanceText: workout.formattedDistanceShort,
                            elevationText: workout.elevationAscendedMeters.map { "爬升 \(Int($0.rounded())) m" }
                        )
                    } else if isLoadingDetail && !workout.isIndoor {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("加载路线中…")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }

                    // Clean Distance Header
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(StudioDateFormatters.yearMonthDayTime.string(from: workout.startDate))
                                .font(.caption.monospacedDigit().weight(.medium))
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(workout.distanceKm.map { String(format: "%.2f", $0) } ?? "—")
                                    .font(.system(size: 38, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(CadenceStudioPalette.ink)
                                Text("公里")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                            }
                        }
                        Spacer()
                        Text(workout.isIndoor ? "室内" : "户外")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(CadenceStudioPalette.violetAdaptive.opacity(colorScheme == .dark ? 0.18 : 0.10), in: Capsule())
                    }
                    .padding(16)
                    .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                    }

                    // Global-Style 2x2 Primary Telemetry Grid
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        CadenceGlobalMetricTile(
                            title: "时长",
                            value: workout.formattedDuration,
                            accent: CadenceStudioPalette.ink,
                            systemImage: "clock.fill"
                        )
                        CadenceGlobalMetricTile(
                            title: "配速",
                            value: workout.paceSecondsPerKm.map { RunningWorkoutRecord.formatPace($0, includeUnit: false) } ?? "—",
                            unit: workout.paceSecondsPerKm != nil ? "/km" : "",
                            accent: CadenceStudioPalette.mintCalm,
                            systemImage: "speedometer"
                        )
                        CadenceGlobalMetricTile(
                            title: "心率",
                            value: workout.averageHeartRate.map { "\(Int($0.rounded()))" } ?? "—",
                            unit: workout.averageHeartRate != nil ? "bpm" : "",
                            accent: CadenceStudioPalette.coralOverload,
                            systemImage: "heart.fill"
                        )
                        CadenceGlobalMetricTile(
                            title: "热量",
                            value: workout.activeEnergyKcal.map { "\(Int($0.rounded()))" } ?? "—",
                            unit: workout.activeEnergyKcal != nil ? "kcal" : "",
                            accent: CadenceStudioPalette.tangerine,
                            systemImage: "flame.fill"
                        )
                    }

                    if let detail {
                        if detail.heartRateSeries.count >= 2 {
                            WorkoutSeriesCurveCard(
                                title: "心率走势",
                                unit: "bpm",
                                points: detail.heartRateSeries,
                                totalDuration: workout.duration,
                                accent: CadenceStudioPalette.coralOverload,
                                invertedY: false,
                                canAnimate: sheetSettled,
                                formatValue: { "\(Int($0.rounded())) bpm" },
                                formatTick: { "\(Int($0.rounded()))" }
                            )
                        }

                        if detail.paceSeries.count >= 2 {
                            WorkoutSeriesCurveCard(
                                title: "配速走势",
                                unit: "/km",
                                points: detail.paceSeries,
                                totalDuration: workout.duration,
                                accent: CadenceStudioPalette.violetAdaptive,
                                invertedY: true,
                                canAnimate: sheetSettled,
                                formatValue: { RunningWorkoutRecord.formatPace($0) },
                                formatTick: { RunningWorkoutRecord.formatPace($0, includeUnit: false) }
                            )
                        }
                    }

                    if !singleWorkoutBioCards.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("跑步数据")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(CadenceStudioPalette.ink)
                                .padding(.horizontal, 2)

                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                                ForEach(singleWorkoutBioCards) { card in
                                    RunningBiomechanicsCard(card: card)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .background(CadenceStudioPalette.canvas.ignoresSafeArea())
            .navigationTitle(workout.isIndoor ? "室内跑步" : "户外跑步")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .task(id: workout.id) {
                isLoadingDetail = true
                let loaded = await healthStore.loadRunningWorkoutDetail(for: workout)
                detail = loaded
                isLoadingDetail = false
            }
            .onSheetPresentationSettled(reduceMotion: reduceMotion) {
                sheetSettled = true
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

private struct RunningRouteMapCard: View {
    let coordinates: [RunningRouteCoordinate]
    let distanceText: String
    let elevationText: String?

    private var clCoords: [CLLocationCoordinate2D] {
        coordinates.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
    }

    private var region: MKCoordinateRegion {
        let lats = coordinates.map(\.latitude)
        let lons = coordinates.map(\.longitude)
        let minLat = lats.min() ?? 0
        let maxLat = lats.max() ?? 0
        let minLon = lons.min() ?? 0
        let maxLon = lons.max() ?? 0
        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) * 0.5,
            longitude: (minLon + maxLon) * 0.5
        )
        let span = MKCoordinateSpan(
            latitudeDelta: max(0.003, (maxLat - minLat) * 1.42),
            longitudeDelta: max(0.003, (maxLon - minLon) * 1.42)
        )
        return MKCoordinateRegion(center: center, span: span)
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Map(initialPosition: .region(region), interactionModes: [.pan, .zoom]) {
                MapPolyline(coordinates: clCoords)
                    .stroke(
                        CadenceStudioPalette.electricViolet,
                        style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round)
                    )

                if let first = clCoords.first {
                    Annotation("", coordinate: first) {
                        Circle()
                            .fill(CadenceStudioPalette.mintCalm)
                            .frame(width: 11, height: 11)
                            .overlay {
                                Circle().strokeBorder(Color.white, lineWidth: 2)
                            }
                    }
                }
                if let last = clCoords.last {
                    Annotation("", coordinate: last) {
                        Circle()
                            .fill(CadenceStudioPalette.electricViolet)
                            .frame(width: 11, height: 11)
                            .overlay {
                                Circle().strokeBorder(Color.white, lineWidth: 2)
                            }
                    }
                }
            }
            .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
            .frame(height: 224)

            HStack(spacing: 8) {
                Text(distanceText)
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(CadenceStudioPalette.ink)
                if let elevationText {
                    Text("· \(elevationText)")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(12)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
    }
}

private struct WorkoutSeriesCurveCard: View {
    @Environment(Store.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let title: String
    let unit: String
    let points: [RunningTimeSeriesPoint]
    let totalDuration: TimeInterval
    let accent: Color
    let invertedY: Bool
    var canAnimate: Bool = true
    let formatValue: (Double) -> String
    let formatTick: (Double) -> String

    @State private var focusedOffset: TimeInterval?
    @State private var revealProgress: CGFloat = 0
    @State private var hasRevealed = false

    private var trendPoints: [RunningTrendPoint] {
        points.map { pt in
            RunningTrendPoint(
                id: String(format: "%.1f", pt.offsetSeconds),
                date: Date(timeIntervalSince1970: pt.offsetSeconds),
                label: RunningWorkoutRecord.formatDuration(pt.offsetSeconds),
                value: pt.value,
                workoutCount: 1,
                workoutId: nil
            )
        }
    }

    private var focusedPoint: RunningTrendPoint? {
        guard let focusedOffset else { return nil }
        let targetID = String(format: "%.1f", focusedOffset)
        return trendPoints.first(where: { $0.id == targetID })
    }

    private var bounds: (min: Double, max: Double) {
        let vals = points.map(\.value)
        guard let lo = vals.min(), let hi = vals.max() else { return (0, 1) }
        let span = max(1.0, hi - lo)
        return (max(0, lo - span * 0.14), hi + span * 0.14)
    }

    var body: some View {
        let b = bounds
        let list = trendPoints
        let avgVal = points.reduce(0.0) { $0 + $1.value } / Double(max(1, points.count))

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(CadenceStudioPalette.ink)
                Spacer()
                if let active = focusedPoint {
                    Text("\(active.label) · \(formatValue(active.value))")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(CadenceStudioPalette.canvas, in: Capsule())
                } else {
                    Text(formatValue(avgVal))
                        .font(.subheadline.monospacedDigit().weight(.bold))
                        .foregroundStyle(accent)
                }
            }

            GeometryReader { geo in
                let leftPad: CGFloat = 6
                let rightPad: CGFloat = 38
                let plotW = max(1, geo.size.width - leftPad - rightPad)

                RunningSmoothCurvePlot(
                    points: list,
                    focusedID: focusedPoint?.id,
                    yMin: b.min,
                    yMax: b.max,
                    invertedY: invertedY,
                    formatTick: formatTick,
                    accent: accent,
                    dark: colorScheme == .dark,
                    progress: revealProgress
                )
                .overlay {
                    StudioTapOrHoldScrubOverlay(
                        onTap: { pt in
                            guard !points.isEmpty else { return }
                            let frac = min(1, max(0, Double((pt.x - leftPad) / plotW)))
                            let idx = min(points.count - 1, max(0, Int(round(frac * Double(points.count - 1)))))
                            let next = points[idx].offsetSeconds
                            store.playHaptic(.selection)
                            focusedOffset = (focusedOffset == next) ? nil : next
                        },
                        onScrubBegin: { pt in
                            guard !points.isEmpty else { return }
                            store.playHaptic(.press)
                            let frac = min(1, max(0, Double((pt.x - leftPad) / plotW)))
                            let idx = min(points.count - 1, max(0, Int(round(frac * Double(points.count - 1)))))
                            focusedOffset = points[idx].offsetSeconds
                        },
                        onScrubMove: { pt in
                            guard !points.isEmpty else { return }
                            let frac = min(1, max(0, Double((pt.x - leftPad) / plotW)))
                            let idx = min(points.count - 1, max(0, Int(round(frac * Double(points.count - 1)))))
                            let next = points[idx].offsetSeconds
                            if focusedOffset != next {
                                store.playHaptic(.selection)
                                focusedOffset = next
                            }
                        },
                        onScrubEnd: {}
                    )
                }
            }
            .frame(height: 128)

            HStack {
                Text("00:00")
                Spacer()
                Text(RunningWorkoutRecord.formatDuration(totalDuration * 0.5))
                Spacer()
                Text(RunningWorkoutRecord.formatDuration(totalDuration))
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(CadenceStudioPalette.secondaryInk)
            .padding(.leading, 6)
            .padding(.trailing, 38)
        }
        .padding(14)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
        .onAppear {
            triggerRevealIfReady()
        }
        .onChange(of: canAnimate) { _, ready in
            if ready {
                triggerRevealIfReady()
            }
        }
    }

    private func triggerRevealIfReady() {
        guard !hasRevealed else { return }
        if reduceMotion {
            hasRevealed = true
            revealProgress = 1.0
            return
        }
        guard canAnimate else { return }
        hasRevealed = true
        revealProgress = 0.0
        withAnimation(.easeOut(duration: 0.72)) {
            revealProgress = 1.0
        }
    }
}

// MARK: - 2. 睡眠 (Compact Aurora Hero + Squeeze Stage Bar + Clickable Recovery Sheets + Smooth Trend Curve)

private enum SleepInspectedMetric: String, Identifiable {
    case sleepDuration
    case sleepScore
    case readiness
    case sleepBank
    case bedtime
    case efficiency
    case heartRateDip
    case nocturnalHRV
    case regularity
    case wristTemp

    var id: String { rawValue }
}

private enum SleepTrendMetric: String, CaseIterable, Identifiable {
    case duration
    case sleepScore
    case readiness
    case efficiency

    var id: String { rawValue }

    var label: String {
        switch self {
        case .duration: "时长"
        case .sleepScore: "质量"
        case .readiness: "电量"
        case .efficiency: "效率"
        }
    }

    var accent: Color {
        switch self {
        case .duration: CadenceStudioPalette.violetAdaptive
        case .sleepScore: CadenceStudioPalette.skyBalance
        case .readiness: CadenceStudioPalette.mintCalm
        case .efficiency: CadenceStudioPalette.acidLime
        }
    }

    func value(for night: SleepNightSummary) -> Double? {
        switch self {
        case .duration:
            return night.totalAsleepHours
        case .sleepScore:
            return night.scoreBreakdown.map { Double($0.totalScore) }
        case .readiness:
            return night.readiness.map { Double($0.score) }
        case .efficiency:
            return night.scoreBreakdown.map { $0.sleepEfficiency * 100.0 }
        }
    }

    func formatTick(_ value: Double) -> String {
        switch self {
        case .duration:
            return String(format: "%.1f时", value)
        case .sleepScore, .readiness:
            return "\(Int(value.rounded()))"
        case .efficiency:
            return "\(Int(value.rounded()))%"
        }
    }

    func formatReadout(for night: SleepNightSummary, value: Double) -> String {
        switch self {
        case .duration:
            return SleepNightSummary.formatCompactCN(night.totalAsleepSeconds)
        case .sleepScore:
            return "\(Int(value.rounded())) 分"
        case .readiness:
            return "\(Int(value.rounded())) 分"
        case .efficiency:
            return "\(Int(value.rounded()))%"
        }
    }
}

private struct SleepStudioTabView: View {
    @Environment(Store.self) private var store
    @Environment(HealthStore.self) private var healthStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let isActive: Bool
    let entranceToken: Int
    let onOpenPermissions: () -> Void

    @AppStorage("CadenceSleepShowHROverlay") private var showHROverlay = false
    @State private var selectedNightID: String?
    @State private var highlightedStage: SleepStageKind? = nil
    @State private var inspectedMetric: SleepInspectedMetric? = nil
    @State private var trendMetric: SleepTrendMetric = .duration
    @State private var hypnogramToken = 0
    @State private var curveAnimToken = 0
    @State private var numericTrigger = 0
    @State private var numericRollRevealed = true
    @State private var prevNightImpulse = 0
    @State private var nextNightImpulse = 0

    private var loadedNights: [SleepNightSummary] {
        if case let .loaded(nights) = healthStore.sleepState { return nights }
        return []
    }

    private var allSnapshotNights: [SleepNightSummary] {
        if let full = healthStore.sleepRecoverySnapshot?.nights, !full.isEmpty {
            return full
        }
        return loadedNights
    }

    private var selectedNightIndex: Int {
        if let id = selectedNightID, let idx = loadedNights.firstIndex(where: { $0.id == id }) {
            return idx
        }
        return 0
    }

    private var selectedNight: SleepNightSummary? {
        guard !loadedNights.isEmpty else { return nil }
        return loadedNights[min(loadedNights.count - 1, max(0, selectedNightIndex))]
    }

    private var hasOlderNight: Bool {
        selectedNightIndex + 1 < loadedNights.count
    }

    private var hasNewerNight: Bool {
        selectedNightIndex > 0
    }

    private func sleepScoreAccent(_ grade: SleepQualityGrade) -> Color {
        switch grade {
        case .restorative: CadenceStudioPalette.mintCalm
        case .good: CadenceStudioPalette.skyBalance
        case .fair: CadenceStudioPalette.tangerine
        case .poor: CadenceStudioPalette.coralOverload
        }
    }

    private func readinessAccent(_ grade: SleepReadinessGrade) -> Color {
        switch grade {
        case .prime: CadenceStudioPalette.mintCalm
        case .ready: CadenceStudioPalette.skyBalance
        case .steady: CadenceStudioPalette.tangerine
        case .strained: CadenceStudioPalette.coralOverload
        }
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    Color.clear
                        .frame(height: 0)
                        .id("sleep.scroll.top")

                    VStack(alignment: .leading, spacing: 18) {
                        Group {
                            switch healthStore.sleepState {
                            case .idle, .loading:
                                StudioLoadingStrip(title: "读取中")
                            case .needsAuthorization:
                                StudioHealthAuthorizeCard(module: .sleep) {
                                    Task { await healthStore.authorizeAndLoad(.sleep) }
                                }
                            case .unsupported:
                                StudioHealthEmptyCard(
                                    title: "不支持 Apple 健康",
                                    showPermissionCheck: false,
                                    onCheckPermission: {}
                                )
                            case .failed:
                                StudioHealthEmptyCard(
                                    title: "读取失败",
                                    showPermissionCheck: true,
                                    onCheckPermission: onOpenPermissions,
                                    onRetry: { Task { await healthStore.loadModule(.sleep, requestIfNeeded: false, forceRefresh: true) } }
                                )
                            case let .loaded(nights):
                                if nights.isEmpty {
                                    StudioHealthEmptyCard(
                                        title: "暂无睡眠记录",
                                        showPermissionCheck: true,
                                        onCheckPermission: onOpenPermissions,
                                        onRetry: { Task { await healthStore.loadModule(.sleep, requestIfNeeded: false, forceRefresh: true) } }
                                    )
                                } else {
                                    if let active = selectedNight {
                                        SleepHypnogramCard(
                                            night: active,
                                            isActive: isActive,
                                            animationToken: entranceToken &+ hypnogramToken,
                                            numericRollRevealed: numericRollRevealed,
                                            numericTrigger: numericTrigger,
                                            showHROverlay: $showHROverlay,
                                            dark: colorScheme == .dark,
                                            highlightedStage: $highlightedStage,
                                            onScrubHaptic: { store.playHaptic(.selection) }
                                        )

                                        sleepRecoverySection(active)
                                            .studioScrollReveal(reduced: reduceMotion)
                                    }

                                    SleepSmoothTrendCard(
                                        nights: nights,
                                        selectedNightID: selectedNight?.id,
                                        selectedMetric: $trendMetric,
                                        isActive: isActive,
                                        animationToken: entranceToken &+ curveAnimToken,
                                        dark: colorScheme == .dark,
                                        onTickHaptic: { store.playHaptic(.selection) },
                                        onActivateNight: { target in
                                            selectNight(target)
                                        }
                                    )
                                    .studioScrollReveal(reduced: reduceMotion)
                                }
                            }
                        }

                        StudioHealthFAQSection(
                            title: "常见问题",
                            items: StudioHealthEditorial.sleepFAQs,
                            accent: CadenceStudioPalette.violetAdaptive,
                            resetToken: entranceToken,
                            onToggleHaptic: { store.playHaptic(.selection) }
                        )
                        .studioScrollReveal(reduced: reduceMotion)

                        StudioAlgorithmDirectorySection(
                            title: "算法说明",
                            categories: StudioHealthEditorial.sleepAlgorithmCategories,
                            linkColor: CadenceStudioPalette.mintCalm,
                            resetToken: entranceToken,
                            onTapHaptic: { store.playHaptic(.selection) }
                        )
                        .studioScrollReveal(reduced: reduceMotion)

                        SleepAlgorithmResearchEntryCard(
                            resetToken: entranceToken,
                            onHaptic: { store.playHaptic(.selection) }
                        )
                        .equatable()
                        .studioScrollReveal(reduced: reduceMotion)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 92)
                }
            }
            .refreshable {
                await healthStore.loadModule(.sleep, requestIfNeeded: false, forceRefresh: true)
                hypnogramToken &+= 1
                curveAnimToken &+= 1
                replaySleepEntrance(rollFromZero: true)
            }
            .onChange(of: entranceToken) { _, _ in
                selectedNightID = nil
                highlightedStage = nil
                trendMetric = .duration
                inspectedMetric = nil
                hypnogramToken &+= 1
                curveAnimToken &+= 1
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    scrollProxy.scrollTo("sleep.scroll.top", anchor: .top)
                }
                replaySleepEntrance(rollFromZero: true)
            }
            .onChange(of: isActive) { _, active in
                guard active else { return }
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    scrollProxy.scrollTo("sleep.scroll.top", anchor: .top)
                }
            }
            .onAppear {
                replaySleepEntrance(rollFromZero: true)
            }
            .sheet(item: $inspectedMetric) { metric in
                if let active = selectedNight {
                    SleepMetricDetailSheet(
                        metric: metric,
                        night: active,
                        allNights: allSnapshotNights,
                        snapshot: healthStore.sleepRecoverySnapshot,
                        sleepGoalHours: healthStore.sleepGoalHours,
                        latestBankHours: healthStore.sleepRecoverySnapshot?.latestSleepBankHours ?? active.sleepBankHours ?? 0,
                        regularityMinutesSD: healthStore.sleepRecoverySnapshot?.regularityMinutesSD,
                        calibration: healthStore.sleepCalibration(for: active.id),
                        onHaptic: { store.playHaptic(.selection) },
                        onSelectNight: { chosen in
                            if loadedNights.contains(where: { $0.id == chosen.id }) {
                                selectNight(chosen)
                            }
                        },
                        onSaveCalibration: { updated in
                            Task { await healthStore.saveSleepCalibration(updated) }
                        },
                        onResetCalibration: {
                            Task { await healthStore.resetSleepCalibration(for: active.id) }
                        }
                    )
                    .tint(CadenceStudioPalette.violetAdaptive)
                }
            }
        }
    }

    private func replaySleepEntrance(rollFromZero: Bool) {
        guard !reduceMotion, isActive else {
            numericRollRevealed = true
            return
        }
        if rollFromZero {
            numericRollRevealed = false
            numericTrigger &+= 1
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(35))
            if rollFromZero {
                withAnimation(.spring(response: 0.54, dampingFraction: 0.84)) {
                    numericRollRevealed = true
                }
            }
        }
    }

    private func stepNight(older: Bool) {
        let nextIdx = older ? (selectedNightIndex + 1) : (selectedNightIndex - 1)
        guard loadedNights.indices.contains(nextIdx) else { return }
        selectNight(loadedNights[nextIdx])
    }

    private func selectNight(_ night: SleepNightSummary) {
        guard night.id != selectedNight?.id else {
            store.playHaptic(.selection)
            hypnogramToken &+= 1
            numericTrigger &+= 1
            return
        }
        store.playHaptic(.selection)
        numericTrigger &+= 1
        CadenceMotion.run(.spring(response: 0.44, dampingFraction: 0.82), reduced: reduceMotion) {
            selectedNightID = night.id
            highlightedStage = nil
        }
        hypnogramToken &+= 1
    }

    // MARK: 1. Clean Floating Night Switcher (Matches Running Tab 1:1 — Zero Surface Clash)

    private static func compactHoursMinutesValue(_ seconds: TimeInterval) -> String {
        SleepNightSummary.formatCompactCN(seconds)
    }

    // MARK: 1. Subtle Inline Night Stepper (Quietly embedded in Recovery header — zero top glare)

    private func inlineNightStepper(_ night: SleepNightSummary) -> some View {
        HStack(spacing: 6) {
            Button {
                prevNightImpulse &+= 1
                stepNight(older: true)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(hasOlderNight ? CadenceStudioPalette.secondaryInk : CadenceStudioPalette.secondaryInk.opacity(0.26))
                    .frame(width: 24, height: 24)
                    .background(CadenceStudioPalette.stageWell, in: Circle())
                    .overlay {
                        Circle().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                    }
            }
            .buttonStyle(CadencePressStyle(scale: 0.92))
            .disabled(!hasOlderNight)
            .accessibilityLabel("前一晚")

            Text(StudioDateFormatters.monthDayCN.string(from: night.nightDate))
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                .studioNumericBlur(trigger: numericTrigger, reduced: reduceMotion)

            if hasNewerNight, let newest = loadedNights.first {
                Button("昨晚") {
                    selectNight(newest)
                }
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                .buttonStyle(.plain)
            }

            Button {
                nextNightImpulse &+= 1
                stepNight(older: false)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(hasNewerNight ? CadenceStudioPalette.secondaryInk : CadenceStudioPalette.secondaryInk.opacity(0.26))
                    .frame(width: 24, height: 24)
                    .background(CadenceStudioPalette.stageWell, in: Circle())
                    .overlay {
                        Circle().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                    }
            }
            .buttonStyle(CadencePressStyle(scale: 0.92))
            .disabled(!hasNewerNight)
            .accessibilityLabel("后一晚")
        }
    }

    // MARK: 2. All-Clickable Recovery & Rhythm Modules (Includes Duration + Date Tile)

    @ViewBuilder
    private func sleepRecoverySection(_ night: SleepNightSummary) -> some View {
        let breakdown = night.scoreBreakdown
        let readiness = night.readiness
        let regSD = healthStore.sleepRecoverySnapshot?.regularityMinutesSD
        let bankVal = night.sleepBankHours ?? healthStore.sleepRecoverySnapshot?.latestSleepBankHours ?? 0
        let dark = colorScheme == .dark

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("睡眠与恢复")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(CadenceStudioPalette.ink)

                if let flag = readiness?.confounders.first {
                    Text(flag.label)
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(flag == .immuneStress ? CadenceStudioPalette.coralOverload : CadenceStudioPalette.tangerine)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(CadenceStudioPalette.stageWell, in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                        }
                } else if let phase = readiness?.calibrationPhase, phase != .personalized {
                    Text(phase.label)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }

                Spacer()

                if healthStore.sleepNeedsExpandedAuthorization {
                    Button {
                        store.playHaptic(.submit)
                        Task {
                            await healthStore.authorizeExpandedSleepMetrics()
                            hypnogramToken &+= 1
                            curveAnimToken &+= 1
                            numericTrigger &+= 1
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "heart.text.square.fill")
                                .font(.system(size: 11, weight: .semibold))
                            Text("补全权限")
                                .font(.caption.weight(.bold))
                        }
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(CadenceStudioPalette.electricViolet, in: Capsule())
                    }
                    .buttonStyle(CadencePressStyle(scale: 0.94))
                } else {
                    inlineNightStepper(night)
                }
            }

            let windowNights: [SleepNightSummary] = {
                guard !allSnapshotNights.isEmpty else { return [night] }
                if let idx = allSnapshotNights.firstIndex(where: { $0.id == night.id }) {
                    let slice = allSnapshotNights.prefix(max(7, idx + 1)).suffix(7)
                    return Array(slice.reversed())
                }
                return Array(allSnapshotNights.prefix(7).reversed())
            }()

            let hrvBand: (low: Double, high: Double) = {
                let vals = allSnapshotNights.compactMap { $0.readiness?.nocturnalHRVMilliseconds }.filter { $0 > 0 }.sorted()
                guard !vals.isEmpty else { return (28, 48) }
                let mid = vals[vals.count / 2]
                let devs = vals.map { abs($0 - mid) }.sorted()
                let mad = max(4.0, devs[devs.count / 2] * 1.4826)
                return (max(8.0, mid - mad * 0.85), mid + mad * 0.85)
            }()

            let bedtimeRec = healthStore.sleepRecoverySnapshot?.bedtimeRecommendation

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                // 1. 睡眠时长
                let durText = numericRollRevealed ? Self.compactHoursMinutesValue(night.totalAsleepSeconds) : "0分"
                let durBadge: (String, Color) = {
                    if night.hasManualTrim { return ("已校准", SleepStagePalette.color(for: .deep, dark: dark)) }
                    if night.isInferred { return ("推算", CadenceStudioPalette.tangerine) }
                    return (StudioDateFormatters.monthDayCN.string(from: night.nightDate), CadenceStudioPalette.secondaryInk)
                }()
                let durAccent = SleepStagePalette.color(for: .deep, dark: dark)
                tappableMetricTile(
                    metric: .sleepDuration,
                    title: "睡眠时长",
                    value: durText,
                    accent: durAccent,
                    systemImage: "moon.zzz.fill",
                    badgeText: durBadge.0,
                    badgeColor: durBadge.1,
                    windowNights: windowNights,
                    activeNight: night,
                    bedtimeRecommendation: bedtimeRec,
                    hrvBand: hrvBand,
                    dark: dark
                )

                // 2. 睡眠质量
                if let breakdown {
                    let sTint = sleepScoreAccent(breakdown.grade)
                    let valText = numericRollRevealed ? "\(breakdown.totalScore)" : "0"
                    tappableMetricTile(
                        metric: .sleepScore,
                        title: "睡眠质量",
                        value: valText,
                        unit: "分",
                        accent: sTint,
                        systemImage: "sparkles",
                        badgeText: breakdown.grade.label,
                        badgeColor: sTint,
                        windowNights: windowNights,
                        activeNight: night,
                        bedtimeRecommendation: bedtimeRec,
                        hrvBand: hrvBand,
                        dark: dark
                    )
                }

                // 3. 今日电量
                if let readiness {
                    let rAccent = readinessAccent(readiness.grade)
                    let valText = numericRollRevealed ? "\(readiness.score)" : "0"
                    tappableMetricTile(
                        metric: .readiness,
                        title: "今日电量",
                        value: valText,
                        unit: "分",
                        accent: rAccent,
                        systemImage: "bolt.heart.fill",
                        badgeText: readiness.grade.label,
                        badgeColor: rAccent,
                        windowNights: windowNights,
                        activeNight: night,
                        bedtimeRecommendation: bedtimeRec,
                        hrvBand: hrvBand,
                        dark: dark
                    )
                }

                // 4. 睡眠银行
                let bankAccent = bankVal < -1.0 ? CadenceStudioPalette.tangerine : CadenceStudioPalette.mintCalm
                let bankBadge: (String, Color) = {
                    if bankVal < -0.25 { return ("欠睡", CadenceStudioPalette.tangerine) }
                    if bankVal > 0.35 { return ("有盈余", CadenceStudioPalette.mintCalm) }
                    return ("正好", CadenceStudioPalette.secondaryInk)
                }()
                let bankNumStr: String = {
                    guard numericRollRevealed else { return "0" }
                    let rounded = (bankVal * 10.0).rounded() / 10.0
                    if abs(rounded) < 0.05 { return "0" }
                    return String(format: "%+.1f", rounded)
                }()
                tappableMetricTile(
                    metric: .sleepBank,
                    title: "睡眠银行",
                    value: bankNumStr,
                    unit: "小时",
                    accent: bankAccent,
                    systemImage: "hourglass",
                    badgeText: bankBadge.0,
                    badgeColor: bankBadge.1,
                    windowNights: windowNights,
                    activeNight: night,
                    bedtimeRecommendation: bedtimeRec,
                    hrvBand: hrvBand,
                    dark: dark
                )

                // 5. 今晚就寝
                if let bedtimeRec {
                    let btAccent = bedtimeRec.debtRepaymentMinutes >= 20 ? CadenceStudioPalette.violetAdaptive : CadenceStudioPalette.skyBalance
                    let btBadge = bedtimeRec.debtRepaymentMinutes >= 10 ? "补睡\(bedtimeRec.debtRepaymentMinutes)分" : "按时入睡"
                    tappableMetricTile(
                        metric: .bedtime,
                        title: "今晚就寝",
                        value: StudioDateFormatters.hourMinute.string(from: bedtimeRec.idealBedtime),
                        accent: btAccent,
                        systemImage: "bed.double.circle.fill",
                        badgeText: btBadge,
                        badgeColor: btAccent,
                        windowNights: windowNights,
                        activeNight: night,
                        bedtimeRecommendation: bedtimeRec,
                        hrvBand: hrvBand,
                        dark: dark
                    )
                }

                // 6. 入睡效率
                if let breakdown {
                    let sePct = numericRollRevealed ? Int((breakdown.sleepEfficiency * 100.0).rounded()) : 0
                    let seAccent = sePct >= 88 ? CadenceStudioPalette.skyBalance : CadenceStudioPalette.tangerine
                    let subBadge: String = {
                        if night.napTotalMinutes > 0 {
                            return "小睡\(night.napTotalMinutes)分"
                        }
                        if breakdown.significantAwakenings > 0 {
                            return "醒来\(breakdown.significantAwakenings)次"
                        }
                        return "清醒\(Int(breakdown.wasoMinutes.rounded()))分"
                    }()
                    tappableMetricTile(
                        metric: .efficiency,
                        title: "入睡效率",
                        value: "\(sePct)",
                        unit: "%",
                        accent: seAccent,
                        systemImage: "bed.double.fill",
                        badgeText: subBadge,
                        badgeColor: CadenceStudioPalette.secondaryInk,
                        windowNights: windowNights,
                        activeNight: night,
                        bedtimeRecommendation: bedtimeRec,
                        hrvBand: hrvBand,
                        dark: dark
                    )
                }

                // 7. 心率下降 / 睡眠心率
                if let dip = breakdown?.heartRateDipRatio, let sleepBPM = breakdown?.sleepingHeartRateBPM {
                    let dipPct = numericRollRevealed ? (dip * 100.0) : 0.0
                    let dipAccent = dip >= 0.10 ? CadenceStudioPalette.electricViolet : CadenceStudioPalette.tangerine
                    tappableMetricTile(
                        metric: .heartRateDip,
                        title: "心率下降",
                        value: String(format: "%.1f", max(0, dipPct)),
                        unit: "%",
                        accent: dipAccent,
                        systemImage: "heart.fill",
                        badgeText: "\(Int(sleepBPM.rounded())) bpm",
                        badgeColor: CadenceStudioPalette.secondaryInk,
                        windowNights: windowNights,
                        activeNight: night,
                        bedtimeRecommendation: bedtimeRec,
                        hrvBand: hrvBand,
                        dark: dark
                    )
                } else if let sleepBPM = breakdown?.sleepingHeartRateBPM {
                    let shownBPM = numericRollRevealed ? Int(sleepBPM.rounded()) : 0
                    tappableMetricTile(
                        metric: .heartRateDip,
                        title: "睡眠心率",
                        value: "\(shownBPM)",
                        unit: "bpm",
                        accent: CadenceStudioPalette.skyBalance,
                        systemImage: "heart.fill",
                        badgeText: breakdown?.lowestHeartRateBPM.map { "最低\(Int($0.rounded()))" } ?? "夜间",
                        badgeColor: CadenceStudioPalette.secondaryInk,
                        windowNights: windowNights,
                        activeNight: night,
                        bedtimeRecommendation: bedtimeRec,
                        hrvBand: hrvBand,
                        dark: dark
                    )
                }

                // 8. 心率变异性 (Apple Health 中文命名)
                if let hrvMs = readiness?.nocturnalHRVMilliseconds {
                    let shownMs = numericRollRevealed ? Int(hrvMs.rounded()) : 0
                    let hrvStatus: (String, Color, Color) = {
                        if hrvMs > hrvBand.high { return ("高于平时", CadenceStudioPalette.mintCalm, CadenceStudioPalette.mintCalm) }
                        if hrvMs < hrvBand.low { return ("低于平时", CadenceStudioPalette.tangerine, CadenceStudioPalette.tangerine) }
                        return ("接近平时", CadenceStudioPalette.mintCalm, CadenceStudioPalette.secondaryInk)
                    }()
                    tappableMetricTile(
                        metric: .nocturnalHRV,
                        title: "心率变异性",
                        value: "\(shownMs)",
                        unit: "ms",
                        accent: hrvStatus.1,
                        systemImage: "waveform.path.ecg",
                        badgeText: hrvStatus.0,
                        badgeColor: hrvStatus.2,
                        windowNights: windowNights,
                        activeNight: night,
                        bedtimeRecommendation: bedtimeRec,
                        hrvBand: hrvBand,
                        dark: dark
                    )
                }

                // 9. 作息规律
                if let sdMin = regSD {
                    let shownSD = numericRollRevealed ? Int(sdMin.rounded()) : 0
                    let isSteady = sdMin <= 45
                    let regAccent = isSteady ? CadenceStudioPalette.mintCalm : CadenceStudioPalette.tangerine
                    tappableMetricTile(
                        metric: .regularity,
                        title: "作息规律",
                        value: "相差\(shownSD)",
                        unit: "分",
                        accent: regAccent,
                        systemImage: "clock.badge.checkmark",
                        badgeText: isSteady ? "很稳" : "有波动",
                        badgeColor: isSteady ? CadenceStudioPalette.secondaryInk : CadenceStudioPalette.tangerine,
                        windowNights: windowNights,
                        activeNight: night,
                        bedtimeRecommendation: bedtimeRec,
                        hrvBand: hrvBand,
                        dark: dark
                    )
                }

                // 10. 夜间体征 (Apple Vitals 统一入口：血氧 + 手腕温度 + 呼吸频率)
                let spo2Val = night.spo2MedianPercent ?? readiness?.spo2MedianPercent
                let tempDelta = readiness?.wristTempDeltaCelsius
                let respVal = readiness?.respiratoryRateBrpm
                if spo2Val != nil || tempDelta != nil || respVal != nil {
                    let abnormalCount = readiness?.abnormalVitalsCount ?? 0
                    let vitalsValAndUnit: (String, String, Color) = {
                        if let t = tempDelta, abs(t) > 0.45 {
                            return (String(format: "%+.2f", numericRollRevealed ? t : 0.0), "°C", CadenceStudioPalette.coralOverload)
                        }
                        if let o2 = spo2Val, o2 < 95.0 {
                            return ("\(numericRollRevealed ? Int(o2.rounded()) : 0)", "%", CadenceStudioPalette.coralOverload)
                        }
                        if let o2 = spo2Val {
                            return ("\(numericRollRevealed ? Int(o2.rounded()) : 0)", "%", CadenceStudioPalette.skyBalance)
                        }
                        if let t = tempDelta {
                            return (String(format: "%+.2f", numericRollRevealed ? t : 0.0), "°C", CadenceStudioPalette.skyBalance)
                        }
                        if let r = respVal {
                            return (String(format: "%.1f", numericRollRevealed ? r : 0.0), "次/分", CadenceStudioPalette.skyBalance)
                        }
                        return ("—", "", CadenceStudioPalette.skyBalance)
                    }()
                    let vitalsBadge: (String, Color) = {
                        if abnormalCount >= 2 { return ("\(abnormalCount)项异常", CadenceStudioPalette.coralOverload) }
                        if abnormalCount == 1 { return ("1项偏离", CadenceStudioPalette.tangerine) }
                        if spo2Val != nil && tempDelta != nil { return ("均正常", CadenceStudioPalette.secondaryInk) }
                        if spo2Val != nil { return ("正常", CadenceStudioPalette.secondaryInk) }
                        if let r = respVal { return (String(format: "%.1f次/分", r), CadenceStudioPalette.secondaryInk) }
                        return ("正常", CadenceStudioPalette.secondaryInk)
                    }()
                    tappableMetricTile(
                        metric: .wristTemp,
                        title: "夜间体征",
                        value: vitalsValAndUnit.0,
                        unit: vitalsValAndUnit.1,
                        accent: vitalsValAndUnit.2,
                        systemImage: "lungs.fill",
                        badgeText: vitalsBadge.0,
                        badgeColor: vitalsBadge.1,
                        windowNights: windowNights,
                        activeNight: night,
                        bedtimeRecommendation: bedtimeRec,
                        hrvBand: hrvBand,
                        dark: dark
                    )
                }
            }
        }
    }

    private func tappableMetricTile(
        metric: SleepInspectedMetric,
        title: String,
        value: String,
        unit: String = "",
        accent: Color,
        systemImage: String,
        badgeText: String,
        badgeColor: Color,
        windowNights: [SleepNightSummary],
        activeNight: SleepNightSummary,
        bedtimeRecommendation: SleepBedtimeRecommendation?,
        hrvBand: (low: Double, high: Double),
        dark: Bool
    ) -> some View {
        Button {
            store.playHaptic(.selection)
            inspectedMetric = metric
        } label: {
            SleepSquareChartTile(
                metric: metric,
                title: title,
                value: value,
                unit: unit,
                accent: accent,
                systemImage: systemImage,
                badgeText: badgeText,
                badgeColor: badgeColor,
                windowNights: windowNights,
                activeNight: activeNight,
                bedtimeRecommendation: bedtimeRecommendation,
                sleepGoalHours: healthStore.sleepGoalHours,
                hrvBand: hrvBand,
                numericTrigger: numericTrigger,
                reducedMotion: reduceMotion,
                dark: dark
            )
        }
        .buttonStyle(CadencePressStyle(scale: 0.96))
    }
}

/// Square Sleep Metric Widget ("正方形磁贴 · 左上图标名称 · 中间核心图表 · 左下精敛数值"):
/// Puts domain-authentic smooth curves & physiological corridors at the heart of every card.
private struct SleepSquareChartTile: View {
    let metric: SleepInspectedMetric
    let title: String
    let value: String
    let unit: String
    let accent: Color
    let systemImage: String
    let badgeText: String
    let badgeColor: Color
    let windowNights: [SleepNightSummary]
    let activeNight: SleepNightSummary
    let bedtimeRecommendation: SleepBedtimeRecommendation?
    let sleepGoalHours: Double
    let hrvBand: (low: Double, high: Double)
    let numericTrigger: Int
    let reducedMotion: Bool
    let dark: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 1. Top-Left: Calm Icon + Title (subordinate to center chart & hero readout)
            HStack(spacing: 5.5) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)

                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(CadenceStudioPalette.ink.opacity(0.86))
                    .lineLimit(1)

                Spacer(minLength: 2)

                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.32))
            }

            // 2. Center Protagonist: Bespoke Physiological Micro-Chart
            if metric == .readiness || metric == .sleepScore || metric == .bedtime {
                ZStack {
                    SleepTileMicroChart(
                        metric: metric,
                        nights: windowNights,
                        activeNight: activeNight,
                        bedtimeRecommendation: bedtimeRecommendation,
                        sleepGoalHours: sleepGoalHours,
                        hrvBand: hrvBand,
                        accent: accent,
                        dark: dark
                    )

                    VStack(spacing: metric == .bedtime ? 3 : 2) {
                        HStack(alignment: metric == .readiness ? .center : .firstTextBaseline, spacing: 2.5) {
                            Text(value)
                                .font(.system(
                                    size: metric == .bedtime ? 22.5 : (metric == .sleepScore ? 26.5 : 28),
                                    weight: .bold,
                                    design: .rounded
                                ).monospacedDigit())
                                .foregroundStyle(value == "—" ? CadenceStudioPalette.secondaryInk : CadenceStudioPalette.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.76)
                                .contentTransition(.numericText())
                                .studioNumericBlur(trigger: numericTrigger, reduced: reducedMotion)

                            if metric == .readiness {
                                Image(systemName: "bolt.fill")
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundStyle(accent)
                                    .offset(y: 1)
                            } else if !unit.isEmpty {
                                Text(unit)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.82))
                                    .lineLimit(1)
                            }
                        }

                        if !badgeText.isEmpty {
                            Text(badgeText)
                                .font(.system(size: metric == .bedtime ? 10.5 : 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(badgeColor)
                                .lineLimit(1)
                                .minimumScaleFactor(0.84)
                        }
                    }
                    .offset(y: metric == .sleepScore ? 1 : (metric == .bedtime ? 11 : 12))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                SleepTileMicroChart(
                    metric: metric,
                    nights: windowNights,
                    activeNight: activeNight,
                    bedtimeRecommendation: bedtimeRecommendation,
                    sleepGoalHours: sleepGoalHours,
                    hrvBand: hrvBand,
                    accent: accent,
                    dark: dark
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, 3)

                // 3. Bottom-Left: Crisp Primary Numeric Readout + Quiet Trailing Status
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 2.5) {
                        Text(value)
                            .font(.system(size: 18.5, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(value == "—" ? CadenceStudioPalette.secondaryInk : CadenceStudioPalette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                            .contentTransition(.numericText())
                            .studioNumericBlur(trigger: numericTrigger, reduced: reducedMotion)

                        if !unit.isEmpty {
                            Text(unit)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.82))
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)

                    if !badgeText.isEmpty {
                        Text(badgeText)
                            .font(.system(size: 10.5, weight: .medium, design: .rounded).monospacedDigit())
                            .foregroundStyle(badgeColor)
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .aspectRatio(1.0, contentMode: .fit)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
    }
}

/// Bespoke Centerpiece Micro-Charts for the 9 Square Sleep Tiles (built on `SmoothCurveGeometry` + domain corridors).
private struct SleepTileMicroChart: View {
    let metric: SleepInspectedMetric
    let nights: [SleepNightSummary]
    let activeNight: SleepNightSummary
    let bedtimeRecommendation: SleepBedtimeRecommendation?
    let sleepGoalHours: Double
    let hrvBand: (low: Double, high: Double)
    let accent: Color
    let dark: Bool

    private func drawBeacon(_ ctx: inout GraphicsContext, at pt: CGPoint, color: Color) {
        ctx.fill(
            Path(ellipseIn: CGRect(x: pt.x - 7, y: pt.y - 7, width: 14, height: 14)),
            with: .color(color.opacity(dark ? 0.24 : 0.16))
        )
        let dotRect = CGRect(x: pt.x - 3.3, y: pt.y - 3.3, width: 6.6, height: 6.6)
        ctx.fill(Path(ellipseIn: dotRect), with: .color(color))
        ctx.stroke(Path(ellipseIn: dotRect), with: .color(CadenceStudioPalette.stageWell), lineWidth: 1.6)
    }

    private func drawSmoothSeries(
        _ ctx: inout GraphicsContext,
        sz: CGSize,
        samples: [(id: String, val: Double)],
        lo: Double,
        hi: Double,
        color: Color,
        refLine: Double? = nil,
        bandRange: (Double, Double)? = nil
    ) {
        let padX: CGFloat = 5
        let padY: CGFloat = 7
        let w = max(1, sz.width - padX * 2)
        let h = max(1, sz.height - padY * 2)
        let span = max(0.0001, hi - lo)
        func yPos(_ v: Double) -> CGFloat {
            let n = min(1.0, max(0.0, (v - lo) / span))
            return padY + (1.0 - CGFloat(n)) * h
        }

        if let (bLo, bHi) = bandRange {
            let top = yPos(bHi)
            let bot = yPos(bLo)
            let rect = CGRect(x: 0, y: top, width: sz.width, height: max(2, bot - top))
            ctx.fill(
                Path(roundedRect: rect, cornerRadius: 5),
                with: .color(color.opacity(dark ? 0.13 : 0.09))
            )
        }

        if let refLine {
            let ry = yPos(refLine)
            var ref = Path()
            ref.move(to: CGPoint(x: 0, y: ry))
            ref.addLine(to: CGPoint(x: sz.width, y: ry))
            ctx.stroke(
                ref,
                with: .color(CadenceStudioPalette.secondaryInk.opacity(dark ? 0.30 : 0.24)),
                style: StrokeStyle(lineWidth: 0.9, dash: [3, 3])
            )
        }

        guard !samples.isEmpty else { return }

        if samples.count == 1 {
            let pt = CGPoint(x: sz.width * 0.5, y: yPos(samples[0].val))
            var base = Path()
            base.move(to: CGPoint(x: padX, y: pt.y))
            base.addLine(to: CGPoint(x: sz.width - padX, y: pt.y))
            ctx.stroke(base, with: .color(color.opacity(0.38)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            drawBeacon(&ctx, at: pt, color: color)
            return
        }

        let coords: [CGPoint] = samples.enumerated().map { idx, item in
            let x = padX + CGFloat(idx) / CGFloat(samples.count - 1) * w
            return CGPoint(x: x, y: yPos(item.val))
        }

        let segs = SmoothCurveGeometry.segments(through: coords)
        let area = SmoothCurveGeometry.areaPath(segments: segs, baselineY: sz.height - 2)
        ctx.fill(
            area,
            with: .linearGradient(
                Gradient(colors: [color.opacity(dark ? 0.26 : 0.17), color.opacity(0.0)]),
                startPoint: CGPoint(x: 0, y: padY),
                endPoint: CGPoint(x: 0, y: sz.height - 2)
            )
        )

        var curve = Path()
        curve.move(to: segs[0].from)
        for s in segs {
            curve.addCurve(to: s.to, control1: s.c1, control2: s.c2)
        }
        ctx.stroke(
            curve,
            with: .color(color.opacity(0.95)),
            style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round)
        )

        let focusIdx = samples.firstIndex(where: { $0.id == activeNight.id }) ?? (samples.count - 1)
        for (idx, p) in coords.enumerated() where idx != focusIdx {
            let dotC: Color = {
                if let (bLo, _) = bandRange, samples[idx].val < bLo {
                    return CadenceStudioPalette.tangerine
                }
                return color
            }()
            ctx.fill(
                Path(ellipseIn: CGRect(x: p.x - 1.8, y: p.y - 1.8, width: 3.6, height: 3.6)),
                with: .color(dotC.opacity(0.65))
            )
        }
        let focusC: Color = {
            if let (bLo, _) = bandRange, samples[focusIdx].val < bLo {
                return CadenceStudioPalette.tangerine
            }
            return color
        }()
        drawBeacon(&ctx, at: coords[focusIdx], color: focusC)
    }

    var body: some View {
        Canvas { ctx, sz in
            switch metric {
            case .sleepDuration:
                drawStackedDurationBars(&ctx, sz: sz)

            case .sleepScore:
                drawQualityArcRing(&ctx, sz: sz)

            case .readiness:
                drawReadinessDial(&ctx, sz: sz)

            case .sleepBank:
                drawSleepBankChart(&ctx, sz: sz)

            case .bedtime:
                drawBedtimeClockArc(&ctx, sz: sz)

            case .efficiency:
                drawEfficiencyBars(&ctx, sz: sz)

            case .heartRateDip:
                drawHeartRateDipChart(&ctx, sz: sz)

            case .nocturnalHRV:
                let samples = nights.compactMap { n -> (String, Double)? in
                    guard let ms = n.readiness?.nocturnalHRVMilliseconds, ms > 0 else { return nil }
                    return (n.id, ms)
                }
                let vals = samples.map(\.1) + [hrvBand.low, hrvBand.high]
                let lo = max(5, (vals.min() ?? 25) - 5)
                let hi = max(lo + 12, (vals.max() ?? 50) + 5)
                drawSmoothSeries(&ctx, sz: sz, samples: samples, lo: lo, hi: hi, color: accent, bandRange: hrvBand)

            case .regularity:
                drawRegularityChart(&ctx, sz: sz)

            case .wristTemp:
                drawOvernightVitalsCorridor(&ctx, sz: sz)
            }
        }
    }

    /// 1. Real Sleep Duration -> Stacked Stage Bars (Deep / Core / REM) + Personal Goal Line
    private func drawStackedDurationBars(_ ctx: inout GraphicsContext, sz: CGSize) {
        guard !nights.isEmpty else { return }
        let padX: CGFloat = 6
        let padY: CGFloat = 7
        let w = max(1, sz.width - padX * 2)
        let h = max(1, sz.height - padY * 2)
        let baseY = sz.height - 4
        let target = activeNight.scoreBreakdown?.sleepNeedHours ?? sleepGoalHours
        let maxH = max(9.5, target + 1.2, (nights.map(\.totalAsleepHours).max() ?? 8.5) + 0.6)

        func yPos(_ hours: Double) -> CGFloat {
            padY + (1.0 - CGFloat(min(1, max(0, hours / maxH)))) * h
        }

        let goalY = yPos(target)
        var ref = Path()
        ref.move(to: CGPoint(x: 0, y: goalY))
        ref.addLine(to: CGPoint(x: sz.width, y: goalY))
        ctx.stroke(ref, with: .color(CadenceStudioPalette.mintCalm.opacity(dark ? 0.68 : 0.58)), style: StrokeStyle(lineWidth: 1.0, dash: [3, 3]))

        let count = nights.count
        let slot = w / CGFloat(max(1, count))
        let barW = min(11, max(4.5, slot * 0.56))
        let deepC = SleepStagePalette.color(for: .deep, dark: dark)
        let coreC = SleepStagePalette.color(for: .core, dark: dark)
        let remC = SleepStagePalette.color(for: .rem, dark: dark)

        for (i, n) in nights.enumerated() {
            let cx = padX + (CGFloat(i) + 0.5) * slot
            let isFocus = n.id == activeNight.id
            let alpha: Double = isFocus ? 0.96 : (dark ? 0.44 : 0.36)
            let totalH = max(6, baseY - yPos(n.totalAsleepHours))
            let topY = baseY - totalH
            let totalSec = max(1, n.totalAsleepSeconds)
            let deepH = totalH * CGFloat(n.deepSeconds / totalSec)
            let remH = totalH * CGFloat(n.remSeconds / totalSec)
            let coreH = max(0, totalH - deepH - remH)

            let barRect = CGRect(x: cx - barW * 0.5, y: topY, width: barW, height: totalH)
            ctx.drawLayer { layer in
                layer.clip(to: Path(roundedRect: barRect, cornerRadius: barW * 0.45))
                if n.hasStageBreakdown {
                    var cursorY = baseY
                    if deepH > 0.5 {
                        layer.fill(Path(CGRect(x: barRect.minX, y: cursorY - deepH, width: barW, height: deepH)), with: .color(deepC.opacity(alpha)))
                        cursorY -= deepH
                    }
                    if coreH > 0.5 {
                        layer.fill(Path(CGRect(x: barRect.minX, y: cursorY - coreH, width: barW, height: coreH)), with: .color(coreC.opacity(alpha)))
                        cursorY -= coreH
                    }
                    if remH > 0.5 {
                        layer.fill(Path(CGRect(x: barRect.minX, y: topY, width: barW, height: max(0.5, cursorY - topY))), with: .color(remC.opacity(alpha)))
                    }
                } else {
                    layer.fill(Path(barRect), with: .color(deepC.opacity(alpha)))
                }
            }
        }
    }

    /// 2. Sleep Quality -> 5-Pillar Multi-Arc Ring Gauge (centered score readout inside ring)
    private func drawQualityArcRing(_ ctx: inout GraphicsContext, sz: CGSize) {
        let radius = min(sz.width, sz.height) * 0.455
        let center = CGPoint(x: sz.width * 0.5, y: sz.height * 0.51)
        let lineW: CGFloat = 6.5

        var track = Path()
        track.addArc(center: center, radius: radius, startAngle: .degrees(0), endAngle: .degrees(360), clockwise: false)
        ctx.stroke(track, with: .color(CadenceStudioPalette.ink.opacity(dark ? 0.11 : 0.08)), lineWidth: lineW)

        let bd = activeNight.scoreBreakdown
        let rComb = bd?.regularityScore ?? bd?.nadirScore ?? 75.0
        let totalFill = Double(bd?.totalScore ?? 75) / 100.0
        let segments: [(Double, Color)] = [
            (0.38 * (bd?.durationScore ?? 75.0) / 100.0, CadenceStudioPalette.violetAdaptive),
            (0.18 * (bd?.efficiencyScore ?? 75.0) / 100.0, CadenceStudioPalette.skyBalance),
            (0.18 * (bd?.architectureScore ?? 75.0) / 100.0, CadenceStudioPalette.mintCalm),
            (0.14 * (bd?.heartRateDipScore ?? 75.0) / 100.0, CadenceStudioPalette.electricViolet),
            (0.12 * rComb / 100.0, CadenceStudioPalette.acidLime),
        ]
        let sumW = max(0.01, segments.reduce(0.0) { $0 + $1.0 })
        let totalDeg = min(352.0, max(32.0, totalFill * 352.0))
        let gapDeg = 6.0
        let usableDeg = max(20.0, totalDeg - gapDeg * Double(segments.count))

        var cursor = -90.0
        for (weight, color) in segments {
            let sweep = usableDeg * (weight / sumW)
            var arc = Path()
            arc.addArc(center: center, radius: radius, startAngle: .degrees(cursor), endAngle: .degrees(cursor + sweep), clockwise: false)
            ctx.stroke(arc, with: .color(color.opacity(0.95)), style: StrokeStyle(lineWidth: lineW, lineCap: .round))
            cursor += sweep + gapDeg
        }
    }

    /// 3. Daily Readiness ("今日电量") -> 220° Energy Arc Gauge with Optimal Zone
    private func drawReadinessDial(_ ctx: inout GraphicsContext, sz: CGSize) {
        let score = Double(activeNight.readiness?.score ?? 75)
        let norm = min(1.0, max(0.05, score / 100.0))
        let radius = min(sz.width * 0.42, sz.height * 0.48)
        let center = CGPoint(x: sz.width * 0.5, y: sz.height * 0.57)
        let startDeg = 160.0
        let sweepDeg = 220.0

        var track = Path()
        track.addArc(center: center, radius: radius, startAngle: .degrees(startDeg), endAngle: .degrees(startDeg + sweepDeg), clockwise: false)
        ctx.stroke(track, with: .color(CadenceStudioPalette.ink.opacity(dark ? 0.11 : 0.08)), style: StrokeStyle(lineWidth: 6.5, lineCap: .round))

        // Optimal 70–100 zone accent along outer rim
        var optArc = Path()
        optArc.addArc(center: center, radius: radius + 5.5, startAngle: .degrees(startDeg + sweepDeg * 0.70), endAngle: .degrees(startDeg + sweepDeg), clockwise: false)
        ctx.stroke(optArc, with: .color(CadenceStudioPalette.mintCalm.opacity(dark ? 0.42 : 0.34)), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))

        let activeEnd = startDeg + sweepDeg * norm
        var fillArc = Path()
        fillArc.addArc(center: center, radius: radius, startAngle: .degrees(startDeg), endAngle: .degrees(activeEnd), clockwise: false)
        ctx.stroke(
            fillArc,
            with: .linearGradient(
                Gradient(colors: [accent.opacity(0.45), accent]),
                startPoint: CGPoint(x: center.x - radius, y: center.y),
                endPoint: CGPoint(x: center.x + radius, y: center.y - radius * 0.4)
            ),
            style: StrokeStyle(lineWidth: 6.5, lineCap: .round)
        )

        let rad = activeEnd * .pi / 180.0
        let tip = CGPoint(x: center.x + CGFloat(cos(rad)) * radius, y: center.y + CGFloat(sin(rad)) * radius)
        drawBeacon(&ctx, at: tip, color: accent)
    }

    /// 5. Sleep Efficiency -> Vertical Two-Tone Proportional Capsule Bars (matches `SleepEfficiencyBarsCanvas` 1:1)
    private func drawEfficiencyBars(_ ctx: inout GraphicsContext, sz: CGSize) {
        let recent = Array(nights.suffix(7))
        guard !recent.isEmpty else { return }
        let padX: CGFloat = 6
        let padY: CGFloat = 7
        let w = max(1, sz.width - padX * 2)
        let h = max(1, sz.height - padY * 2)
        let baseY = padY + h
        let seVals = recent.compactMap { $0.scoreBreakdown?.sleepEfficiency }
        let lo = min(70.0, floor(((seVals.min() ?? 0.8) * 100.0 - 5.0) / 5.0) * 5.0)
        let hi = 100.0
        func yPos(_ pct: Double) -> CGFloat {
            padY + (1.0 - CGFloat((min(hi, max(lo, pct)) - lo) / max(1, hi - lo))) * h
        }

        let slot = w / CGFloat(max(1, recent.count))
        let barW = min(10.0, max(4.2, slot * 0.56))
        let topY = yPos(hi)

        for (i, n) in recent.enumerated() {
            let cx = padX + (CGFloat(i) + 0.5) * slot
            let sePct = (n.scoreBreakdown?.sleepEfficiency ?? 0.88) * 100.0
            let seY = yPos(sePct)
            let isFocus = n.id == activeNight.id
            let alpha: Double = isFocus ? 0.98 : (dark ? 0.50 : 0.40)

            let fullRect = CGRect(x: cx - barW * 0.5, y: topY, width: barW, height: max(4, baseY - topY))
            let clip = Path(roundedRect: fullRect, cornerRadius: barW * 0.5)
            ctx.drawLayer { layer in
                layer.clip(to: clip)
                layer.fill(
                    Path(CGRect(x: fullRect.minX, y: topY, width: barW, height: max(0, seY - topY))),
                    with: .color(CadenceStudioPalette.tangerine.opacity(alpha * 0.85))
                )
                layer.fill(
                    Path(CGRect(x: fullRect.minX, y: seY + 0.8, width: barW, height: max(0, baseY - seY - 0.8))),
                    with: .color(CadenceStudioPalette.skyBalance.opacity(alpha))
                )
            }
        }

        // 90% horizontal target dashed line
        let refY = yPos(90.0)
        var goal = Path()
        goal.move(to: CGPoint(x: 0, y: refY))
        goal.addLine(to: CGPoint(x: sz.width, y: refY))
        ctx.stroke(goal, with: .color(CadenceStudioPalette.ink.opacity(dark ? 0.50 : 0.38)), style: StrokeStyle(lineWidth: 0.95, dash: [3, 2.5]))
    }

    /// 5. Tonight's Bedtime Recommendation -> Nocturnal Twilight Dial Arc highlighting the optimal sleep window
    private func drawBedtimeClockArc(_ ctx: inout GraphicsContext, sz: CGSize) {
        let radius = min(sz.width * 0.445, sz.height * 0.51)
        let center = CGPoint(x: sz.width * 0.5, y: sz.height * 0.58)
        let startDeg = 164.0
        let sweepDeg = 212.0

        var track = Path()
        track.addArc(center: center, radius: radius, startAngle: .degrees(startDeg), endAngle: .degrees(startDeg + sweepDeg), clockwise: false)
        ctx.stroke(track, with: .color(CadenceStudioPalette.ink.opacity(dark ? 0.11 : 0.08)), style: StrokeStyle(lineWidth: 6.2, lineCap: .round))

        // Subtle hour tick notches (21:00 .. 02:00)
        for i in 0...5 {
            let deg = startDeg + sweepDeg * (Double(i) / 5.0)
            let rad = deg * .pi / 180.0
            let inner = CGPoint(x: center.x + CGFloat(cos(rad)) * (radius - 7.5), y: center.y + CGFloat(sin(rad)) * (radius - 7.5))
            let outer = CGPoint(x: center.x + CGFloat(cos(rad)) * (radius - 4.5), y: center.y + CGFloat(sin(rad)) * (radius - 4.5))
            var tick = Path()
            tick.move(to: inner)
            tick.addLine(to: outer)
            ctx.stroke(tick, with: .color(CadenceStudioPalette.secondaryInk.opacity(dark ? 0.30 : 0.22)), style: StrokeStyle(lineWidth: 1.05, lineCap: .round))
        }

        // Map bedtime date onto [20:30 .. 02:00] -> [0..1]
        func eveningNorm(_ date: Date) -> Double {
            let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
            let mins = Double((comps.hour ?? 23) * 60 + (comps.minute ?? 0))
            let shifted = mins < 12 * 60 ? mins + 24 * 60 : mins // 20:30 = 1230, 02:00 = 1560
            return min(0.95, max(0.05, (shifted - 1230.0) / 330.0))
        }

        let idealNorm = bedtimeRecommendation.map { eveningNorm($0.idealBedtime) } ?? 0.50
        let winLo = bedtimeRecommendation.map { eveningNorm($0.windowStart) } ?? max(0.08, idealNorm - 0.11)
        let winHi = bedtimeRecommendation.map { eveningNorm($0.windowEnd) } ?? min(0.92, idealNorm + 0.11)

        // Luminous optimal bedtime window band
        var winArc = Path()
        winArc.addArc(
            center: center,
            radius: radius,
            startAngle: .degrees(startDeg + sweepDeg * winLo),
            endAngle: .degrees(startDeg + sweepDeg * winHi),
            clockwise: false
        )
        ctx.stroke(
            winArc,
            with: .color(accent.opacity(dark ? 0.28 : 0.20)),
            style: StrokeStyle(lineWidth: 12.5, lineCap: .round)
        )
        ctx.stroke(
            winArc,
            with: .linearGradient(
                Gradient(colors: [CadenceStudioPalette.skyBalance, accent]),
                startPoint: CGPoint(x: center.x - radius, y: center.y),
                endPoint: CGPoint(x: center.x + radius, y: center.y)
            ),
            style: StrokeStyle(lineWidth: 6.2, lineCap: .round)
        )

        let idealDeg = startDeg + sweepDeg * idealNorm
        let rad = idealDeg * .pi / 180.0
        let tip = CGPoint(x: center.x + CGFloat(cos(rad)) * radius, y: center.y + CGFloat(sin(rad)) * radius)
        drawBeacon(&ctx, at: tip, color: accent)
    }

    /// 10. Overnight Vitals -> Apple Vitals 3-Lane Baseline Corridor (SpO2 / Wrist Temp / Resp Rate)
    private func drawOvernightVitalsCorridor(_ ctx: inout GraphicsContext, sz: CGSize) {
        let rd = activeNight.readiness
        let spo2 = activeNight.spo2MedianPercent ?? rd?.spo2MedianPercent
        let temp = rd?.wristTempDeltaCelsius
        let resp = rd?.respiratoryRateBrpm
        let presentCount = [spo2 != nil, temp != nil, resp != nil].filter { $0 }.count

        // If only Wrist Temp exists, keep the classic thermal stem plot
        if presentCount <= 1 && temp != nil {
            drawWristTempStems(&ctx, sz: sz)
            return
        }

        // 3-lane Apple Vitals horizontal corridor (血氧 / 腕温 / 呼吸)
        struct VitalLane {
            let label: String
            let normPos: Double? // 0..1 across track; 0.22..0.78 is typical band
            let isNormal: Bool
            let tint: Color
        }

        let spo2Norm: Double? = spo2.map { o2 in
            // 92% -> 0.08, 95% -> 0.30, 98% -> 0.65, 100% -> 0.85
            min(0.92, max(0.08, (o2 - 91.5) / 9.5))
        }
        let tempNorm: Double? = temp.map { d in
            // -0.9°C -> 0.08, 0.0°C -> 0.50, +0.9°C -> 0.92
            min(0.92, max(0.08, 0.50 + (d / 1.8) * 0.84))
        }
        let respNorm: Double? = resp.map { r in
            // 10..22 brpm -> 0.08..0.92, typical 12..19 -> 0.22..0.78
            min(0.92, max(0.08, (r - 10.0) / 12.0))
        }

        let lanes: [VitalLane] = [
            VitalLane(
                label: "血氧",
                normPos: spo2Norm,
                isNormal: (spo2 ?? 98) >= 95.0,
                tint: (spo2 ?? 98) >= 95.0 ? CadenceStudioPalette.skyBalance : CadenceStudioPalette.coralOverload
            ),
            VitalLane(
                label: "腕温",
                normPos: tempNorm,
                isNormal: abs(temp ?? 0) <= 0.45,
                tint: abs(temp ?? 0) <= 0.45 ? CadenceStudioPalette.mintCalm : CadenceStudioPalette.coralOverload
            ),
            VitalLane(
                label: "呼吸",
                normPos: respNorm,
                isNormal: (resp ?? 15) >= 11.5 && (resp ?? 15) <= 20.0,
                tint: ((resp ?? 15) >= 11.5 && (resp ?? 15) <= 20.0) ? CadenceStudioPalette.violetAdaptive : CadenceStudioPalette.tangerine
            ),
        ]

        let padLeft: CGFloat = 28
        let padRight: CGFloat = 6
        let trackW = max(12, sz.width - padLeft - padRight)
        let padY: CGFloat = 8
        let usableH = max(12, sz.height - padY * 2)
        let rowStep = usableH / CGFloat(lanes.count)

        for (idx, lane) in lanes.enumerated() {
            let cy = padY + (CGFloat(idx) + 0.5) * rowStep

            ctx.draw(
                Text(lane.label)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(lane.normPos == nil ? 0.35 : 0.82)),
                at: CGPoint(x: 2, y: cy),
                anchor: .leading
            )

            // Full subtle track
            let trackRect = CGRect(x: padLeft, y: cy - 3.0, width: trackW, height: 6.0)
            ctx.fill(
                Path(roundedRect: trackRect, cornerRadius: 3.0),
                with: .color(CadenceStudioPalette.ink.opacity(dark ? 0.08 : 0.055))
            )

            // Typical baseline corridor band (center 22%..78%)
            let bandX = padLeft + trackW * (idx == 0 ? 0.30 : 0.24)
            let bandW = trackW * (idx == 0 ? 0.62 : 0.52)
            let bandRect = CGRect(x: bandX, y: cy - 5.5, width: bandW, height: 11.0)
            ctx.fill(
                Path(roundedRect: bandRect, cornerRadius: 5.5),
                with: .color(lane.tint.opacity(lane.normPos == nil ? 0.05 : (dark ? 0.16 : 0.11)))
            )

            if let pos = lane.normPos {
                let px = padLeft + trackW * CGFloat(pos)
                drawBeacon(&ctx, at: CGPoint(x: px, y: cy), color: lane.tint)
            }
        }
    }

    /// 9. Wrist Temperature Delta -> Zero-Centered Thermal Stem Plot + Smooth Connecting Curve (±0.45°C corridor)
    private func drawWristTempStems(_ ctx: inout GraphicsContext, sz: CGSize) {
        let samples = nights.compactMap { n -> (id: String, delta: Double)? in
            guard let d = n.readiness?.wristTempDeltaCelsius else { return nil }
            return (n.id, d)
        }
        guard !samples.isEmpty else { return }
        let padX: CGFloat = 8
        let padY: CGFloat = 8
        let w = max(1, sz.width - padX * 2)
        let h = max(1, sz.height - padY * 2)
        let maxAbs = max(0.65, (samples.map { abs($0.delta) }.max() ?? 0.3) + 0.16)
        func yPos(_ d: Double) -> CGFloat {
            let norm = (min(maxAbs, max(-maxAbs, d)) + maxAbs) / (2.0 * maxAbs)
            return padY + (1.0 - CGFloat(norm)) * h
        }
        let zeroY = yPos(0)

        let hiY = yPos(0.45)
        let loY = yPos(-0.45)
        ctx.fill(
            Path(roundedRect: CGRect(x: 0, y: hiY, width: sz.width, height: max(4, loY - hiY)), cornerRadius: 5),
            with: .color(CadenceStudioPalette.skyBalance.opacity(dark ? 0.13 : 0.09))
        )

        var zero = Path()
        zero.move(to: CGPoint(x: 0, y: zeroY))
        zero.addLine(to: CGPoint(x: sz.width, y: zeroY))
        ctx.stroke(zero, with: .color(CadenceStudioPalette.secondaryInk.opacity(dark ? 0.34 : 0.24)), style: StrokeStyle(lineWidth: 0.9, dash: [3, 3]))

        let count = samples.count
        let coords: [CGPoint] = samples.enumerated().map { i, item in
            let x = count > 1 ? (padX + CGFloat(i) / CGFloat(count - 1) * w) : sz.width * 0.5
            return CGPoint(x: x, y: yPos(item.delta))
        }

        if coords.count >= 2 {
            let segs = SmoothCurveGeometry.segments(through: coords)
            var curve = Path()
            curve.move(to: segs[0].from)
            for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
            ctx.stroke(curve, with: .color(CadenceStudioPalette.skyBalance.opacity(0.48)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        }

        for (i, item) in samples.enumerated() {
            let pt = coords[i]
            let isFocus = item.id == activeNight.id
            let stemColor = abs(item.delta) <= 0.45 ? CadenceStudioPalette.skyBalance : CadenceStudioPalette.coralOverload
            var stem = Path()
            stem.move(to: CGPoint(x: pt.x, y: zeroY))
            stem.addLine(to: pt)
            ctx.stroke(
                stem,
                with: .color(stemColor.opacity(isFocus ? 0.92 : 0.50)),
                style: StrokeStyle(lineWidth: isFocus ? 2.3 : 1.6, lineCap: .round)
            )
            if isFocus {
                drawBeacon(&ctx, at: pt, color: stemColor)
            } else {
                ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 2.3, y: pt.y - 2.3, width: 4.6, height: 4.6)), with: .color(stemColor.opacity(0.80)))
            }
        }
    }

    private func drawSleepBankChart(_ ctx: inout GraphicsContext, sz: CGSize) {
        let padX: CGFloat = 6
        let padY: CGFloat = 7
        let w = max(1, sz.width - padX * 2)
        let h = max(1, sz.height - padY * 2)
        guard !nights.isEmpty else { return }

        let deltas: [Double] = nights.map { item in
            let need = item.scoreBreakdown?.sleepNeedHours ?? sleepGoalHours
            let napCred = min(
                SleepRecoveryScorer.Constants.napDailyMaxCreditHours,
                (item.napTotalSeconds / 3600.0) * SleepRecoveryScorer.Constants.napDebtCreditFactor
            )
            return (item.totalAsleepHours + napCred) - need
        }
        let banks: [Double] = nights.enumerated().map { idx, item in
            item.sleepBankHours ?? deltas[idx]
        }
        let span = max(1.4, (deltas.map { abs($0) }.max() ?? 1.0) + 0.3, (banks.map { abs($0) }.max() ?? 1.0) + 0.3)
        func yPos(_ v: Double) -> CGFloat {
            let norm = (min(span, max(-span, v)) + span) / (2.0 * span)
            return padY + (1.0 - CGFloat(norm)) * h
        }
        let zeroY = yPos(0)

        var zero = Path()
        zero.move(to: CGPoint(x: 0, y: zeroY))
        zero.addLine(to: CGPoint(x: sz.width, y: zeroY))
        ctx.stroke(zero, with: .color(CadenceStudioPalette.secondaryInk.opacity(dark ? 0.30 : 0.22)), style: StrokeStyle(lineWidth: 0.9, dash: [3, 3]))

        let count = nights.count
        let barW = max(4, min(9, w / CGFloat(max(2, count * 2))))
        var netCoords: [CGPoint] = []

        for idx in 0..<count {
            let x = count > 1 ? (padX + CGFloat(idx) / CGFloat(count - 1) * w) : sz.width * 0.5
            let d = deltas[idx]
            let dy = yPos(d)
            let c = d >= 0 ? CadenceStudioPalette.mintCalm : CadenceStudioPalette.tangerine
            let isFocus = nights[idx].id == activeNight.id
            let rect = CGRect(x: x - barW * 0.5, y: min(dy, zeroY), width: barW, height: max(2, abs(zeroY - dy)))
            ctx.fill(
                Path(roundedRect: rect, cornerRadius: barW * 0.5),
                with: .color(c.opacity(isFocus ? 0.80 : (dark ? 0.38 : 0.30)))
            )
            netCoords.append(CGPoint(x: x, y: yPos(banks[idx])))
        }

        let lineColor = CadenceStudioPalette.electricViolet
        if netCoords.count >= 2 {
            let segs = SmoothCurveGeometry.segments(through: netCoords)
            var curve = Path()
            curve.move(to: segs[0].from)
            for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
            ctx.stroke(curve, with: .color(lineColor), style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round))
        }
        let focusIdx = nights.firstIndex(where: { $0.id == activeNight.id }) ?? (count - 1)
        if netCoords.indices.contains(focusIdx) {
            drawBeacon(&ctx, at: netCoords[focusIdx], color: lineColor)
        }
    }

    /// 6. Heart Rate Dip -> Daytime → Sleep → Lowest Range Capsules + Smooth Sleep Curve (matches `SleepHeartRateRangeCanvas` 1:1)
    private func drawHeartRateDipChart(_ ctx: inout GraphicsContext, sz: CGSize) {
        let items = nights.compactMap { n -> (id: String, day: Double?, sleep: Double, low: Double?)? in
            guard let s = n.scoreBreakdown?.sleepingHeartRateBPM else { return nil }
            return (n.id, n.scoreBreakdown?.daytimeHeartRateBPM, s, n.scoreBreakdown?.lowestHeartRateBPM)
        }
        guard !items.isEmpty else { return }
        let allVals = items.flatMap { [$0.day, $0.sleep, $0.low].compactMap { $0 } }
        let lo = (allVals.min() ?? 48) - 4
        let hi = max(lo + 14, (allVals.max() ?? 72) + 4)

        let padX: CGFloat = 6
        let padY: CGFloat = 7
        let w = max(1, sz.width - padX * 2)
        let h = max(1, sz.height - padY * 2)
        let span = max(0.0001, hi - lo)
        func yPos(_ v: Double) -> CGFloat {
            padY + (1.0 - CGFloat(min(1, max(0, (v - lo) / span)))) * h
        }

        let count = items.count
        let slot = w / CGFloat(max(1, count))
        let capW = min(7.5, max(4.0, slot * 0.40))
        var sleepPts: [CGPoint] = []
        var dayPts: [CGPoint] = []

        for (i, row) in items.enumerated() {
            let cx = padX + (CGFloat(i) + 0.5) * slot
            let vals = [row.day, row.sleep, row.low].compactMap { $0 }
            let topV = vals.max() ?? row.sleep
            let botV = vals.min() ?? row.sleep
            let isFocus = row.id == activeNight.id
            let rect = CGRect(x: cx - capW * 0.5, y: yPos(topV) - capW * 0.4, width: capW, height: max(capW, yPos(botV) - yPos(topV) + capW * 0.8))
            ctx.fill(
                Path(roundedRect: rect, cornerRadius: capW * 0.5),
                with: .color(CadenceStudioPalette.electricViolet.opacity(isFocus ? (dark ? 0.30 : 0.20) : (dark ? 0.16 : 0.10)))
            )
            sleepPts.append(CGPoint(x: cx, y: yPos(row.sleep)))
            if let d = row.day {
                dayPts.append(CGPoint(x: cx, y: yPos(d)))
            }
        }

        if dayPts.count >= 2 && dayPts.count == count {
            let dSegs = SmoothCurveGeometry.segments(through: dayPts)
            var dLine = Path()
            dLine.move(to: dSegs[0].from)
            for s in dSegs { dLine.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
            ctx.stroke(dLine, with: .color(CadenceStudioPalette.tangerine.opacity(0.55)), style: StrokeStyle(lineWidth: 1.15, dash: [3, 2.5]))
        }

        if sleepPts.count >= 2 {
            let sSegs = SmoothCurveGeometry.segments(through: sleepPts)
            var sLine = Path()
            sLine.move(to: sSegs[0].from)
            for s in sSegs { sLine.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
            ctx.stroke(sLine, with: .color(CadenceStudioPalette.electricViolet.opacity(0.92)), style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
        }

        for (i, row) in items.enumerated() {
            let cx = padX + (CGFloat(i) + 0.5) * slot
            let isFocus = row.id == activeNight.id
            let r: CGFloat = isFocus ? 2.8 : 2.0
            if let d = row.day {
                ctx.fill(Path(ellipseIn: CGRect(x: cx - r, y: yPos(d) - r, width: r * 2, height: r * 2)), with: .color(CadenceStudioPalette.tangerine.opacity(isFocus ? 0.95 : 0.65)))
            }
            if let l = row.low {
                ctx.fill(Path(ellipseIn: CGRect(x: cx - r, y: yPos(l) - r, width: r * 2, height: r * 2)), with: .color(CadenceStudioPalette.mintCalm.opacity(isFocus ? 0.95 : 0.65)))
            }
            if isFocus {
                drawBeacon(&ctx, at: sleepPts[i], color: CadenceStudioPalette.electricViolet)
            } else {
                ctx.fill(Path(ellipseIn: CGRect(x: cx - 2.2, y: sleepPts[i].y - 2.2, width: 4.4, height: 4.4)), with: .color(CadenceStudioPalette.electricViolet.opacity(0.85)))
            }
        }
    }

    private func drawRegularityChart(_ ctx: inout GraphicsContext, sz: CGSize) {
        guard !nights.isEmpty else { return }
        let padX: CGFloat = 6
        let padY: CGFloat = 6
        let w = max(1, sz.width - padX * 2)
        let h = max(1, sz.height - padY * 2)
        let wins = nights.map(SleepRegularityScheduleCanvas.window)
        let lo = (wins.map(\.start).min() ?? 5) - 0.6
        let hi = max(lo + 6, (wins.map(\.end).max() ?? 14) + 0.6)
        func yPos(_ off: Double) -> CGFloat {
            padY + CGFloat((off - lo) / max(0.001, hi - lo)) * h
        }

        let med = SleepRegularityScheduleCanvas.medianOffsets(for: nights)
        for m in [med.start, med.end] {
            var line = Path()
            line.move(to: CGPoint(x: 0, y: yPos(m)))
            line.addLine(to: CGPoint(x: sz.width, y: yPos(m)))
            ctx.stroke(line, with: .color(CadenceStudioPalette.mintCalm.opacity(0.45)), style: StrokeStyle(lineWidth: 0.9, dash: [3, 2.5]))
        }

        let count = nights.count
        let barW = max(4.5, min(9.5, w / CGFloat(max(2, count * 2))))
        let barTint = CadenceStudioPalette.violetAdaptive
        var midCoords: [CGPoint] = []

        for idx in 0..<count {
            let x = count > 1 ? (padX + CGFloat(idx) / CGFloat(count - 1) * w) : sz.width * 0.5
            let win = wins[idx]
            let isFocus = nights[idx].id == activeNight.id
            let top = yPos(win.start)
            let bot = yPos(win.end)
            let rect = CGRect(x: x - barW * 0.5, y: top, width: barW, height: max(barW, bot - top))
            ctx.fill(
                Path(roundedRect: rect, cornerRadius: barW * 0.5),
                with: .color(barTint.opacity(isFocus ? (dark ? 0.58 : 0.46) : (dark ? 0.28 : 0.18)))
            )
            midCoords.append(CGPoint(x: x, y: (top + bot) * 0.5))
        }

        if midCoords.count >= 2 {
            let segs = SmoothCurveGeometry.segments(through: midCoords)
            var curve = Path()
            curve.move(to: segs[0].from)
            for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
            ctx.stroke(curve, with: .color(accent.opacity(0.95)), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
        }
        let focusIdx = nights.firstIndex(where: { $0.id == activeNight.id }) ?? (count - 1)
        if midCoords.indices.contains(focusIdx) {
            drawBeacon(&ctx, at: midCoords[focusIdx], color: accent)
        }
    }
}

/// Apple Stocks / Apple Health scroll-first tap-to-inspect scrub overlay for `SleepHypnogramCard`:
/// - Idle (`isInspecting == false`): pan recognizer is disabled so 100% of scroll gestures pass straight to the parent `ScrollView`.
/// - Tap enters Inspect Mode; once active, horizontal drags (`|vx| > |vy| * 1.15`) scrub immediately with zero hold delay,
///   while vertical drags or parent `ScrollView` scrolling immediately yield to scrolling and exit Inspect Mode.
private struct StudioTapToInspectScrubOverlay: UIViewRepresentable {
    let isInspecting: Bool
    let onTap: (CGPoint) -> Void
    let onScrub: (CGPoint) -> Void
    let onVerticalScrollExit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            isInspecting: isInspecting,
            onTap: onTap,
            onScrub: onScrub,
            onVerticalScrollExit: onVerticalScrollExit
        )
    }

    func makeUIView(context: Context) -> InspectHostView {
        let view = InspectHostView()
        view.backgroundColor = .clear

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = true
        pan.delaysTouchesBegan = false
        pan.delegate = context.coordinator
        pan.isEnabled = isInspecting

        context.coordinator.panRecognizer = pan
        view.onWindowAttach = { [weak coordinator = context.coordinator] host in
            coordinator?.attachToEnclosingScrollView(from: host)
        }

        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ uiView: InspectHostView, context: Context) {
        context.coordinator.isInspecting = isInspecting
        context.coordinator.onTap = onTap
        context.coordinator.onScrub = onScrub
        context.coordinator.onVerticalScrollExit = onVerticalScrollExit
        context.coordinator.panRecognizer?.isEnabled = isInspecting
        context.coordinator.attachToEnclosingScrollView(from: uiView)
    }

    final class InspectHostView: UIView {
        var onWindowAttach: ((UIView) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil {
                onWindowAttach?(self)
            }
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isInspecting: Bool
        var onTap: (CGPoint) -> Void
        var onScrub: (CGPoint) -> Void
        var onVerticalScrollExit: () -> Void
        weak var panRecognizer: UIPanGestureRecognizer?
        private weak var observedScrollView: UIScrollView?
        private var scrollObservation: NSKeyValueObservation?

        init(
            isInspecting: Bool,
            onTap: @escaping (CGPoint) -> Void,
            onScrub: @escaping (CGPoint) -> Void,
            onVerticalScrollExit: @escaping () -> Void
        ) {
            self.isInspecting = isInspecting
            self.onTap = onTap
            self.onScrub = onScrub
            self.onVerticalScrollExit = onVerticalScrollExit
        }

        deinit {
            scrollObservation?.invalidate()
        }

        func attachToEnclosingScrollView(from view: UIView) {
            var current = view.superview
            var found: UIScrollView?
            while let parent = current {
                if let sv = parent as? UIScrollView {
                    found = sv
                    break
                }
                current = parent.superview
            }
            guard let sv = found, sv !== observedScrollView else { return }
            scrollObservation?.invalidate()
            observedScrollView = sv
            scrollObservation = sv.observe(\.contentOffset, options: [.old, .new]) { [weak self] scrollView, change in
                guard let self, self.isInspecting, scrollView.isDragging else { return }
                guard let oldY = change.oldValue?.y, let newY = change.newValue?.y else { return }
                if abs(newY - oldY) > 4.0 {
                    DispatchQueue.main.async {
                        self.onVerticalScrollExit()
                    }
                }
            }
        }

        @objc func handleTap(_ gr: UITapGestureRecognizer) {
            guard gr.state == .ended, let v = gr.view else { return }
            onTap(gr.location(in: v))
        }

        @objc func handlePan(_ gr: UIPanGestureRecognizer) {
            guard let v = gr.view else { return }
            switch gr.state {
            case .began, .changed:
                onScrub(gr.location(in: v))
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let v = pan.view else { return true }
            guard isInspecting else { return false }
            let vel = pan.velocity(in: v)
            let isHorizontal = abs(vel.x) > abs(vel.y) * 1.15
            if !isHorizontal {
                DispatchQueue.main.async {
                    self.onVerticalScrollExit()
                }
            }
            return isHorizontal
        }
    }
}

/// Cohesive Nocturnal Twilight Stage Palette (harmonized with Running's Indigo–Sky–Mint spectrum; replaces harsh yellow with Dawn Rose).
private enum SleepStagePalette {
    static func rgb(for stage: SleepStageKind, dark: Bool) -> (r: Double, g: Double, b: Double) {
        switch stage {
        case .deep:
            return dark ? (0.44, 0.43, 0.98) : (0.35, 0.31, 0.90)
        case .core, .unspecified:
            return dark ? (0.31, 0.62, 1.00) : (0.18, 0.52, 0.96)
        case .rem:
            return dark ? (0.18, 0.83, 0.71) : (0.08, 0.69, 0.58)
        case .awake:
            return dark ? (0.90, 0.48, 0.68) : (0.84, 0.33, 0.56)
        case .inBed:
            return dark ? (0.62, 0.64, 0.70) : (0.45, 0.48, 0.54)
        }
    }

    static func color(for stage: SleepStageKind, dark: Bool) -> Color {
        let c = rgb(for: stage, dark: dark)
        return Color(red: c.r, green: c.g, blue: c.b)
    }

    /// Physically linear-light (gamma 2.2) smoothstep optical blend between adjacent stages:
    /// eliminates both sRGB gray-dip muddiness and artificial hue-jump stripes (especially Mint-Teal -> Dawn Rose).
    static func opticalBlend(from a: SleepStageKind, to b: SleepStageKind, t: Double, dark: Bool) -> Color {
        let u = min(1.0, max(0.0, t))
        let s = u * u * (3.0 - 2.0 * u) // cubic smoothstep
        let ca = rgb(for: a, dark: dark)
        let cb = rgb(for: b, dark: dark)
        let gamma = 2.2
        let invGamma = 1.0 / gamma
        func mixLin(_ x: Double, _ y: Double) -> Double {
            let lx = pow(max(0.0, x), gamma)
            let ly = pow(max(0.0, y), gamma)
            return pow(max(0.0, lx + (ly - lx) * s), invGamma)
        }
        var r = mixLin(ca.r, cb.r)
        var g = mixLin(ca.g, cb.g)
        var bl = mixLin(ca.b, cb.b)
        // Subtle bell-curve luminance lift only on near-complementary REM -> Awake melt
        if (a == .rem && b == .awake) || (a == .awake && b == .rem) {
            let midBell = sin(u * .pi)
            let lift = (dark ? 0.045 : 0.03) * midBell
            r = min(1.0, r + lift * 1.15)
            g = min(1.0, g + lift * 0.85)
            bl = min(1.0, bl + lift * 1.05)
        }
        return Color(red: r, green: g, blue: bl)
    }
}

/// 120Hz Animatable Edge-Dissolved Horizon Spectrum + Upward Aurora Veil + Embedded Adaptive Luminous Anchor Beads.
private struct SleepHorizonSpectrumCanvas: View, Animatable {
    var w0: CGFloat
    var w1: CGFloat
    var w2: CGFloat
    var w3: CGFloat
    var shimmerPhase: CGFloat
    let stages: [SleepStageKind]
    let selectedIndex: Int?
    let dark: Bool

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>>> {
        get { .init(.init(w0, w1), .init(w2, .init(w3, shimmerPhase))) }
        set {
            w0 = newValue.first.first
            w1 = newValue.first.second
            w2 = newValue.second.first
            w3 = newValue.second.second.first
            shimmerPhase = newValue.second.second.second
        }
    }

    private func normalizedBoundaries() -> [Double] {
        let count = stages.count
        guard count > 0 else { return [0.0, 1.0] }
        let raw = [w0, w1, w2, w3].prefix(count).map { max(0.001, Double($0)) }
        let sum = max(0.001, raw.reduce(0, +))
        var boundaries: [Double] = [0.0]
        var acc = 0.0
        for r in raw {
            acc += r / sum
            boundaries.append(min(1.0, acc))
        }
        return boundaries
    }

    private func spectrumStops(veilMode: Bool) -> [Gradient.Stop] {
        let count = stages.count
        guard count > 0 else { return [.init(color: .clear, location: 0), .init(color: .clear, location: 1)] }

        func stageOpacity(_ idx: Int) -> Double {
            guard let sel = selectedIndex else {
                return veilMode ? (dark ? 0.30 : 0.20) : 0.94
            }
            if idx == sel {
                return veilMode ? (dark ? 0.44 : 0.30) : 1.0
            }
            return veilMode ? (dark ? 0.11 : 0.08) : 0.38
        }

        if count == 1 {
            let c = SleepStagePalette.color(for: stages[0], dark: dark).opacity(stageOpacity(0))
            return [.init(color: c, location: 0), .init(color: c, location: 1)]
        }

        let boundaries = normalizedBoundaries()

        var stops: [Gradient.Stop] = []
        for idx in 0..<count {
            let segStart = boundaries[idx]
            let segEnd = boundaries[idx + 1]
            let segLen = segEnd - segStart
            let curOp = stageOpacity(idx)
            let baseColor = SleepStagePalette.color(for: stages[idx], dark: dark).opacity(curOp)

            let leftFeather = idx == 0 ? 0.0 : min(0.088, segLen * 0.44)
            let rightFeather = idx == count - 1 ? 0.0 : min(0.088, segLen * 0.44)

            stops.append(.init(color: baseColor, location: CGFloat(min(1, max(0, segStart + leftFeather)))))
            stops.append(.init(color: baseColor, location: CGFloat(min(1, max(0, segEnd - rightFeather)))))

            if idx < count - 1 {
                let seam = segEnd
                let nextSpan = boundaries[idx + 2] - boundaries[idx + 1]
                let nextLeftFeather = min(0.088, nextSpan * 0.44)
                let blendStart = max(0.0, seam - rightFeather)
                let blendEnd = min(1.0, seam + nextLeftFeather)
                let nextOp = stageOpacity(idx + 1)

                for frac in [0.18, 0.35, 0.50, 0.65, 0.82] {
                    let loc = blendStart + (blendEnd - blendStart) * frac
                    let op = curOp + (nextOp - curOp) * frac
                    let blended = SleepStagePalette.opticalBlend(
                        from: stages[idx],
                        to: stages[idx + 1],
                        t: frac,
                        dark: dark
                    ).opacity(op)
                    stops.append(.init(color: blended, location: CGFloat(min(1, max(0, loc)))))
                }
            }
        }

        return stops.sorted { $0.location < $1.location }
    }

    var body: some View {
        Canvas { ctx, sz in
            let w = max(1, sz.width)
            let h = max(1, sz.height)
            let spineY = h - 7.5
            let veilStops = spectrumStops(veilMode: true)
            let spineStops = spectrumStops(veilMode: false)
            let boundaries = normalizedBoundaries()

            // 1. Borderless Upward & Sideways Dissolving Aurora Mist (0 alpha on all 4 outer edges -> melts into canvas)
            ctx.drawLayer { layer in
                layer.fill(
                    Path(CGRect(origin: .zero, size: sz)),
                    with: .linearGradient(
                        Gradient(stops: veilStops),
                        startPoint: CGPoint(x: 0, y: 0),
                        endPoint: CGPoint(x: w, y: 0)
                    )
                )
                layer.blendMode = .destinationIn
                layer.fill(
                    Path(CGRect(origin: .zero, size: sz)),
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black.opacity(0.62), location: 0.38),
                            .init(color: .black, location: 0.78),
                            .init(color: .black.opacity(0.45), location: 0.92),
                            .init(color: .clear, location: 1.0),
                        ]),
                        startPoint: CGPoint(x: 0, y: 0),
                        endPoint: CGPoint(x: 0, y: h)
                    )
                )
                layer.fill(
                    Path(CGRect(origin: .zero, size: sz)),
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black, location: 0.05),
                            .init(color: .black, location: 0.95),
                            .init(color: .clear, location: 1.0),
                        ]),
                        startPoint: CGPoint(x: 0, y: 0),
                        endPoint: CGPoint(x: w, y: 0)
                    )
                )
            }

            // 2. Soft Optical Dispersion Bloom around the Horizon Spine
            ctx.drawLayer { glow in
                glow.addFilter(.blur(radius: 6.5))
                let glowRect = CGRect(x: 6, y: spineY - 4.0, width: max(1, w - 12), height: 8.0)
                glow.fill(
                    Path(roundedRect: glowRect, cornerRadius: 4.0),
                    with: .linearGradient(
                        Gradient(stops: spineStops),
                        startPoint: CGPoint(x: 0, y: spineY),
                        endPoint: CGPoint(x: w, y: spineY)
                    )
                )
            }

            // 3. Crisp Sculpted 5.0pt Continuous Prismatic Horizon Ribbon (hosts the 4 adaptive anchor beads)
            ctx.drawLayer { lineLayer in
                let spineRect = CGRect(x: 2, y: spineY - 2.5, width: max(1, w - 4), height: 5.0)
                lineLayer.fill(
                    Path(roundedRect: spineRect, cornerRadius: 2.5),
                    with: .linearGradient(
                        Gradient(stops: spineStops),
                        startPoint: CGPoint(x: 0, y: spineY),
                        endPoint: CGPoint(x: w, y: spineY)
                    )
                )
                lineLayer.blendMode = .destinationIn
                lineLayer.fill(
                    Path(spineRect),
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: .black.opacity(0.28), location: 0.0),
                            .init(color: .black, location: 0.03),
                            .init(color: .black, location: 0.97),
                            .init(color: .black.opacity(0.28), location: 1.0),
                        ]),
                        startPoint: CGPoint(x: 2, y: spineY),
                        endPoint: CGPoint(x: w - 2, y: spineY)
                    )
                )
            }

            // 4. Embedded Adaptive Luminous Anchor Beads (White in Dark Mode / Studio Charcoal in Light Mode)
            let count = stages.count
            for idx in 0..<count {
                guard idx + 1 < boundaries.count else { continue }
                let segCenterFrac = (boundaries[idx] + boundaries[idx + 1]) * 0.5
                let cx = max(8, min(w - 8, CGFloat(segCenterFrac) * w))
                let stageColor = SleepStagePalette.color(for: stages[idx], dark: dark)

                if let sel = selectedIndex {
                    if idx == sel {
                        // Expanded active segment: luminous core bead + subtle stage halo
                        let haloR: CGFloat = 7.5
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: cx - haloR, y: spineY - haloR, width: haloR * 2, height: haloR * 2)),
                            with: .color(stageColor.opacity(dark ? 0.34 : 0.22))
                        )
                        let rimR: CGFloat = 3.6
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: cx - rimR, y: spineY - rimR, width: rimR * 2, height: rimR * 2)),
                            with: .color(dark ? Color.black.opacity(0.45) : Color.white.opacity(0.82))
                        )
                        let coreR: CGFloat = 2.5
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: cx - coreR, y: spineY - coreR, width: coreR * 2, height: coreR * 2)),
                            with: .color(dark ? Color.white.opacity(0.96) : CadenceStudioPalette.charcoal.opacity(0.92))
                        )
                    } else {
                        // Squeezed flanking segment: inviting crisp stage-colored bead
                        let rimR: CGFloat = 3.4
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: cx - rimR, y: spineY - rimR, width: rimR * 2, height: rimR * 2)),
                            with: .color(dark ? Color.black.opacity(0.42) : Color.white.opacity(0.76))
                        )
                        let dotR: CGFloat = 2.35
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: cx - dotR, y: spineY - dotR, width: dotR * 2, height: dotR * 2)),
                            with: .color(stageColor.opacity(0.96))
                        )
                    }
                } else {
                    // Default idle state: one-shot sequential entrance shimmer wave (0% idle CPU once settled)
                    let wave: Double = {
                        guard shimmerPhase > 0.001 && shimmerPhase < 1.19 else { return 0.0 }
                        let pos = count > 1 ? Double(idx) / Double(count - 1) : 0.5
                        let sweepPos = Double(shimmerPhase) * 1.25 - 0.12
                        let d = sweepPos - pos
                        return exp(-(d * d) / 0.042)
                    }()

                    let haloR = CGFloat(5.2 + wave * 5.2)
                    let haloAlpha = (dark ? 0.22 : 0.14) + wave * (dark ? 0.42 : 0.34)
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: cx - haloR, y: spineY - haloR, width: haloR * 2, height: haloR * 2)),
                        with: .color((dark ? Color.white : stageColor).opacity(haloAlpha))
                    )

                    let rimR = CGFloat(3.25 + wave * 0.75)
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: cx - rimR, y: spineY - rimR, width: rimR * 2, height: rimR * 2)),
                        with: .color(dark ? Color.black.opacity(0.46) : Color.white.opacity(0.84))
                    )

                    let coreR = CGFloat(2.2 + wave * 0.75)
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: cx - coreR, y: spineY - coreR, width: coreR * 2, height: coreR * 2)),
                        with: .color(dark ? Color.white.opacity(0.95) : CadenceStudioPalette.charcoal.opacity(0.90))
                    )
                }
            }
        }
    }
}

/// Scroll-first Tap + Horizontal Scrubbing Overlay for `SleepStageSqueezeBar` (never hijacks vertical ScrollView panning).
private struct SleepHorizonScrubOverlay: UIViewRepresentable {
    let onTap: (CGFloat) -> Void
    let onScrub: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onTap: onTap, onScrub: onScrub)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.delegate = context.coordinator
        tap.require(toFail: pan)
        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onTap = onTap
        context.coordinator.onScrub = onScrub
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onTap: (CGFloat) -> Void
        var onScrub: (CGFloat) -> Void

        init(onTap: @escaping (CGFloat) -> Void, onScrub: @escaping (CGFloat) -> Void) {
            self.onTap = onTap
            self.onScrub = onScrub
        }

        @objc func handleTap(_ gr: UITapGestureRecognizer) {
            guard gr.state == .ended, let v = gr.view else { return }
            onTap(gr.location(in: v).x)
        }

        @objc func handlePan(_ gr: UIPanGestureRecognizer) {
            guard let v = gr.view else { return }
            switch gr.state {
            case .began, .changed:
                onScrub(gr.location(in: v).x)
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let v = pan.view else { return true }
            let vel = pan.velocity(in: v)
            return abs(vel.x) > abs(vel.y) * 1.15
        }
    }
}

/// Editorial Duration Typography: `6h34` (muted smaller `h`, zero-padded minutes, no minute unit) or `18分` when < 1 hour.
private struct SleepEditorialDurationText: View {
    let seconds: TimeInterval
    let numberSize: CGFloat
    let unitSize: CGFloat
    let revealed: Bool

    var body: some View {
        let totalMins = revealed ? max(0, Int((seconds / 60.0).rounded())) : 0
        let h = totalMins / 60
        let m = totalMins % 60

        HStack(alignment: .firstTextBaseline, spacing: 0.5) {
            if h > 0 {
                Text("\(h)")
                    .font(.system(size: numberSize, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(CadenceStudioPalette.ink)
                    .contentTransition(.numericText())
                Text("h")
                    .font(.system(size: unitSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.76))
                Text(String(format: "%02d", m))
                    .font(.system(size: numberSize, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(CadenceStudioPalette.ink)
                    .contentTransition(.numericText())
            } else {
                Text("\(m)")
                    .font(.system(size: numberSize, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(CadenceStudioPalette.ink)
                    .contentTransition(.numericText())
                Text("分")
                    .font(.system(size: unitSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.78))
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.84)
    }
}

/// Seamless Connected 4-Stage Aurora Horizon Strip:
/// Default shows centered `6h34` above 4 luminous adaptive anchor beads; tap or scrub horizontally to squeeze-expand any stage.
private struct SleepStageSqueezeBar: View {
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    let night: SleepNightSummary
    @Binding var selectedStage: SleepStageKind?
    let entranceToken: Int
    let numericRollRevealed: Bool
    let numericTrigger: Int
    let dark: Bool
    let onSelectHaptic: () -> Void

    @State private var shimmerPhase: CGFloat = 0

    private struct StageEntry: Identifiable {
        var id: SleepStageKind { stage }
        let stage: SleepStageKind
        let title: String
        let seconds: TimeInterval
        let color: Color
    }

    private var entries: [StageEntry] {
        [
            StageEntry(stage: .deep, title: "深睡", seconds: night.deepSeconds, color: SleepStagePalette.color(for: .deep, dark: dark)),
            StageEntry(stage: .core, title: "核心", seconds: night.coreSeconds + night.unspecifiedSeconds, color: SleepStagePalette.color(for: .core, dark: dark)),
            StageEntry(stage: .rem, title: "REM", seconds: night.remSeconds, color: SleepStagePalette.color(for: .rem, dark: dark)),
            StageEntry(stage: .awake, title: "清醒", seconds: night.awakeSeconds, color: SleepStagePalette.color(for: .awake, dark: dark)),
        ].filter { $0.seconds > 0 }
    }

    private func stageAt(x: CGFloat, widths: [CGFloat], entries: [StageEntry]) -> SleepStageKind? {
        guard !entries.isEmpty, entries.count == widths.count else { return nil }
        var acc: CGFloat = 0
        for (idx, w) in widths.enumerated() {
            acc += w
            if x <= acc || idx == widths.count - 1 {
                return entries[idx].stage
            }
        }
        return entries.last?.stage
    }

    private func selectOrToggle(_ stage: SleepStageKind) {
        onSelectHaptic()
        CadenceMotion.run(.spring(response: 0.44, dampingFraction: 0.82), reduced: reduceMotion) {
            selectedStage = (selectedStage == stage) ? nil : stage
        }
    }

    private func scrubTo(_ stage: SleepStageKind) {
        guard selectedStage != stage else { return }
        onSelectHaptic()
        CadenceMotion.run(.spring(response: 0.36, dampingFraction: 0.84), reduced: reduceMotion) {
            selectedStage = stage
        }
    }

    private func triggerEntranceShimmer() {
        guard !reduceMotion else {
            shimmerPhase = 0
            return
        }
        shimmerPhase = 0
        withAnimation(.easeInOut(duration: 0.86).delay(0.18)) {
            shimmerPhase = 1.2
        }
    }

    var body: some View {
        let barEntries = entries
        let total = night.stageSpanSeconds
        let barTotal = max(1.0, barEntries.reduce(0.0) { $0 + $1.seconds })
        let selectedIdx = barEntries.firstIndex(where: { $0.stage == selectedStage })
        let hasActiveFocus = selectedIdx != nil

        GeometryReader { geo in
            let count = barEntries.count
            let availW = max(1, geo.size.width)
            let idleMinW = min(46.0, availW / CGFloat(max(1, count)))
            let idleFlexW = max(0, availW - idleMinW * CGFloat(count))
            let idleWidths: [CGFloat] = barEntries.map { entry in
                idleMinW + idleFlexW * CGFloat(entry.seconds / barTotal)
            }
            let squeezedNeighborW = min(28.0, availW * 0.084)
            let expandedTargetW = count > 1
                ? max(idleMinW, availW - squeezedNeighborW * CGFloat(count - 1))
                : availW

            let widths: [CGFloat] = barEntries.enumerated().map { idx, _ in
                guard hasActiveFocus else { return idleWidths[idx] }
                return (selectedIdx == idx) ? expandedTargetW : squeezedNeighborW
            }

            let w0 = widths.indices.contains(0) ? widths[0] / availW : 0
            let w1 = widths.indices.contains(1) ? widths[1] / availW : 0
            let w2 = widths.indices.contains(2) ? widths[2] / availW : 0
            let w3 = widths.indices.contains(3) ? widths[3] / availW : 0

            ZStack {
                SleepHorizonSpectrumCanvas(
                    w0: w0,
                    w1: w1,
                    w2: w2,
                    w3: w3,
                    shimmerPhase: shimmerPhase,
                    stages: barEntries.map(\.stage),
                    selectedIndex: selectedIdx,
                    dark: dark
                )
                .allowsHitTesting(false)

                if !hasActiveFocus {
                    SleepEditorialDurationText(
                        seconds: night.totalAsleepSeconds,
                        numberSize: 23.5,
                        unitSize: 13.5,
                        revealed: numericRollRevealed
                    )
                    .studioNumericBlur(trigger: numericTrigger, reduced: reduceMotion)
                    .padding(.bottom, 12)
                    .allowsHitTesting(false)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                } else {
                    HStack(spacing: 0) {
                        ForEach(Array(barEntries.enumerated()), id: \.element.id) { idx, entry in
                            let isSelected = selectedIdx == idx
                            let blockW = widths[idx]
                            let pct = numericRollRevealed ? Int(((entry.seconds / total) * 100.0).rounded()) : 0

                            ZStack {
                                if isSelected {
                                    HStack(spacing: 8) {
                                        HStack(spacing: 6) {
                                            Circle()
                                                .fill(entry.color)
                                                .frame(width: 6.5, height: 6.5)
                                            Text(entry.title)
                                                .font(.system(size: 14, weight: .bold))
                                                .foregroundStyle(CadenceStudioPalette.ink)
                                            Text("\(pct)%")
                                                .font(.system(size: 13.5, weight: .bold, design: .rounded).monospacedDigit())
                                                .foregroundStyle(entry.color)
                                        }

                                        Spacer(minLength: 4)

                                        SleepEditorialDurationText(
                                            seconds: entry.seconds,
                                            numberSize: 15.5,
                                            unitSize: 10.5,
                                            revealed: numericRollRevealed
                                        )
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.bottom, 12)
                                    .transition(.opacity)
                                }
                            }
                            .frame(width: blockW, height: 54)
                        }
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }

                SleepHorizonScrubOverlay(
                    onTap: { x in
                        if let hit = stageAt(x: x, widths: widths, entries: barEntries) {
                            selectOrToggle(hit)
                        }
                    },
                    onScrub: { x in
                        let clampedX = min(availW, max(0, x))
                        if let hit = stageAt(x: clampedX, widths: idleWidths, entries: barEntries) {
                            scrubTo(hit)
                        }
                    }
                )
            }
        }
        .frame(height: 54)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("睡眠时长 \(SleepNightSummary.formatCompactCN(night.totalAsleepSeconds))，轻点或滑动查看各阶段分布")
        .animation(reduceMotion ? nil : .spring(response: 0.44, dampingFraction: 0.82), value: selectedStage)
        .animation(reduceMotion ? nil : .spring(response: 0.46, dampingFraction: 0.80), value: night.id)
        .onAppear {
            triggerEntranceShimmer()
        }
        .onChange(of: night.id) { _, _ in
            triggerEntranceShimmer()
        }
        .onChange(of: entranceToken) { _, _ in
            triggerEntranceShimmer()
        }
    }
}

// MARK: - Smooth 7-Night Sleep Trend Card (Monotone Cubic Spline + Camera Mode Dial + Scroll-First Inspect)

private struct SleepTrendCurvePoint: Identifiable, Equatable {
    var id: String { night.id }
    let night: SleepNightSummary
    let dateLabel: String
    let value: Double
}

private struct SleepSmoothTrendCard: View {
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    let nights: [SleepNightSummary]
    let selectedNightID: String?
    @Binding var selectedMetric: SleepTrendMetric
    let isActive: Bool
    let animationToken: Int
    let dark: Bool
    let onTickHaptic: () -> Void
    let onActivateNight: (SleepNightSummary) -> Void

    @State private var inspectedID: String? = nil
    @State private var revealProgress: CGFloat = 1.0

    private var points: [SleepTrendCurvePoint] {
        nights.reversed().compactMap { night in
            guard let v = selectedMetric.value(for: night), v.isFinite else { return nil }
            return SleepTrendCurvePoint(
                night: night,
                dateLabel: StudioDateFormatters.monthDay.string(from: night.nightDate),
                value: v
            )
        }
    }

    private var inspectedPoint: SleepTrendCurvePoint? {
        guard let id = inspectedID else { return nil }
        return points.first(where: { $0.id == id })
    }

    private var targetLineValue: Double? {
        guard selectedMetric == .duration else { return nil }
        if let active = nights.first(where: { $0.id == selectedNightID }),
           let need = active.scoreBreakdown?.sleepNeedHours {
            return need
        }
        return nights.first?.scoreBreakdown?.sleepNeedHours ?? 7.5
    }

    private var yBounds: (min: Double, max: Double) {
        let vals = points.map(\.value)
        guard let rawMin = vals.min(), let rawMax = vals.max() else {
            return (0, 10)
        }
        switch selectedMetric {
        case .duration:
            let tVal = targetLineValue ?? 7.5
            let lo = max(0, floor(min(rawMin, tVal) - 1.0))
            let hi = ceil(max(rawMax, tVal) + 0.8)
            return (lo, max(lo + 2.0, hi))
        case .sleepScore, .readiness, .efficiency:
            let lo = max(0, floor((rawMin - 8.0) / 5.0) * 5.0)
            let hi = min(100, ceil((rawMax + 6.0) / 5.0) * 5.0)
            return (lo, max(lo + 20.0, hi))
        }
    }

    private func exitInspect(haptic: Bool) {
        guard inspectedID != nil else { return }
        if haptic { onTickHaptic() }
        CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
            inspectedID = nil
        }
    }

    private func nearestPoint(at x: CGFloat, leftPad: CGFloat, plotW: CGFloat, pts: [SleepTrendCurvePoint]) -> SleepTrendCurvePoint? {
        guard !pts.isEmpty else { return nil }
        if pts.count == 1 { return pts[0] }
        let frac = min(1.0, max(0.0, Double((x - leftPad) / max(1, plotW))))
        let idx = min(pts.count - 1, max(0, Int(round(frac * Double(pts.count - 1)))))
        return pts[idx]
    }

    var body: some View {
        let pts = points
        let bounds = yBounds
        let accent = selectedMetric.accent

        VStack(alignment: .leading, spacing: 10) {
            // Top Apple Camera Mode Dial (matches RunningSmoothTrendCard 1:1)
            AppleCameraModeDial(
                items: SleepTrendMetric.allCases,
                selection: $selectedMetric,
                label: \.label,
                accent: accent,
                itemWidth: 72,
                onTick: onTickHaptic
            )

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let focused = inspectedPoint {
                    HStack(spacing: 6) {
                        Text(focused.dateLabel)
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)

                        if focused.night.id != selectedNightID {
                            Button {
                                onActivateNight(focused.night)
                                exitInspect(haptic: false)
                            } label: {
                                Text("查看当晚")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(accent)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else {
                    Text("近 7 晚")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }

                Spacer(minLength: 4)

                if let focused = inspectedPoint {
                    HStack(spacing: 6) {
                        Text(selectedMetric.formatReadout(for: focused.night, value: focused.value))
                            .font(.system(size: 18, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(accent)
                            .contentTransition(.numericText())

                        Button {
                            exitInspect(haptic: true)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.65))
                        }
                        .buttonStyle(.plain)
                    }
                } else if !pts.isEmpty {
                    let avg = pts.reduce(0.0) { $0 + $1.value } / Double(pts.count)
                    Text(selectedMetric.formatReadout(for: pts.last!.night, value: avg))
                        .font(.system(size: 18, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(accent)
                        .contentTransition(.numericText())
                }
            }
            .padding(.horizontal, 4)

            GeometryReader { geo in
                let leftPad: CGFloat = 8
                let rightPad: CGFloat = 38
                let plotW = max(1, geo.size.width - leftPad - rightPad)

                SleepSmoothCurvePlot(
                    points: pts,
                    activeNightID: selectedNightID,
                    inspectedID: inspectedID,
                    targetValue: targetLineValue,
                    yMin: bounds.min,
                    yMax: bounds.max,
                    formatTick: { selectedMetric.formatTick($0) },
                    accent: accent,
                    dark: dark,
                    progress: revealProgress
                )
                .overlay {
                    StudioTapToInspectScrubOverlay(
                        isInspecting: inspectedID != nil,
                        onTap: { pt in
                            guard let hit = nearestPoint(at: pt.x, leftPad: leftPad, plotW: plotW, pts: pts) else { return }
                            if inspectedID == hit.id {
                                onActivateNight(hit.night)
                                exitInspect(haptic: false)
                            } else {
                                onTickHaptic()
                                CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                                    inspectedID = hit.id
                                }
                            }
                        },
                        onScrub: { pt in
                            guard inspectedID != nil,
                                  let hit = nearestPoint(at: pt.x, leftPad: leftPad, plotW: plotW, pts: pts) else { return }
                            if hit.id != inspectedID {
                                inspectedID = hit.id
                                onTickHaptic()
                            }
                        },
                        onVerticalScrollExit: {
                            exitInspect(haptic: false)
                        }
                    )
                }
            }
            .frame(height: 156)

            // X-axis night labels
            if !pts.isEmpty {
                HStack(spacing: 0) {
                    ForEach(Array(pts.enumerated()), id: \.element.id) { idx, pt in
                        if idx > 0 { Spacer(minLength: 2) }
                        let highlighted = (inspectedID ?? selectedNightID) == pt.id
                        Button {
                            onActivateNight(pt.night)
                        } label: {
                            Text(pt.dateLabel)
                                .font(.system(size: 10, weight: highlighted ? .bold : .medium, design: .rounded).monospacedDigit())
                                .foregroundStyle(highlighted ? accent : CadenceStudioPalette.secondaryInk)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.leading, 4)
                .padding(.trailing, 38)
            }
        }
        .padding(14)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    inspectedID != nil ? accent.opacity(dark ? 0.52 : 0.40) : CadenceStudioPalette.hairline,
                    lineWidth: inspectedID != nil ? 1.15 : 0.75
                )
        }
        .onAppear { replayCurveReveal() }
        .onChange(of: animationToken) { _, _ in
            inspectedID = nil
            replayCurveReveal()
        }
        .onChange(of: selectedMetric) { _, _ in
            inspectedID = nil
            replayCurveReveal()
        }
        .onChange(of: isActive) { _, active in
            if !active { exitInspect(haptic: false) }
        }
    }

    private func replayCurveReveal() {
        guard !reduceMotion, isActive else {
            revealProgress = 1.0
            return
        }
        revealProgress = 0.0
        withAnimation(.easeOut(duration: 0.72)) {
            revealProgress = 1.0
        }
    }
}

private struct SleepSmoothCurvePlot: View, Animatable {
    let points: [SleepTrendCurvePoint]
    let activeNightID: String?
    let inspectedID: String?
    let targetValue: Double?
    let yMin: Double
    let yMax: Double
    let formatTick: (Double) -> String
    let accent: Color
    let dark: Bool
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { ctx, sz in
            let topPad: CGFloat = 12
            let bottomPad: CGFloat = 10
            let leftPad: CGFloat = 8
            let rightPad: CGFloat = 38
            let plotW = max(1, sz.width - leftPad - rightPad)
            let plotH = max(1, sz.height - topPad - bottomPad)
            let baselineY = topPad + plotH
            let span = max(0.0001, yMax - yMin)

            func yPos(_ val: Double) -> CGFloat {
                let norm = min(1.0, max(0.0, (val - yMin) / span))
                return topPad + (1.0 - CGFloat(norm)) * plotH
            }

            func coord(at idx: Int) -> CGPoint {
                let nx: CGFloat = points.count > 1 ? CGFloat(idx) / CGFloat(points.count - 1) : 0.5
                return CGPoint(x: leftPad + nx * plotW, y: yPos(points[idx].value))
            }

            let gridColor = dark ? Color.white.opacity(0.07) : CadenceStudioPalette.charcoal.opacity(0.065)
            for gf in [CGFloat(0.0), 0.5, 1.0] {
                let y = topPad + (1.0 - gf) * plotH
                var line = Path()
                line.move(to: CGPoint(x: leftPad, y: y))
                line.addLine(to: CGPoint(x: leftPad + plotW, y: y))
                ctx.stroke(line, with: .color(gridColor), style: StrokeStyle(lineWidth: 0.75, dash: gf == 0 ? [] : [3, 3]))

                let tickVal = yMin + Double(gf) * span
                ctx.draw(
                    Text(formatTick(tickVal))
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(CadenceStudioPalette.secondaryInk),
                    at: CGPoint(x: leftPad + plotW + 20, y: y)
                )
            }

            if let targetValue {
                let ty = yPos(targetValue)
                var tPath = Path()
                tPath.move(to: CGPoint(x: leftPad, y: ty))
                tPath.addLine(to: CGPoint(x: leftPad + plotW, y: ty))
                ctx.stroke(
                    tPath,
                    with: .color(CadenceStudioPalette.acidLime.opacity(dark ? 0.52 : 0.62)),
                    style: StrokeStyle(lineWidth: 1.1, dash: [4, 4])
                )
            }

            let coords = points.indices.map(coord)
            let clipRect = CGRect(x: 0, y: 0, width: leftPad + plotW * max(0, min(1, progress)) + 12, height: sz.height)

            ctx.drawLayer { layer in
                layer.clip(to: Path(clipRect))

                if coords.count >= 2 {
                    let segs = SmoothCurveGeometry.segments(through: coords)
                    let area = SmoothCurveGeometry.areaPath(segments: segs, baselineY: baselineY)
                    layer.fill(
                        area,
                        with: .linearGradient(
                            Gradient(colors: [
                                accent.opacity(dark ? 0.28 : 0.20),
                                accent.opacity(0.0),
                            ]),
                            startPoint: CGPoint(x: 0, y: topPad),
                            endPoint: CGPoint(x: 0, y: baselineY)
                        )
                    )

                    var curve = Path()
                    curve.move(to: segs[0].from)
                    for seg in segs {
                        curve.addCurve(to: seg.to, control1: seg.c1, control2: seg.c2)
                    }
                    layer.stroke(
                        curve,
                        with: .color(accent),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
                    )
                } else if let only = coords.first {
                    var ref = Path()
                    ref.move(to: CGPoint(x: leftPad, y: only.y))
                    ref.addLine(to: CGPoint(x: leftPad + plotW, y: only.y))
                    layer.stroke(ref, with: .color(accent.opacity(0.4)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                }

                for (idx, pt) in points.enumerated() {
                    let p = coords[idx]
                    let isInspected = pt.id == inspectedID
                    let isCurrentNight = pt.id == activeNightID

                    if isInspected {
                        var vLine = Path()
                        vLine.move(to: CGPoint(x: p.x, y: topPad))
                        vLine.addLine(to: CGPoint(x: p.x, y: baselineY))
                        layer.stroke(vLine, with: .color(accent.opacity(0.42)), style: StrokeStyle(lineWidth: 1.15, dash: [3, 3]))

                        layer.fill(
                            Path(ellipseIn: CGRect(x: p.x - 10, y: p.y - 10, width: 20, height: 20)),
                            with: .color(accent.opacity(0.22))
                        )
                    }

                    let r: CGFloat = isInspected ? 5.2 : (isCurrentNight ? 4.4 : 3.0)
                    layer.fill(
                        Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                        with: .color(accent)
                    )
                    layer.stroke(
                        Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                        with: .color(CadenceStudioPalette.stageWell),
                        lineWidth: isInspected || isCurrentNight ? 2.0 : 1.4
                    )
                }
            }
        }
    }
}

/// 120Hz Coupled Spring Physics Engine for `SleepHypnogramCard`:
/// Eliminates stiff boolean cuts during vertical-line scrubbing — every segment breathes in height, lift, opacity, and halo,
/// nearby segments sympathetically lean toward the magnetic beam, and crossing segments emits a subtle ripple wave.
private final class HypnogramFieldSimulation {
    struct SegParticle {
        var focus: Double = 0.0
        var vFocus: Double = 0.0
        var alpha: Double = 0.95
        var vAlpha: Double = 0.0
        var scaleY: Double = 1.0
        var vScaleY: Double = 0.0
        var liftY: Double = 0.0
        var vLiftY: Double = 0.0
    }

    struct Ripple {
        let originFrac: Double
        let startTime: TimeInterval
        let amplitude: Double
    }

    var particles: [SegParticle] = []
    var ripples: [Ripple] = []

    private(set) var beamX: Double = 0.5
    private var vBeamX: Double = 0.0

    private(set) var beamPresence: Double = 0.0
    private var vBeamPresence: Double = 0.0

    private(set) var beamR: Double = 0.44
    private var vBeamR: Double = 0.0
    private(set) var beamG: Double = 0.43
    private var vBeamG: Double = 0.0
    private(set) var beamB: Double = 0.98
    private var vBeamB: Double = 0.0

    private var syncedNightID: String = ""
    private var lastStepTime: TimeInterval = 0

    static func stageRGB(_ stage: SleepStageKind, dark: Bool) -> (Double, Double, Double) {
        switch stage {
        case .deep:
            return dark ? (0.44, 0.43, 0.98) : (0.35, 0.31, 0.90)
        case .core, .unspecified:
            return dark ? (0.31, 0.62, 1.00) : (0.18, 0.52, 0.96)
        case .rem:
            return dark ? (0.18, 0.83, 0.71) : (0.08, 0.69, 0.58)
        case .awake:
            return dark ? (0.90, 0.48, 0.68) : (0.84, 0.33, 0.56)
        case .inBed:
            return (0.55, 0.58, 0.65)
        }
    }

    func ensureSynced(night: SleepNightSummary, dark: Bool) {
        if syncedNightID != night.id || particles.count != night.segments.count {
            syncedNightID = night.id
            particles = Array(repeating: SegParticle(), count: night.segments.count)
            ripples.removeAll()
            beamPresence = 0
            vBeamPresence = 0
            let rgb = Self.stageRGB(.deep, dark: dark)
            beamR = rgb.0; beamG = rgb.1; beamB = rgb.2
            vBeamR = 0; vBeamG = 0; vBeamB = 0
            lastStepTime = 0
        }
    }

    func snapBeamIfEntering(to frac: Double, stage: SleepStageKind, dark: Bool) {
        if beamPresence < 0.06 {
            beamX = frac
            vBeamX = 0
            let rgb = Self.stageRGB(stage, dark: dark)
            beamR = rgb.0; beamG = rgb.1; beamB = rgb.2
            vBeamR = 0; vBeamG = 0; vBeamB = 0
        }
    }

    func emitRipple(at frac: Double, now: TimeInterval, amplitude: Double = 0.44) {
        ripples.removeAll { now - $0.startTime > 0.65 }
        if ripples.count >= 5 { ripples.removeFirst() }
        ripples.append(Ripple(originFrac: min(1, max(0, frac)), startTime: now, amplitude: amplitude))
    }

    func advance(
        to now: TimeInterval,
        night: SleepNightSummary,
        scrubbedFraction: CGFloat?,
        focusedSegID: String?,
        highlightedStage: SleepStageKind?,
        dark: Bool,
        reducedMotion: Bool
    ) {
        ensureSynced(night: night, dark: dark)
        let n = night.segments.count
        guard n > 0 else { return }

        let totalSpan = max(1.0, night.timelineEnd.timeIntervalSince(night.timelineStart))
        let targetPresence: Double = scrubbedFraction != nil ? 1.0 : 0.0
        let targetBeamX: Double = scrubbedFraction.map { Double($0) } ?? beamX

        let targetStage: SleepStageKind = {
            if let fid = focusedSegID, let hit = night.segments.first(where: { $0.id == fid }) {
                return hit.stage
            }
            return highlightedStage ?? .deep
        }()
        let targetRGB = Self.stageRGB(targetStage, dark: dark)

        if reducedMotion || lastStepTime == 0 {
            lastStepTime = now
            if reducedMotion {
                beamX = targetBeamX
                beamPresence = targetPresence
                beamR = targetRGB.0; beamG = targetRGB.1; beamB = targetRGB.2
                for i in 0..<n {
                    let seg = night.segments[i]
                    let isHit = focusedSegID == seg.id
                    let matchesBar = highlightedStage.map { hs in
                        hs == .core ? (seg.stage == .core || seg.stage == .unspecified) : (seg.stage == hs)
                    } ?? false
                    particles[i].focus = isHit ? 1.0 : (matchesBar ? 0.75 : 0.0)
                    particles[i].scaleY = isHit ? 1.24 : 1.0
                    particles[i].liftY = isHit ? -2.0 : 0.0
                    if scrubbedFraction != nil {
                        particles[i].alpha = isHit ? 1.0 : 0.32
                    } else if highlightedStage != nil {
                        particles[i].alpha = matchesBar ? 1.0 : 0.24
                    } else {
                        particles[i].alpha = 0.95
                    }
                }
                return
            }
        }

        let rawDt = now - lastStepTime
        lastStepTime = now
        guard rawDt > 0.0001 else { return }
        let clampedDt = min(rawDt, 1.0 / 28.0)
        let subSteps = max(1, Int(ceil(clampedDt / (1.0 / 120.0))))
        let dt = clampedDt / Double(subSteps)

        ripples.removeAll { now - $0.startTime > 0.65 }

        for _ in 0..<subSteps {
            // Beam position, presence, and stage-color springs
            let ax = 420.0 * (targetBeamX - beamX) - 34.0 * vBeamX
            vBeamX += ax * dt
            beamX += vBeamX * dt

            let ap = 300.0 * (targetPresence - beamPresence) - 28.0 * vBeamPresence
            vBeamPresence += ap * dt
            beamPresence = min(1.15, max(0.0, beamPresence + vBeamPresence * dt))

            let ar = 260.0 * (targetRGB.0 - beamR) - 28.0 * vBeamR
            let ag = 260.0 * (targetRGB.1 - beamG) - 28.0 * vBeamG
            let ab = 260.0 * (targetRGB.2 - beamB) - 28.0 * vBeamB
            vBeamR += ar * dt; beamR += vBeamR * dt
            vBeamG += ag * dt; beamG += vBeamG * dt
            vBeamB += ab * dt; beamB += vBeamB * dt

            for i in 0..<n {
                let seg = night.segments[i]
                let sFrac = seg.startDate.timeIntervalSince(night.timelineStart) / totalSpan
                let eFrac = seg.endDate.timeIntervalSince(night.timelineStart) / totalSpan
                let midFrac = (sFrac + eFrac) * 0.5
                let distToBeam = max(0.0, max(sFrac - beamX, beamX - eFrac))
                let proximity = beamPresence * exp(-pow(distToBeam / 0.068, 2))

                var rippleWave = 0.0
                for rp in ripples {
                    let age = max(0.0, now - rp.startTime)
                    let front = age * 1.85
                    let d = abs(midFrac - rp.originFrac)
                    let packet = exp(-pow((d - front) / 0.065, 2)) * exp(-age * 4.4)
                    rippleWave += packet * rp.amplitude
                }

                let isHit = (scrubbedFraction != nil) && (focusedSegID == seg.id)
                let matchesBar: Bool = {
                    guard let hs = highlightedStage else { return false }
                    if hs == .core { return seg.stage == .core || seg.stage == .unspecified }
                    return seg.stage == hs
                }()

                let tgtFocus: Double = {
                    if scrubbedFraction != nil {
                        return isHit ? 1.0 : min(0.42, proximity * 0.42)
                    }
                    if highlightedStage != nil {
                        return matchesBar ? 0.78 : 0.0
                    }
                    return 0.0
                }()

                let tgtAlpha: Double = {
                    if scrubbedFraction != nil {
                        return isHit ? 1.0 : (0.32 + 0.28 * proximity)
                    }
                    if highlightedStage != nil {
                        return matchesBar ? 1.0 : 0.24
                    }
                    return 0.95
                }()

                let tgtScaleY: Double = {
                    let base: Double
                    if scrubbedFraction != nil {
                        base = isHit ? 1.28 : (0.91 + 0.17 * proximity)
                    } else if highlightedStage != nil {
                        base = matchesBar ? 1.12 : 0.90
                    } else {
                        base = 1.0
                    }
                    return base + rippleWave * 0.16
                }()

                let tgtLiftY: Double = (isHit ? -2.4 : (-0.7 * proximity)) - rippleWave * 2.2

                var p = particles[i]
                let af = 310.0 * (tgtFocus - p.focus) - 23.0 * p.vFocus
                p.vFocus += af * dt
                p.focus = max(0.0, p.focus + p.vFocus * dt)

                let aa = 260.0 * (tgtAlpha - p.alpha) - 28.0 * p.vAlpha
                p.vAlpha += aa * dt
                p.alpha = min(1.0, max(0.12, p.alpha + p.vAlpha * dt))

                let asy = 300.0 * (tgtScaleY - p.scaleY) - 20.5 * p.vScaleY
                p.vScaleY += asy * dt
                p.scaleY = max(0.65, p.scaleY + p.vScaleY * dt)

                let aly = 290.0 * (tgtLiftY - p.liftY) - 20.0 * p.vLiftY
                p.vLiftY += aly * dt
                p.liftY += p.vLiftY * dt

                particles[i] = p
            }
        }
    }

    func isSettled(now: TimeInterval, scrubbedFraction: CGFloat?) -> Bool {
        if !ripples.allSatisfy({ now - $0.startTime > 0.62 }) { return false }
        let tgtPres = scrubbedFraction != nil ? 1.0 : 0.0
        if abs(beamPresence - tgtPres) > 0.004 || abs(vBeamPresence) > 0.004 || abs(vBeamX) > 0.004 {
            return false
        }
        for p in particles {
            if abs(p.vFocus) > 0.005 || abs(p.vScaleY) > 0.005 || abs(p.vAlpha) > 0.005 || abs(p.vLiftY) > 0.02 {
                return false
            }
        }
        return true
    }
}

/// Unboxed Open-Canvas Sleep Hypnogram Hero ("悬浮融入主界面 · 120Hz 灵动分段交互"):
/// Matches `RunningDotMatrixRing` studio language — breathing diffused aura backdrop, coupled spring segment physics,
/// edge-feathered luminous stage field, and borderless aurora horizon stage strip.
private struct SleepHypnogramCard: View {
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    let night: SleepNightSummary
    let isActive: Bool
    let animationToken: Int
    let numericRollRevealed: Bool
    let numericTrigger: Int
    @Binding var showHROverlay: Bool
    let dark: Bool
    @Binding var highlightedStage: SleepStageKind?
    let onScrubHaptic: () -> Void

    @State private var sim = HypnogramFieldSimulation()
    @State private var isSimulating = false
    @State private var simWakeToken = 0
    @State private var splitStartTime: TimeInterval = 0
    @State private var isSplitAnimating = false
    @State private var hrAnimStartTime: TimeInterval = 0
    @State private var hrAnimDelay: TimeInterval = 0
    @State private var isHRAnimating = false
    @State private var hrDrawForward = false
    @State private var scrubbedFraction: CGFloat? = nil
    @State private var lastScrubbedSegmentID: String? = nil

    private let splitTotalDuration: TimeInterval = 0.94
    private let hrRevealDuration: TimeInterval = 0.72
    private let hrHideDuration: TimeInterval = 0.24

    private var isInspecting: Bool {
        scrubbedFraction != nil
    }

    private struct TrackRow {
        let label: String
        let stages: [SleepStageKind]
        let color: Color
    }

    private var tracks: [TrackRow] {
        if night.hasStageBreakdown {
            return [
                TrackRow(label: "清醒", stages: [.awake], color: SleepStagePalette.color(for: .awake, dark: dark)),
                TrackRow(label: "REM", stages: [.rem], color: SleepStagePalette.color(for: .rem, dark: dark)),
                TrackRow(label: "核心", stages: [.core, .unspecified], color: SleepStagePalette.color(for: .core, dark: dark)),
                TrackRow(label: "深睡", stages: [.deep], color: SleepStagePalette.color(for: .deep, dark: dark)),
            ]
        }
        return [
            TrackRow(label: "清醒", stages: [.awake], color: SleepStagePalette.color(for: .awake, dark: dark)),
            TrackRow(label: "睡眠", stages: [.unspecified, .core, .rem, .deep], color: SleepStagePalette.color(for: .core, dark: dark)),
        ]
    }

    private func rowIndex(for stage: SleepStageKind) -> Int {
        tracks.firstIndex(where: { $0.stages.contains(stage) }) ?? max(0, tracks.count - 1)
    }

    private func color(for stage: SleepStageKind) -> Color {
        tracks[rowIndex(for: stage)].color
    }

    private func label(for stage: SleepStageKind) -> String {
        switch stage {
        case .awake: "清醒"
        case .rem: "REM"
        case .core: "核心"
        case .deep: "深睡"
        case .unspecified: "睡眠"
        case .inBed: "卧床"
        }
    }

    private func compactDuration(_ seconds: TimeInterval) -> String {
        SleepNightSummary.formatCompactCN(seconds)
    }

    private func interpolatedHeartRateBPM(at fraction: CGFloat) -> Double? {
        let pts = night.heartRateTimeline
        guard pts.count >= 2 else { return pts.first?.bpm }
        let span = max(1, night.timelineEnd.timeIntervalSince(night.timelineStart))
        let scale: CGFloat = 1000.0
        let normPts: [CGPoint] = pts.map { pt in
            let xf = min(1.0, max(0.0, pt.timestamp.timeIntervalSince(night.timelineStart) / span))
            return CGPoint(x: CGFloat(xf) * scale, y: CGFloat(pt.bpm))
        }
        let segs = SmoothCurveGeometry.segments(through: normPts)
        guard let exactBPM = SmoothCurveGeometry.evaluateY(segments: segs, atX: fraction * scale, tolerance: 2.0) else {
            return nil
        }
        return Double(exactBPM)
    }

    private func segment(for fraction: CGFloat) -> SleepStageSegment? {
        let span = max(1, night.timelineEnd.timeIntervalSince(night.timelineStart))
        let targetDate = night.timelineStart.addingTimeInterval(Double(fraction) * span)
        return night.segments.first(where: { targetDate >= $0.startDate && targetDate <= $0.endDate })
            ?? night.segments.min(by: { abs($0.startDate.timeIntervalSince(targetDate)) < abs($1.startDate.timeIntervalSince(targetDate)) })
    }

    private var scrubbedSegment: SleepStageSegment? {
        guard let frac = scrubbedFraction else { return nil }
        return segment(for: frac)
    }

    private func wakeSimulation() {
        isSimulating = true
        simWakeToken &+= 1
    }

    private func exitInspect(haptic: Bool) {
        guard isInspecting else { return }
        if haptic { onScrubHaptic() }
        let lastFrac = Double(scrubbedFraction ?? 0.5)
        sim.emitRipple(at: lastFrac, now: Date.timeIntervalSinceReferenceDate, amplitude: 0.36)
        CadenceMotion.run(.spring(response: 0.36, dampingFraction: 0.82), reduced: reduceMotion) {
            scrubbedFraction = nil
            lastScrubbedSegmentID = nil
        }
        wakeSimulation()
    }

    private func handleTap(at pt: CGPoint, width w: CGFloat) {
        guard !night.segments.isEmpty else { return }
        if highlightedStage != nil {
            highlightedStage = nil
        }
        let frac = min(1, max(0, pt.x / max(1, w)))
        let hit = segment(for: frac)
        if isInspecting, let hit, hit.id == scrubbedSegment?.id {
            exitInspect(haptic: true)
            return
        }
        let now = Date.timeIntervalSinceReferenceDate
        sim.ensureSynced(night: night, dark: dark)
        sim.snapBeamIfEntering(to: Double(frac), stage: hit?.stage ?? .core, dark: dark)
        sim.emitRipple(at: Double(frac), now: now, amplitude: 0.52)
        onScrubHaptic()
        CadenceMotion.run(.spring(response: 0.34, dampingFraction: 0.80), reduced: reduceMotion) {
            scrubbedFraction = frac
            lastScrubbedSegmentID = hit?.id
        }
        wakeSimulation()
    }

    private func handleScrub(at pt: CGPoint, width w: CGFloat) {
        guard isInspecting, !night.segments.isEmpty else { return }
        let frac = min(1, max(0, pt.x / max(1, w)))
        scrubbedFraction = frac
        if let seg = segment(for: frac), seg.id != lastScrubbedSegmentID {
            lastScrubbedSegmentID = seg.id
            sim.emitRipple(at: Double(frac), now: Date.timeIntervalSinceReferenceDate, amplitude: 0.42)
            onScrubHaptic()
        }
        wakeSimulation()
    }

    private var axisTimeLabels: [Date] {
        let start = night.timelineStart
        let end = night.timelineEnd
        let span = end.timeIntervalSince(start)
        guard span > 0 else { return [start] }
        return (0...4).map { i in
            start.addingTimeInterval(span * Double(i) / 4.0)
        }
    }

    private func stageSeconds(for stage: SleepStageKind) -> TimeInterval {
        switch stage {
        case .deep: night.deepSeconds
        case .core, .unspecified: night.coreSeconds + night.unspecifiedSeconds
        case .rem: night.remSeconds
        case .awake: night.awakeSeconds
        case .inBed: 0
        }
    }

    private var activeAuraPrimaryColor: Color {
        if let seg = scrubbedSegment {
            return color(for: seg.stage)
        }
        if let hs = highlightedStage {
            return color(for: hs)
        }
        return SleepStagePalette.color(for: .deep, dark: dark)
    }

    private var activeAuraSecondaryColor: Color {
        if let seg = scrubbedSegment {
            return seg.stage == .rem
                ? SleepStagePalette.color(for: .core, dark: dark)
                : SleepStagePalette.color(for: .rem, dark: dark)
        }
        if let hs = highlightedStage {
            return hs == .deep
                ? SleepStagePalette.color(for: .core, dark: dark)
                : SleepStagePalette.color(for: .deep, dark: dark)
        }
        return SleepStagePalette.color(for: .rem, dark: dark)
    }

    var body: some View {
        let chartHeight: CGFloat = night.hasStageBreakdown ? 252 : 168
        let labelGutter: CGFloat = 38
        let auraXNorm: CGFloat = scrubbedFraction.map { ($0 - 0.5) * 0.72 } ?? -0.08
        let auraAnimKey = "\(night.id)-\(highlightedStage?.rawValue ?? "none")-\(Int((scrubbedFraction ?? -1) * 24))"

        ZStack {
            // 0. Breathing Diffused Blurred Backdrop ("模糊背影") —heroic scale matching RunningDotMatrixRing
            GeometryReader { auraGeo in
                let w = auraGeo.size.width
                let h = auraGeo.size.height
                ZStack {
                    Ellipse()
                        .fill(
                            RadialGradient(
                                stops: [
                                    .init(color: activeAuraPrimaryColor.opacity(dark ? 0.26 : 0.15), location: 0.0),
                                    .init(color: activeAuraPrimaryColor.opacity(dark ? 0.13 : 0.075), location: 0.45),
                                    .init(color: activeAuraPrimaryColor.opacity(dark ? 0.04 : 0.02), location: 0.76),
                                    .init(color: .clear, location: 1.0),
                                ],
                                center: .center,
                                startRadius: 0,
                                endRadius: max(w, h) * 0.48
                            )
                        )
                        .frame(width: w * 0.96, height: h * 0.88)
                        .offset(x: auraXNorm * w, y: -6)

                    Ellipse()
                        .fill(
                            RadialGradient(
                                stops: [
                                    .init(color: activeAuraSecondaryColor.opacity(dark ? 0.17 : 0.10), location: 0.0),
                                    .init(color: activeAuraSecondaryColor.opacity(dark ? 0.08 : 0.045), location: 0.48),
                                    .init(color: .clear, location: 1.0),
                                ],
                                center: .center,
                                startRadius: 0,
                                endRadius: max(w, h) * 0.38
                            )
                        )
                        .frame(width: w * 0.76, height: h * 0.72)
                        .offset(x: -auraXNorm * w * 0.65 + 26, y: 20)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(reduceMotion ? nil : .spring(response: 0.62, dampingFraction: 0.78), value: auraAnimKey)
            }
            .allowsHitTesting(false)

            VStack(spacing: 16) {
                // 1. Heroic Unboxed Hypnogram Stage Field (Commands ~60% of viewport alongside Aurora Stage Strip)
                VStack(spacing: 10) {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(spacing: 0) {
                            ForEach(tracks.indices, id: \.self) { idx in
                                let trackStageMatch: Bool = {
                                    if let seg = scrubbedSegment {
                                        return tracks[idx].stages.contains(seg.stage)
                                    }
                                    if let hs = highlightedStage {
                                        return tracks[idx].stages.contains(hs)
                                    }
                                    return false
                                }()
                                Text(tracks[idx].label)
                                    .font(.system(size: 11.5, weight: trackStageMatch ? .bold : .semibold, design: .rounded))
                                    .foregroundStyle(trackStageMatch ? tracks[idx].color : CadenceStudioPalette.secondaryInk.opacity(0.76))
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                            }
                        }
                        .frame(width: labelGutter, height: chartHeight)

                        TimelineView(.animation(minimumInterval: 1.0 / 120.0, paused: (!isSplitAnimating && !isSimulating && !isHRAnimating) || !isActive || reduceMotion)) { context in
                            let now = context.date.timeIntervalSinceReferenceDate
                            let elapsed = isSplitAnimating
                                ? max(0.0, now - splitStartTime)
                                : splitTotalDuration
                            let animating = isSplitAnimating && !reduceMotion && elapsed < splitTotalDuration
                            let hrProgress: Double = {
                                guard night.heartRateTimeline.count >= 2 else { return 0 }
                                if reduceMotion { return showHROverlay ? 1.0 : 0.0 }
                                if isHRAnimating {
                                    let dt = max(0.0, now - hrAnimStartTime - hrAnimDelay)
                                    if hrDrawForward {
                                        let u = min(1.0, dt / hrRevealDuration)
                                        // Smooth cubic ease-out for silky left-to-right stroke draw-in
                                        return 1.0 - pow(1.0 - u, 3.0)
                                    } else {
                                        let u = min(1.0, dt / hrHideDuration)
                                        return pow(1.0 - u, 2.0)
                                    }
                                }
                                return showHROverlay ? 1.0 : 0.0
                            }()

                            GeometryReader { geo in
                                let w = geo.size.width
                                let h = geo.size.height
                                let totalSpan = max(1, night.timelineEnd.timeIntervalSince(night.timelineStart))
                                let rowH = h / CGFloat(max(1, tracks.count))
                                let barH = min(32, rowH * 0.52)
                                let centerY = h * 0.5

                                Canvas { ctx, sz in
                                    sim.advance(
                                        to: now,
                                        night: night,
                                        scrubbedFraction: scrubbedFraction,
                                        focusedSegID: scrubbedSegment?.id,
                                        highlightedStage: highlightedStage,
                                        dark: dark,
                                        reducedMotion: reduceMotion
                                    )

                                    let guidePeak = dark ? Color.white.opacity(0.075) : CadenceStudioPalette.charcoal.opacity(0.065)
                                    for r in 0..<tracks.count {
                                        let yCenter = rowH * (CGFloat(r) + 0.5)
                                        var guide = Path()
                                        guide.move(to: CGPoint(x: 0, y: yCenter))
                                        guide.addLine(to: CGPoint(x: sz.width, y: yCenter))
                                        ctx.stroke(
                                            guide,
                                            with: .linearGradient(
                                                Gradient(stops: [
                                                    .init(color: .clear, location: 0.0),
                                                    .init(color: guidePeak, location: 0.10),
                                                    .init(color: guidePeak, location: 0.90),
                                                    .init(color: .clear, location: 1.0),
                                                ]),
                                                startPoint: CGPoint(x: 0, y: yCenter),
                                                endPoint: CGPoint(x: sz.width, y: yCenter)
                                            ),
                                            lineWidth: 0.8
                                        )
                                    }

                                    let connectorAlpha: Double = animating
                                        ? min(1.0, max(0.0, (elapsed - 0.48) / 0.36))
                                        : 1.0
                                    if connectorAlpha > 0.02 && night.segments.count >= 2 {
                                        for i in 0..<(night.segments.count - 1) {
                                            let a = night.segments[i]
                                            let b = night.segments[i + 1]
                                            let gap = b.startDate.timeIntervalSince(a.endDate)
                                            guard gap <= 180 else { continue }
                                            let x = CGFloat(a.endDate.timeIntervalSince(night.timelineStart) / totalSpan) * sz.width
                                            let fA = sim.particles.indices.contains(i) ? sim.particles[i].focus : 0.0
                                            let fB = sim.particles.indices.contains(i + 1) ? sim.particles[i + 1].focus : 0.0
                                            let liftA = sim.particles.indices.contains(i) ? CGFloat(sim.particles[i].liftY) : 0
                                            let liftB = sim.particles.indices.contains(i + 1) ? CGFloat(sim.particles[i + 1].liftY) : 0
                                            let yA = rowH * (CGFloat(rowIndex(for: a.stage)) + 0.5) + liftA
                                            let yB = rowH * (CGFloat(rowIndex(for: b.stage)) + 0.5) + liftB
                                            var link = Path()
                                            link.move(to: CGPoint(x: x, y: yA))
                                            link.addLine(to: CGPoint(x: x, y: yB))
                                            let idleConn = dark ? 0.34 : 0.26
                                            let focusBoost = max(fA, fB)
                                            let baseDim = (sim.beamPresence > 0.05 || highlightedStage != nil) ? 0.14 : idleConn
                                            let dynConn = min(0.76, baseDim + focusBoost * 0.48) * connectorAlpha
                                            ctx.stroke(
                                                link,
                                                with: .linearGradient(
                                                    Gradient(colors: [
                                                        color(for: a.stage).opacity(dynConn),
                                                        color(for: b.stage).opacity(dynConn),
                                                    ]),
                                                    startPoint: CGPoint(x: x, y: yA),
                                                    endPoint: CGPoint(x: x, y: yB)
                                                ),
                                                style: StrokeStyle(lineWidth: 1.35 + CGFloat(focusBoost) * 0.55, lineCap: .round)
                                            )
                                        }
                                    }

                                    var focusedSegCenterY: CGFloat = centerY
                                    for (idx, seg) in night.segments.enumerated() {
                                        let r = rowIndex(for: seg.stage)
                                        let targetY = rowH * (CGFloat(r) + 0.5)
                                        let startFrac = seg.startDate.timeIntervalSince(night.timelineStart) / totalSpan
                                        let endFrac = seg.endDate.timeIntervalSince(night.timelineStart) / totalSpan
                                        let x0 = CGFloat(startFrac) * sz.width
                                        let x1 = CGFloat(endFrac) * sz.width
                                        let baseW = max(3.0, x1 - x0)

                                        let midFrac = min(1.0, max(0.0, (startFrac + endFrac) * 0.5))
                                        let segU: Double = {
                                            guard animating else { return 1.0 }
                                            let segStart = 0.08 + midFrac * 0.14
                                            let segDur = 0.62
                                            return min(1.0, max(0.0, (elapsed - segStart) / segDur))
                                        }()
                                        let eased: Double = segU >= 1.0
                                            ? 1.0
                                            : (1.0 - exp(-6.6 * segU) * cos(segU * .pi * 1.45))
                                        let clampedEased = max(0.0, eased)

                                        let p = sim.particles.indices.contains(idx) ? sim.particles[idx] : HypnogramFieldSimulation.SegParticle()
                                        let liveY = centerY + (targetY + CGFloat(p.liftY) - centerY) * CGFloat(eased)
                                        let liveH = barH * CGFloat(1.08 - 0.08 * min(1.0, clampedEased)) * CGFloat(p.scaleY)
                                        let expandX = CGFloat(min(1.0, p.focus)) * 1.5
                                        let barW = baseW + expandX * 2.0
                                        let radius = min(barW * 0.5, CGFloat(1.4 + 5.8 * min(1.0, clampedEased) + p.focus * 2.2))

                                        let rect = CGRect(x: x0 - expandX, y: liveY - liveH * 0.5, width: barW, height: liveH)
                                        let segColor = color(for: seg.stage)
                                        let segAlpha = p.alpha

                                        if scrubbedSegment?.id == seg.id {
                                            focusedSegCenterY = liveY
                                        }

                                        // Soft spring-driven luminous halo that swells smoothly with `p.focus`
                                        if segAlpha > 0.45 || p.focus > 0.04 {
                                            let haloPad: CGFloat = 2.0 + CGFloat(p.focus) * 4.6
                                            let haloRect = rect.insetBy(dx: -haloPad, dy: -haloPad)
                                            let baseHalo = (dark ? 0.12 : 0.07) * max(0.0, (segAlpha - 0.45) / 0.55)
                                            let focusHalo = (dark ? 0.26 : 0.18) * min(1.2, p.focus)
                                            ctx.fill(
                                                Path(roundedRect: haloRect, cornerRadius: radius + haloPad),
                                                with: .color(segColor.opacity(min(0.45, baseHalo + focusHalo)))
                                            )
                                        }

                                        ctx.fill(
                                            Path(roundedRect: rect, cornerRadius: radius),
                                            with: .color(segColor.opacity(segAlpha))
                                        )
                                    }

                                    // 2. Vertical Magnetic Selection Beam (drawn BEFORE HR curve & intersection dot so focal beads stay razor sharp)
                                    let pres = min(1.0, max(0.0, sim.beamPresence))
                                    let beamScreenX = max(1, min(sz.width - 1, CGFloat(sim.beamX) * sz.width))
                                    if pres > 0.015 {
                                        let sx = beamScreenX
                                        let beamColor = Color(
                                            red: min(1, max(0, sim.beamR)),
                                            green: min(1, max(0, sim.beamG)),
                                            blue: min(1, max(0, sim.beamB))
                                        )

                                        var cursor = Path()
                                        cursor.move(to: CGPoint(x: sx, y: 0))
                                        cursor.addLine(to: CGPoint(x: sx, y: sz.height))

                                        // Soft outer magnetic beam glow
                                        ctx.stroke(
                                            cursor,
                                            with: .linearGradient(
                                                Gradient(stops: [
                                                    .init(color: .clear, location: 0.0),
                                                    .init(color: beamColor.opacity(0.22 * pres), location: 0.18),
                                                    .init(color: beamColor.opacity(0.22 * pres), location: 0.82),
                                                    .init(color: .clear, location: 1.0),
                                                ]),
                                                startPoint: CGPoint(x: sx, y: 0),
                                                endPoint: CGPoint(x: sx, y: sz.height)
                                            ),
                                            style: StrokeStyle(lineWidth: 5.5, lineCap: .round)
                                        )

                                        // Crisp elastic vertical needle
                                        ctx.stroke(
                                            cursor,
                                            with: .linearGradient(
                                                Gradient(stops: [
                                                    .init(color: .clear, location: 0.0),
                                                    .init(color: beamColor.opacity(0.92 * pres), location: 0.14),
                                                    .init(color: beamColor.opacity(0.92 * pres), location: 0.86),
                                                    .init(color: .clear, location: 1.0),
                                                ]),
                                                startPoint: CGPoint(x: sx, y: 0),
                                                endPoint: CGPoint(x: sx, y: sz.height)
                                            ),
                                            style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
                                        )

                                        // Luminous focal bead at the active segment's vertical track
                                        let beadR: CGFloat = 3.2 * CGFloat(pres)
                                        let beadRect = CGRect(x: sx - beadR, y: focusedSegCenterY - beadR, width: beadR * 2, height: beadR * 2)
                                        ctx.fill(Path(ellipseIn: beadRect), with: .color(Color.white.opacity(0.92 * pres)))
                                        ctx.stroke(Path(ellipseIn: beadRect), with: .color(beamColor.opacity(pres)), lineWidth: 1.5)
                                    }

                                    // 3. Optional Nocturnal Heart Rate Curve Overlay (120Hz arc-length reveal + exact cubic intersection bead)
                                    if hrProgress > 0.005 && night.heartRateTimeline.count >= 2 {
                                        let hrPts = night.heartRateTimeline
                                        let minBPM = (hrPts.map(\.bpm).min() ?? 50) - 3.0
                                        let maxBPM = max(minBPM + 12.0, (hrPts.map(\.bpm).max() ?? 75) + 3.0)
                                        let hrSpan = max(1.0, maxBPM - minBPM)
                                        let hrPadY: CGFloat = 14
                                        let hrUsableH = max(10, sz.height - hrPadY * 2)
                                        let coords: [CGPoint] = hrPts.map { pt in
                                            let xf = min(1.0, max(0.0, pt.timestamp.timeIntervalSince(night.timelineStart) / totalSpan))
                                            let yf = min(1.0, max(0.0, (pt.bpm - minBPM) / hrSpan))
                                            return CGPoint(x: CGFloat(xf) * sz.width, y: hrPadY + (1.0 - CGFloat(yf)) * hrUsableH)
                                        }
                                        let hrSegs = SmoothCurveGeometry.segments(through: coords)
                                        if let firstSeg = hrSegs.first, let lastSeg = hrSegs.last {
                                            var fullHRPath = Path()
                                            fullHRPath.move(to: firstSeg.from)
                                            for s in hrSegs {
                                                fullHRPath.addCurve(to: s.to, control1: s.c1, control2: s.c2)
                                            }

                                            let drawnPath = hrProgress >= 0.999
                                                ? fullHRPath
                                                : fullHRPath.trimmedPath(from: 0, to: CGFloat(hrProgress))
                                            let hrAlpha = hrDrawForward ? min(1.0, hrProgress * 2.5) : hrProgress
                                            let hrTint = CadenceStudioPalette.coralOverload

                                            ctx.stroke(
                                                drawnPath,
                                                with: .color(hrTint.opacity((dark ? 0.24 : 0.16) * hrAlpha)),
                                                style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round)
                                            )
                                            ctx.stroke(
                                                drawnPath,
                                                with: .color(hrTint.opacity((dark ? 0.88 : 0.80) * hrAlpha)),
                                                style: StrokeStyle(lineWidth: 1.85, lineCap: .round, lineJoin: .round)
                                            )

                                            // Luminous leading spark while curve is actively drawing in
                                            if hrDrawForward && hrProgress > 0.02 && hrProgress < 0.985,
                                               let tip = drawnPath.currentPoint {
                                                let fadeTip = min(1.0, (1.0 - hrProgress) * 10.0)
                                                let glowR: CGFloat = 6.5
                                                ctx.fill(
                                                    Path(ellipseIn: CGRect(x: tip.x - glowR, y: tip.y - glowR, width: glowR * 2, height: glowR * 2)),
                                                    with: .radialGradient(
                                                        Gradient(colors: [hrTint.opacity(0.62 * fadeTip), hrTint.opacity(0.0)]),
                                                        center: tip,
                                                        startRadius: 0,
                                                        endRadius: glowR
                                                    )
                                                )
                                                let coreR: CGFloat = 2.6
                                                ctx.fill(
                                                    Path(ellipseIn: CGRect(x: tip.x - coreR, y: tip.y - coreR, width: coreR * 2, height: coreR * 2)),
                                                    with: .color(Color.white.opacity(0.95 * fadeTip))
                                                )
                                            }

                                            let drawnMaxX = hrProgress >= 0.999
                                                ? lastSeg.to.x
                                                : (drawnPath.currentPoint?.x ?? lastSeg.to.x)

                                            // Quietly reveal nocturnal lowest HR nadir marker when idle; fade it out while scrubbing
                                            // so only the single live dot + BPM readout tracks along the curve with the vertical beam.
                                            if let nadirIdx = hrPts.indices.min(by: { hrPts[$0].bpm < hrPts[$1].bpm }) {
                                                let np = coords[nadirIdx]
                                                let baseNadirAlpha: Double = hrDrawForward
                                                    ? (hrProgress >= 0.995 ? 1.0 : min(1.0, max(0.0, Double((drawnMaxX - (np.x - 4.0)) / 24.0))))
                                                    : hrProgress * hrProgress
                                                let nadirAlpha = baseNadirAlpha * (1.0 - pres)
                                                if nadirAlpha > 0.02 {
                                                    let nBPM = Int(hrPts[nadirIdx].bpm.rounded())
                                                    ctx.fill(
                                                        Path(ellipseIn: CGRect(x: np.x - 3.2, y: np.y - 3.2, width: 6.4, height: 6.4)),
                                                        with: .color(hrTint.opacity(nadirAlpha))
                                                    )
                                                    ctx.stroke(
                                                        Path(ellipseIn: CGRect(x: np.x - 3.2, y: np.y - 3.2, width: 6.4, height: 6.4)),
                                                        with: .color(Color.white.opacity(0.92 * nadirAlpha)),
                                                        lineWidth: 1.2
                                                    )
                                                    let labelX = min(sz.width - 30, max(24, np.x))
                                                    let labelY = min(sz.height - 8, np.y + 11)
                                                    ctx.draw(
                                                        Text("\(nBPM) bpm")
                                                            .font(.system(size: 9.5, weight: .bold, design: .rounded).monospacedDigit())
                                                            .foregroundStyle(hrTint.opacity(0.92 * nadirAlpha)),
                                                        at: CGPoint(x: labelX, y: labelY),
                                                        anchor: .center
                                                    )
                                                }
                                            }

                                            // Single Live Cubic-Spline × Vertical-Beam Intersection Bead + Live BPM Readout
                                            if pres > 0.04,
                                               beamScreenX >= firstSeg.from.x - 0.5,
                                               beamScreenX <= drawnMaxX + 2.0,
                                               let exactY = SmoothCurveGeometry.evaluateY(segments: hrSegs, atX: beamScreenX) {
                                                let dotReveal: Double = hrDrawForward
                                                    ? (hrProgress >= 0.995 ? 1.0 : min(1.0, max(0.0, Double((drawnMaxX - (beamScreenX - 6.0)) / 18.0))))
                                                    : hrAlpha
                                                let dotAlpha = pres * hrAlpha * dotReveal
                                                let centerPt = CGPoint(x: beamScreenX, y: exactY)
                                                let popScale = CGFloat(0.68 + 0.32 * dotReveal)
                                                let haloR: CGFloat = 8.0 * CGFloat(pres) * popScale
                                                ctx.fill(
                                                    Path(ellipseIn: CGRect(x: centerPt.x - haloR, y: centerPt.y - haloR, width: haloR * 2, height: haloR * 2)),
                                                    with: .radialGradient(
                                                        Gradient(colors: [hrTint.opacity(0.45 * dotAlpha), hrTint.opacity(0.0)]),
                                                        center: centerPt,
                                                        startRadius: 0,
                                                        endRadius: haloR
                                                    )
                                                )
                                                let coreR: CGFloat = 4.2 * CGFloat(pres) * popScale
                                                let dotRect = CGRect(x: centerPt.x - coreR, y: centerPt.y - coreR, width: coreR * 2, height: coreR * 2)
                                                ctx.fill(Path(ellipseIn: dotRect), with: .color(hrTint.opacity(dotAlpha)))
                                                ctx.stroke(Path(ellipseIn: dotRect), with: .color(Color.white.opacity(0.96 * dotAlpha)), lineWidth: 1.8)

                                                // Live BPM pill gliding alongside the active bead (flips left near right edge, stays clear of top pill)
                                                let liveYF = 1.0 - Double((exactY - hrPadY) / hrUsableH)
                                                let liveBPM = Int((minBPM + liveYF * hrSpan).rounded())
                                                let placeLeft = beamScreenX > sz.width - 66
                                                let badgeW: CGFloat = 46
                                                let badgeH: CGFloat = 17
                                                let rawLabelX = placeLeft ? (beamScreenX - 8 - badgeW * 0.5) : (beamScreenX + 8 + badgeW * 0.5)
                                                let labelX = min(sz.width - badgeW * 0.5 - 2, max(badgeW * 0.5 + 2, rawLabelX))
                                                let labelY = min(sz.height - badgeH * 0.5 - 2, max(34, exactY))
                                                let badgeRect = CGRect(
                                                    x: labelX - badgeW * 0.5,
                                                    y: labelY - badgeH * 0.5,
                                                    width: badgeW,
                                                    height: badgeH
                                                )
                                                let badgePath = Path(roundedRect: badgeRect, cornerRadius: badgeH * 0.5)
                                                ctx.fill(badgePath, with: .color(CadenceStudioPalette.canvas.opacity((dark ? 0.88 : 0.90) * dotAlpha)))
                                                ctx.stroke(badgePath, with: .color(hrTint.opacity(0.36 * dotAlpha)), lineWidth: 0.8)
                                                ctx.draw(
                                                    Text("\(liveBPM) bpm")
                                                        .font(.system(size: 9.5, weight: .bold, design: .rounded).monospacedDigit())
                                                        .foregroundStyle(hrTint.opacity(0.96 * dotAlpha)),
                                                    at: CGPoint(x: labelX, y: labelY),
                                                    anchor: .center
                                                )
                                            }
                                        }
                                    }
                                }
                                .overlay {
                                    StudioTapToInspectScrubOverlay(
                                        isInspecting: isInspecting,
                                        onTap: { pt in handleTap(at: pt, width: w) },
                                        onScrub: { pt in handleScrub(at: pt, width: w) },
                                        onVerticalScrollExit: { exitInspect(haptic: false) }
                                    )
                                }
                                .overlay(alignment: .topTrailing) {
                                    if let seg = scrubbedSegment {
                                        let hrSuffix: String = {
                                            guard showHROverlay,
                                                  let frac = scrubbedFraction,
                                                  let bpm = interpolatedHeartRateBPM(at: frac) else { return "" }
                                            return " · \(Int(bpm.rounded())) bpm"
                                        }()
                                        Button {
                                            exitInspect(haptic: true)
                                        } label: {
                                            HStack(spacing: 5) {
                                                Circle()
                                                    .fill(color(for: seg.stage))
                                                    .frame(width: 6, height: 6)
                                                Text("\(label(for: seg.stage)) · \(StudioDateFormatters.hourMinute.string(from: seg.startDate))–\(StudioDateFormatters.hourMinute.string(from: seg.endDate)) · \(compactDuration(seg.durationSeconds))\(hrSuffix)")
                                                    .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                                                    .foregroundStyle(CadenceStudioPalette.ink)
                                                    .contentTransition(.numericText())
                                                Image(systemName: "xmark")
                                                    .font(.system(size: 8.5, weight: .bold))
                                                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                            }
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(.ultraThinMaterial, in: Capsule())
                                            .overlay {
                                                Capsule().strokeBorder(color(for: seg.stage).opacity(0.45), lineWidth: 0.85)
                                            }
                                            .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.82), value: seg.id)
                                        }
                                        .buttonStyle(.plain)
                                        .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .topTrailing)))
                                    }
                                }
                            }
                        }
                        .frame(height: chartHeight)
                    }

                    HStack {
                        ForEach(Array(axisTimeLabels.enumerated()), id: \.offset) { idx, date in
                            if idx > 0 { Spacer() }
                            Text(StudioDateFormatters.hourMinute.string(from: date))
                                .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.68))
                        }
                    }
                    .padding(.leading, labelGutter + 6)

                    if night.heartRateTimeline.count >= 2 {
                        HStack {
                            Spacer()
                            Button {
                                onScrubHaptic()
                                showHROverlay.toggle()
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: showHROverlay ? "heart.fill" : "heart")
                                        .font(.system(size: 10.5, weight: .bold))
                                    Text("显示心率")
                                        .font(.system(size: 11.5, weight: .semibold))
                                }
                                .foregroundStyle(
                                    showHROverlay
                                        ? CadenceStudioPalette.coralOverload
                                        : CadenceStudioPalette.ink.opacity(0.84)
                                )
                                .padding(.horizontal, 11)
                                .frame(minHeight: 28)
                                .background(
                                    showHROverlay
                                        ? CadenceStudioPalette.coralOverload.opacity(dark ? 0.20 : 0.12)
                                        : CadenceStudioPalette.stageWell,
                                    in: Capsule()
                                )
                                .overlay {
                                    Capsule().strokeBorder(
                                        showHROverlay
                                            ? CadenceStudioPalette.coralOverload.opacity(0.48)
                                            : CadenceStudioPalette.hairline,
                                        lineWidth: 0.75
                                    )
                                }
                            }
                            .buttonStyle(CadencePressStyle(scale: 0.94))
                            .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82), value: showHROverlay)
                            .accessibilityLabel(showHROverlay ? "隐藏夜间心率曲线" : "显示夜间心率曲线")
                            .accessibilityAddTraits(showHROverlay ? .isSelected : [])
                        }
                    }
                }

                // 3. Connected 4-Stage Chromatic Dispersion & Feathered Ribbon
                if night.hasStageBreakdown {
                    SleepStageSqueezeBar(
                        night: night,
                        selectedStage: Binding(
                            get: { highlightedStage },
                            set: { next in
                                if isInspecting {
                                    scrubbedFraction = nil
                                    lastScrubbedSegmentID = nil
                                }
                                highlightedStage = next
                                sim.emitRipple(at: 0.5, now: Date.timeIntervalSinceReferenceDate, amplitude: 0.36)
                                wakeSimulation()
                            }
                        ),
                        entranceToken: animationToken,
                        numericRollRevealed: numericRollRevealed,
                        numericTrigger: numericTrigger,
                        dark: dark,
                        onSelectHaptic: onScrubHaptic
                    )
                }
            }
        }
        .padding(.vertical, 4)
        .onAppear {
            sim.ensureSynced(night: night, dark: dark)
            triggerSplit()
            if showHROverlay {
                triggerHRAnimation(forward: true, delay: 0.16)
            }
        }
        .onChange(of: animationToken) { _, _ in
            triggerSplit()
            if showHROverlay {
                triggerHRAnimation(forward: true, delay: 0.16)
            }
        }
        .onChange(of: showHROverlay) { _, enabled in
            triggerHRAnimation(forward: enabled, delay: 0.0)
        }
        .onChange(of: highlightedStage) { _, _ in wakeSimulation() }
        .onChange(of: night.id) { _, _ in
            scrubbedFraction = nil
            lastScrubbedSegmentID = nil
            sim.ensureSynced(night: night, dark: dark)
            triggerSplit()
            if showHROverlay {
                triggerHRAnimation(forward: true, delay: 0.16)
            }
            wakeSimulation()
        }
        .onChange(of: isActive) { _, active in
            if !active {
                exitInspect(haptic: false)
            }
        }
        .task(id: splitStartTime) {
            guard isSplitAnimating else { return }
            try? await Task.sleep(for: .milliseconds(Int(splitTotalDuration * 1000) + 60))
            if !Task.isCancelled {
                isSplitAnimating = false
            }
        }
        .task(id: hrAnimStartTime) {
            guard isHRAnimating else { return }
            let dur = (hrDrawForward ? hrRevealDuration : hrHideDuration) + hrAnimDelay
            try? await Task.sleep(for: .milliseconds(Int(dur * 1000) + 60))
            if !Task.isCancelled {
                isHRAnimating = false
            }
        }
        .task(id: simWakeToken) {
            guard isSimulating else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(160))
                let now = Date.timeIntervalSinceReferenceDate
                if !isSplitAnimating && !isHRAnimating && sim.isSettled(now: now, scrubbedFraction: scrubbedFraction) {
                    isSimulating = false
                    break
                }
            }
        }
    }

    private func triggerSplit() {
        guard !reduceMotion, isActive else {
            isSplitAnimating = false
            return
        }
        splitStartTime = Date.timeIntervalSinceReferenceDate
        isSplitAnimating = true
    }

    private func triggerHRAnimation(forward: Bool, delay: TimeInterval = 0.0) {
        hrDrawForward = forward
        hrAnimDelay = forward ? delay : 0.0
        guard !reduceMotion, isActive, night.heartRateTimeline.count >= 2 else {
            isHRAnimating = false
            return
        }
        hrAnimStartTime = Date.timeIntervalSinceReferenceDate
        isHRAnimating = true
    }
}

// MARK: - Apple Health-Grade Interactive Sleep & Recovery Detail Sheet

private enum SleepDetailRange: Int, CaseIterable, Identifiable {
    case sevenNights = 7
    case thirtyNights = 30

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .sevenNights: "近 7 晚"
        case .thirtyNights: "近 30 晚"
        }
    }
}

private enum SleepVitalDetailTab: String, CaseIterable, Identifiable {
    case spo2
    case wristTemp
    case respiratory

    var id: String { rawValue }

    var label: String {
        switch self {
        case .spo2: "血氧"
        case .wristTemp: "手腕温度"
        case .respiratory: "呼吸频率"
        }
    }
}

private struct SleepMetricDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let metric: SleepInspectedMetric
    let night: SleepNightSummary
    let allNights: [SleepNightSummary]
    let snapshot: SleepRecoverySnapshot?
    let sleepGoalHours: Double
    let latestBankHours: Double
    let regularityMinutesSD: Double?
    let calibration: SleepNightCalibration
    let onHaptic: () -> Void
    var onSelectNight: ((SleepNightSummary) -> Void)? = nil
    var onSaveCalibration: ((SleepNightCalibration) -> Void)? = nil
    var onResetCalibration: (() -> Void)? = nil

    @State private var rangeMode: SleepDetailRange = .sevenNights
    @State private var scrubbedNightID: String? = nil
    @State private var revealProgress: CGFloat = 0
    @State private var contentAppeared = false
    @State private var showCalibrationSheet = false
    @State private var selectedVitalTab: SleepVitalDetailTab = .spo2
    @Namespace private var rangeNamespace

    private var dark: Bool { colorScheme == .dark }

    private var sheetTitle: String {
        switch metric {
        case .sleepDuration: "睡眠时长"
        case .sleepScore: "睡眠质量"
        case .readiness: "今日电量"
        case .sleepBank: "睡眠银行"
        case .bedtime: "今晚就寝"
        case .efficiency: "入睡效率"
        case .heartRateDip: night.scoreBreakdown?.heartRateDipRatio != nil ? "心率下降" : "睡眠心率"
        case .nocturnalHRV: "心率变异性"
        case .regularity: "作息规律"
        case .wristTemp: "夜间体征"
        }
    }

    private var guideAccent: Color {
        switch metric {
        case .sleepDuration, .sleepScore, .bedtime: CadenceStudioPalette.violetAdaptive
        case .readiness, .nocturnalHRV, .regularity: CadenceStudioPalette.mintCalm
        case .sleepBank: CadenceStudioPalette.tangerine
        case .efficiency, .wristTemp: CadenceStudioPalette.skyBalance
        case .heartRateDip: CadenceStudioPalette.electricViolet
        }
    }

    /// Chronological window (oldest left -> newest right) anchored so `night` is always visible.
    private var chronologicalNights: [SleepNightSummary] {
        guard !allNights.isEmpty else { return [night] }
        let count = rangeMode.rawValue
        if let idx = allNights.firstIndex(where: { $0.id == night.id }), idx >= count {
            let start = max(0, idx - (count - 1))
            let end = min(allNights.count, start + count)
            return Array(allNights[start..<end].reversed())
        }
        return Array(allNights.prefix(count).reversed())
    }

    private var focusedNight: SleepNightSummary {
        if let id = scrubbedNightID, let match = chronologicalNights.first(where: { $0.id == id }) {
            return match
        }
        return night
    }

    private var isInspecting: Bool {
        scrubbedNightID != nil
    }

    private func exitInspect(haptic: Bool) {
        guard scrubbedNightID != nil else { return }
        if haptic { onHaptic() }
        CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
            scrubbedNightID = nil
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    if allNights.count > 7 && metric != .bedtime {
                        rangeSwitcherBar
                    }

                    switch metric {
                    case .sleepDuration:
                        sleepDurationContent
                    case .sleepScore:
                        sleepScoreContent
                    case .readiness:
                        readinessContent
                    case .sleepBank:
                        sleepBankContent
                    case .bedtime:
                        bedtimeContent
                    case .efficiency:
                        efficiencyContent
                    case .heartRateDip:
                        heartRateContent
                    case .nocturnalHRV:
                        hrvContent
                    case .regularity:
                        regularityContent
                    case .wristTemp:
                        wristTempContent
                    }

                    StudioMetricGuideCard(
                        guide: StudioHealthEditorial.sleepGuide(for: metric),
                        accent: guideAccent
                    )
                    .opacity(contentAppeared ? 1 : 0)
                    .offset(y: contentAppeared ? 0 : 14)
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 32)
            }
            .background(CadenceStudioPalette.canvas.ignoresSafeArea())
            .navigationTitle(sheetTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if metric == .sleepDuration, onSaveCalibration != nil {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("校准") {
                            onHaptic()
                            showCalibrationSheet = true
                        }
                        .fontWeight(.semibold)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .sheet(isPresented: $showCalibrationSheet) {
                SleepNightCalibrationSheet(
                    night: night,
                    initialCalibration: calibration,
                    onSave: { updated in
                        onSaveCalibration?(updated)
                    },
                    onReset: {
                        onResetCalibration?()
                    }
                )
            }
            .onAppear {
                if metric == .wristTemp {
                    let hasO2 = (night.spo2MedianPercent ?? night.readiness?.spo2MedianPercent) != nil
                    let hasTemp = night.readiness?.wristTempDeltaCelsius != nil
                    if hasO2 {
                        selectedVitalTab = .spo2
                    } else if hasTemp {
                        selectedVitalTab = .wristTemp
                    } else {
                        selectedVitalTab = .respiratory
                    }
                }
            }
            .onSheetPresentationSettled(reduceMotion: reduceMotion) {
                triggerEntrance()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(CadenceStudioPalette.canvas)
    }

    private func triggerEntrance() {
        guard !reduceMotion else {
            revealProgress = 1.0
            contentAppeared = true
            return
        }
        revealProgress = 0.0
        contentAppeared = false
        withAnimation(.spring(response: 0.68, dampingFraction: 0.84)) {
            revealProgress = 1.0
        }
        withAnimation(.spring(response: 0.54, dampingFraction: 0.86).delay(0.06)) {
            contentAppeared = true
        }
    }

    private func replayChartReveal() {
        guard !reduceMotion else {
            revealProgress = 1.0
            return
        }
        revealProgress = 0.0
        withAnimation(.spring(response: 0.62, dampingFraction: 0.84)) {
            revealProgress = 1.0
        }
    }

    private var rangeSwitcherBar: some View {
        HStack(spacing: 4) {
            ForEach(SleepDetailRange.allCases) { item in
                let active = rangeMode == item
                Button {
                    guard rangeMode != item else { return }
                    onHaptic()
                    CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                        rangeMode = item
                        scrubbedNightID = nil
                    }
                    replayChartReveal()
                } label: {
                    Text(item.label)
                        .font(.system(size: 13, weight: active ? .bold : .semibold, design: .rounded))
                        .foregroundStyle(active ? CadenceStudioPalette.ink : CadenceStudioPalette.secondaryInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background {
                            if active {
                                Capsule()
                                    .fill(CadenceStudioPalette.stageWell)
                                    .overlay {
                                        Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                                    }
                                    .matchedGeometryEffect(id: "sleep.detail.range", in: rangeNamespace)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(CadenceStudioPalette.ink.opacity(dark ? 0.09 : 0.055), in: Capsule())
    }

    // MARK: 0. Sleep Duration & Date Detail (Stacked Stage Duration Bars + Goal Line + Night Switcher + Calibration)

    @ViewBuilder
    private var sleepDurationContent: some View {
        let active = focusedNight
        let accent = SleepStagePalette.color(for: .deep, dark: dark)
        let targetH = active.scoreBreakdown?.sleepNeedHours ?? sleepGoalHours
        let avgSec: TimeInterval = {
            guard !chronologicalNights.isEmpty else { return active.totalAsleepSeconds }
            return chronologicalNights.reduce(0.0) { $0 + $1.totalAsleepSeconds } / Double(chronologicalNights.count)
        }()
        let metGoalCount = chronologicalNights.filter { $0.totalAsleepHours >= targetH * 0.96 }.count
        let durValue = SleepNightSummary.formatCompactCN(active.totalAsleepSeconds)

        primaryChartCard(
            eyebrow: StudioDateFormatters.headerDateCN.string(from: active.nightDate),
            value: durValue,
            unit: "",
            badge: active.totalAsleepHours >= targetH * 0.96 ? "达成目标" : "低于目标",
            accent: active.totalAsleepHours >= targetH * 0.96 ? CadenceStudioPalette.mintCalm : accent,
            valueFontSize: 28,
            idleRightView: AnyView(
                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(StudioDateFormatters.hourMinute.string(from: active.sleepStart)) – \(StudioDateFormatters.hourMinute.string(from: active.sleepEnd))")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(CadenceStudioPalette.ink)
                    Text("平均 \(SleepNightSummary.formatCompactCN(avgSec))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }
            )
        ) {
            SleepDetailScrubContainer(
                nights: chronologicalNights,
                activeNightID: night.id,
                scrubbedNightID: $scrubbedNightID,
                accent: accent,
                height: 168,
                onHaptic: onHaptic
            ) { plotNights, focusedID, leftPad, rightPad in
                SleepDurationBarsCanvas(
                    nights: plotNights,
                    activeNightID: night.id,
                    scrubbedNightID: focusedID,
                    targetHours: targetH,
                    leftPad: leftPad,
                    rightPad: rightPad,
                    dark: dark,
                    revealProgress: revealProgress
                )
            }

            HStack {
                legendRow([
                    (SleepStagePalette.color(for: .deep, dark: dark), "深睡", true),
                    (SleepStagePalette.color(for: .core, dark: dark), "核心", true),
                    (SleepStagePalette.color(for: .rem, dark: dark), "REM", true),
                ])

                if active.id != night.id, let onSelectNight {
                    Button {
                        onHaptic()
                        onSelectNight(active)
                        dismiss()
                    } label: {
                        Text("查看当晚分段图")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(accent.opacity(dark ? 0.18 : 0.11), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        if active.isInferred || active.hasManualTrim || active.excludedFromBaseline {
            HStack(spacing: 6) {
                if active.isInferred {
                    statusTagPill("心率推算", tint: CadenceStudioPalette.tangerine)
                }
                if active.hasManualTrim {
                    statusTagPill("已手动校准", tint: accent)
                }
                if active.excludedFromBaseline {
                    statusTagPill("不算进平时标准", tint: CadenceStudioPalette.secondaryInk)
                }
            }
        }

        twoByTwoFacts([
            ("入睡 – 醒来", "\(StudioDateFormatters.hourMinute.string(from: active.sleepStart)) – \(StudioDateFormatters.hourMinute.string(from: active.sleepEnd))"),
            ("当晚建议目标", String(format: "%.1f 小时", targetH)),
            ("\(rangeMode.label)平均", SleepNightSummary.formatCompactCN(avgSec)),
            ("达标晚数", "\(metGoalCount) / \(max(1, chronologicalNights.count)) 晚"),
        ])

        if active.hasStageBreakdown {
            twoByTwoFacts([
                ("深度睡眠", SleepNightSummary.formatCompactCN(active.deepSeconds)),
                ("核心睡眠", SleepNightSummary.formatCompactCN(active.coreSeconds + active.unspecifiedSeconds)),
                ("快速动眼 (REM)", SleepNightSummary.formatCompactCN(active.remSeconds)),
                ("中途清醒", SleepNightSummary.formatCompactCN(active.awakeSeconds)),
            ])
        }
    }

    // MARK: 1. Sleep Score Detail (Apple Health Score Ring + Capsule Bar Chart + Pillar Breakdown)

    @ViewBuilder
    private var sleepScoreContent: some View {
        let active = focusedNight
        let bd = active.scoreBreakdown
        let score = bd?.totalScore ?? 0
        let grade = bd?.grade ?? .good
        let accent = gradeColor(grade)
        let windowScores = chronologicalNights.compactMap { $0.scoreBreakdown?.totalScore }
        let avgScore = windowScores.isEmpty ? score : Int((Double(windowScores.reduce(0, +)) / Double(windowScores.count)).rounded())
        let highCount = windowScores.filter { $0 >= 85 }.count

        let ringArcs: [(Double, Color)] = {
            guard let bd else { return [(1.0, accent)] }
            let rComb = bd.regularityScore ?? bd.nadirScore ?? 75.0
            return [
                (max(0.05, bd.durationScore / 100.0 * 0.38), CadenceStudioPalette.violetAdaptive),
                (max(0.04, bd.efficiencyScore / 100.0 * 0.18), CadenceStudioPalette.skyBalance),
                (max(0.04, (bd.architectureScore ?? 75.0) / 100.0 * 0.18), CadenceStudioPalette.mintCalm),
                (max(0.03, (bd.heartRateDipScore ?? 75.0) / 100.0 * 0.14), CadenceStudioPalette.electricViolet),
                (max(0.03, rComb / 100.0 * 0.12), CadenceStudioPalette.acidLime),
            ]
        }()

        primaryChartCard(
            eyebrow: StudioDateFormatters.headerDateCN.string(from: active.nightDate),
            value: "\(score)",
            unit: "分",
            badge: grade.label,
            accent: accent,
            idleRightView: AnyView(
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(rangeMode.label)平均")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    Text("\(avgScore) 分")
                        .font(.subheadline.monospacedDigit().weight(.bold))
                        .foregroundStyle(CadenceStudioPalette.ink)
                }
            )
        ) {
            ZStack {
                SleepMultiArcScoreRing(
                    arcs: ringArcs,
                    trackOpacity: dark ? 0.12 : 0.08,
                    lineWidth: 8.5,
                    revealProgress: Double(revealProgress)
                )
                .frame(width: 112, height: 112)

                VStack(spacing: 1) {
                    Text("\(score)")
                        .font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(CadenceStudioPalette.ink)
                        .contentTransition(.numericText())
                    Text(grade.label)
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(accent)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)

            SleepDetailScrubContainer(
                nights: chronologicalNights,
                activeNightID: night.id,
                scrubbedNightID: $scrubbedNightID,
                accent: accent,
                height: 132,
                onHaptic: onHaptic
            ) { plotNights, focusedID, leftPad, rightPad in
                SleepScoreBarsCanvas(
                    nights: plotNights,
                    activeNightID: night.id,
                    scrubbedNightID: focusedID,
                    averageScore: Double(avgScore),
                    leftPad: leftPad,
                    rightPad: rightPad,
                    dark: dark,
                    revealProgress: revealProgress,
                    gradeColor: gradeColor
                )
            }
        }

        if let bd {
            let rhythmCombined: Double? = {
                if let r = bd.regularityScore, let n = bd.nadirScore {
                    return (2.0 * r + n) / 3.0
                }
                return bd.regularityScore ?? bd.nadirScore
            }()
            let remPct = Int(((active.remSeconds / max(1, active.totalAsleepSeconds)) * 100.0).rounded())

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("评分构成")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    Spacer()
                    Text("\(StudioDateFormatters.monthDayCN.string(from: active.nightDate)) · \(SleepNightSummary.formatCompactCN(active.totalAsleepSeconds))")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }

                pillarBarRow(
                    title: "睡眠时长",
                    weight: "38%",
                    score: bd.durationScore,
                    detail: String(format: "%.1f / 目标 %.1f小时", active.totalAsleepHours, bd.sleepNeedHours),
                    tint: CadenceStudioPalette.violetAdaptive
                )
                pillarBarRow(
                    title: "效率与连贯",
                    weight: "18%",
                    score: bd.efficiencyScore,
                    detail: "效率 \(Int((bd.sleepEfficiency * 100).rounded()))% · 清醒 \(Int(bd.wasoMinutes.rounded()))分",
                    tint: CadenceStudioPalette.skyBalance
                )
                pillarBarRow(
                    title: "深睡与快速动眼",
                    weight: "18%",
                    score: bd.architectureScore,
                    detail: bd.deepRatio.map { "深睡 \(Int(($0 * 100).rounded()))% · REM \(remPct)%" } ?? "暂无分期",
                    tint: CadenceStudioPalette.mintCalm
                )
                pillarBarRow(
                    title: "夜间心率下降",
                    weight: "14%",
                    score: bd.heartRateDipScore,
                    detail: bd.heartRateDipRatio.map { String(format: "下降 %.1f%%", max(0, $0 * 100)) } ?? "暂无数据",
                    tint: CadenceStudioPalette.electricViolet
                )
                pillarBarRow(
                    title: "作息与心率低点",
                    weight: "12%",
                    score: rhythmCombined,
                    detail: bd.hrNadirRatio.map { "最低点在前 \(Int(($0 * 100).rounded()))%" } ?? "暂无数据",
                    tint: CadenceStudioPalette.acidLime
                )
            }
            .padding(16)
            .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
            }
        }

        twoByTwoFacts([
            ("\(rangeMode.label)平均", "\(avgScore) 分"),
            ("85 分以上", "\(highCount) / \(max(1, windowScores.count)) 晚"),
            ("入睡 – 醒来", "\(StudioDateFormatters.hourMinute.string(from: active.sleepStart)) – \(StudioDateFormatters.hourMinute.string(from: active.sleepEnd))"),
            ("累计入睡", active.napTotalMinutes > 0 ? "\(SleepNightSummary.formatCompactCN(active.totalAsleepSeconds)) + 小睡\(active.napTotalMinutes)分" : SleepNightSummary.formatCompactCN(active.totalAsleepSeconds)),
        ])
    }

    // MARK: 2. Readiness Detail (Optimal Zone Curve + Open Arc Dial + 5-Pillar Recovery)

    @ViewBuilder
    private var readinessContent: some View {
        let active = focusedNight
        if let rd = active.readiness {
            let accent = readinessColor(rd.grade)
            let vals = chronologicalNights.compactMap { $0.readiness?.score }
            let avgScore = vals.isEmpty ? rd.score : Int((Double(vals.reduce(0, +)) / Double(vals.count)).rounded())

            primaryChartCard(
                eyebrow: StudioDateFormatters.headerDateCN.string(from: active.nightDate),
                value: "\(rd.score)",
                unit: "分",
                badge: rd.grade.label,
                accent: accent,
                idleRightView: AnyView(
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(rangeMode.label)平均")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                        Text("\(avgScore) 分")
                            .font(.subheadline.monospacedDigit().weight(.bold))
                            .foregroundStyle(CadenceStudioPalette.ink)
                    }
                )
            ) {
                StudioOpenArcDial(
                    norm: Double(rd.score) / 100.0,
                    revealProgress: Double(revealProgress),
                    valueText: "\(rd.score)",
                    unitText: "",
                    unitSystemImage: "bolt.fill",
                    badgeText: rd.grade.label,
                    accent: accent,
                    badgeColor: accent,
                    optimalZoneStartNorm: 0.72,
                    dark: dark
                )

                SleepDetailScrubContainer(
                    nights: chronologicalNights,
                    activeNightID: night.id,
                    scrubbedNightID: $scrubbedNightID,
                    accent: accent,
                    height: 136,
                    onHaptic: onHaptic
                ) { plotNights, focusedID, leftPad, rightPad in
                    SleepReadinessZoneCanvas(
                        nights: plotNights,
                        activeNightID: night.id,
                        scrubbedNightID: focusedID,
                        leftPad: leftPad,
                        rightPad: rightPad,
                        dark: dark,
                        revealProgress: revealProgress,
                        readinessColor: readinessColor
                    )
                }

                legendRow([
                    (CadenceStudioPalette.mintCalm, "72–100 精力充足", true),
                    (accent, "每日电量变化", false),
                ])
            }

            if !rd.confounders.isEmpty || rd.calibrationPhase != .personalized {
                HStack(spacing: 6) {
                    if rd.calibrationPhase != .personalized {
                        statusTagPill("\(rd.calibrationPhase.label) · 已记录 \(rd.baselineNights) 晚", tint: CadenceStudioPalette.secondaryInk)
                    }
                    ForEach(rd.confounders, id: \.rawValue) { flag in
                        statusTagPill(flag.label, tint: flag == .immuneStress ? CadenceStudioPalette.coralOverload : CadenceStudioPalette.tangerine)
                    }
                }
            }

            let loadLabel: String = {
                guard let acwr = rd.acwr else { return "暂无数据" }
                if acwr < 0.75 { return "偏轻松" }
                if acwr <= 1.30 { return "负荷适中" }
                if acwr <= 1.50 { return "负荷偏高" }
                return "明显超量"
            }()

            let vitalsLabel: String = {
                var parts: [String] = []
                if let o2 = active.spo2MedianPercent ?? rd.spo2MedianPercent {
                    parts.append("血氧 \(Int(o2.rounded()))%")
                }
                if let t = rd.wristTempDeltaCelsius {
                    parts.append(String(format: "腕温 %+.2f°C", t))
                }
                if parts.isEmpty, let r = rd.respiratoryRateBrpm {
                    parts.append(String(format: "呼吸 %.1f次/分", r))
                }
                return parts.isEmpty ? "暂无数据" : parts.joined(separator: " · ")
            }()

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("评分构成")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    Spacer()
                    if rd.baselineNights > 0 {
                        Text("近 \(rd.baselineNights) 晚")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    }
                }

                pillarBarRow(
                    title: "心率变异性",
                    weight: "30%",
                    score: rd.hrvSubscore,
                    detail: rd.nocturnalHRVMilliseconds.map { "\(Int($0.rounded())) ms" } ?? "暂无数据",
                    tint: CadenceStudioPalette.mintCalm
                )
                pillarBarRow(
                    title: "昨晚与近期睡眠",
                    weight: "25%",
                    score: rd.sleepDebtSubscore,
                    detail: SleepNightSummary.formatSignedHoursCN(active.sleepBankHours ?? latestBankHours),
                    tint: CadenceStudioPalette.violetAdaptive
                )
                pillarBarRow(
                    title: "睡眠心率",
                    weight: "20%",
                    score: rd.rhrSubscore,
                    detail: rd.restingOrSleepingBPM.map { "\(Int($0.rounded())) bpm" } ?? "暂无数据",
                    tint: CadenceStudioPalette.skyBalance
                )
                pillarBarRow(
                    title: "近期运动量",
                    weight: "15%",
                    score: rd.loadSubscore,
                    detail: loadLabel,
                    tint: CadenceStudioPalette.acidLime
                )
                pillarBarRow(
                    title: "夜间体征",
                    weight: "10%",
                    score: rd.vitalsSubscore,
                    detail: vitalsLabel,
                    tint: CadenceStudioPalette.tangerine
                )
            }
            .padding(16)
            .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
            }
        }
    }

    // MARK: 3. Rolling 7-Day Sleep Bank Detail (Transparent Base + Athletic Extra + Weighted Ledger)

    private func dailyDeltaHours(for item: SleepNightSummary) -> Double {
        let need = item.scoreBreakdown?.sleepNeedHours ?? sleepGoalHours
        let napCred = min(
            SleepRecoveryScorer.Constants.napDailyMaxCreditHours,
            (item.napTotalSeconds / 3600.0) * SleepRecoveryScorer.Constants.napDebtCreditFactor
        )
        return (item.totalAsleepHours + napCred) - need
    }

    @ViewBuilder
    private var sleepBankContent: some View {
        let active = focusedNight
        let bankVal = active.sleepBankHours ?? latestBankHours
        let tonightDelta = dailyDeltaHours(for: active)
        let baseGoalH = active.scoreBreakdown?.baseSleepGoalHours ?? sleepGoalHours
        let extraH = active.scoreBreakdown?.athleticExtraHours ?? 0
        let totalNeedH = active.scoreBreakdown?.sleepNeedHours ?? sleepGoalHours
        let accent = bankVal < -0.5 ? CadenceStudioPalette.tangerine : CadenceStudioPalette.mintCalm
        let cal = Calendar.current
        let anchorDay = cal.startOfDay(for: active.nightDate)

        primaryChartCard(
            eyebrow: "\(StudioDateFormatters.headerDateCN.string(from: active.nightDate)) · 近 7 晚累计",
            value: SleepNightSummary.formatSignedHoursCN(bankVal),
            unit: "",
            badge: bankVal < -0.25 ? "欠睡" : (bankVal > 0.35 ? "有盈余" : "状态正好"),
            accent: accent,
            valueFontSize: 28,
            idleRightView: AnyView(
                VStack(alignment: .trailing, spacing: 3) {
                    Text("当晚 \(SleepNightSummary.formatSignedHoursCN(tonightDelta))")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(tonightDelta < -0.05 ? CadenceStudioPalette.tangerine : CadenceStudioPalette.mintCalm)
                    Text(
                        extraH >= 0.08
                            ? String(format: "基础 %.1f + 运动 +%.1f小时", baseGoalH, extraH)
                            : String(format: "当晚需求 %.1f小时", totalNeedH)
                    )
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }
            )
        ) {
            SleepDetailScrubContainer(
                nights: chronologicalNights,
                activeNightID: night.id,
                scrubbedNightID: $scrubbedNightID,
                accent: CadenceStudioPalette.electricViolet,
                height: 174,
                onHaptic: onHaptic
            ) { plotNights, focusedID, leftPad, rightPad in
                SleepBankDivergingCanvas(
                    nights: plotNights,
                    activeNightID: night.id,
                    scrubbedNightID: focusedID,
                    sleepGoalHours: sleepGoalHours,
                    leftPad: leftPad,
                    rightPad: rightPad,
                    dark: dark,
                    revealProgress: revealProgress
                )
            }

            legendRow([
                (CadenceStudioPalette.mintCalm, "单晚多睡", true),
                (CadenceStudioPalette.tangerine, "单晚少睡", true),
                (CadenceStudioPalette.electricViolet, "近 7 晚净余额", false),
            ])
        }

        let payoffText: String = {
            if bankVal >= -0.20 { return "已还清" }
            let nightsNeeded = max(1, Int(ceil(abs(bankVal) / 0.6)))
            return "每晚早睡35分 · 约\(nightsNeeded)晚"
        }()

        twoByTwoFacts([
            ("当晚睡眠需求", extraH >= 0.08 ? String(format: "%.1f + %.1f = %.1f小时", baseGoalH, extraH, totalNeedH) : String(format: "%.1f 小时", totalNeedH)),
            ("当晚实际入睡", active.napTotalMinutes > 0 ? "\(SleepNightSummary.formatCompactCN(active.totalAsleepSeconds)) + 小睡\(active.napTotalMinutes)分" : SleepNightSummary.formatCompactCN(active.totalAsleepSeconds)),
            ("单晚盈亏", SleepNightSummary.formatSignedHoursCN(tonightDelta)),
            ("补觉节奏", payoffText),
        ])

        let windowRows: [(night: SleepNightSummary, age: Int, weight: Double, delta: Double, weighted: Double)] = allNights
            .compactMap { item in
                let d = cal.startOfDay(for: item.nightDate)
                let age = cal.dateComponents([.day], from: d, to: anchorDay).day ?? -1
                guard age >= 0 && age < SleepRecoveryScorer.Constants.sleepBankWindowDays else { return nil }
                let w = SleepRecoveryScorer.rolling7DayWeight(daysAgo: age)
                let delta = dailyDeltaHours(for: item)
                return (item, age, w, delta, delta * w)
            }
            .sorted { $0.age < $1.age }

        let maxAbsWeighted = max(0.5, windowRows.map { abs($0.weighted) }.max() ?? 1.0)

        VStack(alignment: .leading, spacing: 10) {
            Text("近 7 晚明细")
                .font(.caption.weight(.bold))
                .foregroundStyle(CadenceStudioPalette.secondaryInk)

            ForEach(Array(windowRows.enumerated()), id: \.element.night.id) { idx, row in
                let rowTint = row.weighted < -0.05 ? CadenceStudioPalette.tangerine : CadenceStudioPalette.mintCalm
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(StudioDateFormatters.monthDayCN.string(from: row.night.nightDate))
                                .font(.subheadline.monospacedDigit().weight(.semibold))
                                .foregroundStyle(CadenceStudioPalette.ink)
                            Text(String(format: "×%.1f", row.weight))
                                .font(.system(size: 10, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(CadenceStudioPalette.canvas, in: Capsule())
                        }
                        Text(
                            row.night.napTotalMinutes > 0
                                ? "\(SleepNightSummary.formatCompactCN(row.night.totalAsleepSeconds)) + 小睡 \(row.night.napTotalMinutes)分"
                                : SleepNightSummary.formatCompactCN(row.night.totalAsleepSeconds)
                        )
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    }

                    Spacer(minLength: 6)

                    // Mini zero-centered diverging bar
                    GeometryReader { geo in
                        let halfW = geo.size.width * 0.5
                        let barLen = max(3, halfW * CGFloat(min(1.0, abs(row.weighted) / maxAbsWeighted)) * revealProgress)
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(CadenceStudioPalette.canvas)
                                .frame(height: 6)
                            Rectangle()
                                .fill(CadenceStudioPalette.secondaryInk.opacity(0.35))
                                .frame(width: 1, height: 10)
                                .offset(x: halfW)
                            Capsule()
                                .fill(rowTint)
                                .frame(width: barLen, height: 6)
                                .offset(x: row.weighted >= 0 ? halfW : (halfW - barLen))
                        }
                        .frame(maxHeight: .infinity)
                    }
                    .frame(width: 68, height: 16)

                    Text(SleepNightSummary.formatSignedHoursCN(row.weighted))
                        .font(.subheadline.monospacedDigit().weight(.bold))
                        .foregroundStyle(rowTint)
                        .frame(width: 66, alignment: .trailing)
                }
                .padding(.vertical, 5)

                if idx < windowRows.count - 1 {
                    Rectangle().fill(CadenceStudioPalette.hairline).frame(height: 0.75)
                }
            }
        }
        .padding(16)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
    }

    // MARK: 3.5 Tonight's Bedtime Recommendation Detail

    @ViewBuilder
    private var bedtimeContent: some View {
        let rec = snapshot?.bedtimeRecommendation
        let accent = (rec?.debtRepaymentMinutes ?? 0) >= 20 ? CadenceStudioPalette.violetAdaptive : CadenceStudioPalette.skyBalance

        if let rec {
            let idealStr = StudioDateFormatters.hourMinute.string(from: rec.idealBedtime)
            let winStartStr = StudioDateFormatters.hourMinute.string(from: rec.windowStart)
            let winEndStr = StudioDateFormatters.hourMinute.string(from: rec.windowEnd)
            let wakeStr = StudioDateFormatters.hourMinute.string(from: rec.expectedWakeTime)
            let targetDurationStr = SleepNightSummary.formatCompactCN(rec.recommendedSleepHours * 3600.0)
            let extraMins = Int((rec.athleticExtraHours * 60.0).rounded())

            primaryChartCard(
                eyebrow: "今晚建议入睡窗口",
                value: idealStr,
                unit: "",
                badge: rec.debtRepaymentMinutes >= 10 ? "温和补睡 \(rec.debtRepaymentMinutes)分" : "按平时节律",
                accent: accent,
                valueFontSize: 34,
                idleRightView: AnyView(
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("\(winStartStr) – \(winEndStr)")
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(CadenceStudioPalette.ink)
                        Text("预计醒来 \(wakeStr)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    }
                )
            ) {
                SleepBedtimeArcDetailCanvas(
                    recommendation: rec,
                    accent: accent,
                    dark: dark,
                    revealProgress: revealProgress
                )
                .frame(height: 152)

                legendRow([
                    (accent, "建议就寝时段 (\(winStartStr)–\(winEndStr))", true),
                    (CadenceStudioPalette.mintCalm, "次日预计醒来 \(wakeStr)", false),
                ])
            }

            twoByTwoFacts([
                ("建议入睡时段", "\(winStartStr) – \(winEndStr)"),
                ("今晚目标时长", targetDurationStr),
                ("基础目标", String(format: "%.1f 小时", rec.baseGoalHours)),
                ("额外加时", extraMins + rec.debtRepaymentMinutes > 0 ? "+\(extraMins + rec.debtRepaymentMinutes) 分钟" : "无需加时"),
            ])
        } else {
            HStack {
                Text("记录几晚睡眠后生成")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                Spacer()
            }
            .padding(16)
            .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
            }
        }
    }

    // MARK: 4. Efficiency & Continuity Detail (Sleep-vs-Awake Proportional Bars + Continuity Metrics)

    @ViewBuilder
    private var efficiencyContent: some View {
        let active = focusedNight
        let bd = active.scoreBreakdown
        let sePct = Int(((bd?.sleepEfficiency ?? 0) * 100.0).rounded())
        let sptSec = max(0, active.sleepEnd.timeIntervalSince(active.sleepStart))
        let accent = sePct >= 88 ? CadenceStudioPalette.skyBalance : CadenceStudioPalette.tangerine
        let seSeries = chronologicalNights.compactMap { $0.scoreBreakdown.map { $0.sleepEfficiency * 100.0 } }
        let avgSE = seSeries.isEmpty ? sePct : Int((seSeries.reduce(0, +) / Double(seSeries.count)).rounded())

        primaryChartCard(
            eyebrow: StudioDateFormatters.headerDateCN.string(from: active.nightDate),
            value: "\(sePct)",
            unit: "%",
            badge: sePct >= 90 ? "连贯安稳" : (sePct >= 85 ? "偶有醒来" : "中断偏多"),
            accent: accent,
            idleRightView: AnyView(
                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(rangeMode.label)平均 \(avgSE)%")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(CadenceStudioPalette.ink)
                    Text(bd?.usesInBedEfficiency == true ? "按卧床时间估算" : "按睡眠时段估算")
                        .font(.caption2)
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }
            )
        ) {
            SleepDetailScrubContainer(
                nights: chronologicalNights,
                activeNightID: night.id,
                scrubbedNightID: $scrubbedNightID,
                accent: CadenceStudioPalette.skyBalance,
                height: 164,
                onHaptic: onHaptic
            ) { plotNights, focusedID, leftPad, rightPad in
                SleepEfficiencyBarsCanvas(
                    nights: plotNights,
                    activeNightID: night.id,
                    scrubbedNightID: focusedID,
                    leftPad: leftPad,
                    rightPad: rightPad,
                    dark: dark,
                    revealProgress: revealProgress
                )
            }

            legendRow([
                (CadenceStudioPalette.skyBalance, "有效睡眠占比", true),
                (CadenceStudioPalette.tangerine, "清醒耗时", true),
            ])
        }

        let wasoMin = Int((bd?.wasoMinutes ?? 0).rounded())

        twoByTwoFacts([
            ("实际入睡", SleepNightSummary.formatCompactCN(active.totalAsleepSeconds)),
            (bd?.usesInBedEfficiency == true ? "卧床时长" : "睡眠跨度", SleepNightSummary.formatCompactCN(active.inBedSeconds ?? sptSec)),
            ("中途清醒", "\(wasoMin) 分钟"),
            (
                bd?.sleepOnsetLatencyMinutes != nil ? "入睡耗时" : "较长醒来",
                bd?.sleepOnsetLatencyMinutes.map { "\(Int($0.rounded())) 分钟" } ?? "\(active.significantAwakenings) 次"
            ),
        ])

        if !active.naps.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("当日小睡")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                ForEach(active.naps) { nap in
                    HStack(spacing: 8) {
                        Text("\(StudioDateFormatters.hourMinute.string(from: nap.startDate)) – \(StudioDateFormatters.hourMinute.string(from: nap.endDate))")
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                            .foregroundStyle(CadenceStudioPalette.ink)
                        if nap.isInferred {
                            statusTagPill("推算", tint: CadenceStudioPalette.tangerine)
                        }
                        Spacer()
                        Text("\(nap.asleepMinutes) 分钟")
                            .font(.subheadline.monospacedDigit().weight(.bold))
                            .foregroundStyle(CadenceStudioPalette.acidLime)
                    }
                }
            }
            .padding(16)
            .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
            }
        }
    }

    // MARK: 5. Nocturnal Heart Rate & Dip Detail (Apple Health BPM Range Capsules + Nadir Timing Gauge)

    @ViewBuilder
    private var heartRateContent: some View {
        let active = focusedNight
        let bd = active.scoreBreakdown
        let dipPct = (bd?.heartRateDipRatio ?? 0) * 100.0
        let hasDip = bd?.heartRateDipRatio != nil
        let accent = CadenceStudioPalette.electricViolet

        primaryChartCard(
            eyebrow: StudioDateFormatters.headerDateCN.string(from: active.nightDate),
            value: hasDip ? String(format: "%.1f", max(0, dipPct)) : (bd?.sleepingHeartRateBPM.map { "\(Int($0.rounded()))" } ?? "—"),
            unit: hasDip ? "%" : "bpm",
            badge: hasDip ? (dipPct >= 10.0 ? "充分放松" : "降幅偏小") : "睡眠中位",
            accent: accent,
            idleRightView: AnyView(
                VStack(alignment: .trailing, spacing: 3) {
                    if let d = bd?.daytimeHeartRateBPM, let s = bd?.sleepingHeartRateBPM {
                        Text("\(Int(d.rounded())) → \(Int(s.rounded())) bpm")
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(CadenceStudioPalette.ink)
                    } else if let s = bd?.sleepingHeartRateBPM {
                        Text("中位 \(Int(s.rounded())) bpm")
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(CadenceStudioPalette.ink)
                    }
                    Text(bd?.lowestHeartRateBPM.map { "最低 \(Int($0.rounded())) bpm" } ?? "白天与夜间心率")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }
            )
        ) {
            SleepDetailScrubContainer(
                nights: chronologicalNights,
                activeNightID: night.id,
                scrubbedNightID: $scrubbedNightID,
                accent: accent,
                height: 170,
                onHaptic: onHaptic
            ) { plotNights, focusedID, leftPad, rightPad in
                SleepHeartRateRangeCanvas(
                    nights: plotNights,
                    activeNightID: night.id,
                    scrubbedNightID: focusedID,
                    leftPad: leftPad,
                    rightPad: rightPad,
                    dark: dark,
                    revealProgress: revealProgress
                )
            }

            legendRow([
                (CadenceStudioPalette.tangerine, "白天静坐", false),
                (CadenceStudioPalette.electricViolet, "睡眠中位", false),
                (CadenceStudioPalette.mintCalm, "夜间最低", false),
            ])
        }

        if let nadir = bd?.hrNadirRatio {
            SleepNadirTimingBar(
                nadirRatio: nadir,
                lowestBPM: bd?.lowestHeartRateBPM,
                sleepStart: active.sleepStart,
                sleepEnd: active.sleepEnd,
                dark: dark,
                revealProgress: revealProgress
            )
        }

        twoByTwoFacts([
            ("白天静坐", bd?.daytimeHeartRateBPM.map { "\(Int($0.rounded())) bpm" } ?? "—"),
            ("睡眠中位", bd?.sleepingHeartRateBPM.map { "\(Int($0.rounded())) bpm" } ?? "—"),
            ("夜间最低", bd?.lowestHeartRateBPM.map { "\(Int($0.rounded())) bpm" } ?? "—"),
            ("心率降幅", bd?.heartRateDipRatio.map { String(format: "%.1f%%", max(0, $0 * 100)) } ?? "—"),
        ])
    }

    // MARK: 6. Nocturnal HRV Detail (Apple Vitals Personal Baseline Corridor Chart)

    private var hrvBaselineBand: (low: Double, high: Double, median: Double) {
        let allVals = allNights.compactMap { $0.readiness?.nocturnalHRVMilliseconds }.filter { $0 > 0 }.sorted()
        guard !allVals.isEmpty else { return (28, 48, 38) }
        let mid = allVals[allVals.count / 2]
        let absDevs = allVals.map { abs($0 - mid) }.sorted()
        let mad = absDevs[absDevs.count / 2]
        let robustSD = max(4.0, mad * 1.4826)
        return (max(8.0, mid - robustSD * 0.85), mid + robustSD * 0.85, mid)
    }

    @ViewBuilder
    private var hrvContent: some View {
        let active = focusedNight
        let rd = active.readiness
        let ms = rd?.nocturnalHRVMilliseconds ?? 0
        let band = hrvBaselineBand
        let inOrAboveBand = ms <= 0 || ms >= band.low
        let accent = inOrAboveBand ? CadenceStudioPalette.mintCalm : CadenceStudioPalette.tangerine
        let statusLabel: String = {
            guard ms > 0 else { return "暂无记录" }
            if ms > band.high { return "高于平时" }
            if ms < band.low { return "低于平时" }
            return "接近平时"
        }()

        primaryChartCard(
            eyebrow: StudioDateFormatters.headerDateCN.string(from: active.nightDate),
            value: ms > 0 ? "\(Int(ms.rounded()))" : "—",
            unit: "ms",
            badge: statusLabel,
            accent: accent,
            idleRightView: AnyView(
                VStack(alignment: .trailing, spacing: 2) {
                    Text("平时范围")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    Text("\(Int(band.low.rounded()))–\(Int(band.high.rounded())) ms")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(CadenceStudioPalette.ink)
                }
            )
        ) {
            SleepDetailScrubContainer(
                nights: chronologicalNights,
                activeNightID: night.id,
                scrubbedNightID: $scrubbedNightID,
                accent: CadenceStudioPalette.mintCalm,
                height: 168,
                onHaptic: onHaptic
            ) { plotNights, focusedID, leftPad, rightPad in
                SleepHRVCorridorCanvas(
                    nights: plotNights,
                    activeNightID: night.id,
                    scrubbedNightID: focusedID,
                    bandLow: band.low,
                    bandHigh: band.high,
                    leftPad: leftPad,
                    rightPad: rightPad,
                    dark: dark,
                    revealProgress: revealProgress
                )
            }

            legendRow([
                (CadenceStudioPalette.mintCalm, "平时范围", true),
                (CadenceStudioPalette.tangerine, "低于平时", false),
            ])
        }

        twoByTwoFacts([
            ("昨晚数值", ms > 0 ? "\(Int(ms.rounded())) ms" : "—"),
            ("平时参考值", "\(Int(band.median.rounded())) ms"),
            ("恢复表现", rd?.hrvSubscore.map { "\(Int($0.rounded())) 分" } ?? "—"),
            ("参考阶段", "深睡与核心睡眠"),
        ])
    }

    // MARK: 7. Circular Regularity Detail (Apple Health Bedtime-to-Wake Floating Schedule Bars)

    @ViewBuilder
    private var regularityContent: some View {
        let active = focusedNight
        let sd = regularityMinutesSD ?? 0
        let accent = sd <= 45 ? CadenceStudioPalette.mintCalm : CadenceStudioPalette.tangerine
        let midDate = active.sleepStart.addingTimeInterval(active.sleepEnd.timeIntervalSince(active.sleepStart) * 0.5)
        let scheduleMedians = SleepRegularityScheduleCanvas.medianOffsets(for: chronologicalNights)

        primaryChartCard(
            eyebrow: isInspecting
                ? "\(StudioDateFormatters.headerDateCN.string(from: active.nightDate)) · 入睡–醒来"
                : "近 \(chronologicalNights.count) 晚作息浮动",
            value: isInspecting
                ? "\(StudioDateFormatters.hourMinute.string(from: active.sleepStart))–\(StudioDateFormatters.hourMinute.string(from: active.sleepEnd))"
                : (regularityMinutesSD != nil ? "相差 \(Int(sd.rounded()))" : "—"),
            unit: isInspecting ? "" : "分钟",
            badge: sd <= 45 ? "作息很稳" : "作息有波动",
            accent: accent,
            valueFontSize: isInspecting ? 24 : 28,
            idleRightView: AnyView(
                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(SleepRegularityScheduleCanvas.formatOffsetClock(scheduleMedians.start)) – \(SleepRegularityScheduleCanvas.formatOffsetClock(scheduleMedians.end))")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(CadenceStudioPalette.ink)
                    Text("平时入睡 – 醒来")
                        .font(.caption2)
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }
            )
        ) {
            SleepDetailScrubContainer(
                nights: chronologicalNights,
                activeNightID: night.id,
                scrubbedNightID: $scrubbedNightID,
                accent: CadenceStudioPalette.violetAdaptive,
                height: 180,
                onHaptic: onHaptic
            ) { plotNights, focusedID, leftPad, rightPad in
                SleepRegularityScheduleCanvas(
                    nights: plotNights,
                    activeNightID: night.id,
                    scrubbedNightID: focusedID,
                    midpointAccent: accent,
                    leftPad: leftPad,
                    rightPad: rightPad,
                    dark: dark,
                    revealProgress: revealProgress
                )
            }

            legendRow([
                (CadenceStudioPalette.violetAdaptive, "睡眠时段", true),
                (accent, "中点轨迹", false),
                (CadenceStudioPalette.mintCalm, "平时作息", false),
            ])
        }

        twoByTwoFacts([
            ("当晚入睡", StudioDateFormatters.hourMinute.string(from: active.sleepStart)),
            ("当晚醒来", StudioDateFormatters.hourMinute.string(from: active.sleepEnd)),
            ("睡眠中点", StudioDateFormatters.hourMinute.string(from: midDate)),
            ("规律得分", active.scoreBreakdown?.regularityScore.map { "\(Int($0.rounded())) 分" } ?? "—"),
        ])
    }

    // MARK: 8. Overnight Vitals Detail (Unified Apple Vitals: SpO2 + Wrist Temperature + Respiratory Rate)

    @ViewBuilder
    private var wristTempContent: some View {
        let active = focusedNight
        let rd = active.readiness
        let spo2Med = active.spo2MedianPercent ?? rd?.spo2MedianPercent
        let spo2Min = active.spo2MinPercent ?? rd?.spo2MinPercent
        let tempDelta = rd?.wristTempDeltaCelsius
        let respRate = rd?.respiratoryRateBrpm

        // 3-vital Apple Vitals switcher capsule
        HStack(spacing: 4) {
            ForEach(SleepVitalDetailTab.allCases) { tab in
                let isSelected = selectedVitalTab == tab
                Button {
                    guard selectedVitalTab != tab else { return }
                    onHaptic()
                    CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                        selectedVitalTab = tab
                    }
                    replayChartReveal()
                } label: {
                    Text(tab.label)
                        .font(.system(size: 12.5, weight: isSelected ? .bold : .semibold, design: .rounded))
                        .foregroundStyle(isSelected ? CadenceStudioPalette.ink : CadenceStudioPalette.secondaryInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6.5)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(CadenceStudioPalette.stageWell)
                                    .overlay {
                                        Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                                    }
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(CadenceStudioPalette.ink.opacity(dark ? 0.09 : 0.055), in: Capsule())

        switch selectedVitalTab {
        case .spo2:
            let o2Val = spo2Med ?? 0
            let o2Accent = (spo2Med == nil || o2Val >= 95.0) ? CadenceStudioPalette.skyBalance : CadenceStudioPalette.coralOverload
            primaryChartCard(
                eyebrow: "\(StudioDateFormatters.headerDateCN.string(from: active.nightDate)) · 夜间血氧",
                value: spo2Med.map { "\(Int($0.rounded()))" } ?? "—",
                unit: spo2Med != nil ? "%" : "",
                badge: spo2Med == nil ? "暂无记录" : (o2Val >= 95.0 ? "处于正常范围" : "偏低需留意"),
                accent: o2Accent,
                idleRightView: AnyView(
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("常见 95–100%")
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(CadenceStudioPalette.ink)
                        if let spo2Min {
                            Text("最低 \(Int(spo2Min.rounded()))%")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                        }
                    }
                )
            ) {
                SleepDetailScrubContainer(
                    nights: chronologicalNights,
                    activeNightID: night.id,
                    scrubbedNightID: $scrubbedNightID,
                    accent: o2Accent,
                    height: 168,
                    onHaptic: onHaptic
                ) { plotNights, focusedID, leftPad, rightPad in
                    SleepSpO2CorridorCanvas(
                        nights: plotNights,
                        activeNightID: night.id,
                        scrubbedNightID: focusedID,
                        leftPad: leftPad,
                        rightPad: rightPad,
                        dark: dark,
                        revealProgress: revealProgress
                    )
                }

                legendRow([
                    (CadenceStudioPalette.skyBalance, "95–100% 正常范围", true),
                    (CadenceStudioPalette.coralOverload, "低于 95%", false),
                ])
            }

        case .wristTemp:
            let delta = tempDelta ?? 0
            let tempAccent = abs(delta) <= 0.45 ? CadenceStudioPalette.skyBalance : CadenceStudioPalette.coralOverload
            primaryChartCard(
                eyebrow: "\(StudioDateFormatters.headerDateCN.string(from: active.nightDate)) · 手腕温度",
                value: tempDelta != nil ? String(format: "%+.2f", delta) : "—",
                unit: tempDelta != nil ? "°C" : "",
                badge: tempDelta == nil ? "暂无记录" : (abs(delta) <= 0.45 ? "接近平时" : "偏离平时"),
                accent: tempAccent,
                idleRightView: AnyView(
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("平时范围")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                        Text("±0.45°C")
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(CadenceStudioPalette.ink)
                    }
                )
            ) {
                SleepDetailScrubContainer(
                    nights: chronologicalNights,
                    activeNightID: night.id,
                    scrubbedNightID: $scrubbedNightID,
                    accent: tempAccent,
                    height: 168,
                    onHaptic: onHaptic
                ) { plotNights, focusedID, leftPad, rightPad in
                    SleepWristTempCorridorCanvas(
                        nights: plotNights,
                        activeNightID: night.id,
                        scrubbedNightID: focusedID,
                        leftPad: leftPad,
                        rightPad: rightPad,
                        dark: dark,
                        revealProgress: revealProgress
                    )
                }

                legendRow([
                    (CadenceStudioPalette.skyBalance, "±0.45°C 平时范围", true),
                    (CadenceStudioPalette.coralOverload, "偏离平时", false),
                ])
            }

        case .respiratory:
            let resp = respRate ?? 0
            let respNormal = respRate == nil || (resp >= 11.5 && resp <= 20.0)
            let respAccent = respNormal ? CadenceStudioPalette.violetAdaptive : CadenceStudioPalette.tangerine
            primaryChartCard(
                eyebrow: "\(StudioDateFormatters.headerDateCN.string(from: active.nightDate)) · 呼吸频率",
                value: respRate.map { String(format: "%.1f", $0) } ?? "—",
                unit: respRate != nil ? "次/分" : "",
                badge: respRate == nil ? "暂无记录" : (respNormal ? "平稳" : "有波动"),
                accent: respAccent,
                idleRightView: AnyView(
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("常见范围")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                        Text("12–19 次/分")
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(CadenceStudioPalette.ink)
                    }
                )
            ) {
                SleepDetailScrubContainer(
                    nights: chronologicalNights,
                    activeNightID: night.id,
                    scrubbedNightID: $scrubbedNightID,
                    accent: respAccent,
                    height: 168,
                    onHaptic: onHaptic
                ) { plotNights, focusedID, leftPad, rightPad in
                    SleepRespRateCorridorCanvas(
                        nights: plotNights,
                        activeNightID: night.id,
                        scrubbedNightID: focusedID,
                        leftPad: leftPad,
                        rightPad: rightPad,
                        dark: dark,
                        revealProgress: revealProgress
                    )
                }

                legendRow([
                    (CadenceStudioPalette.violetAdaptive, "12–19 次/分 常见范围", true),
                    (CadenceStudioPalette.tangerine, "偏高或偏低", false),
                ])
            }
        }

        twoByTwoFacts([
            ("夜间血氧", spo2Med.map { "\(Int($0.rounded()))%\(spo2Min.map { " · 最低 \($0 >= 1 ? Int($0.rounded()) : 0)%" } ?? "")" } ?? "暂无"),
            ("手腕温差", tempDelta.map { String(format: "%+.2f °C", $0) } ?? "暂无"),
            ("呼吸频率", respRate.map { String(format: "%.1f 次/分", $0) } ?? "暂无"),
            ("体征状态", (rd?.abnormalVitalsCount ?? 0) == 0 ? "均正常" : "\(rd?.abnormalVitalsCount ?? 0) 项偏离"),
        ])
    }

    // MARK: Shared Apple Health Sheet Building Blocks

    private func statusTagPill(_ title: String, tint: Color) -> some View {
        Text(title)
            .font(.caption.monospacedDigit().weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(CadenceStudioPalette.stageWell, in: Capsule())
            .overlay {
                Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
            }
    }

    private func gradeColor(_ grade: SleepQualityGrade) -> Color {
        switch grade {
        case .restorative: CadenceStudioPalette.mintCalm
        case .good: CadenceStudioPalette.skyBalance
        case .fair: CadenceStudioPalette.tangerine
        case .poor: CadenceStudioPalette.coralOverload
        }
    }

    private func readinessColor(_ grade: SleepReadinessGrade) -> Color {
        switch grade {
        case .prime: CadenceStudioPalette.mintCalm
        case .ready: CadenceStudioPalette.skyBalance
        case .steady: CadenceStudioPalette.tangerine
        case .strained: CadenceStudioPalette.coralOverload
        }
    }

    private func primaryChartCard<ChartBody: View>(
        eyebrow: String,
        value: String,
        unit: String,
        badge: String,
        accent: Color,
        valueFontSize: CGFloat = 32,
        idleRightView: AnyView,
        @ViewBuilder chartBody: () -> ChartBody
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(accent)
                            .frame(width: 6, height: 6)
                        Text(eyebrow)
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(isInspecting ? accent : CadenceStudioPalette.secondaryInk)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        HStack(alignment: metric == .readiness ? .center : .firstTextBaseline, spacing: 3) {
                            Text(value)
                                .font(.system(size: valueFontSize, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(CadenceStudioPalette.ink)
                                .contentTransition(.numericText())
                            if metric == .readiness {
                                Image(systemName: "bolt.fill")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(accent)
                                    .offset(y: 1)
                            } else if !unit.isEmpty {
                                Text(unit)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                            }
                        }

                        Text(badge)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(accent.opacity(dark ? 0.18 : 0.11), in: Capsule())
                    }
                }

                Spacer(minLength: 4)

                if isInspecting {
                    Button {
                        exitInspect(haptic: true)
                    } label: {
                        HStack(spacing: 4) {
                            Text("还原")
                                .font(.caption2.weight(.bold))
                            Image(systemName: "xmark")
                                .font(.system(size: 8.5, weight: .bold))
                        }
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(CadenceStudioPalette.canvas, in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                        }
                    }
                    .buttonStyle(CadencePressStyle(scale: 0.94))
                } else {
                    idleRightView
                }
            }

            Rectangle()
                .fill(CadenceStudioPalette.hairline)
                .frame(height: 0.75)

            chartBody()
        }
        .padding(16)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    isInspecting ? accent.opacity(dark ? 0.52 : 0.38) : CadenceStudioPalette.hairline,
                    lineWidth: isInspecting ? 1.15 : 0.75
                )
        }
    }

    private func legendRow(_ items: [(Color, String, Bool)]) -> some View {
        HStack(spacing: 14) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(spacing: 5) {
                    if item.2 {
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(item.0.opacity(0.85))
                            .frame(width: 9, height: 9)
                    } else {
                        Circle()
                            .fill(item.0)
                            .frame(width: 6.5, height: 6.5)
                    }
                    Text(item.1)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func pillarBarRow(
        title: String,
        weight: String,
        score: Double?,
        detail: String,
        tint: Color
    ) -> some View {
        let clamped = min(100.0, max(0.0, score ?? 0.0))
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CadenceStudioPalette.ink)
                Text(weight)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                Spacer()
                Text(detail)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                if let score {
                    Text("\(Int(score.rounded()))")
                        .font(.subheadline.monospacedDigit().weight(.bold))
                        .foregroundStyle(CadenceStudioPalette.ink)
                        .frame(minWidth: 28, alignment: .trailing)
                }
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(CadenceStudioPalette.canvas)
                    if score != nil {
                        Capsule()
                            .fill(tint)
                            .frame(width: max(6, geo.size.width * CGFloat(clamped / 100.0) * revealProgress))
                    }
                }
            }
            .frame(height: 7)
        }
    }

    private func twoByTwoFacts(_ items: [(String, String)]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, pair in
                VStack(alignment: .leading, spacing: 5) {
                    Text(pair.0)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    Text(pair.1)
                        .font(.system(size: 16, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(CadenceStudioPalette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                }
            }
        }
        .opacity(contentAppeared ? 1 : 0)
        .offset(y: contentAppeared ? 0 : 10)
    }
}

// MARK: - Bespoke Apple Health Detail Charts & Rings

/// Shared slot geometry: every night owns an equal-width column; marks sit at the column center.
private enum SleepDetailChartGeometry {
    static let leftPad: CGFloat = 4
    static let rightPad: CGFloat = 36
    static let topPad: CGFloat = 10
    static let bottomPad: CGFloat = 8

    static func slotWidth(count: Int, plotW: CGFloat) -> CGFloat {
        plotW / CGFloat(max(1, count))
    }

    static func slotX(_ idx: Int, count: Int, leftPad: CGFloat, plotW: CGFloat) -> CGFloat {
        leftPad + (CGFloat(idx) + 0.5) * slotWidth(count: count, plotW: plotW)
    }

    static func gridColor(dark: Bool) -> Color {
        dark ? Color.white.opacity(0.07) : CadenceStudioPalette.charcoal.opacity(0.065)
    }

    static func drawGridLine(
        _ ctx: inout GraphicsContext,
        y: CGFloat,
        leftPad: CGFloat,
        plotW: CGFloat,
        label: String?,
        dark: Bool,
        solid: Bool = false
    ) {
        var line = Path()
        line.move(to: CGPoint(x: leftPad, y: y))
        line.addLine(to: CGPoint(x: leftPad + plotW, y: y))
        ctx.stroke(line, with: .color(gridColor(dark: dark)), style: StrokeStyle(lineWidth: 0.75, dash: solid ? [] : [3, 3]))
        if let label {
            ctx.draw(
                Text(label)
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(CadenceStudioPalette.secondaryInk),
                at: CGPoint(x: leftPad + plotW + 6, y: y),
                anchor: .leading
            )
        }
    }

    static func drawCursor(_ ctx: inout GraphicsContext, x: CGFloat, top: CGFloat, bottom: CGFloat, color: Color) {
        var cursor = Path()
        cursor.move(to: CGPoint(x: x, y: top))
        cursor.addLine(to: CGPoint(x: x, y: bottom))
        ctx.stroke(cursor, with: .color(color.opacity(0.45)), style: StrokeStyle(lineWidth: 1.1, dash: [3, 3]))
    }

    static func drawDot(_ ctx: inout GraphicsContext, at p: CGPoint, radius r: CGFloat, color: Color, ringWidth: CGFloat = 1.6) {
        let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
        ctx.fill(Path(ellipseIn: rect), with: .color(color))
        ctx.stroke(Path(ellipseIn: rect), with: .color(CadenceStudioPalette.stageWell), lineWidth: ringWidth)
    }
}

/// Scroll-first tap-to-inspect wrapper (Apple Health / Stocks): vertical drags always scroll the sheet;
/// a tap selects a night, then horizontal scrubbing moves across nights; tapping the same night again resets.
private struct SleepDetailScrubContainer<Content: View>: View {
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let nights: [SleepNightSummary]
    let activeNightID: String
    @Binding var scrubbedNightID: String?
    let accent: Color
    let height: CGFloat
    let onHaptic: () -> Void
    let content: ([SleepNightSummary], String?, CGFloat, CGFloat) -> Content

    init(
        nights: [SleepNightSummary],
        activeNightID: String,
        scrubbedNightID: Binding<String?>,
        accent: Color,
        height: CGFloat,
        onHaptic: @escaping () -> Void,
        @ViewBuilder content: @escaping ([SleepNightSummary], String?, CGFloat, CGFloat) -> Content
    ) {
        self.nights = nights
        self.activeNightID = activeNightID
        self._scrubbedNightID = scrubbedNightID
        self.accent = accent
        self.height = height
        self.onHaptic = onHaptic
        self.content = content
    }

    private var leftPad: CGFloat { SleepDetailChartGeometry.leftPad }
    private var rightPad: CGFloat { SleepDetailChartGeometry.rightPad }

    private func hitIndex(x: CGFloat, width: CGFloat) -> Int? {
        guard !nights.isEmpty else { return nil }
        let plotW = max(1, width - leftPad - rightPad)
        let slot = SleepDetailChartGeometry.slotWidth(count: nights.count, plotW: plotW)
        let raw = Int(floor((x - leftPad) / max(1, slot)))
        return min(nights.count - 1, max(0, raw))
    }

    private var labelIndices: [Int] {
        let n = nights.count
        guard n > 0 else { return [] }
        if n <= 8 { return Array(0..<n) }
        let step = Int(ceil(Double(n) / 5.0))
        var idxs = Array(stride(from: n - 1, through: 0, by: -step)).reversed().map { $0 }
        if idxs.first != 0, let first = idxs.first, first > step / 2 { idxs.insert(0, at: 0) }
        return idxs
    }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                content(nights, scrubbedNightID, leftPad, rightPad)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .overlay {
                        StudioTapToInspectScrubOverlay(
                            isInspecting: scrubbedNightID != nil,
                            onTap: { pt in
                                guard let idx = hitIndex(x: pt.x, width: geo.size.width) else { return }
                                let hitID = nights[idx].id
                                onHaptic()
                                CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                                    scrubbedNightID = (scrubbedNightID == hitID) ? nil : hitID
                                }
                            },
                            onScrub: { pt in
                                guard scrubbedNightID != nil,
                                      let idx = hitIndex(x: pt.x, width: geo.size.width) else { return }
                                let hitID = nights[idx].id
                                if hitID != scrubbedNightID {
                                    scrubbedNightID = hitID
                                    onHaptic()
                                }
                            },
                            onVerticalScrollExit: {}
                        )
                    }
            }
            .frame(height: height)

            GeometryReader { geo in
                let plotW = max(1, geo.size.width - leftPad - rightPad)
                let focusID = scrubbedNightID ?? activeNightID
                ZStack {
                    ForEach(labelIndices, id: \.self) { idx in
                        let item = nights[idx]
                        let highlighted = item.id == focusID
                        Text(StudioDateFormatters.monthDay.string(from: item.nightDate))
                            .font(.system(size: 9.5, weight: highlighted ? .bold : .medium, design: .rounded).monospacedDigit())
                            .foregroundStyle(highlighted ? accent : CadenceStudioPalette.secondaryInk)
                            .fixedSize()
                            .position(
                                x: SleepDetailChartGeometry.slotX(idx, count: nights.count, leftPad: leftPad, plotW: plotW),
                                y: 7
                            )
                    }
                }
            }
            .frame(height: 14)
        }
    }
}

/// Apple-Health-style segmented ring: each arc length = pillar weight × pillar score (120Hz Animatable sweep).
private struct SleepMultiArcScoreRing: View, Animatable {
    let arcs: [(Double, Color)]
    let trackOpacity: Double
    var lineWidth: CGFloat = 5
    var revealProgress: Double = 1.0

    var animatableData: Double {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    var body: some View {
        Canvas { ctx, sz in
            let lw = lineWidth
            let r = min(sz.width, sz.height) * 0.5 - lw * 0.5
            let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
            let prog = min(1.0, max(0.0, revealProgress))
            var track = Path()
            track.addArc(center: c, radius: r, startAngle: .degrees(0), endAngle: .degrees(360), clockwise: false)
            ctx.stroke(track, with: .color(CadenceStudioPalette.ink.opacity(trackOpacity)), lineWidth: lw)

            var cursor = -90.0
            let gapDeg = 5.0
            for (frac, color) in arcs {
                let sweep = max(0, frac * 360.0 - gapDeg) * prog
                guard sweep > 0.5 else {
                    cursor += frac * 360.0 * prog
                    continue
                }
                var arc = Path()
                arc.addArc(
                    center: c,
                    radius: r,
                    startAngle: .degrees(cursor + gapDeg * 0.5),
                    endAngle: .degrees(cursor + gapDeg * 0.5 + sweep),
                    clockwise: false
                )
                ctx.stroke(arc, with: .color(color), style: StrokeStyle(lineWidth: lw, lineCap: .round))
                cursor += frac * 360.0 * prog
            }
        }
    }
}

// MARK: Sleep Duration — Stacked Stage Capsule Bars + Personal Target Line

private struct SleepDurationBarsCanvas: View, Animatable {
    let nights: [SleepNightSummary]
    let activeNightID: String
    let scrubbedNightID: String?
    let targetHours: Double
    let leftPad: CGFloat
    let rightPad: CGFloat
    let dark: Bool
    var revealProgress: CGFloat = 1.0

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    var body: some View {
        Canvas { ctx, sz in
            let g = SleepDetailChartGeometry.self
            let plotW = max(1, sz.width - leftPad - rightPad)
            let plotH = max(1, sz.height - g.topPad - g.bottomPad)
            let baseY = g.topPad + plotH
            let prog = min(1.0, max(0.0, revealProgress))
            let maxH = max(targetHours + 1.2, (nights.map(\.totalAsleepHours).max() ?? 8.0) + 0.8)
            let hi = ceil(maxH)
            func yPos(_ v: Double) -> CGFloat { g.topPad + (1.0 - CGFloat(min(hi, max(0, v)) / max(1, hi))) * plotH }

            for v in [0.0, (hi * 0.5).rounded(), hi] {
                g.drawGridLine(&ctx, y: yPos(v), leftPad: leftPad, plotW: plotW, label: "\(Int(v))h", dark: dark, solid: v == 0)
            }

            let slot = g.slotWidth(count: nights.count, plotW: plotW)
            let barW = max(3.5, min(16, slot * 0.56))
            let cDeep = SleepStagePalette.color(for: .deep, dark: dark)
            let cCore = SleepStagePalette.color(for: .core, dark: dark)
            let cRem = SleepStagePalette.color(for: .rem, dark: dark)

            for (idx, item) in nights.enumerated() {
                let totalH = item.totalAsleepHours
                guard totalH > 0 else { continue }
                let x = g.slotX(idx, count: nights.count, leftPad: leftPad, plotW: plotW)
                let rawTopY = yPos(totalH)
                let topY = baseY - (baseY - rawTopY) * prog
                let alpha: Double = {
                    if let s = scrubbedNightID { return s == item.id ? 1.0 : 0.28 }
                    return item.id == activeNightID ? 1.0 : 0.68
                }()
                if item.id == scrubbedNightID {
                    g.drawCursor(&ctx, x: x, top: g.topPad - 4, bottom: topY - 3, color: cDeep)
                }

                let fullRect = CGRect(x: x - barW * 0.5, y: topY, width: barW, height: max(2, baseY - topY))
                let clip = Path(roundedRect: fullRect, cornerRadius: min(barW * 0.5, 5.5))

                if item.hasStageBreakdown {
                    let totS = max(1, item.totalAsleepSeconds)
                    let deepFrac = CGFloat(item.deepSeconds / totS)
                    let coreFrac = CGFloat((item.coreSeconds + item.unspecifiedSeconds) / totS)
                    let hTotal = fullRect.height
                    let hDeep = hTotal * deepFrac
                    let hCore = hTotal * coreFrac
                    let hRem = max(0, hTotal - hDeep - hCore)

                    ctx.drawLayer { layer in
                        layer.clip(to: clip)
                        layer.fill(Path(CGRect(x: fullRect.minX, y: fullRect.minY, width: barW, height: hRem + 0.5)), with: .color(cRem.opacity(alpha)))
                        layer.fill(Path(CGRect(x: fullRect.minX, y: fullRect.minY + hRem, width: barW, height: hCore + 0.5)), with: .color(cCore.opacity(alpha)))
                        layer.fill(Path(CGRect(x: fullRect.minX, y: fullRect.minY + hRem + hCore, width: barW, height: hDeep + 1)), with: .color(cDeep.opacity(alpha)))
                    }
                } else {
                    ctx.fill(clip, with: .color(cCore.opacity(alpha)))
                }
            }

            let ty = yPos(targetHours)
            var tLine = Path()
            tLine.move(to: CGPoint(x: leftPad, y: ty))
            tLine.addLine(to: CGPoint(x: leftPad + plotW, y: ty))
            ctx.stroke(tLine, with: .color(CadenceStudioPalette.mintCalm.opacity(dark ? 0.72 : 0.65)), style: StrokeStyle(lineWidth: 1.15, dash: [4, 3]))
        }
    }
}

// MARK: Sleep Score — Capsule Bars + Average Guide

private struct SleepScoreBarsCanvas: View, Animatable {
    let nights: [SleepNightSummary]
    let activeNightID: String
    let scrubbedNightID: String?
    let averageScore: Double
    let leftPad: CGFloat
    let rightPad: CGFloat
    let dark: Bool
    var revealProgress: CGFloat = 1.0
    let gradeColor: (SleepQualityGrade) -> Color

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    var body: some View {
        Canvas { ctx, sz in
            let g = SleepDetailChartGeometry.self
            let plotW = max(1, sz.width - leftPad - rightPad)
            let plotH = max(1, sz.height - g.topPad - g.bottomPad)
            let baseY = g.topPad + plotH
            let prog = min(1.0, max(0.0, revealProgress))
            func yPos(_ v: Double) -> CGFloat { g.topPad + (1.0 - CGFloat(min(100, max(0, v)) / 100.0)) * plotH }

            for v in [0.0, 50.0, 100.0] {
                g.drawGridLine(&ctx, y: yPos(v), leftPad: leftPad, plotW: plotW, label: "\(Int(v))", dark: dark, solid: v == 0)
            }

            let slot = g.slotWidth(count: nights.count, plotW: plotW)
            let barW = max(3, min(18, slot * 0.58))
            for (idx, item) in nights.enumerated() {
                guard let bd = item.scoreBreakdown else { continue }
                let x = g.slotX(idx, count: nights.count, leftPad: leftPad, plotW: plotW)
                let rawTop = yPos(Double(bd.totalScore))
                let top = baseY - (baseY - rawTop) * prog
                let rect = CGRect(x: x - barW * 0.5, y: top, width: barW, height: max(2, baseY - top))
                let color = gradeColor(bd.grade)
                let alpha: Double = {
                    if let s = scrubbedNightID { return s == item.id ? 1.0 : 0.28 }
                    return item.id == activeNightID ? 1.0 : 0.62
                }()
                if item.id == scrubbedNightID {
                    g.drawCursor(&ctx, x: x, top: g.topPad - 4, bottom: top - 3, color: color)
                }
                ctx.fill(
                    Path(roundedRect: rect, cornerRadius: min(barW * 0.5, 6)),
                    with: .linearGradient(
                        Gradient(colors: [color.opacity(alpha), color.opacity(alpha * 0.42)]),
                        startPoint: CGPoint(x: x, y: top),
                        endPoint: CGPoint(x: x, y: baseY)
                    )
                )
            }

            let ay = yPos(averageScore)
            var avg = Path()
            avg.move(to: CGPoint(x: leftPad, y: ay))
            avg.addLine(to: CGPoint(x: leftPad + plotW, y: ay))
            ctx.stroke(avg, with: .color(CadenceStudioPalette.ink.opacity(dark ? 0.55 : 0.45)), style: StrokeStyle(lineWidth: 1.1, dash: [4, 3]))
        }
    }
}

// MARK: Readiness — Optimal Zone + Smooth Curve

private struct SleepReadinessZoneCanvas: View, Animatable {
    let nights: [SleepNightSummary]
    let activeNightID: String
    let scrubbedNightID: String?
    let leftPad: CGFloat
    let rightPad: CGFloat
    let dark: Bool
    var revealProgress: CGFloat = 1.0
    let readinessColor: (SleepReadinessGrade) -> Color

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    var body: some View {
        Canvas { ctx, sz in
            let g = SleepDetailChartGeometry.self
            let plotW = max(1, sz.width - leftPad - rightPad)
            let plotH = max(1, sz.height - g.topPad - g.bottomPad)
            let baseY = g.topPad + plotH
            let prog = min(1.0, max(0.0, revealProgress))
            let lo = 30.0, hi = 100.0
            func yPos(_ v: Double) -> CGFloat { g.topPad + (1.0 - CGFloat((min(hi, max(lo, v)) - lo) / (hi - lo))) * plotH }

            let zone = CGRect(x: leftPad, y: yPos(100), width: plotW, height: yPos(70) - yPos(100))
            ctx.fill(Path(roundedRect: zone, cornerRadius: 6), with: .color(CadenceStudioPalette.mintCalm.opacity((dark ? 0.13 : 0.09) * Double(prog))))

            for v in [30.0, 70.0, 100.0] {
                g.drawGridLine(&ctx, y: yPos(v), leftPad: leftPad, plotW: plotW, label: "\(Int(v))", dark: dark, solid: v == 30)
            }

            var coords: [CGPoint] = []
            var meta: [(SleepNightSummary, SleepReadinessResult, CGPoint)] = []
            for (idx, item) in nights.enumerated() {
                guard let rd = item.readiness else { continue }
                let p = CGPoint(x: g.slotX(idx, count: nights.count, leftPad: leftPad, plotW: plotW), y: yPos(Double(rd.score)))
                coords.append(p)
                meta.append((item, rd, p))
            }

            let lineColor = CadenceStudioPalette.mintCalm
            ctx.drawLayer { layer in
                layer.clip(to: Path(CGRect(x: leftPad - 6, y: 0, width: (plotW + 12) * prog, height: sz.height)))
                if coords.count >= 2 {
                    let segs = SmoothCurveGeometry.segments(through: coords)
                    layer.fill(
                        SmoothCurveGeometry.areaPath(segments: segs, baselineY: baseY),
                        with: .linearGradient(
                            Gradient(colors: [lineColor.opacity(dark ? 0.24 : 0.15), lineColor.opacity(0)]),
                            startPoint: CGPoint(x: 0, y: g.topPad),
                            endPoint: CGPoint(x: 0, y: baseY)
                        )
                    )
                    var curve = Path()
                    curve.move(to: segs[0].from)
                    for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
                    layer.stroke(curve, with: .color(lineColor.opacity(0.90)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                }

                let dense = nights.count > 14
                for (item, rd, p) in meta {
                    let focused = item.id == (scrubbedNightID ?? activeNightID)
                    if item.id == scrubbedNightID {
                        g.drawCursor(&layer, x: p.x, top: g.topPad - 4, bottom: baseY, color: readinessColor(rd.grade))
                    }
                    let r: CGFloat = focused ? 5.0 : (dense ? 2.2 : 3.2)
                    let dim = scrubbedNightID != nil && !focused
                    g.drawDot(&layer, at: p, radius: r, color: readinessColor(rd.grade).opacity(dim ? 0.45 : 1.0), ringWidth: focused ? 2.0 : 1.2)
                }
            }
        }
    }
}

// MARK: Sleep Bank — Diverging Surplus/Deficit Bars + Rolling Net Line

private struct SleepBankDivergingCanvas: View, Animatable {
    let nights: [SleepNightSummary]
    let activeNightID: String
    let scrubbedNightID: String?
    let sleepGoalHours: Double
    let leftPad: CGFloat
    let rightPad: CGFloat
    let dark: Bool
    var revealProgress: CGFloat = 1.0

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    private func delta(_ item: SleepNightSummary) -> Double {
        let need = item.scoreBreakdown?.sleepNeedHours ?? sleepGoalHours
        let napCred = min(
            SleepRecoveryScorer.Constants.napDailyMaxCreditHours,
            (item.napTotalSeconds / 3600.0) * SleepRecoveryScorer.Constants.napDebtCreditFactor
        )
        return (item.totalAsleepHours + napCred) - need
    }

    var body: some View {
        Canvas { ctx, sz in
            let g = SleepDetailChartGeometry.self
            let plotW = max(1, sz.width - leftPad - rightPad)
            let plotH = max(1, sz.height - g.topPad - g.bottomPad)
            let prog = min(1.0, max(0.0, revealProgress))
            let deltas = nights.map(delta)
            let banks = nights.map { $0.sleepBankHours }
            let maxAbs = max(
                1.5,
                (deltas.map { abs($0) }.max() ?? 0) + 0.2,
                (banks.compactMap { $0.map { abs($0) } }.max() ?? 0) + 0.2
            )
            let span = ceil(maxAbs * 2.0) / 2.0
            func yPos(_ v: Double) -> CGFloat {
                let norm = (min(span, max(-span, v)) + span) / (2 * span)
                return g.topPad + (1.0 - CGFloat(norm)) * plotH
            }
            let zeroY = yPos(0)

            g.drawGridLine(&ctx, y: yPos(span), leftPad: leftPad, plotW: plotW, label: String(format: "+%.1fh", span), dark: dark)
            g.drawGridLine(&ctx, y: yPos(-span), leftPad: leftPad, plotW: plotW, label: String(format: "-%.1fh", span), dark: dark)
            var zero = Path()
            zero.move(to: CGPoint(x: leftPad, y: zeroY))
            zero.addLine(to: CGPoint(x: leftPad + plotW, y: zeroY))
            ctx.stroke(zero, with: .color(CadenceStudioPalette.ink.opacity(dark ? 0.38 : 0.28)), lineWidth: 1)
            ctx.draw(
                Text("0")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(CadenceStudioPalette.secondaryInk),
                at: CGPoint(x: leftPad + plotW + 6, y: zeroY),
                anchor: .leading
            )

            let slot = g.slotWidth(count: nights.count, plotW: plotW)
            let barW = max(3, min(16, slot * 0.54))
            for (idx, item) in nights.enumerated() {
                let d = deltas[idx]
                let x = g.slotX(idx, count: nights.count, leftPad: leftPad, plotW: plotW)
                let rawY = yPos(d)
                let y = zeroY + (rawY - zeroY) * prog
                let color = d >= 0 ? CadenceStudioPalette.mintCalm : CadenceStudioPalette.tangerine
                let alpha: Double = {
                    if let s = scrubbedNightID { return s == item.id ? 1.0 : 0.26 }
                    return item.id == activeNightID ? 1.0 : 0.6
                }()
                if item.id == scrubbedNightID {
                    g.drawCursor(&ctx, x: x, top: g.topPad - 4, bottom: g.topPad + plotH, color: color)
                }
                let rect = CGRect(x: x - barW * 0.5, y: min(y, zeroY), width: barW, height: max(2, abs(zeroY - y)))
                ctx.fill(Path(roundedRect: rect, cornerRadius: min(barW * 0.5, 4.5)), with: .color(color.opacity(alpha)))
            }

            var netPts: [CGPoint] = []
            for (idx, b) in banks.enumerated() {
                guard let b else { continue }
                netPts.append(CGPoint(x: g.slotX(idx, count: nights.count, leftPad: leftPad, plotW: plotW), y: yPos(b)))
            }
            let netColor = CadenceStudioPalette.electricViolet
            ctx.drawLayer { layer in
                layer.clip(to: Path(CGRect(x: leftPad - 6, y: 0, width: (plotW + 12) * prog, height: sz.height)))
                if netPts.count >= 2 {
                    let segs = SmoothCurveGeometry.segments(through: netPts)
                    var curve = Path()
                    curve.move(to: segs[0].from)
                    for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
                    layer.stroke(curve, with: .color(netColor), style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round))
                }
                let dense = nights.count > 14
                for (idx, b) in banks.enumerated() {
                    guard let b else { continue }
                    let item = nights[idx]
                    let focused = item.id == (scrubbedNightID ?? activeNightID)
                    guard focused || !dense else { continue }
                    let p = CGPoint(x: g.slotX(idx, count: nights.count, leftPad: leftPad, plotW: plotW), y: yPos(b))
                    g.drawDot(&layer, at: p, radius: focused ? 4.6 : 2.6, color: netColor, ringWidth: focused ? 2.0 : 1.2)
                }
            }
        }
    }
}

// MARK: Efficiency — Sleep vs Awake Proportional Bars

private struct SleepEfficiencyBarsCanvas: View, Animatable {
    let nights: [SleepNightSummary]
    let activeNightID: String
    let scrubbedNightID: String?
    let leftPad: CGFloat
    let rightPad: CGFloat
    let dark: Bool
    var revealProgress: CGFloat = 1.0

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    var body: some View {
        Canvas { ctx, sz in
            let g = SleepDetailChartGeometry.self
            let plotW = max(1, sz.width - leftPad - rightPad)
            let plotH = max(1, sz.height - g.topPad - g.bottomPad)
            let baseY = g.topPad + plotH
            let prog = min(1.0, max(0.0, revealProgress))
            let seVals = nights.compactMap { $0.scoreBreakdown?.sleepEfficiency }
            let lo = min(70.0, floor(((seVals.min() ?? 0.8) * 100.0 - 5.0) / 5.0) * 5.0)
            let hi = 100.0
            func yPos(_ v: Double) -> CGFloat { g.topPad + (1.0 - CGFloat((min(hi, max(lo, v)) - lo) / (hi - lo))) * plotH }

            g.drawGridLine(&ctx, y: yPos(hi), leftPad: leftPad, plotW: plotW, label: "100%", dark: dark)
            g.drawGridLine(&ctx, y: yPos(lo), leftPad: leftPad, plotW: plotW, label: "\(Int(lo))%", dark: dark, solid: true)

            let slot = g.slotWidth(count: nights.count, plotW: plotW)
            let barW = max(3, min(16, slot * 0.56))
            for (idx, item) in nights.enumerated() {
                guard let se = item.scoreBreakdown?.sleepEfficiency else { continue }
                let x = g.slotX(idx, count: nights.count, leftPad: leftPad, plotW: plotW)
                let rawTopY = yPos(hi)
                let topY = baseY - (baseY - rawTopY) * prog
                let rawSeY = yPos(se * 100.0)
                let seY = baseY - (baseY - rawSeY) * prog
                let alpha: Double = {
                    if let s = scrubbedNightID { return s == item.id ? 1.0 : 0.28 }
                    return item.id == activeNightID ? 1.0 : 0.62
                }()
                if item.id == scrubbedNightID {
                    g.drawCursor(&ctx, x: x, top: g.topPad - 4, bottom: baseY, color: CadenceStudioPalette.skyBalance)
                }
                let fullRect = CGRect(x: x - barW * 0.5, y: topY, width: barW, height: max(2, baseY - topY))
                let clip = Path(roundedRect: fullRect, cornerRadius: min(barW * 0.5, 5))
                ctx.drawLayer { layer in
                    layer.clip(to: clip)
                    layer.fill(
                        Path(CGRect(x: fullRect.minX, y: topY, width: barW, height: max(0, seY - topY))),
                        with: .color(CadenceStudioPalette.tangerine.opacity(alpha * 0.85))
                    )
                    layer.fill(
                        Path(CGRect(x: fullRect.minX, y: seY + 1, width: barW, height: max(0, baseY - seY - 1))),
                        with: .color(CadenceStudioPalette.skyBalance.opacity(alpha))
                    )
                }
            }

            let refY = yPos(90)
            var ref = Path()
            ref.move(to: CGPoint(x: leftPad, y: refY))
            ref.addLine(to: CGPoint(x: leftPad + plotW, y: refY))
            ctx.stroke(ref, with: .color(CadenceStudioPalette.ink.opacity(dark ? 0.55 : 0.42)), style: StrokeStyle(lineWidth: 1.1, dash: [4, 3]))
            ctx.draw(
                Text("90%")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(CadenceStudioPalette.ink.opacity(0.7)),
                at: CGPoint(x: leftPad + plotW + 6, y: refY),
                anchor: .leading
            )
        }
    }
}

// MARK: Heart Rate — Daytime → Sleep → Lowest Range Capsules + Smooth Curves

private struct SleepHeartRateRangeCanvas: View, Animatable {
    let nights: [SleepNightSummary]
    let activeNightID: String
    let scrubbedNightID: String?
    let leftPad: CGFloat
    let rightPad: CGFloat
    let dark: Bool
    var revealProgress: CGFloat = 1.0

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    var body: some View {
        Canvas { ctx, sz in
            let g = SleepDetailChartGeometry.self
            let plotW = max(1, sz.width - leftPad - rightPad)
            let plotH = max(1, sz.height - g.topPad - g.bottomPad)
            let prog = min(1.0, max(0.0, revealProgress))
            let all = nights.flatMap { n -> [Double] in
                guard let bd = n.scoreBreakdown else { return [] }
                return [bd.daytimeHeartRateBPM, bd.sleepingHeartRateBPM, bd.lowestHeartRateBPM].compactMap { $0 }
            }
            let lo = floor(((all.min() ?? 45) - 4) / 5.0) * 5.0
            let hi = max(lo + 20, ceil(((all.max() ?? 75) + 4) / 5.0) * 5.0)
            func yPos(_ v: Double) -> CGFloat { g.topPad + (1.0 - CGFloat((v - lo) / (hi - lo))) * plotH }

            let mid = ((lo + hi) / 2.0).rounded()
            for v in [lo, mid, hi] {
                g.drawGridLine(&ctx, y: yPos(v), leftPad: leftPad, plotW: plotW, label: "\(Int(v))", dark: dark, solid: v == lo)
            }

            let slot = g.slotWidth(count: nights.count, plotW: plotW)
            let capW = max(4, min(12, slot * 0.42))
            let dense = nights.count > 14
            var sleepPts: [CGPoint] = []
            var dayPts: [CGPoint] = []

            for (idx, item) in nights.enumerated() {
                guard let bd = item.scoreBreakdown else { continue }
                let vals = [bd.daytimeHeartRateBPM, bd.sleepingHeartRateBPM, bd.lowestHeartRateBPM].compactMap { $0 }
                guard let top = vals.max(), let bottom = vals.min() else { continue }
                let x = g.slotX(idx, count: nights.count, leftPad: leftPad, plotW: plotW)
                let focused = item.id == (scrubbedNightID ?? activeNightID)
                let dim = scrubbedNightID != nil && !focused
                if item.id == scrubbedNightID {
                    g.drawCursor(&ctx, x: x, top: g.topPad - 4, bottom: g.topPad + plotH, color: CadenceStudioPalette.electricViolet)
                }
                let midY = (yPos(top) + yPos(bottom)) * 0.5
                let halfSpan = (yPos(bottom) - yPos(top)) * 0.5 * prog
                let rect = CGRect(x: x - capW * 0.5, y: midY - halfSpan - capW * 0.5, width: capW, height: max(capW, halfSpan * 2 + capW))
                ctx.fill(
                    Path(roundedRect: rect, cornerRadius: capW * 0.5),
                    with: .color(CadenceStudioPalette.electricViolet.opacity(dim ? 0.06 : (dark ? 0.20 : 0.13)))
                )
                if let s = bd.sleepingHeartRateBPM {
                    sleepPts.append(CGPoint(x: x, y: yPos(s)))
                }
                if let d = bd.daytimeHeartRateBPM {
                    dayPts.append(CGPoint(x: x, y: yPos(d)))
                }
            }

            ctx.drawLayer { layer in
                layer.clip(to: Path(CGRect(x: leftPad - 6, y: 0, width: (plotW + 12) * prog, height: sz.height)))
                if dayPts.count >= 2 && dayPts.count == sleepPts.count {
                    let dSegs = SmoothCurveGeometry.segments(through: dayPts)
                    var dLine = Path()
                    dLine.move(to: dSegs[0].from)
                    for s in dSegs { dLine.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
                    layer.stroke(dLine, with: .color(CadenceStudioPalette.tangerine.opacity(0.52)), style: StrokeStyle(lineWidth: 1.3, dash: [3.5, 3]))
                }
                if sleepPts.count >= 2 {
                    let sSegs = SmoothCurveGeometry.segments(through: sleepPts)
                    var sLine = Path()
                    sLine.move(to: sSegs[0].from)
                    for s in sSegs { sLine.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
                    layer.stroke(sLine, with: .color(CadenceStudioPalette.electricViolet.opacity(0.88)), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
                }
                for (idx, item) in nights.enumerated() {
                    guard let bd = item.scoreBreakdown else { continue }
                    let x = g.slotX(idx, count: nights.count, leftPad: leftPad, plotW: plotW)
                    let focused = item.id == (scrubbedNightID ?? activeNightID)
                    let dim = scrubbedNightID != nil && !focused
                    let r: CGFloat = focused ? 4.2 : (dense ? 2.0 : 2.8)
                    let ring: CGFloat = focused ? 1.8 : 1.0
                    let alpha = dim ? 0.38 : 1.0
                    if let d = bd.daytimeHeartRateBPM {
                        g.drawDot(&layer, at: CGPoint(x: x, y: yPos(d)), radius: r, color: CadenceStudioPalette.tangerine.opacity(alpha), ringWidth: ring)
                    }
                    if let s = bd.sleepingHeartRateBPM {
                        g.drawDot(&layer, at: CGPoint(x: x, y: yPos(s)), radius: r, color: CadenceStudioPalette.electricViolet.opacity(alpha), ringWidth: ring)
                    }
                    if let l = bd.lowestHeartRateBPM {
                        g.drawDot(&layer, at: CGPoint(x: x, y: yPos(l)), radius: r, color: CadenceStudioPalette.mintCalm.opacity(alpha), ringWidth: ring)
                    }
                }
            }
        }
    }
}

/// Heart-rate nadir timing gauge: 0–100% of the sleep window with the 35–65% recovery sweet spot.
private struct SleepNadirTimingBar: View {
    let nadirRatio: Double
    let lowestBPM: Double?
    let sleepStart: Date
    let sleepEnd: Date
    let dark: Bool
    var revealProgress: CGFloat = 1.0

    var body: some View {
        let r = min(1.0, max(0.0, nadirRatio))
        let animR = CGFloat(r) * min(1.0, max(0.0, revealProgress))
        let inZone = r >= 0.35 && r <= 0.65
        let tint = inZone ? CadenceStudioPalette.mintCalm : CadenceStudioPalette.tangerine
        let nadirDate = sleepStart.addingTimeInterval(sleepEnd.timeIntervalSince(sleepStart) * r)

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("最低心率时间")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                Spacer()
                Text(inZone ? "理想区间" : (r < 0.35 ? "偏早" : "偏晚"))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(tint.opacity(dark ? 0.18 : 0.11), in: Capsule())
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(StudioDateFormatters.hourMinute.string(from: nadirDate))
                    .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(CadenceStudioPalette.ink)
                Text("睡眠进程 \(Int((r * 100).rounded()))%")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                if let lowestBPM {
                    Spacer()
                    Text("\(Int(lowestBPM.rounded())) bpm")
                        .font(.subheadline.monospacedDigit().weight(.bold))
                        .foregroundStyle(CadenceStudioPalette.mintCalm)
                }
            }

            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(CadenceStudioPalette.canvas)
                        .frame(height: 10)
                    Capsule()
                        .fill(CadenceStudioPalette.mintCalm.opacity(dark ? 0.38 : 0.28))
                        .frame(width: w * 0.30, height: 10)
                        .offset(x: w * 0.35)
                    Circle()
                        .fill(tint)
                        .frame(width: 16, height: 16)
                        .overlay { Circle().strokeBorder(CadenceStudioPalette.stageWell, lineWidth: 2.5) }
                        .offset(x: min(w - 16, max(0, w * animR - 8)))
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 18)

            HStack {
                Text(StudioDateFormatters.hourMinute.string(from: sleepStart))
                Spacer()
                Text("35% – 65%")
                    .foregroundStyle(CadenceStudioPalette.mintCalm)
                Spacer()
                Text(StudioDateFormatters.hourMinute.string(from: sleepEnd))
            }
            .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(CadenceStudioPalette.secondaryInk)
        }
        .padding(16)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
    }
}

// MARK: HRV — Personal Baseline Corridor + Gradient Area Fill

private struct SleepHRVCorridorCanvas: View, Animatable {
    let nights: [SleepNightSummary]
    let activeNightID: String
    let scrubbedNightID: String?
    let bandLow: Double
    let bandHigh: Double
    let leftPad: CGFloat
    let rightPad: CGFloat
    let dark: Bool
    var revealProgress: CGFloat = 1.0

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    var body: some View {
        Canvas { ctx, sz in
            let g = SleepDetailChartGeometry.self
            let plotW = max(1, sz.width - leftPad - rightPad)
            let plotH = max(1, sz.height - g.topPad - g.bottomPad)
            let baseY = g.topPad + plotH
            let prog = min(1.0, max(0.0, revealProgress))
            let vals = nights.compactMap { $0.readiness?.nocturnalHRVMilliseconds }.filter { $0 > 0 }
            let rawLo = min(vals.min() ?? bandLow, bandLow)
            let rawHi = max(vals.max() ?? bandHigh, bandHigh)
            let pad = max(4.0, (rawHi - rawLo) * 0.18)
            let lo = max(0, floor((rawLo - pad) / 5.0) * 5.0)
            let hi = ceil((rawHi + pad) / 5.0) * 5.0
            func yPos(_ v: Double) -> CGFloat { g.topPad + (1.0 - CGFloat((v - lo) / max(1, hi - lo))) * plotH }

            let band = CGRect(x: leftPad, y: yPos(bandHigh), width: plotW, height: yPos(bandLow) - yPos(bandHigh))
            ctx.fill(Path(roundedRect: band, cornerRadius: 6), with: .color(CadenceStudioPalette.mintCalm.opacity((dark ? 0.14 : 0.10) * Double(prog))))

            g.drawGridLine(&ctx, y: yPos(hi), leftPad: leftPad, plotW: plotW, label: "\(Int(hi))", dark: dark)
            g.drawGridLine(&ctx, y: yPos(bandHigh), leftPad: leftPad, plotW: plotW, label: "\(Int(bandHigh.rounded()))", dark: dark)
            g.drawGridLine(&ctx, y: yPos(bandLow), leftPad: leftPad, plotW: plotW, label: "\(Int(bandLow.rounded()))", dark: dark)
            g.drawGridLine(&ctx, y: yPos(lo), leftPad: leftPad, plotW: plotW, label: nil, dark: dark, solid: true)

            var meta: [(SleepNightSummary, Double, CGPoint)] = []
            for (idx, item) in nights.enumerated() {
                guard let v = item.readiness?.nocturnalHRVMilliseconds, v > 0 else { continue }
                meta.append((item, v, CGPoint(x: g.slotX(idx, count: nights.count, leftPad: leftPad, plotW: plotW), y: yPos(v))))
            }
            let lineColor = CadenceStudioPalette.mintCalm
            ctx.drawLayer { layer in
                layer.clip(to: Path(CGRect(x: leftPad - 6, y: 0, width: (plotW + 12) * prog, height: sz.height)))
                if meta.count >= 2 {
                    let segs = SmoothCurveGeometry.segments(through: meta.map(\.2))
                    let area = SmoothCurveGeometry.areaPath(segments: segs, baselineY: baseY)
                    layer.fill(
                        area,
                        with: .linearGradient(
                            Gradient(colors: [lineColor.opacity(dark ? 0.24 : 0.15), .clear]),
                            startPoint: CGPoint(x: leftPad, y: g.topPad),
                            endPoint: CGPoint(x: leftPad, y: baseY)
                        )
                    )
                    var curve = Path()
                    curve.move(to: segs[0].from)
                    for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
                    layer.stroke(curve, with: .color(lineColor.opacity(0.92)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                }
                let dense = nights.count > 14
                for (item, v, p) in meta {
                    let focused = item.id == (scrubbedNightID ?? activeNightID)
                    let color = v < bandLow ? CadenceStudioPalette.tangerine : lineColor
                    if item.id == scrubbedNightID {
                        g.drawCursor(&layer, x: p.x, top: g.topPad - 4, bottom: baseY, color: color)
                    }
                    let dim = scrubbedNightID != nil && !focused
                    g.drawDot(&layer, at: p, radius: focused ? 5.0 : (dense ? 2.2 : 3.2), color: color.opacity(dim ? 0.45 : 1.0), ringWidth: focused ? 2.0 : 1.2)
                }
            }
        }
    }
}

// MARK: Regularity — Bedtime-to-Wake Floating Schedule Bars + Smooth Sleep-Midpoint Curve

private struct SleepRegularityScheduleCanvas: View, Animatable {
    let nights: [SleepNightSummary]
    let activeNightID: String
    let scrubbedNightID: String?
    var midpointAccent: Color = CadenceStudioPalette.tangerine
    let leftPad: CGFloat
    let rightPad: CGFloat
    let dark: Bool
    var revealProgress: CGFloat = 1.0

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    static func offsetHours(_ date: Date) -> Double {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        let h = Double(comps.hour ?? 0) + Double(comps.minute ?? 0) / 60.0
        return (h - 18.0 + 24.0).truncatingRemainder(dividingBy: 24.0)
    }

    static func window(for item: SleepNightSummary) -> (start: Double, end: Double) {
        let s = offsetHours(item.sleepStart)
        let dur = max(0, item.sleepEnd.timeIntervalSince(item.sleepStart)) / 3600.0
        return (s, s + dur)
    }

    static func medianOffsets(for nights: [SleepNightSummary]) -> (start: Double, end: Double) {
        guard !nights.isEmpty else { return (6, 14) }
        let wins = nights.map(window)
        let starts = wins.map(\.start).sorted()
        let ends = wins.map(\.end).sorted()
        return (starts[starts.count / 2], ends[ends.count / 2])
    }

    static func formatOffsetClock(_ offset: Double) -> String {
        let total = Int(((offset + 18.0) * 60.0).rounded())
        let wrapped = ((total % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", wrapped / 60, wrapped % 60)
    }

    var body: some View {
        Canvas { ctx, sz in
            let g = SleepDetailChartGeometry.self
            let plotW = max(1, sz.width - leftPad - rightPad)
            let plotH = max(1, sz.height - g.topPad - g.bottomPad)
            let prog = min(1.0, max(0.0, revealProgress))
            let wins = nights.map(Self.window)
            let lo = floor((wins.map(\.start).min() ?? 5) - 0.5)
            let hi = max(lo + 6, ceil((wins.map(\.end).max() ?? 14) + 0.5))
            func yPos(_ off: Double) -> CGFloat { g.topPad + CGFloat((off - lo) / (hi - lo)) * plotH }

            let tickStep = (hi - lo) > 10 ? 4.0 : 2.0
            var t = ceil(lo / tickStep) * tickStep
            while t <= hi {
                g.drawGridLine(&ctx, y: yPos(t), leftPad: leftPad, plotW: plotW, label: Self.formatOffsetClock(t), dark: dark)
                t += tickStep
            }

            let med = Self.medianOffsets(for: nights)
            for m in [med.start, med.end] {
                var p = Path()
                p.move(to: CGPoint(x: leftPad, y: yPos(m)))
                p.addLine(to: CGPoint(x: leftPad + plotW, y: yPos(m)))
                ctx.stroke(p, with: .color(CadenceStudioPalette.mintCalm.opacity(0.85)), style: StrokeStyle(lineWidth: 1.1, dash: [4, 3]))
            }

            let slot = g.slotWidth(count: nights.count, plotW: plotW)
            let barW = max(3.5, min(14, slot * 0.50))
            let barColor = CadenceStudioPalette.violetAdaptive
            var midPts: [(id: String, pt: CGPoint)] = []

            for (idx, item) in nights.enumerated() {
                let w = wins[idx]
                let x = g.slotX(idx, count: nights.count, leftPad: leftPad, plotW: plotW)
                let top = yPos(w.start)
                let bot = yPos(w.end)
                let midY = (top + bot) * 0.5
                let halfH = (bot - top) * 0.5 * prog
                let alpha: Double = {
                    if let s = scrubbedNightID { return s == item.id ? 0.90 : 0.24 }
                    return item.id == activeNightID ? 0.86 : 0.48
                }()
                if item.id == scrubbedNightID {
                    g.drawCursor(&ctx, x: x, top: g.topPad - 4, bottom: g.topPad + plotH, color: midpointAccent)
                }
                let rect = CGRect(x: x - barW * 0.5, y: midY - halfH, width: barW, height: max(barW, halfH * 2))
                ctx.fill(Path(roundedRect: rect, cornerRadius: barW * 0.5), with: .color(barColor.opacity(alpha)))
                midPts.append((item.id, CGPoint(x: x, y: midY)))
            }

            // Smooth sleep-midpoint trajectory + beacon (matches outer `作息稳定` tile 1:1)
            ctx.drawLayer { layer in
                layer.clip(to: Path(CGRect(x: leftPad - 6, y: 0, width: (plotW + 12) * prog, height: sz.height)))
                if midPts.count >= 2 {
                    let segs = SmoothCurveGeometry.segments(through: midPts.map(\.pt))
                    var curve = Path()
                    curve.move(to: segs[0].from)
                    for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
                    layer.stroke(curve, with: .color(midpointAccent.opacity(0.95)), style: StrokeStyle(lineWidth: 2.1, lineCap: .round))
                }
                let focusID = scrubbedNightID ?? activeNightID
                for row in midPts {
                    let focused = row.id == focusID
                    if focused {
                        layer.fill(Path(ellipseIn: CGRect(x: row.pt.x - 8, y: row.pt.y - 8, width: 16, height: 16)), with: .color(midpointAccent.opacity(0.24)))
                    }
                    g.drawDot(&layer, at: row.pt, radius: focused ? 4.6 : 2.6, color: midpointAccent, ringWidth: focused ? 2.0 : 1.2)
                }
            }
        }
    }
}

// MARK: Wrist Temperature — Zero Baseline Deviation Corridor + Stems + Smooth Curve

private struct SleepWristTempCorridorCanvas: View, Animatable {
    let nights: [SleepNightSummary]
    let activeNightID: String
    let scrubbedNightID: String?
    let leftPad: CGFloat
    let rightPad: CGFloat
    let dark: Bool
    var revealProgress: CGFloat = 1.0

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    var body: some View {
        Canvas { ctx, sz in
            let g = SleepDetailChartGeometry.self
            let plotW = max(1, sz.width - leftPad - rightPad)
            let plotH = max(1, sz.height - g.topPad - g.bottomPad)
            let prog = min(1.0, max(0.0, revealProgress))
            let vals = nights.compactMap { $0.readiness?.wristTempDeltaCelsius }
            let span = max(0.8, ceil(((vals.map { abs($0) }.max() ?? 0) + 0.15) * 5.0) / 5.0)
            func yPos(_ v: Double) -> CGFloat {
                let norm = (min(span, max(-span, v)) + span) / (2 * span)
                return g.topPad + (1.0 - CGFloat(norm)) * plotH
            }
            let zeroY = yPos(0)

            let band = CGRect(x: leftPad, y: yPos(0.45), width: plotW, height: yPos(-0.45) - yPos(0.45))
            ctx.fill(Path(roundedRect: band, cornerRadius: 6), with: .color(CadenceStudioPalette.skyBalance.opacity((dark ? 0.14 : 0.10) * Double(prog))))

            g.drawGridLine(&ctx, y: yPos(span), leftPad: leftPad, plotW: plotW, label: String(format: "+%.1f°", span), dark: dark)
            g.drawGridLine(&ctx, y: yPos(-span), leftPad: leftPad, plotW: plotW, label: String(format: "-%.1f°", span), dark: dark)
            var zero = Path()
            zero.move(to: CGPoint(x: leftPad, y: zeroY))
            zero.addLine(to: CGPoint(x: leftPad + plotW, y: zeroY))
            ctx.stroke(zero, with: .color(CadenceStudioPalette.ink.opacity(dark ? 0.38 : 0.28)), lineWidth: 1)
            ctx.draw(
                Text("0°")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(CadenceStudioPalette.secondaryInk),
                at: CGPoint(x: leftPad + plotW + 6, y: zeroY),
                anchor: .leading
            )

            let dense = nights.count > 14
            var pts: [CGPoint] = []
            for (idx, item) in nights.enumerated() {
                guard let d = item.readiness?.wristTempDeltaCelsius else { continue }
                let x = g.slotX(idx, count: nights.count, leftPad: leftPad, plotW: plotW)
                let rawY = yPos(d)
                let animY = zeroY + (rawY - zeroY) * prog
                let p = CGPoint(x: x, y: animY)
                pts.append(CGPoint(x: x, y: rawY))
                let focused = item.id == (scrubbedNightID ?? activeNightID)
                let dim = scrubbedNightID != nil && !focused
                let color = abs(d) <= 0.45 ? CadenceStudioPalette.skyBalance : CadenceStudioPalette.coralOverload
                if item.id == scrubbedNightID {
                    g.drawCursor(&ctx, x: x, top: g.topPad - 4, bottom: g.topPad + plotH, color: color)
                }
                var stem = Path()
                stem.move(to: CGPoint(x: x, y: zeroY))
                stem.addLine(to: p)
                ctx.stroke(stem, with: .color(color.opacity(dim ? 0.22 : 0.58)), style: StrokeStyle(lineWidth: dense ? 1.4 : 2.1, lineCap: .round))
                g.drawDot(&ctx, at: p, radius: focused ? 5.0 : (dense ? 2.4 : 3.4), color: color.opacity(dim ? 0.45 : 1.0), ringWidth: focused ? 2.0 : 1.2)
            }

            if pts.count >= 2 {
                ctx.drawLayer { layer in
                    layer.clip(to: Path(CGRect(x: leftPad - 6, y: 0, width: (plotW + 12) * prog, height: sz.height)))
                    let segs = SmoothCurveGeometry.segments(through: pts)
                    var curve = Path()
                    curve.move(to: segs[0].from)
                    for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
                    layer.stroke(curve, with: .color(CadenceStudioPalette.skyBalance.opacity(0.46)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                }
            }
        }
    }
}

private struct SleepSpO2CorridorCanvas: View, Animatable {
    let nights: [SleepNightSummary]
    let activeNightID: String
    let scrubbedNightID: String?
    let leftPad: CGFloat
    let rightPad: CGFloat
    let dark: Bool
    var revealProgress: CGFloat = 1.0

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    var body: some View {
        Canvas { ctx, sz in
            let g = SleepDetailChartGeometry.self
            let plotW = max(1, sz.width - leftPad - rightPad)
            let plotH = max(1, sz.height - g.topPad - g.bottomPad)
            let prog = min(1.0, max(0.0, revealProgress))
            let vals = nights.compactMap { $0.spo2MedianPercent ?? $0.readiness?.spo2MedianPercent }
            let lo = min(91.0, floor((vals.min() ?? 95.0) - 2.0))
            let hi = 100.0
            let span = max(4.0, hi - lo)
            func yPos(_ v: Double) -> CGFloat {
                let norm = (min(hi, max(lo, v)) - lo) / span
                return g.topPad + (1.0 - CGFloat(norm)) * plotH
            }

            // 95–100% normal corridor band
            let bandTop = yPos(100.0)
            let bandBot = yPos(95.0)
            let band = CGRect(x: leftPad, y: bandTop, width: plotW, height: max(4, bandBot - bandTop))
            ctx.fill(Path(roundedRect: band, cornerRadius: 6), with: .color(CadenceStudioPalette.skyBalance.opacity((dark ? 0.14 : 0.10) * Double(prog))))

            g.drawGridLine(&ctx, y: yPos(100), leftPad: leftPad, plotW: plotW, label: "100%", dark: dark)
            g.drawGridLine(&ctx, y: yPos(95), leftPad: leftPad, plotW: plotW, label: "95%", dark: dark)
            g.drawGridLine(&ctx, y: yPos(lo), leftPad: leftPad, plotW: plotW, label: "\(Int(lo))%", dark: dark)

            let dense = nights.count > 14
            var pts: [CGPoint] = []
            for (idx, item) in nights.enumerated() {
                guard let med = item.spo2MedianPercent ?? item.readiness?.spo2MedianPercent else { continue }
                let x = g.slotX(idx, count: nights.count, leftPad: leftPad, plotW: plotW)
                let yMed = yPos(med)
                pts.append(CGPoint(x: x, y: yMed))
                let focused = item.id == (scrubbedNightID ?? activeNightID)
                let dim = scrubbedNightID != nil && !focused
                let color = med >= 95.0 ? CadenceStudioPalette.skyBalance : CadenceStudioPalette.coralOverload
                if item.id == scrubbedNightID {
                    g.drawCursor(&ctx, x: x, top: g.topPad - 4, bottom: g.topPad + plotH, color: color)
                }
                if let minO2 = item.spo2MinPercent ?? item.readiness?.spo2MinPercent, minO2 < med {
                    let yMin = yPos(minO2)
                    var stem = Path()
                    stem.move(to: CGPoint(x: x, y: yMed))
                    stem.addLine(to: CGPoint(x: x, y: yMin))
                    ctx.stroke(stem, with: .color(color.opacity(dim ? 0.20 : 0.45)), style: StrokeStyle(lineWidth: dense ? 1.5 : 2.2, lineCap: .round))
                }
                g.drawDot(&ctx, at: CGPoint(x: x, y: yMed), radius: focused ? 5.0 : (dense ? 2.4 : 3.4), color: color.opacity(dim ? 0.45 : 1.0), ringWidth: focused ? 2.0 : 1.2)
            }

            if pts.count >= 2 {
                ctx.drawLayer { layer in
                    layer.clip(to: Path(CGRect(x: leftPad - 6, y: 0, width: (plotW + 12) * prog, height: sz.height)))
                    let segs = SmoothCurveGeometry.segments(through: pts)
                    var curve = Path()
                    curve.move(to: segs[0].from)
                    for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
                    layer.stroke(curve, with: .color(CadenceStudioPalette.skyBalance.opacity(0.65)), style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                }
            }
        }
    }
}

private struct SleepRespRateCorridorCanvas: View, Animatable {
    let nights: [SleepNightSummary]
    let activeNightID: String
    let scrubbedNightID: String?
    let leftPad: CGFloat
    let rightPad: CGFloat
    let dark: Bool
    var revealProgress: CGFloat = 1.0

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    var body: some View {
        Canvas { ctx, sz in
            let g = SleepDetailChartGeometry.self
            let plotW = max(1, sz.width - leftPad - rightPad)
            let plotH = max(1, sz.height - g.topPad - g.bottomPad)
            let prog = min(1.0, max(0.0, revealProgress))
            let vals = nights.compactMap { $0.readiness?.respiratoryRateBrpm }
            let lo = min(10.0, floor((vals.min() ?? 14.0) - 2.0))
            let hi = max(22.0, ceil((vals.max() ?? 17.0) + 2.0))
            let span = max(6.0, hi - lo)
            func yPos(_ v: Double) -> CGFloat {
                let norm = (min(hi, max(lo, v)) - lo) / span
                return g.topPad + (1.0 - CGFloat(norm)) * plotH
            }

            let band = CGRect(x: leftPad, y: yPos(19.0), width: plotW, height: max(4, yPos(12.0) - yPos(19.0)))
            ctx.fill(Path(roundedRect: band, cornerRadius: 6), with: .color(CadenceStudioPalette.violetAdaptive.opacity((dark ? 0.14 : 0.10) * Double(prog))))

            g.drawGridLine(&ctx, y: yPos(hi), leftPad: leftPad, plotW: plotW, label: "\(Int(hi))", dark: dark)
            g.drawGridLine(&ctx, y: yPos(15.5), leftPad: leftPad, plotW: plotW, label: "16", dark: dark)
            g.drawGridLine(&ctx, y: yPos(lo), leftPad: leftPad, plotW: plotW, label: "\(Int(lo))", dark: dark)

            let dense = nights.count > 14
            var pts: [CGPoint] = []
            for (idx, item) in nights.enumerated() {
                guard let r = item.readiness?.respiratoryRateBrpm else { continue }
                let x = g.slotX(idx, count: nights.count, leftPad: leftPad, plotW: plotW)
                let p = CGPoint(x: x, y: yPos(r))
                pts.append(p)
                let focused = item.id == (scrubbedNightID ?? activeNightID)
                let dim = scrubbedNightID != nil && !focused
                let normal = r >= 11.5 && r <= 20.0
                let color = normal ? CadenceStudioPalette.violetAdaptive : CadenceStudioPalette.tangerine
                if item.id == scrubbedNightID {
                    g.drawCursor(&ctx, x: x, top: g.topPad - 4, bottom: g.topPad + plotH, color: color)
                }
                g.drawDot(&ctx, at: p, radius: focused ? 5.0 : (dense ? 2.4 : 3.4), color: color.opacity(dim ? 0.45 : 1.0), ringWidth: focused ? 2.0 : 1.2)
            }

            if pts.count >= 2 {
                ctx.drawLayer { layer in
                    layer.clip(to: Path(CGRect(x: leftPad - 6, y: 0, width: (plotW + 12) * prog, height: sz.height)))
                    let segs = SmoothCurveGeometry.segments(through: pts)
                    var curve = Path()
                    curve.move(to: segs[0].from)
                    for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
                    layer.stroke(curve, with: .color(CadenceStudioPalette.violetAdaptive.opacity(0.65)), style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                }
            }
        }
    }
}

private struct SleepBedtimeArcDetailCanvas: View, Animatable {
    let recommendation: SleepBedtimeRecommendation
    let accent: Color
    let dark: Bool
    var revealProgress: CGFloat = 1.0

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    var body: some View {
        Canvas { ctx, sz in
            let radius = min(sz.width * 0.36, sz.height * 0.72)
            let center = CGPoint(x: sz.width * 0.5, y: sz.height * 0.80)
            let startDeg = 188.0
            let sweepDeg = 164.0
            let prog = min(1.0, max(0.0, Double(revealProgress)))

            var track = Path()
            track.addArc(center: center, radius: radius, startAngle: .degrees(startDeg), endAngle: .degrees(startDeg + sweepDeg), clockwise: false)
            ctx.stroke(track, with: .color(CadenceStudioPalette.ink.opacity(dark ? 0.11 : 0.08)), style: StrokeStyle(lineWidth: 9.0, lineCap: .round))

            // Hour labels around arc: 21:00, 22:30, 00:00, 01:30
            let labels = ["21:00", "22:30", "00:00", "01:30"]
            for (i, label) in labels.enumerated() {
                let frac = Double(i) / Double(labels.count - 1)
                let deg = startDeg + sweepDeg * frac
                let rad = deg * .pi / 180.0
                let labelPt = CGPoint(x: center.x + CGFloat(cos(rad)) * (radius + 20), y: center.y + CGFloat(sin(rad)) * (radius + 18))
                ctx.draw(
                    Text(label)
                        .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.75)),
                    at: labelPt,
                    anchor: .center
                )
            }

            func eveningNorm(_ date: Date) -> Double {
                let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
                let mins = Double((comps.hour ?? 23) * 60 + (comps.minute ?? 0))
                let shifted = mins < 12 * 60 ? mins + 24 * 60 : mins
                return min(0.96, max(0.04, (shifted - 1260.0) / 270.0)) // 21:00 (1260) .. 01:30 (1530)
            }

            let lo = eveningNorm(recommendation.windowStart)
            let hi = eveningNorm(recommendation.windowEnd)
            let mid = eveningNorm(recommendation.idealBedtime)
            let curHi = lo + (hi - lo) * prog

            var winArc = Path()
            winArc.addArc(
                center: center,
                radius: radius,
                startAngle: .degrees(startDeg + sweepDeg * lo),
                endAngle: .degrees(startDeg + sweepDeg * curHi),
                clockwise: false
            )
            ctx.stroke(winArc, with: .color(accent.opacity(dark ? 0.26 : 0.18)), style: StrokeStyle(lineWidth: 18.0, lineCap: .round))
            ctx.stroke(
                winArc,
                with: .linearGradient(
                    Gradient(colors: [CadenceStudioPalette.skyBalance, accent]),
                    startPoint: CGPoint(x: center.x - radius, y: center.y),
                    endPoint: CGPoint(x: center.x + radius, y: center.y)
                ),
                style: StrokeStyle(lineWidth: 9.0, lineCap: .round)
            )

            let idealDeg = startDeg + sweepDeg * (lo + (mid - lo) * prog)
            let rad = idealDeg * .pi / 180.0
            let tip = CGPoint(x: center.x + CGFloat(cos(rad)) * radius, y: center.y + CGFloat(sin(rad)) * radius)
            ctx.fill(Path(ellipseIn: CGRect(x: tip.x - 10, y: tip.y - 10, width: 20, height: 20)), with: .color(accent.opacity(dark ? 0.25 : 0.16)))
            ctx.fill(Path(ellipseIn: CGRect(x: tip.x - 5, y: tip.y - 5, width: 10, height: 10)), with: .color(accent))
            ctx.stroke(Path(ellipseIn: CGRect(x: tip.x - 5, y: tip.y - 5, width: 10, height: 10)), with: .color(Color.white), lineWidth: 2.0)

            let targetStr = SleepNightSummary.formatCompactCN(recommendation.recommendedSleepHours * 3600.0)
            ctx.draw(
                Text("目标睡眠 \(targetStr)")
                    .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(CadenceStudioPalette.ink),
                at: CGPoint(x: center.x, y: center.y - 26),
                anchor: .center
            )
            ctx.draw(
                Text("预计 \(StudioDateFormatters.hourMinute.string(from: recommendation.expectedWakeTime)) 醒来")
                    .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                    .foregroundStyle(CadenceStudioPalette.secondaryInk),
                at: CGPoint(x: center.x, y: center.y - 7),
                anchor: .center
            )
        }
    }
}

private struct SleepNightCalibrationSheet: View {
    @Environment(\.dismiss) private var dismiss

    let night: SleepNightSummary
    let initialCalibration: SleepNightCalibration
    let onSave: (SleepNightCalibration) -> Void
    let onReset: () -> Void

    @State private var trimStart: Date
    @State private var trimEnd: Date
    @State private var hasEditedTimes: Bool
    @State private var excludeFromBaseline: Bool
    @State private var ignoredNapIDs: Set<String>

    init(
        night: SleepNightSummary,
        initialCalibration: SleepNightCalibration,
        onSave: @escaping (SleepNightCalibration) -> Void,
        onReset: @escaping () -> Void
    ) {
        self.night = night
        self.initialCalibration = initialCalibration
        self.onSave = onSave
        self.onReset = onReset
        _trimStart = State(initialValue: initialCalibration.trimmedStart ?? night.sleepStart)
        _trimEnd = State(initialValue: initialCalibration.trimmedEnd ?? night.sleepEnd)
        _hasEditedTimes = State(initialValue: initialCalibration.trimmedStart != nil || initialCalibration.trimmedEnd != nil)
        _excludeFromBaseline = State(initialValue: initialCalibration.excludedFromBaseline)
        _ignoredNapIDs = State(initialValue: Set(initialCalibration.ignoredNapIDs))
    }

    private var hasAnyOverride: Bool {
        hasEditedTimes || excludeFromBaseline || !ignoredNapIDs.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("入睡时间", selection: $trimStart, displayedComponents: [.date, .hourAndMinute])
                        .onChange(of: trimStart) { _, next in
                            hasEditedTimes = true
                            if trimEnd.timeIntervalSince(next) < 30 * 60 {
                                trimEnd = next.addingTimeInterval(30 * 60)
                            }
                        }

                    DatePicker("醒来时间", selection: $trimEnd, in: trimStart.addingTimeInterval(30 * 60)..., displayedComponents: [.date, .hourAndMinute])
                        .onChange(of: trimEnd) { _, _ in
                            hasEditedTimes = true
                        }
                } header: {
                    Text("入睡与醒来")
                }

                if !night.naps.isEmpty {
                    Section {
                        ForEach(night.naps) { nap in
                            let isIgnored = ignoredNapIDs.contains(nap.id)
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text("\(StudioDateFormatters.hourMinute.string(from: nap.startDate)) – \(StudioDateFormatters.hourMinute.string(from: nap.endDate))")
                                            .font(.subheadline.monospacedDigit().weight(.semibold))
                                            .strikethrough(isIgnored)
                                            .foregroundStyle(isIgnored ? CadenceStudioPalette.secondaryInk : CadenceStudioPalette.ink)
                                        if nap.isInferred {
                                            Text("推算")
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(CadenceStudioPalette.tangerine)
                                        }
                                    }
                                    Text("\(nap.asleepMinutes) 分钟")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                }
                                Spacer()
                                Button(isIgnored ? "恢复" : "移除") {
                                    if isIgnored {
                                        ignoredNapIDs.remove(nap.id)
                                    } else {
                                        ignoredNapIDs.insert(nap.id)
                                    }
                                }
                                .font(.caption.weight(.bold))
                                .foregroundStyle(isIgnored ? CadenceStudioPalette.mintCalm : CadenceStudioPalette.coralOverload)
                                .buttonStyle(.plain)
                            }
                        }
                    } header: {
                        Text("当日小睡")
                    }
                }

                Section {
                    Toggle("这一晚不计入平时参考", isOn: $excludeFromBaseline)
                } footer: {
                    Text("熬夜、饮酒或身体不适时可排除。")
                }

                if !initialCalibration.isEmpty || hasAnyOverride {
                    Section {
                        Button("恢复原始记录", role: .destructive) {
                            onReset()
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("校准睡眠记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let updated = SleepNightCalibration(
                            nightKey: night.nightKey,
                            trimmedStart: hasEditedTimes ? trimStart : nil,
                            trimmedEnd: hasEditedTimes ? trimEnd : nil,
                            excludedFromBaseline: excludeFromBaseline,
                            ignoredNapIDs: Array(ignoredNapIDs).sorted()
                        )
                        onSave(updated)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - 3. 压力 (Open-Canvas Living Waveform + 3D Companion + Aurora Squeeze Bar + 1:1 Square Chart Tiles)

private enum StressInspectedMetric: String, Identifiable {
    case dailyLoad
    case loadBalance
    case hrvCorridor
    case restingHR
    case circadianRhythm
    case stressRange

    var id: String { rawValue }
}

private enum StressZoneBand: String, CaseIterable, Identifiable {
    case relaxed   // <25
    case daily     // 25..<50
    case elevated  // 50..<75
    case overload  // >=75

    var id: String { rawValue }

    var title: String {
        switch self {
        case .relaxed: "放松"
        case .daily: "日常"
        case .elevated: "偏高"
        case .overload: "高压"
        }
    }

    static func from(score: Int) -> StressZoneBand {
        switch score {
        case ..<25: .relaxed
        case 25..<50: .daily
        case 50..<75: .elevated
        default: .overload
        }
    }
}

private enum StressZonePalette {
    static func color(for zone: StressZoneBand, dark: Bool) -> Color {
        switch zone {
        case .relaxed: CadenceStudioPalette.mintCalm
        case .daily: CadenceStudioPalette.skyBalance
        case .elevated: CadenceStudioPalette.tangerine
        case .overload: CadenceStudioPalette.coralOverload
        }
    }

    static func rgb(for zone: StressZoneBand, dark: Bool) -> (Double, Double, Double) {
        switch zone {
        case .relaxed:
            return dark ? (45.0 / 255.0, 212.0 / 255.0, 154.0 / 255.0) : (24.0 / 255.0, 184.0 / 255.0, 126.0 / 255.0)
        case .daily:
            return dark ? (92.0 / 255.0, 164.0 / 255.0, 255.0 / 255.0) : (47.0 / 255.0, 134.0 / 255.0, 246.0 / 255.0)
        case .elevated:
            return dark ? (251.0 / 255.0, 191.0 / 255.0, 36.0 / 255.0) : (245.0 / 255.0, 158.0 / 255.0, 11.0 / 255.0)
        case .overload:
            return dark ? (248.0 / 255.0, 113.0 / 255.0, 113.0 / 255.0) : (239.0 / 255.0, 68.0 / 255.0, 68.0 / 255.0)
        }
    }

    static func dispersionMidColors(from a: StressZoneBand, to b: StressZoneBand, dark: Bool) -> [Color] {
        switch (a, b) {
        case (.relaxed, .daily):
            return [CadenceStudioPalette.acidLime]
        case (.daily, .elevated):
            return dark
                ? [Color(red: 0.50, green: 0.62, blue: 0.96), Color(red: 0.92, green: 0.72, blue: 0.36)]
                : [Color(red: 0.36, green: 0.50, blue: 0.90), Color(red: 0.88, green: 0.62, blue: 0.24)]
        case (.elevated, .overload):
            return [CadenceStudioPalette.highLoad]
        default:
            return [CadenceStudioPalette.violetAdaptive]
        }
    }
}

private enum StressTrendMetric: String, CaseIterable, Identifiable {
    case average
    case peak
    case hrv
    case restingHR

    var id: String { rawValue }

    var label: String {
        switch self {
        case .average: "日均"
        case .peak: "峰值"
        case .hrv: "HRV"
        case .restingHR: "心率"
        }
    }

    var accent: Color {
        switch self {
        case .average: CadenceStudioPalette.skyBalance
        case .peak: CadenceStudioPalette.highLoad
        case .hrv: CadenceStudioPalette.violetAdaptive
        case .restingHR: CadenceStudioPalette.coralOverload
        }
    }

    func value(for day: StressDaySummary) -> Double? {
        switch self {
        case .average: day.averageScore.map(Double.init)
        case .peak: day.peakScore.map(Double.init)
        case .hrv: day.medianHRV
        case .restingHR: day.medianRestingHR
        }
    }

    func formatTick(_ value: Double) -> String {
        switch self {
        case .average, .peak:
            return "\(Int(value.rounded()))%"
        case .hrv, .restingHR:
            return "\(Int(value.rounded()))"
        }
    }

    func formatReadout(for day: StressDaySummary, value: Double) -> String {
        switch self {
        case .average, .peak:
            let score = Int(value.rounded())
            return "\(score)% · \(StressGrade.from(score: score).label)"
        case .hrv:
            return "\(value.formatted(.number.precision(.fractionLength(1)))) ms"
        case .restingHR:
            return "\(Int(value.rounded())) bpm"
        }
    }
}

private enum StressFocus: Equatable {
    case live
    case curvePoint(Date)
    case breathing
}

private struct StressFocusedReading {
    var score: Int?
    var time: Date?
    var source: String
    var detail: StressScoreResult?
    var curveTime: Date?
    var referenceTime: Date?
    var allDay = false
    var isStale = false
    var isSleeping = false
    var secondaryMeta: String? = nil

    var grade: StressGrade? { score.map { StressGrade.from(score: $0) } }
}

private struct StressWatchStudioTabView: View {
    @Environment(Store.self) private var store
    @Environment(HealthStore.self) private var healthStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let isActive: Bool
    let entranceToken: Int
    let onOpenPermissions: () -> Void

    @State private var selectedDayID: String? = nil
    @State private var highlightedZone: StressZoneBand? = nil
    @State private var isBreathingMode = false
    @State private var focus: StressFocus = .live
    @State private var orbFocusPoint: CGPoint = .zero
    @State private var inspectedMetric: StressInspectedMetric? = nil
    @State private var trendMetric: StressTrendMetric = .average
    @State private var curveAnimToken = 0
    @State private var trendAnimToken = 0
    @State private var heroNumericTrigger = 0
    @State private var dayNumericTrigger = 0
    @State private var numericRollRevealed = true
    @State private var statsMemo = StressPhysiologyStatsMemo()

    private var dark: Bool { colorScheme == .dark }

    private var loadedSnapshot: StressScoreSnapshot? {
        if case let .loaded(snapshot) = healthStore.stressState { return snapshot }
        return nil
    }

    private var allDays: [StressDaySummary] {
        loadedSnapshot?.dailySummaries ?? []
    }

    private var browsableDays: [StressDaySummary] {
        Array(allDays.prefix(14))
    }

    private var selectedDayIndex: Int {
        if let id = selectedDayID, let idx = browsableDays.firstIndex(where: { $0.id == id }) {
            return idx
        }
        return 0
    }

    private var selectedDay: StressDaySummary? {
        guard !browsableDays.isEmpty else { return nil }
        return browsableDays[min(browsableDays.count - 1, max(0, selectedDayIndex))]
    }

    private var isViewingLatestDay: Bool {
        selectedDayIndex == 0
    }

    private var hasOlderDay: Bool {
        selectedDayIndex + 1 < browsableDays.count
    }

    private var hasNewerDay: Bool {
        selectedDayIndex > 0
    }

    private func displayStatusLabel(for result: StressScoreResult, isNowStale: Bool) -> String {
        if result.score != nil {
            if isNowStale { return StressReadingStatus.historical.label }
            if result.pairingQuality == .recentFallback {
                return StressReadingStatus.limitedPairingQuality.label
            }
            return StressReadingStatus.valid.label
        }
        switch result.status {
        case .missingHRVSample: return "暂无可用读数"
        default: return result.status.label
        }
    }

    private func formattedMeasurementTime(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return StudioDateFormatters.hourMinute.string(from: date)
        }
        return StudioDateFormatters.monthDayTime.string(from: date)
    }

    private func compactSourceLabel(for kind: StressTrendPoint.Kind, stale: Bool, sleeping: Bool = false) -> String {
        let base: String
        switch kind {
        case .measured: base = "HRV 实测"
        case .calibrated, .blended: base = "实时校准"
        case .heart: base = "心率估算"
        case .gap: base = kind.rawValue
        }
        if sleeping {
            return "睡眠 · \(base)"
        }
        return stale ? "历史 · \(base)" : base
    }

    static func compactMinutesValue(_ minutes: Int) -> (value: String, unit: String) {
        let m = max(0, minutes)
        if m >= 60 {
            let h = m / 60
            let rem = m % 60
            if rem > 0 { return ("\(h)h \(rem)m", "") }
            return ("\(h)", "h")
        }
        return ("\(m)", "m")
    }

    private func circadianLabel(_ bucket: StressCircadianBucket) -> String {
        switch bucket {
        case .overnight: "夜间"
        case .morning: "上午"
        case .daytime: "午后"
        case .evening: "晚间"
        }
    }

    private func refresh() {
        Task { await healthStore.loadModule(.stress, requestIfNeeded: false, forceRefresh: true) }
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    Color.clear
                        .frame(height: 0)
                        .id("stress.scroll.top")

                    VStack(alignment: .leading, spacing: 18) {
                        Group {
                            switch healthStore.stressState {
                            case .idle, .loading:
                                StudioLoadingStrip(title: "读取中")
                            case .needsAuthorization:
                                StudioHealthAuthorizeCard(module: .stress) {
                                    Task { await healthStore.authorizeAndLoad(.stress) }
                                }
                            case .unsupported:
                                StudioHealthEmptyCard(
                                    title: "不支持 Apple 健康",
                                    showPermissionCheck: false,
                                    onCheckPermission: {}
                                )
                            case let .failed(message):
                                StudioHealthEmptyCard(
                                    title: message,
                                    showPermissionCheck: true,
                                    onCheckPermission: onOpenPermissions,
                                    onRetry: refresh
                                )
                            case let .loaded(snapshot):
                                loadedBody(snapshot)
                            }
                        }

                        StudioHealthFAQSection(
                            title: "常见问题",
                            items: StudioHealthEditorial.stressFAQs,
                            accent: CadenceStudioPalette.mintCalm,
                            resetToken: entranceToken,
                            onToggleHaptic: { store.playHaptic(.selection) }
                        )
                        .equatable()
                        .studioScrollReveal(reduced: reduceMotion)

                        StudioAlgorithmDirectorySection(
                            title: "算法说明",
                            categories: StudioHealthEditorial.stressAlgorithmCategories,
                            linkColor: CadenceStudioPalette.mintCalm,
                            resetToken: entranceToken,
                            onTapHaptic: { store.playHaptic(.selection) }
                        )
                        .equatable()
                        .studioScrollReveal(reduced: reduceMotion)

                        CadenceStressOpenResearchEntry(
                            resetToken: entranceToken,
                            onTapHaptic: { store.playHaptic(.selection) }
                        )
                        .equatable()
                        .studioScrollReveal(reduced: reduceMotion)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 92)
                }
            }
            .refreshable {
                resetToLive()
                await healthStore.loadModule(.stress, requestIfNeeded: false, forceRefresh: true)
                curveAnimToken &+= 1
                trendAnimToken &+= 1
                replayNumericRoll()
            }
            .onChange(of: entranceToken) { _, _ in
                selectedDayID = nil
                highlightedZone = nil
                isBreathingMode = false
                trendMetric = .average
                inspectedMetric = nil
                resetToLive(animated: false)
                curveAnimToken &+= 1
                trendAnimToken &+= 1
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    scrollProxy.scrollTo("stress.scroll.top", anchor: .top)
                }
                replayNumericRoll()
            }
            .onChange(of: isActive) { _, active in
                guard active else { return }
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    scrollProxy.scrollTo("stress.scroll.top", anchor: .top)
                }
            }
            .onAppear {
                replayNumericRoll()
            }
            .sheet(item: $inspectedMetric) { metric in
                if let snapshot = loadedSnapshot {
                    StressMetricDetailSheet(
                        metric: metric,
                        snapshot: snapshot,
                        activeDay: selectedDay,
                        allDays: allDays,
                        onHaptic: { store.playHaptic(.selection) },
                        onSelectDay: { chosen in
                            if browsableDays.contains(where: { $0.id == chosen.id }) {
                                selectDay(chosen)
                            }
                        }
                    )
                    .tint(CadenceStudioPalette.violetAdaptive)
                }
            }
        }
    }

    // MARK: 1. Day Selection Helpers

    private func stepDay(older: Bool) {
        let nextIdx = older ? (selectedDayIndex + 1) : (selectedDayIndex - 1)
        guard browsableDays.indices.contains(nextIdx) else { return }
        selectDay(browsableDays[nextIdx])
    }

    private func selectDay(_ day: StressDaySummary) {
        guard day.id != selectedDay?.id else {
            store.playHaptic(.selection)
            resetToLive()
            curveAnimToken &+= 1
            return
        }
        store.playHaptic(.selection)
        heroNumericTrigger &+= 1
        dayNumericTrigger &+= 1
        CadenceMotion.run(.spring(response: 0.44, dampingFraction: 0.82), reduced: reduceMotion) {
            selectedDayID = day.id
            highlightedZone = nil
            focus = .live
            orbFocusPoint = .zero
            isBreathingMode = false
        }
        curveAnimToken &+= 1
    }

    // MARK: Focus & Reading Resolution

    private func activeCurvePoints(for snapshot: StressScoreSnapshot, day: StressDaySummary?) -> [StressTrendPoint] {
        if isViewingLatestDay {
            let cal = Calendar.current
            let todayStart = day?.dayStart ?? cal.startOfDay(for: snapshot.evaluatedAt)
            let realtimeToday = (snapshot.realtime ?? []).filter { $0.time >= todayStart }
            if !realtimeToday.isEmpty {
                return realtimeToday
            }
            if let intraday = day?.intradayPoints, !intraday.isEmpty {
                return intraday
            }
            return snapshot.realtime ?? []
        }
        return day?.intradayPoints ?? []
    }

    private func resolveReading(snapshot: StressScoreSnapshot?, day: StressDaySummary?, now: Date) -> StressFocusedReading {
        guard let snapshot else {
            return StressFocusedReading(score: nil, time: nil, source: "等待读数")
        }

        let curvePoints = activeCurvePoints(for: snapshot, day: day)

        func measuredResult(near date: Date) -> StressScoreResult? {
            if let hit = day?.measuredResults.first(where: { $0.measuredAt == date }) {
                return hit
            }
            if let exact = snapshot.recentScored.first(where: { $0.measuredAt == date }) {
                return exact
            }
            if snapshot.latest.measuredAt == date, snapshot.latest.score != nil {
                return snapshot.latest
            }
            let pool = (day?.measuredResults ?? []) + snapshot.recentScored
            return pool.first { result in
                guard let m = result.measuredAt else { return false }
                return abs(m.timeIntervalSince(date)) <= 90
            }
        }

        switch focus {
        case let .curvePoint(time):
            if let point = curvePoints.first(where: { $0.time == time }), let score = point.score {
                let stale = isViewingLatestDay && now.timeIntervalSince(point.time) > point.lifetime
                return StressFocusedReading(
                    score: score,
                    time: point.time,
                    source: compactSourceLabel(for: point.kind, stale: false, sleeping: point.isSleeping),
                    detail: point.kind == .measured ? measuredResult(near: point.time) : nil,
                    curveTime: point.time,
                    referenceTime: point.referenceTime,
                    allDay: point.allDay,
                    isStale: stale,
                    isSleeping: point.isSleeping
                )
            }
        case .breathing:
            if let result = snapshot.breathingResult, let score = result.score {
                let curveHit = result.measuredAt.flatMap { m in
                    curvePoints.first { $0.score != nil && abs($0.time.timeIntervalSince(m)) <= 90 }?.time
                }
                return StressFocusedReading(
                    score: score,
                    time: result.measuredAt,
                    source: "手表测压",
                    detail: result,
                    curveTime: curveHit
                )
            }
        case .live:
            break
        }

        if !isViewingLatestDay, let day {
            let meta: String? = {
                if let peak = day.peakScore, let peakTime = day.peakTime {
                    return "最高 \(peak)% · " + StudioDateFormatters.hourMinute.string(from: peakTime)
                }
                return nil
            }()
            let avgLabel = day.sleepAverageScore != nil ? "白天平均" : "日均"
            return StressFocusedReading(
                score: day.averageScore,
                time: day.dayStart,
                source: day.averageScore != nil ? "\(StudioDateFormatters.monthDayCN.string(from: day.dayStart)) · \(avgLabel)" : "当日无评分",
                detail: day.measuredResults.first,
                curveTime: nil,
                secondaryMeta: meta
            )
        }

        if let current = (snapshot.realtime ?? []).last {
            if current.score == nil, current.isActivityExcluded,
               let recentScored = (snapshot.realtime ?? []).last(where: { $0.score != nil && now.timeIntervalSince($0.time) <= 2400 }) {
                return StressFocusedReading(
                    score: recentScored.score,
                    time: recentScored.time,
                    source: "活动中 · 近期静息",
                    detail: recentScored.kind == .measured ? measuredResult(near: recentScored.time) : nil,
                    curveTime: recentScored.time,
                    referenceTime: recentScored.referenceTime,
                    allDay: recentScored.allDay,
                    isStale: false,
                    isSleeping: recentScored.isSleeping
                )
            }
            let stale = now.timeIntervalSince(current.time) > current.lifetime
            let source = current.kind == .gap
                ? (current.reason ?? current.kind.rawValue)
                : compactSourceLabel(for: current.kind, stale: stale, sleeping: current.isSleeping)
            return StressFocusedReading(
                score: current.score,
                time: current.time,
                source: source,
                detail: current.kind == .measured ? measuredResult(near: current.time) : nil,
                curveTime: current.score == nil ? nil : current.time,
                referenceTime: current.referenceTime,
                allDay: current.allDay,
                isStale: stale,
                isSleeping: current.isSleeping
            )
        }

        let latest = snapshot.latest
        let stale = latest.measuredAt.map {
            now.timeIntervalSince($0) > PhysiologicalStressScorer.Constants.staleReadingThresholdSeconds
        } ?? latest.isStale
        let baseLabel = displayStatusLabel(for: latest, isNowStale: stale)
        return StressFocusedReading(
            score: latest.score,
            time: latest.measuredAt,
            source: (latest.isSleeping && latest.score != nil) ? "睡眠 · \(baseLabel)" : baseLabel,
            detail: latest.score == nil ? nil : latest,
            curveTime: nil,
            isStale: stale,
            isSleeping: latest.isSleeping
        )
    }

    private func selectFocus(_ next: StressFocus, gaze: CGPoint = .zero, haptic: Bool = true) {
        let changed = next != focus
        if haptic && changed {
            store.playHaptic(.selection)
        }
        if changed {
            heroNumericTrigger &+= 1
        }
        CadenceMotion.run(.spring(response: 0.34, dampingFraction: 0.78), reduced: reduceMotion) {
            focus = next
            orbFocusPoint = gaze
            if next != .live { isBreathingMode = false }
        }
    }

    private func resetToLive(animated: Bool = true) {
        if focus != .live {
            heroNumericTrigger &+= 1
        }
        if animated {
            CadenceMotion.run(.spring(response: 0.36, dampingFraction: 0.78), reduced: reduceMotion) {
                focus = .live
                orbFocusPoint = .zero
            }
        } else {
            focus = .live
            orbFocusPoint = .zero
        }
    }

    private func replayNumericRoll() {
        guard !reduceMotion, isActive else {
            numericRollRevealed = true
            return
        }
        numericRollRevealed = false
        heroNumericTrigger &+= 1
        dayNumericTrigger &+= 1
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(35))
            withAnimation(.spring(response: 0.54, dampingFraction: 0.84)) {
                numericRollRevealed = true
            }
        }
    }

    // MARK: Loaded Body (Open-Canvas Hero + Equatable 3×2 Tile Grid + Dial Trend)

    @ViewBuilder
    private func loadedBody(_ snapshot: StressScoreSnapshot) -> some View {
        let day = selectedDay
        let curvePoints = activeCurvePoints(for: snapshot, day: day)
        let activeCurveTime: Date? = {
            if case let .curvePoint(t) = focus { return t }
            return nil
        }()
        let reading = resolveReading(snapshot: snapshot, day: day, now: Date())
        let derived = statsMemo.resolve(snapshot: snapshot, allDays: allDays, day: day)
        let latestBaseline = day?.measuredResults.first?.baseline
            ?? snapshot.latest.baseline
            ?? snapshot.recentScored.first?.baseline
        let lastRaw = snapshot.rawReadings?.last
        let lastRawBaseline = lastRaw.flatMap { snapshot.rawBaselines?[$0.id] }

        // 1. Open-Canvas Hero (~345pt, Zero Box, RadialGradient Aura + 120Hz Wave + 3D Companion + Seamless Aurora Squeeze Bar)
        StressOpenCanvasHero(
            reading: reading,
            points: curvePoints,
            sleepIntervals: isViewingLatestDay ? (snapshot.recentSleepIntervals ?? []) : (day?.sleepIntervals ?? []),
            sleepAverageScore: day?.sleepAverageScore,
            dayID: day?.id ?? "live",
            dayStart: isViewingLatestDay ? (day?.dayStart ?? Calendar.current.startOfDay(for: snapshot.evaluatedAt)) : day?.dayStart,
            isToday: isViewingLatestDay,
            selectedTime: activeCurveTime,
            highlightedZone: $highlightedZone,
            isBreathingMode: $isBreathingMode,
            orbFocusPoint: orbFocusPoint,
            numericRollRevealed: numericRollRevealed,
            numericTrigger: heroNumericTrigger,
            dayNumericTrigger: dayNumericTrigger,
            isActive: isActive,
            entranceToken: entranceToken,
            animationToken: entranceToken &+ curveAnimToken,
            dark: dark,
            onScrubHaptic: { store.playHaptic(.selection) },
            onPressHaptic: { store.playHaptic(.press) },
            onSelectPoint: { pt, normX in
                if let pt {
                    let gaze = CGPoint(x: (normX * 2.0 - 1.0) * 0.72, y: 0.34)
                    selectFocus(.curvePoint(pt.time), gaze: gaze, haptic: false)
                } else {
                    resetToLive()
                }
            },
            onResetFocus: {
                store.playHaptic(.selection)
                highlightedZone = nil
                resetToLive()
            }
        )

        if !curvePoints.contains(where: { $0.score != nil }) && (snapshot.latest.status == .missingHRVSample
            || snapshot.latest.status == .activityStateUnknown
            || snapshot.latest.status == .waitingForInWindowHeartRate) {
            StudioHealthEmptyCard(
                title: displayStatusLabel(for: snapshot.latest, isNowStale: snapshot.latest.isStale),
                showPermissionCheck: true,
                onCheckPermission: onOpenPermissions,
                onRetry: refresh
            )
        }

        // 2. Equatable-Isolated Eager 3×2 Square Chart Tiles (Skipped 100% during Hero scrubbing; zero LazyVGrid scroll hitches)
        StressPhysiologySectionView(
            day: day,
            derived: derived,
            hasReadFailures: snapshot.hasReadFailures,
            hasAnyBaseline: latestBaseline != nil,
            latestScore: snapshot.latest.score,
            latestPairedHR: snapshot.latest.pairedHeartRateBPM,
            latestBaselineHR: latestBaseline?.medianHR,
            rawLastMS: lastRaw?.milliseconds,
            rawLastBaseline: lastRawBaseline,
            rawLastMetricLabel: lastRaw?.metric.label,
            hasBrowsableDays: !browsableDays.isEmpty,
            hasOlderDay: hasOlderDay,
            hasNewerDay: hasNewerDay,
            numericRollRevealed: numericRollRevealed,
            dayNumericTrigger: dayNumericTrigger,
            reduceMotion: reduceMotion,
            dark: dark,
            onStepDay: { older in stepDay(older: older) },
            onJumpToday: {
                if let newest = browsableDays.first { selectDay(newest) }
            },
            onInspectMetric: { metric in
                store.playHaptic(.selection)
                inspectedMetric = metric
            }
        )
        .equatable()
        .studioScrollReveal(reduced: reduceMotion)

        // 3. Multi-Day Smooth Trend Card with AppleCameraModeDial
        if browsableDays.count >= 2 {
            StressMultiDayTrendCard(
                days: browsableDays,
                selectedDayID: day?.id,
                selectedMetric: $trendMetric,
                isActive: isActive,
                animationToken: entranceToken &+ trendAnimToken,
                dark: dark,
                onTickHaptic: { store.playHaptic(.selection) },
                onActivateDay: { target in
                    selectDay(target)
                }
            )
            .studioScrollReveal(reduced: reduceMotion)
        }

        // 4. Compact Watch Active Measurement & High-Stress Alert Utility Strip
        stressUtilityCard(snapshot)
            .studioScrollReveal(reduced: reduceMotion)
    }

    // MARK: 4. Compact Watch Active Measurement & High-Stress Alert Strip

    @ViewBuilder
    private func stressUtilityCard(_ snapshot: StressScoreSnapshot) -> some View {
        let request = healthStore.breathingRequest
        if request != nil && snapshot.breathingResult == nil {
            TimelineView(.periodic(from: .now, by: 15.0)) { tick in
                stressUtilityCardBody(snapshot, now: tick.date)
            }
        } else {
            stressUtilityCardBody(snapshot, now: Date())
        }
    }

    private func stressUtilityCardBody(_ snapshot: StressScoreSnapshot, now: Date) -> some View {
        let request = healthStore.breathingRequest
        let pending = request.map { now < $0.expiresAt } ?? false
        let result = snapshot.breathingResult
        let subtitle: String = {
            if let result {
                if let score = result.score, let grade = result.grade {
                    return "\(score)% · \(grade.label)" + (result.measuredAt.map { " · " + formattedMeasurementTime($0) } ?? "")
                }
                return result.status.label
            }
            if pending { return "请在手表打开 Cadence 并保持静止" }
            if request != nil { return "等待手表同步" }
            return "3 分钟静息测压"
        }()
        let canInspect = result?.score != nil

        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    guard canInspect else { return }
                    if focus == .breathing {
                        store.playHaptic(.selection)
                        resetToLive()
                    } else {
                        if !isViewingLatestDay, let newest = browsableDays.first {
                            selectedDayID = newest.id
                        }
                        selectFocus(.breathing, gaze: CGPoint(x: 0, y: 0.45))
                    }
                } label: {
                    HStack(spacing: 12) {
                        utilityIcon("applewatch", tint: CadenceStudioPalette.violetAdaptive)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("手表主动测压")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(CadenceStudioPalette.ink)
                            Text(subtitle)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(focus == .breathing ? CadenceStudioPalette.violetAdaptive : CadenceStudioPalette.secondaryInk)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canInspect)

                if !pending || result != nil {
                    Button {
                        store.playHaptic(.submit)
                        Task { await healthStore.requestBreathingMeasurement() }
                    } label: {
                        Text(result == nil ? "开始" : "重测")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(CadenceStudioPalette.ctaInk)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 30)
                            .background(CadenceStudioPalette.ctaFill, in: Capsule())
                    }
                    .buttonStyle(CadencePressStyle(scale: 0.95))
                } else {
                    MitosisOrbitBadge(size: 18, dotColor: CadenceStudioPalette.violetAdaptive, speed: 2.4)
                }
            }
            .padding(.vertical, 11)

            Rectangle()
                .fill(CadenceStudioPalette.hairline)
                .frame(height: 0.5)

            HStack(spacing: 12) {
                CadenceMorphIcon(
                    healthStore.stressAlertsEnabled ? .bellRing : .bell,
                    size: 15,
                    strokeWidth: 1.9,
                    spring: .bouncy
                )
                .foregroundStyle(CadenceStudioPalette.tangerine)
                .frame(width: 30, height: 30)
                .background(CadenceStudioPalette.tangerine.opacity(dark ? 0.18 : 0.11), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                Text("持续高压提醒")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CadenceStudioPalette.ink)
                Spacer(minLength: 0)
                Toggle("持续高压提醒", isOn: Binding(
                    get: { healthStore.stressAlertsEnabled },
                    set: { enabled in Task { await healthStore.setStressAlertsEnabled(enabled) } }
                ))
                .labelsHidden()
                .tint(CadenceStudioPalette.violetAdaptive)
            }
            .padding(.vertical, 9)

            let warnings = [healthStore.backgroundMonitoringMessage, healthStore.stressAlertMessage].compactMap { $0 }
            if !warnings.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(warnings, id: \.self) { message in
                        Label(message, systemImage: "exclamationmark.triangle")
                            .font(.caption2)
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 10)
            }
        }
        .padding(.horizontal, 14)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
    }

    private func utilityIcon(_ systemName: String, tint: Color) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 30, height: 30)
            .background(tint.opacity(dark ? 0.18 : 0.11), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

// MARK: - Memoized Physiology Tile Stats & Equatable 3×2 Tile Section

private struct StressPhysiologyStatsKey: Equatable {
    let evaluatedAt: Date
    let daysCount: Int
    let selectedDayID: String?
    let rawCount: Int
}

private struct StressPhysiologyDerivedStats: Equatable {
    let key: StressPhysiologyStatsKey
    let windowDays: [StressDaySummary]
    let fallbackRawHRV: [StressHRVSample]
    let hrvBandLow: Double
    let hrvBandHigh: Double
}

private final class StressPhysiologyStatsMemo {
    private var cached: StressPhysiologyDerivedStats?

    func resolve(
        snapshot: StressScoreSnapshot,
        allDays: [StressDaySummary],
        day: StressDaySummary?
    ) -> StressPhysiologyDerivedStats {
        let raw = snapshot.rawReadings ?? []
        let key = StressPhysiologyStatsKey(
            evaluatedAt: snapshot.evaluatedAt,
            daysCount: allDays.count,
            selectedDayID: day?.id,
            rawCount: raw.count
        )
        if let existing = cached, existing.key == key {
            return existing
        }

        let windowDays: [StressDaySummary] = {
            guard !allDays.isEmpty else { return day.map { [$0] } ?? [] }
            if let day, let idx = allDays.firstIndex(where: { $0.id == day.id }) {
                let slice = allDays.prefix(max(7, idx + 1)).suffix(7)
                return Array(slice.reversed())
            }
            return Array(allDays.prefix(7).reversed())
        }()

        let hrvBand: (low: Double, high: Double) = {
            let vals = allDays.compactMap(\.medianHRV).filter { $0 > 0 }.sorted()
            guard !vals.isEmpty else {
                let rawVals = raw.map(\.milliseconds).filter { $0 > 0 }.sorted()
                guard !rawVals.isEmpty else { return (32, 56) }
                let mid = rawVals[rawVals.count / 2]
                return (max(10, mid * 0.85), mid * 1.15)
            }
            let mid = vals[vals.count / 2]
            let devs = vals.map { abs($0 - mid) }.sorted()
            let mad = max(4.0, devs[devs.count / 2] * 1.4826)
            return (max(8.0, mid - mad * 0.85), mid + mad * 0.85)
        }()

        let fallbackRaw = Array(raw.suffix(8))
        let built = StressPhysiologyDerivedStats(
            key: key,
            windowDays: windowDays,
            fallbackRawHRV: fallbackRaw,
            hrvBandLow: hrvBand.low,
            hrvBandHigh: hrvBand.high
        )
        cached = built
        return built
    }
}

private struct StressPhysiologySectionView: View, Equatable {
    let day: StressDaySummary?
    let derived: StressPhysiologyDerivedStats
    let hasReadFailures: Bool
    let hasAnyBaseline: Bool
    let latestScore: Int?
    let latestPairedHR: Double?
    let latestBaselineHR: Double?
    let rawLastMS: Double?
    let rawLastBaseline: Double?
    let rawLastMetricLabel: String?
    let hasBrowsableDays: Bool
    let hasOlderDay: Bool
    let hasNewerDay: Bool
    let numericRollRevealed: Bool
    let dayNumericTrigger: Int
    let reduceMotion: Bool
    let dark: Bool
    let onStepDay: (Bool) -> Void
    let onJumpToday: () -> Void
    let onInspectMetric: (StressInspectedMetric) -> Void

    static func == (lhs: StressPhysiologySectionView, rhs: StressPhysiologySectionView) -> Bool {
        lhs.day == rhs.day &&
        lhs.derived == rhs.derived &&
        lhs.hasReadFailures == rhs.hasReadFailures &&
        lhs.hasAnyBaseline == rhs.hasAnyBaseline &&
        lhs.latestScore == rhs.latestScore &&
        lhs.latestPairedHR == rhs.latestPairedHR &&
        lhs.latestBaselineHR == rhs.latestBaselineHR &&
        lhs.rawLastMS == rhs.rawLastMS &&
        lhs.rawLastBaseline == rhs.rawLastBaseline &&
        lhs.rawLastMetricLabel == rhs.rawLastMetricLabel &&
        lhs.hasBrowsableDays == rhs.hasBrowsableDays &&
        lhs.hasOlderDay == rhs.hasOlderDay &&
        lhs.hasNewerDay == rhs.hasNewerDay &&
        lhs.numericRollRevealed == rhs.numericRollRevealed &&
        lhs.dayNumericTrigger == rhs.dayNumericTrigger &&
        lhs.reduceMotion == rhs.reduceMotion &&
        lhs.dark == rhs.dark
    }

    private func circadianLabel(_ bucket: StressCircadianBucket) -> String {
        switch bucket {
        case .overnight: "夜间"
        case .morning: "上午"
        case .daytime: "午后"
        case .evening: "晚间"
        }
    }

    private var inlineDayStepper: some View {
        let labelText: String = {
            guard let day else { return "今天" }
            if Calendar.current.isDateInToday(day.dayStart) {
                return "今天"
            }
            return StudioDateFormatters.monthDayCN.string(from: day.dayStart)
        }()

        return HStack(spacing: 6) {
            Button {
                onStepDay(true)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(hasOlderDay ? CadenceStudioPalette.secondaryInk : CadenceStudioPalette.secondaryInk.opacity(0.26))
                    .frame(width: 24, height: 24)
                    .background(CadenceStudioPalette.stageWell, in: Circle())
                    .overlay {
                        Circle().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                    }
            }
            .buttonStyle(CadencePressStyle(scale: 0.92))
            .disabled(!hasOlderDay)
            .accessibilityLabel("前一天")

            Text(labelText)
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                .studioNumericBlur(trigger: dayNumericTrigger, reduced: reduceMotion)

            if hasNewerDay {
                Button("今天") {
                    onJumpToday()
                }
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                .buttonStyle(.plain)
            }

            Button {
                onStepDay(false)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(hasNewerDay ? CadenceStudioPalette.secondaryInk : CadenceStudioPalette.secondaryInk.opacity(0.26))
                    .frame(width: 24, height: 24)
                    .background(CadenceStudioPalette.stageWell, in: Circle())
                    .overlay {
                        Circle().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                    }
            }
            .buttonStyle(CadencePressStyle(scale: 0.92))
            .disabled(!hasNewerDay)
            .accessibilityLabel("后一天")
        }
    }

    private func tappableTile(
        metric: StressInspectedMetric,
        title: String,
        value: String,
        unit: String = "",
        accent: Color,
        systemImage: String,
        badgeText: String,
        badgeColor: Color,
        hrBaseline: Double?
    ) -> some View {
        Button {
            onInspectMetric(metric)
        } label: {
            StressSquareChartTile(
                metric: metric,
                title: title,
                value: value,
                unit: unit,
                accent: accent,
                systemImage: systemImage,
                badgeText: badgeText,
                badgeColor: badgeColor,
                windowDays: derived.windowDays,
                activeDay: day,
                rawHRV: metric == .hrvCorridor ? derived.fallbackRawHRV : [],
                hrvBand: (derived.hrvBandLow, derived.hrvBandHigh),
                hrBaseline: hrBaseline,
                numericTrigger: dayNumericTrigger,
                reducedMotion: reduceMotion,
                dark: dark
            )
        }
        .buttonStyle(CadencePressStyle(scale: 0.96))
    }

    var body: some View {
        let hrvValue: Double? = day?.medianHRV ?? rawLastMS
        let hrvBaseline: Double? = day?.hrvBaseline ?? rawLastBaseline
        let hrvMetricLabel: String = day?.hrvMetric?.label ?? rawLastMetricLabel ?? "HRV"

        let hrValue: Double? = day?.medianRestingHR ?? day?.measuredResults.first?.pairedHeartRateBPM ?? latestPairedHR
        let hrBaseline: Double? = day?.restingHRBaseline ?? latestBaselineHR

        let circadianBuckets: [(bucket: StressCircadianBucket, avg: Int)] = StressCircadianBucket.allCases.compactMap { b in
            guard let avg = day?.circadianAverage(for: b) else { return nil }
            return (b, avg)
        }
        let peakBucket = circadianBuckets.max { $0.avg < $1.avg }

        // Tile 1: 日均压力
        let avgScore = day?.averageScore ?? latestScore
        let avgGrade = avgScore.map { StressGrade.from(score: $0) }
        let avgTint = CadencePulseCompanionView.companionTint(for: avgGrade)
        let sleepAvg = day?.sleepAverageScore
        let dailyBadgeText = sleepAvg.map { "睡眠 \($0)%" } ?? (avgGrade?.label ?? "")
        let dailyBadgeColor = sleepAvg != nil ? CadenceStudioPalette.secondaryInk : (avgGrade == nil ? CadenceStudioPalette.secondaryInk : avgTint)

        // Tile 2: 高压与放松
        let elevMin = day?.elevatedMinutes ?? 0
        let calmMin = day?.calmMinutes ?? 0
        let elevFmt = StressWatchStudioTabView.compactMinutesValue(numericRollRevealed ? elevMin : 0)
        let calmFmt = StressWatchStudioTabView.compactMinutesValue(calmMin)
        let elevAccent = elevMin >= 90 ? CadenceStudioPalette.coralOverload : (elevMin >= 36 ? CadenceStudioPalette.tangerine : CadenceStudioPalette.mintCalm)

        // Tile 3: 心率变异性 (unified Apple Health terminology)
        let hrvBadge: (String, Color) = {
            if let v = hrvValue, let b = hrvBaseline, b > 0 {
                let ratio = (v - b) / b
                if ratio > 0.10 { return ("高于平时", CadenceStudioPalette.mintCalm) }
                if ratio < -0.10 { return ("低于平时", CadenceStudioPalette.tangerine) }
                return ("接近平时", CadenceStudioPalette.secondaryInk)
            }
            return ("", CadenceStudioPalette.secondaryInk)
        }()

        // Tile 4: 静息心率
        let hrBadge: (String, Color) = {
            if let v = hrValue, let b = hrBaseline {
                let d = Int((v - b).rounded())
                if abs(d) <= 2 { return ("接近平时", CadenceStudioPalette.secondaryInk) }
                let tint = d > 2 ? CadenceStudioPalette.coralOverload : CadenceStudioPalette.mintCalm
                return (String(format: "%+d bpm", d), tint)
            }
            return ("", CadenceStudioPalette.secondaryInk)
        }()

        // Tile 5: 全天节律
        let rhythmValue: String = peakBucket.map { circadianLabel($0.bucket) } ?? "—"
        let rhythmBadge: String = peakBucket.map { "平均 \($0.avg)%" } ?? ""
        let rhythmAccent = peakBucket.map { CadencePulseCompanionView.companionTint(for: StressGrade.from(score: $0.avg)) } ?? CadenceStudioPalette.skyBalance

        // Tile 6: 全天起伏
        let rangeText: String = {
            if let lo = day?.minScore, let hi = day?.peakScore {
                return numericRollRevealed ? "\(lo)–\(hi)" : "0–0"
            }
            if let peak = day?.peakScore {
                return numericRollRevealed ? "\(peak)" : "0"
            }
            return "—"
        }()
        let spanVal: Int? = {
            guard let lo = day?.minScore, let hi = day?.peakScore else { return nil }
            return max(0, hi - lo)
        }()
        let rangeAccent = (day?.peakScore ?? 0) >= 75 ? CadenceStudioPalette.highLoad : CadenceStudioPalette.acidLime
        let rangeBadge: (String, Color) = {
            if let peakTime = day?.peakTime {
                return ("\(StudioDateFormatters.hourMinute.string(from: peakTime)) 最高", CadenceStudioPalette.secondaryInk)
            }
            if let spanVal {
                return spanVal >= 45 ? ("起伏大", rangeAccent) : ("平稳", CadenceStudioPalette.secondaryInk)
            }
            return ("", CadenceStudioPalette.secondaryInk)
        }()

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("压力数据")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(CadenceStudioPalette.ink)

                if hasReadFailures {
                    Text("数据受限")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(CadenceStudioPalette.tangerine)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(CadenceStudioPalette.stageWell, in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                        }
                } else if !hasAnyBaseline {
                    Text("正在了解习惯")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }

                Spacer()

                if hasBrowsableDays {
                    inlineDayStepper
                }
            }

            // Deterministic eager 3×2 grid — measures once at load time with zero LazyVGrid scroll instantiation hitches!
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    tappableTile(
                        metric: .dailyLoad,
                        title: "日均压力",
                        value: avgScore.map { numericRollRevealed ? "\($0)" : "0" } ?? "—",
                        unit: avgScore == nil ? "" : "%",
                        accent: avgTint,
                        systemImage: "waveform.path.ecg",
                        badgeText: dailyBadgeText,
                        badgeColor: dailyBadgeColor,
                        hrBaseline: hrBaseline
                    )

                    tappableTile(
                        metric: .loadBalance,
                        title: "高压与放松",
                        value: (day?.totalZoneCount ?? 0) > 0 ? elevFmt.value : "—",
                        unit: (day?.totalZoneCount ?? 0) > 0 ? elevFmt.unit : "",
                        accent: elevAccent,
                        systemImage: "flame.fill",
                        badgeText: calmMin > 0 ? "放松 \(calmFmt.value)\(calmFmt.unit)" : "",
                        badgeColor: calmMin > 0 ? CadenceStudioPalette.secondaryInk : CadenceStudioPalette.secondaryInk,
                        hrBaseline: hrBaseline
                    )
                }

                HStack(spacing: 12) {
                    tappableTile(
                        metric: .hrvCorridor,
                        title: "心率变异性",
                        value: hrvValue.map { "\(numericRollRevealed ? Int($0.rounded()) : 0)" } ?? "—",
                        unit: hrvValue == nil ? "" : "ms",
                        accent: CadenceStudioPalette.violetAdaptive,
                        systemImage: "sparkles",
                        badgeText: hrvBadge.0,
                        badgeColor: hrvBadge.1,
                        hrBaseline: hrBaseline
                    )

                    tappableTile(
                        metric: .restingHR,
                        title: "静息心率",
                        value: hrValue.map { "\(numericRollRevealed ? Int($0.rounded()) : 0)" } ?? "—",
                        unit: hrValue == nil ? "" : "bpm",
                        accent: CadenceStudioPalette.coralOverload,
                        systemImage: "heart.fill",
                        badgeText: hrBadge.0,
                        badgeColor: hrBadge.1,
                        hrBaseline: hrBaseline
                    )
                }

                HStack(spacing: 12) {
                    tappableTile(
                        metric: .circadianRhythm,
                        title: "全天节律",
                        value: rhythmValue,
                        unit: "",
                        accent: CadenceStudioPalette.skyBalance,
                        systemImage: "sun.horizon.fill",
                        badgeText: rhythmBadge,
                        badgeColor: rhythmAccent,
                        hrBaseline: hrBaseline
                    )

                    tappableTile(
                        metric: .stressRange,
                        title: "全天起伏",
                        value: rangeText,
                        unit: rangeText == "—" ? "" : "%",
                        accent: rangeAccent,
                        systemImage: "waveform.badge.magnifyingglass",
                        badgeText: rangeBadge.0,
                        badgeColor: rangeBadge.1,
                        hrBaseline: hrBaseline
                    )
                }
            }
        }
    }
}

// MARK: - 1:1 Square Stress Chart Widget & Bespoke Physiological Micro-Charts

private struct StressSquareChartTile: View {
    let metric: StressInspectedMetric
    let title: String
    let value: String
    let unit: String
    let accent: Color
    let systemImage: String
    let badgeText: String
    let badgeColor: Color
    let windowDays: [StressDaySummary]
    let activeDay: StressDaySummary?
    let rawHRV: [StressHRVSample]
    let hrvBand: (low: Double, high: Double)
    let hrBaseline: Double?
    let numericTrigger: Int
    let reducedMotion: Bool
    let dark: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5.5) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)

                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(CadenceStudioPalette.ink.opacity(0.86))
                    .lineLimit(1)

                Spacer(minLength: 2)

                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.32))
            }

            StressTileMicroChart(
                metric: metric,
                days: windowDays,
                activeDay: activeDay,
                rawHRV: rawHRV,
                hrvBand: hrvBand,
                hrBaseline: hrBaseline,
                accent: accent,
                dark: dark
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, 3)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 2.5) {
                    Text(value)
                        .font(.system(size: 18.5, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(value == "—" ? CadenceStudioPalette.secondaryInk : CadenceStudioPalette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                        .contentTransition(.numericText())
                        .studioNumericBlur(trigger: numericTrigger, reduced: reducedMotion)

                    if !unit.isEmpty {
                        Text(unit)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.82))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                if !badgeText.isEmpty {
                    Text(badgeText)
                        .font(.system(size: 10.5, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(badgeColor)
                        .lineLimit(1)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .aspectRatio(1.0, contentMode: .fit)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
    }
}

private struct StressTileMicroChart: View {
    let metric: StressInspectedMetric
    let days: [StressDaySummary]
    let activeDay: StressDaySummary?
    let rawHRV: [StressHRVSample]
    let hrvBand: (low: Double, high: Double)
    let hrBaseline: Double?
    let accent: Color
    let dark: Bool

    private func drawBeacon(_ ctx: inout GraphicsContext, at pt: CGPoint, color: Color) {
        ctx.fill(
            Path(ellipseIn: CGRect(x: pt.x - 7, y: pt.y - 7, width: 14, height: 14)),
            with: .color(color.opacity(dark ? 0.24 : 0.16))
        )
        let dotRect = CGRect(x: pt.x - 3.3, y: pt.y - 3.3, width: 6.6, height: 6.6)
        ctx.fill(Path(ellipseIn: dotRect), with: .color(color))
        ctx.stroke(Path(ellipseIn: dotRect), with: .color(CadenceStudioPalette.stageWell), lineWidth: 1.6)
    }

    private func drawSmoothSeries(
        _ ctx: inout GraphicsContext,
        sz: CGSize,
        samples: [(id: String, val: Double)],
        focusID: String?,
        lo: Double,
        hi: Double,
        color: Color,
        refLine: Double? = nil,
        bandRange: (Double, Double)? = nil
    ) {
        let padX: CGFloat = 5
        let padY: CGFloat = 7
        let w = max(1, sz.width - padX * 2)
        let h = max(1, sz.height - padY * 2)
        let span = max(0.0001, hi - lo)
        func yPos(_ v: Double) -> CGFloat {
            let n = min(1.0, max(0.0, (v - lo) / span))
            return padY + (1.0 - CGFloat(n)) * h
        }

        if let (bLo, bHi) = bandRange {
            let top = yPos(bHi)
            let bot = yPos(bLo)
            let rect = CGRect(x: 0, y: top, width: sz.width, height: max(2, bot - top))
            ctx.fill(
                Path(roundedRect: rect, cornerRadius: 5),
                with: .color(color.opacity(dark ? 0.13 : 0.09))
            )
        }

        if let refLine {
            let ry = yPos(refLine)
            var ref = Path()
            ref.move(to: CGPoint(x: 0, y: ry))
            ref.addLine(to: CGPoint(x: sz.width, y: ry))
            ctx.stroke(
                ref,
                with: .color(CadenceStudioPalette.secondaryInk.opacity(dark ? 0.30 : 0.24)),
                style: StrokeStyle(lineWidth: 0.9, dash: [3, 3])
            )
        }

        guard !samples.isEmpty else { return }

        if samples.count == 1 {
            let pt = CGPoint(x: sz.width * 0.5, y: yPos(samples[0].val))
            var base = Path()
            base.move(to: CGPoint(x: padX, y: pt.y))
            base.addLine(to: CGPoint(x: sz.width - padX, y: pt.y))
            ctx.stroke(base, with: .color(color.opacity(0.38)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            drawBeacon(&ctx, at: pt, color: color)
            return
        }

        let coords: [CGPoint] = samples.enumerated().map { idx, item in
            let x = padX + CGFloat(idx) / CGFloat(samples.count - 1) * w
            return CGPoint(x: x, y: yPos(item.val))
        }

        let segs = SmoothCurveGeometry.segments(through: coords)
        let area = SmoothCurveGeometry.areaPath(segments: segs, baselineY: sz.height - 2)
        ctx.fill(
            area,
            with: .linearGradient(
                Gradient(colors: [color.opacity(dark ? 0.26 : 0.17), color.opacity(0.0)]),
                startPoint: CGPoint(x: 0, y: padY),
                endPoint: CGPoint(x: 0, y: sz.height - 2)
            )
        )

        var curve = Path()
        curve.move(to: segs[0].from)
        for s in segs {
            curve.addCurve(to: s.to, control1: s.c1, control2: s.c2)
        }
        ctx.stroke(
            curve,
            with: .color(color.opacity(0.95)),
            style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round)
        )

        let focusIdx = focusID.flatMap { fid in samples.firstIndex(where: { $0.id == fid }) } ?? (samples.count - 1)
        let midRef: Double? = bandRange.map { ($0.0 + $0.1) * 0.5 } ?? refLine
        for (idx, p) in coords.enumerated() where idx != focusIdx {
            let dotC: Color = {
                if let midRef {
                    return samples[idx].val >= midRef ? CadenceStudioPalette.mintCalm : CadenceStudioPalette.tangerine
                }
                return color
            }()
            ctx.fill(
                Path(ellipseIn: CGRect(x: p.x - 1.8, y: p.y - 1.8, width: 3.6, height: 3.6)),
                with: .color(dotC.opacity(0.70))
            )
        }
        let focusC: Color = {
            if let midRef {
                return samples[focusIdx].val >= midRef ? CadenceStudioPalette.mintCalm : CadenceStudioPalette.tangerine
            }
            return color
        }()
        drawBeacon(&ctx, at: coords[focusIdx], color: focusC)
    }

    var body: some View {
        Canvas { ctx, sz in
            switch metric {
            case .dailyLoad:
                drawDailyLoadPillars(&ctx, sz: sz)

            case .loadBalance:
                drawLoadBalanceMicro(&ctx, sz: sz)

            case .hrvCorridor:
                let daySamples = days.compactMap { d -> (String, Double)? in
                    guard let ms = d.medianHRV, ms > 0 else { return nil }
                    return (d.id, ms)
                }
                let samples: [(String, Double)] = !daySamples.isEmpty
                    ? daySamples
                    : Array(rawHRV.suffix(8)).map { ($0.id, $0.milliseconds) }
                let vals = samples.map(\.1) + [hrvBand.low, hrvBand.high]
                let lo = max(5, (vals.min() ?? 25) - 6)
                let hi = max(lo + 14, (vals.max() ?? 55) + 6)
                drawSmoothSeries(&ctx, sz: sz, samples: samples, focusID: activeDay?.id, lo: lo, hi: hi, color: accent, bandRange: hrvBand)

            case .restingHR:
                drawRestingHRCapsules(&ctx, sz: sz)

            case .circadianRhythm:
                drawCircadianMicro(&ctx, sz: sz)

            case .stressRange:
                drawStressRangeMicro(&ctx, sz: sz)
            }
        }
    }

    /// 1. Awake Daily Load -> 7-Day Grade-Colored Pillars + 60% Alert Threshold
    private func drawDailyLoadPillars(_ ctx: inout GraphicsContext, sz: CGSize) {
        let valid = days.filter { $0.averageScore != nil }
        guard !valid.isEmpty else { return }
        let padX: CGFloat = 6
        let padY: CGFloat = 7
        let w = max(1, sz.width - padX * 2)
        let h = max(1, sz.height - padY * 2)
        let baseY = sz.height - 4
        func yPos(_ score: Double) -> CGFloat {
            padY + (1.0 - CGFloat(min(100, max(0, score)) / 100.0)) * h
        }

        // 50% elevated threshold line
        let line50 = yPos(50)
        var ref = Path()
        ref.move(to: CGPoint(x: 0, y: line50))
        ref.addLine(to: CGPoint(x: sz.width, y: line50))
        ctx.stroke(ref, with: .color(CadenceStudioPalette.secondaryInk.opacity(dark ? 0.30 : 0.22)), style: StrokeStyle(lineWidth: 0.9, dash: [3, 3]))

        let count = valid.count
        let slot = w / CGFloat(max(1, count))
        let barW = min(11.0, max(4.5, slot * 0.56))

        for (idx, d) in valid.enumerated() {
            guard let avg = d.averageScore else { continue }
            let cx = padX + (CGFloat(idx) + 0.5) * slot
            let isFocus = d.id == activeDay?.id
            let topY = yPos(Double(avg))
            let c = CadencePulseCompanionView.companionTint(for: StressGrade.from(score: avg))
            let rect = CGRect(x: cx - barW * 0.5, y: topY, width: barW, height: max(6, baseY - topY))
            ctx.fill(
                Path(roundedRect: rect, cornerRadius: barW * 0.5),
                with: .linearGradient(
                    Gradient(colors: [
                        c.opacity(isFocus ? 0.98 : (dark ? 0.48 : 0.36)),
                        c.opacity(isFocus ? 0.44 : (dark ? 0.18 : 0.14)),
                    ]),
                    startPoint: CGPoint(x: cx, y: topY),
                    endPoint: CGPoint(x: cx, y: baseY)
                )
            )
            if let peak = d.peakScore, peak > avg + 6 {
                let py = yPos(Double(peak))
                let pc = CadencePulseCompanionView.companionTint(for: StressGrade.from(score: peak))
                ctx.fill(
                    Path(ellipseIn: CGRect(x: cx - 2.0, y: py - 2.0, width: 4.0, height: 4.0)),
                    with: .color(pc.opacity(isFocus ? 0.95 : 0.45))
                )
            }
        }
    }

    /// 4. Quiet Sitting HR -> ±3 bpm Personal Corridor + Daily Paired HR Range Capsules
    private func drawRestingHRCapsules(_ ctx: inout GraphicsContext, sz: CGSize) {
        let valid = days.filter { $0.medianRestingHR != nil }
        guard !valid.isEmpty else { return }
        let padX: CGFloat = 6
        let padY: CGFloat = 7
        let w = max(1, sz.width - padX * 2)
        let h = max(1, sz.height - padY * 2)

        let medians = valid.compactMap(\.medianRestingHR)
        let pairedAll = valid.flatMap { $0.measuredResults.compactMap(\.pairedHeartRateBPM) }
        let base = hrBaseline ?? (medians.reduce(0, +) / Double(max(1, medians.count)))
        let allVals = medians + pairedAll + [base - 3, base + 3]
        let lo = max(38, (allVals.min() ?? 54) - 4)
        let hi = max(lo + 14, (allVals.max() ?? 78) + 4)
        func yPos(_ bpm: Double) -> CGFloat {
            padY + (1.0 - CGFloat(min(1, max(0, (bpm - lo) / max(1, hi - lo))))) * h
        }

        // ±3 bpm personal corridor
        let hiY = yPos(base + 3)
        let loY = yPos(base - 3)
        ctx.fill(
            Path(roundedRect: CGRect(x: 0, y: hiY, width: sz.width, height: max(4, loY - hiY)), cornerRadius: 5),
            with: .color(CadenceStudioPalette.skyBalance.opacity(dark ? 0.16 : 0.11))
        )
        let by = yPos(base)
        var bLine = Path()
        bLine.move(to: CGPoint(x: 0, y: by))
        bLine.addLine(to: CGPoint(x: sz.width, y: by))
        ctx.stroke(bLine, with: .color(CadenceStudioPalette.skyBalance.opacity(0.45)), style: StrokeStyle(lineWidth: 0.9, dash: [3, 3]))

        let count = valid.count
        let slot = w / CGFloat(max(1, count))
        let capW = min(7.5, max(4.0, slot * 0.42))
        var medCoords: [(isFocus: Bool, pt: CGPoint, color: Color)] = []

        for (idx, d) in valid.enumerated() {
            guard let med = d.medianRestingHR else { continue }
            let cx = padX + (CGFloat(idx) + 0.5) * slot
            let isFocus = d.id == activeDay?.id
            let dayHRs = d.measuredResults.compactMap(\.pairedHeartRateBPM)
            let capLo = min(med - 2.0, dayHRs.min() ?? (med - 2.0))
            let capHi = max(med + 2.0, dayHRs.max() ?? (med + 2.0))
            let topY = yPos(capHi)
            let botY = yPos(capLo)

            let dotColor: Color = {
                if med > base + 3.0 { return CadenceStudioPalette.coralOverload }
                if med < base - 3.0 { return CadenceStudioPalette.mintCalm }
                return CadenceStudioPalette.skyBalance
            }()

            ctx.fill(
                Path(roundedRect: CGRect(x: cx - capW * 0.5, y: topY, width: capW, height: max(8, botY - topY)), cornerRadius: capW * 0.5),
                with: .color(CadenceStudioPalette.coralOverload.opacity(isFocus ? (dark ? 0.36 : 0.26) : (dark ? 0.20 : 0.14)))
            )

            medCoords.append((isFocus, CGPoint(x: cx, y: yPos(med)), dotColor))
        }

        if medCoords.count >= 2 {
            let segs = SmoothCurveGeometry.segments(through: medCoords.map(\.pt))
            var curve = Path()
            curve.move(to: segs[0].from)
            for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
            ctx.stroke(curve, with: .color(CadenceStudioPalette.coralOverload.opacity(0.85)), style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
        }

        for item in medCoords {
            if item.isFocus {
                drawBeacon(&ctx, at: item.pt, color: item.color)
            } else {
                ctx.fill(Path(ellipseIn: CGRect(x: item.pt.x - 2.4, y: item.pt.y - 2.4, width: 4.8, height: 4.8)), with: .color(item.color.opacity(0.85)))
            }
        }
    }

    private func drawLoadBalanceMicro(_ ctx: inout GraphicsContext, sz: CGSize) {
        guard !days.isEmpty else { return }
        let padX: CGFloat = 6
        let padY: CGFloat = 7
        let w = max(1, sz.width - padX * 2)
        let h = max(1, sz.height - padY * 2)
        let maxMin = max(45.0, Double(days.map { max($0.elevatedMinutes, $0.calmMinutes) }.max() ?? 45))
        func yPos(_ signedMinutes: Double) -> CGFloat {
            let norm = (min(maxMin, max(-maxMin, signedMinutes)) + maxMin) / (2.0 * maxMin)
            return padY + (1.0 - CGFloat(norm)) * h
        }
        let zeroY = yPos(0)

        var zero = Path()
        zero.move(to: CGPoint(x: 0, y: zeroY))
        zero.addLine(to: CGPoint(x: sz.width, y: zeroY))
        ctx.stroke(zero, with: .color(CadenceStudioPalette.secondaryInk.opacity(dark ? 0.30 : 0.22)), style: StrokeStyle(lineWidth: 0.9, dash: [3, 3]))

        let count = days.count
        let barW = max(4, min(9, w / CGFloat(max(2, count * 2))))
        var netCoords: [CGPoint] = []

        for idx in 0..<count {
            let x = count > 1 ? (padX + CGFloat(idx) / CGFloat(count - 1) * w) : sz.width * 0.5
            let d = days[idx]
            let isFocus = d.id == activeDay?.id
            if d.elevatedMinutes > 0 {
                let top = yPos(Double(d.elevatedMinutes))
                let rect = CGRect(x: x - barW * 0.5, y: top, width: barW, height: max(2, zeroY - top))
                ctx.fill(Path(roundedRect: rect, cornerRadius: barW * 0.5), with: .color(CadenceStudioPalette.tangerine.opacity(isFocus ? 0.78 : (dark ? 0.36 : 0.28))))
            }
            if d.calmMinutes > 0 {
                let bot = yPos(-Double(d.calmMinutes))
                let rect = CGRect(x: x - barW * 0.5, y: zeroY, width: barW, height: max(2, bot - zeroY))
                ctx.fill(Path(roundedRect: rect, cornerRadius: barW * 0.5), with: .color(CadenceStudioPalette.mintCalm.opacity(isFocus ? 0.75 : (dark ? 0.34 : 0.26))))
            }
            let net = Double(d.elevatedMinutes - d.calmMinutes) * 0.65
            netCoords.append(CGPoint(x: x, y: yPos(net)))
        }

        if netCoords.count >= 2 {
            let segs = SmoothCurveGeometry.segments(through: netCoords)
            var curve = Path()
            curve.move(to: segs[0].from)
            for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
            ctx.stroke(curve, with: .color(accent.opacity(0.92)), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
        }
        let focusIdx = activeDay.flatMap { ad in days.firstIndex(where: { $0.id == ad.id }) } ?? (count - 1)
        if netCoords.indices.contains(focusIdx) {
            drawBeacon(&ctx, at: netCoords[focusIdx], color: accent)
        }
    }

    private func drawCircadianMicro(_ ctx: inout GraphicsContext, sz: CGSize) {
        let padX: CGFloat = 8
        let padY: CGFloat = 6
        let bottomLabelH: CGFloat = 13
        let w = max(1, sz.width - padX * 2)
        let h = max(1, sz.height - padY - bottomLabelH)
        let baseY = padY + h
        let buckets = StressCircadianBucket.allCases
        let shortLabels = ["夜", "早", "午", "晚"]

        let vals: [Double] = buckets.map { b in
            if let v = activeDay?.circadianAverage(for: b) { return Double(v) }
            let wVals = days.compactMap { $0.circadianAverage(for: b) }
            guard !wVals.isEmpty else { return 36.0 }
            return Double(wVals.reduce(0, +)) / Double(wVals.count)
        }
        let winRefs: [Double?] = buckets.map { b in
            let wVals = days.compactMap { $0.circadianAverage(for: b) }
            guard !wVals.isEmpty else { return nil }
            return Double(wVals.reduce(0, +)) / Double(wVals.count)
        }
        let maxV = max(65.0, (vals.max() ?? 60) + 10)
        func yPos(_ v: Double) -> CGFloat {
            padY + (1.0 - CGFloat(min(1, max(0, v / maxV)))) * h
        }

        let slot = w / CGFloat(buckets.count)
        let barW = min(15.0, max(9.0, slot * 0.52))
        var peakIdx = 0
        for i in 0..<buckets.count where vals[i] >= vals[peakIdx] { peakIdx = i }
        var centers: [CGPoint] = []

        for i in 0..<buckets.count {
            let cx = padX + (CGFloat(i) + 0.5) * slot
            let top = yPos(vals[i])
            centers.append(CGPoint(x: cx, y: top))
            let isPeak = i == peakIdx
            let c = CadencePulseCompanionView.companionTint(for: StressGrade.from(score: Int(vals[i].rounded())))
            let rect = CGRect(x: cx - barW * 0.5, y: top, width: barW, height: max(6, baseY - top))
            ctx.fill(
                Path(roundedRect: rect, cornerRadius: barW * 0.42),
                with: .linearGradient(
                    Gradient(colors: [
                        c.opacity(isPeak ? 0.96 : (dark ? 0.48 : 0.38)),
                        c.opacity(isPeak ? 0.34 : (dark ? 0.14 : 0.10)),
                    ]),
                    startPoint: CGPoint(x: cx, y: top),
                    endPoint: CGPoint(x: cx, y: baseY)
                )
            )
            if let ref = winRefs[i] {
                let ry = yPos(ref)
                var rTick = Path()
                rTick.move(to: CGPoint(x: cx - barW * 0.62, y: ry))
                rTick.addLine(to: CGPoint(x: cx + barW * 0.62, y: ry))
                ctx.stroke(rTick, with: .color(CadenceStudioPalette.ink.opacity(0.55)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
            ctx.draw(
                Text(shortLabels[i])
                    .font(.system(size: 9.0, weight: isPeak ? .bold : .medium))
                    .foregroundStyle(isPeak ? c : CadenceStudioPalette.secondaryInk.opacity(0.70)),
                at: CGPoint(x: cx, y: baseY + 7.5)
            )
        }

        if centers.count >= 2 {
            let segs = SmoothCurveGeometry.segments(through: centers)
            var curve = Path()
            curve.move(to: segs[0].from)
            for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
            ctx.stroke(curve, with: .color(CadenceStudioPalette.skyBalance.opacity(0.65)), style: StrokeStyle(lineWidth: 1.35, lineCap: .round, dash: [2.5, 2.5]))
        }
        let peakColor = CadencePulseCompanionView.companionTint(for: StressGrade.from(score: Int(vals[peakIdx].rounded())))
        drawBeacon(&ctx, at: centers[peakIdx], color: peakColor)
    }

    private func drawStressRangeMicro(_ ctx: inout GraphicsContext, sz: CGSize) {
        let valid = days.filter { $0.minScore != nil && $0.peakScore != nil }
        guard !valid.isEmpty else { return }
        let padX: CGFloat = 6
        let padY: CGFloat = 7
        let w = max(1, sz.width - padX * 2)
        let h = max(1, sz.height - padY * 2)
        let lo = max(0, Double(valid.compactMap(\.minScore).min() ?? 18) - 8)
        let hi = min(100, max(lo + 28, Double(valid.compactMap(\.peakScore).max() ?? 72) + 8))
        func yPos(_ v: Double) -> CGFloat {
            padY + (1.0 - CGFloat(min(1, max(0, (v - lo) / max(1, hi - lo))))) * h
        }

        let count = valid.count
        let slot = w / CGFloat(max(1, count))
        let barW = min(9.5, max(4.5, slot * 0.48))
        var avgPts: [(isFocus: Bool, pt: CGPoint)] = []

        for (idx, d) in valid.enumerated() {
            let cx = padX + (CGFloat(idx) + 0.5) * slot
            let isFocus = d.id == activeDay?.id
            let peak = d.peakScore ?? 50
            let minS = d.minScore ?? 30
            let top = yPos(Double(peak))
            let bot = yPos(Double(minS))
            let hiC = CadencePulseCompanionView.companionTint(for: StressGrade.from(score: peak))
            let loC = CadencePulseCompanionView.companionTint(for: StressGrade.from(score: minS))
            let rect = CGRect(x: cx - barW * 0.5, y: top, width: barW, height: max(barW, bot - top))
            ctx.fill(
                Path(roundedRect: rect, cornerRadius: barW * 0.5),
                with: .linearGradient(
                    Gradient(colors: [
                        hiC.opacity(isFocus ? 0.96 : (dark ? 0.52 : 0.42)),
                        loC.opacity(isFocus ? 0.80 : (dark ? 0.34 : 0.24)),
                    ]),
                    startPoint: CGPoint(x: cx, y: top),
                    endPoint: CGPoint(x: cx, y: bot)
                )
            )
            if let avg = d.averageScore {
                avgPts.append((isFocus, CGPoint(x: cx, y: yPos(Double(avg)))))
            }
        }

        if avgPts.count >= 2 {
            let segs = SmoothCurveGeometry.segments(through: avgPts.map(\.pt))
            var curve = Path()
            curve.move(to: segs[0].from)
            for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
            ctx.stroke(curve, with: .color(CadenceStudioPalette.skyBalance.opacity(0.90)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
        }

        for item in avgPts {
            if item.isFocus {
                drawBeacon(&ctx, at: item.pt, color: CadenceStudioPalette.skyBalance)
            } else {
                ctx.fill(Path(ellipseIn: CGRect(x: item.pt.x - 2.0, y: item.pt.y - 2.0, width: 4.0, height: 4.0)), with: .color(CadenceStudioPalette.skyBalance))
            }
        }
    }
}

// MARK: - Smooth Monotone Cubic Spline Utility

private enum SmoothCurveGeometry {
    struct CubicSegment {
        let from: CGPoint
        let c1: CGPoint
        let c2: CGPoint
        let to: CGPoint
    }

    /// Fritsch-Carlson monotone cubic Hermite spline (never overshoots local extrema).
    static func segments(through pts: [CGPoint]) -> [CubicSegment] {
        guard pts.count >= 2 else { return [] }
        if pts.count == 2 {
            let a = pts[0], b = pts[1]
            let midX = (a.x + b.x) * 0.5
            return [CubicSegment(from: a, c1: CGPoint(x: midX, y: a.y), c2: CGPoint(x: midX, y: b.y), to: b)]
        }

        let n = pts.count
        var dx = [CGFloat](repeating: 0, count: n - 1)
        var dy = [CGFloat](repeating: 0, count: n - 1)
        var slope = [CGFloat](repeating: 0, count: n - 1)

        for i in 0..<(n - 1) {
            dx[i] = max(0.001, pts[i + 1].x - pts[i].x)
            dy[i] = pts[i + 1].y - pts[i].y
            slope[i] = dy[i] / dx[i]
        }

        var tangent = [CGFloat](repeating: 0, count: n)
        tangent[0] = slope[0]
        tangent[n - 1] = slope[n - 2]

        for i in 1..<(n - 1) {
            if slope[i - 1] * slope[i] <= 0 {
                tangent[i] = 0
            } else {
                let w1 = 2 * dx[i] + dx[i - 1]
                let w2 = dx[i] + 2 * dx[i - 1]
                tangent[i] = (w1 + w2) / (w1 / slope[i - 1] + w2 / slope[i])
            }
        }

        for i in 0..<(n - 1) {
            if abs(slope[i]) < 0.0001 {
                tangent[i] = 0
                tangent[i + 1] = 0
            } else {
                let a = tangent[i] / slope[i]
                let b = tangent[i + 1] / slope[i]
                let mag = hypot(a, b)
                if mag > 3 {
                    let scale = 3 / mag
                    tangent[i] = scale * a * slope[i]
                    tangent[i + 1] = scale * b * slope[i]
                }
            }
        }

        var result: [CubicSegment] = []
        result.reserveCapacity(n - 1)
        for i in 0..<(n - 1) {
            let h = dx[i] / 3.0
            let p0 = pts[i]
            let p1 = pts[i + 1]
            let c1 = CGPoint(x: p0.x + h, y: p0.y + h * tangent[i])
            let c2 = CGPoint(x: p1.x - h, y: p1.y - h * tangent[i + 1])
            result.append(CubicSegment(from: p0, c1: c1, c2: c2, to: p1))
        }
        return result
    }

    static func areaPath(segments: [CubicSegment], baselineY: CGFloat) -> Path {
        guard let first = segments.first, let last = segments.last else { return Path() }
        var p = Path()
        p.move(to: CGPoint(x: first.from.x, y: baselineY))
        p.addLine(to: first.from)
        for seg in segments {
            p.addCurve(to: seg.to, control1: seg.c1, control2: seg.c2)
        }
        p.addLine(to: CGPoint(x: last.to.x, y: baselineY))
        p.closeSubpath()
        return p
    }

    /// Evaluates the exact pixel Y on the Fritsch-Carlson cubic spline at `x`.
    /// Uses closed-form linear `u` when `c1.x = from.x + dx/3` and `c2.x = to.x - dx/3`,
    /// with monotonic bisection fallback for general cubic segments (e.g. 2-point S-curves).
    static func evaluateY(segments: [CubicSegment], atX x: CGFloat, tolerance: CGFloat = 0.5) -> CGFloat? {
        guard let first = segments.first, let last = segments.last else { return nil }
        guard x >= first.from.x - tolerance && x <= last.to.x + tolerance else { return nil }
        let clampedX = min(last.to.x, max(first.from.x, x))

        guard let seg = segments.first(where: { clampedX >= $0.from.x - 0.001 && clampedX <= $0.to.x + 0.001 })
            ?? (clampedX <= first.from.x ? first : last) as CubicSegment? else {
            return nil
        }

        let span = seg.to.x - seg.from.x
        let u: CGFloat
        if span <= 0.0001 {
            u = 0
        } else if abs((seg.c1.x - seg.from.x) - span / 3.0) < 0.01 && abs((seg.to.x - seg.c2.x) - span / 3.0) < 0.01 {
            u = min(1, max(0, (clampedX - seg.from.x) / span))
        } else {
            var lo: CGFloat = 0
            var hi: CGFloat = 1
            for _ in 0..<16 {
                let mid = (lo + hi) * 0.5
                let m = 1 - mid
                let bx = m * m * m * seg.from.x
                    + 3 * m * m * mid * seg.c1.x
                    + 3 * m * mid * mid * seg.c2.x
                    + mid * mid * mid * seg.to.x
                if bx < clampedX {
                    lo = mid
                } else {
                    hi = mid
                }
            }
            u = (lo + hi) * 0.5
        }
        let mt = 1 - u
        return mt * mt * mt * seg.from.y
            + 3 * mt * mt * u * seg.c1.y
            + 3 * mt * u * u * seg.c2.y
            + u * u * u * seg.to.y
    }
}

// MARK: - Seamless Edge-Dissolved 4-Zone Aurora Horizon Strip ("融入背景 · 无边框色散羽化光谱")

private struct StressHorizonSpectrumCanvas: View, Animatable {
    var w0: CGFloat
    var w1: CGFloat
    var w2: CGFloat
    var w3: CGFloat
    let zones: [StressZoneBand]
    let selectedIndex: Int?
    let dark: Bool

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(.init(w0, w1), .init(w2, w3)) }
        set {
            w0 = newValue.first.first
            w1 = newValue.first.second
            w2 = newValue.second.first
            w3 = newValue.second.second
        }
    }

    private func spectrumStops(veilMode: Bool, opacityScale: Double = 1.0) -> [Gradient.Stop] {
        let count = zones.count
        guard count > 0 else { return [.init(color: .clear, location: 0), .init(color: .clear, location: 1)] }
        let raw = [w0, w1, w2, w3].prefix(count).map { max(0.001, Double($0)) }
        let sum = max(0.001, raw.reduce(0, +))
        let fracs = raw.map { $0 / sum }

        func zoneOpacity(_ idx: Int) -> Double {
            let base: Double
            if let sel = selectedIndex {
                if idx == sel {
                    base = veilMode ? (dark ? 0.44 : 0.30) : 1.0
                } else {
                    base = veilMode ? (dark ? 0.11 : 0.08) : 0.36
                }
            } else {
                base = veilMode ? (dark ? 0.30 : 0.20) : 0.94
            }
            return base * opacityScale
        }

        let edgeFade: Double = veilMode ? 0.045 : 0.025

        if count == 1 {
            let c = StressZonePalette.color(for: zones[0], dark: dark).opacity(zoneOpacity(0))
            let edgeC = veilMode ? Color.clear : StressZonePalette.color(for: zones[0], dark: dark).opacity(zoneOpacity(0) * 0.25)
            return [
                .init(color: edgeC, location: 0.0),
                .init(color: c, location: CGFloat(edgeFade)),
                .init(color: c, location: CGFloat(1.0 - edgeFade)),
                .init(color: edgeC, location: 1.0),
            ]
        }

        var boundaries: [Double] = [0.0]
        var acc = 0.0
        for f in fracs {
            acc += f
            boundaries.append(min(1.0, acc))
        }

        let firstBase = StressZonePalette.color(for: zones[0], dark: dark)
        let lastBase = StressZonePalette.color(for: zones[count - 1], dark: dark)
        var stops: [Gradient.Stop] = [
            .init(color: veilMode ? .clear : firstBase.opacity(zoneOpacity(0) * 0.25), location: 0.0),
        ]
        stops.reserveCapacity(count * 4 + 2)

        for idx in 0..<count {
            let segStart = boundaries[idx]
            let segEnd = boundaries[idx + 1]
            let segLen = segEnd - segStart
            let baseColor = StressZonePalette.color(for: zones[idx], dark: dark).opacity(zoneOpacity(idx))

            let leftFeather = idx == 0 ? edgeFade : min(0.065, segLen * 0.42)
            let rightFeather = idx == count - 1 ? edgeFade : min(0.065, segLen * 0.42)

            stops.append(.init(color: baseColor, location: CGFloat(min(1, max(0, segStart + leftFeather)))))
            stops.append(.init(color: baseColor, location: CGFloat(min(1, max(0, segEnd - rightFeather)))))

            if idx < count - 1 {
                let seam = segEnd
                let nextOp = zoneOpacity(idx + 1)
                let midOp = (zoneOpacity(idx) + nextOp) * 0.5
                let bridges = StressZonePalette.dispersionMidColors(from: zones[idx], to: zones[idx + 1], dark: dark)
                let nextSpan = boundaries[idx + 2] - boundaries[idx + 1]
                let spanHalf = min(0.060, min(segLen, nextSpan) * 0.40)

                if bridges.count == 2 {
                    stops.append(.init(color: bridges[0].opacity(midOp), location: CGFloat(seam - spanHalf * 0.34)))
                    stops.append(.init(color: bridges[1].opacity(midOp), location: CGFloat(seam + spanHalf * 0.34)))
                } else if let only = bridges.first {
                    stops.append(.init(color: only.opacity(midOp), location: CGFloat(seam)))
                }
            }
        }

        stops.append(.init(color: veilMode ? .clear : lastBase.opacity(zoneOpacity(count - 1) * 0.25), location: 1.0))
        return stops.sorted { $0.location < $1.location }
    }

    var body: some View {
        Canvas { ctx, sz in
            let w = max(1, sz.width)
            let h = max(1, sz.height)
            let spineY = h - 5.5
            let veilStops = spectrumStops(veilMode: true)
            let bloomStops = spectrumStops(veilMode: true, opacityScale: 0.72)
            let spineStops = spectrumStops(veilMode: false)

            // 1. Borderless 4-edge dissolving aurora mist (horizontal edge-fade baked into stops; 1 vertical mask)
            ctx.drawLayer { layer in
                layer.fill(
                    Path(CGRect(origin: .zero, size: sz)),
                    with: .linearGradient(
                        Gradient(stops: veilStops),
                        startPoint: CGPoint(x: 0, y: 0),
                        endPoint: CGPoint(x: w, y: 0)
                    )
                )
                layer.blendMode = .destinationIn
                layer.fill(
                    Path(CGRect(origin: .zero, size: sz)),
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black.opacity(0.62), location: 0.36),
                            .init(color: .black, location: 0.76),
                            .init(color: .black.opacity(0.45), location: 0.90),
                            .init(color: .clear, location: 1.0),
                        ]),
                        startPoint: CGPoint(x: 0, y: 0),
                        endPoint: CGPoint(x: 0, y: h)
                    )
                )
            }

            // 2. Analytical Optical Dispersion Bloom (zero Gaussian blur filter & zero extra offscreen layer!)
            let outerBloomRect = CGRect(x: 4, y: spineY - 6.5, width: max(1, w - 8), height: 13)
            ctx.fill(
                Path(roundedRect: outerBloomRect, cornerRadius: 6.5),
                with: .linearGradient(
                    Gradient(stops: bloomStops),
                    startPoint: CGPoint(x: 0, y: spineY),
                    endPoint: CGPoint(x: w, y: spineY)
                )
            )
            let innerBloomRect = CGRect(x: 5, y: spineY - 3.6, width: max(1, w - 10), height: 7.2)
            ctx.fill(
                Path(roundedRect: innerBloomRect, cornerRadius: 3.6),
                with: .linearGradient(
                    Gradient(stops: veilStops),
                    startPoint: CGPoint(x: 0, y: spineY),
                    endPoint: CGPoint(x: w, y: spineY)
                )
            )

            // 3. Crisp Sculpted 3.2pt Continuous Prismatic Horizon Filament (single direct draw!)
            let spineRect = CGRect(x: 2, y: spineY - 1.6, width: max(1, w - 4), height: 3.2)
            ctx.fill(
                Path(roundedRect: spineRect, cornerRadius: 1.6),
                with: .linearGradient(
                    Gradient(stops: spineStops),
                    startPoint: CGPoint(x: 0, y: spineY),
                    endPoint: CGPoint(x: w, y: spineY)
                )
            )
        }
    }
}

private struct StressZoneSqueezeBar: View {
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let zoneMinutes: [(zone: StressZoneBand, minutes: Int)]
    let dayID: String
    @Binding var selectedZone: StressZoneBand?
    let numericRollRevealed: Bool
    let numericTrigger: Int
    let dark: Bool
    let onSelectHaptic: () -> Void

    private struct ZoneEntry: Identifiable {
        var id: StressZoneBand { zone }
        let zone: StressZoneBand
        let title: String
        let minutes: Int
        let color: Color
    }

    private static func formatMinutes(_ minutes: Int) -> String {
        let m = max(0, minutes)
        let h = m / 60
        let rem = m % 60
        if h > 0 && rem > 0 { return "\(h)h \(rem)m" }
        if h > 0 { return "\(h)h" }
        return "\(rem)m"
    }

    private var entries: [ZoneEntry] {
        zoneMinutes.map { item in
            ZoneEntry(
                zone: item.zone,
                title: item.zone.title,
                minutes: item.minutes,
                color: StressZonePalette.color(for: item.zone, dark: dark)
            )
        }
    }

    private func toggle(_ zone: StressZoneBand) {
        onSelectHaptic()
        CadenceMotion.run(.spring(response: 0.44, dampingFraction: 0.82), reduced: reduceMotion) {
            selectedZone = (selectedZone == zone) ? nil : zone
        }
    }

    var body: some View {
        let barEntries = entries
        let totalMinutes = max(1, barEntries.reduce(0) { $0 + $1.minutes })
        let selectedIdx = barEntries.firstIndex(where: { $0.zone == selectedZone })
        let hasActiveFocus = selectedIdx != nil

        GeometryReader { geo in
            let count = barEntries.count
            let availW = max(1, geo.size.width)
            let idleMinW = min(46.0, availW / CGFloat(max(1, count)))
            let idleFlexW = max(0, availW - idleMinW * CGFloat(count))
            let squeezedNeighborW = min(28.0, availW * 0.084)
            let expandedTargetW = count > 1
                ? max(idleMinW, availW - squeezedNeighborW * CGFloat(count - 1))
                : availW

            let widths: [CGFloat] = barEntries.enumerated().map { idx, entry in
                guard hasActiveFocus else {
                    return idleMinW + idleFlexW * CGFloat(Double(entry.minutes) / Double(totalMinutes))
                }
                return (selectedIdx == idx) ? expandedTargetW : squeezedNeighborW
            }

            let w0 = widths.indices.contains(0) ? widths[0] / availW : 0
            let w1 = widths.indices.contains(1) ? widths[1] / availW : 0
            let w2 = widths.indices.contains(2) ? widths[2] / availW : 0
            let w3 = widths.indices.contains(3) ? widths[3] / availW : 0

            ZStack {
                StressHorizonSpectrumCanvas(
                    w0: w0,
                    w1: w1,
                    w2: w2,
                    w3: w3,
                    zones: barEntries.map(\.zone),
                    selectedIndex: selectedIdx,
                    dark: dark
                )
                .allowsHitTesting(false)

                HStack(spacing: 0) {
                    ForEach(Array(barEntries.enumerated()), id: \.element.id) { idx, entry in
                        let isSelected = selectedIdx == idx
                        let blockW = widths[idx]
                        let pct = numericRollRevealed ? Int((Double(entry.minutes) / Double(totalMinutes) * 100.0).rounded()) : 0

                        Button {
                            toggle(entry.zone)
                        } label: {
                            ZStack {
                                if isSelected {
                                    HStack(spacing: 8) {
                                        HStack(spacing: 6) {
                                            Circle()
                                                .fill(entry.color)
                                                .frame(width: 6.5, height: 6.5)
                                            Text(entry.title)
                                                .font(.system(size: 14, weight: .bold))
                                                .foregroundStyle(CadenceStudioPalette.ink)
                                            Text("\(pct)%")
                                                .font(.system(size: 13.5, weight: .bold, design: .rounded).monospacedDigit())
                                                .foregroundStyle(entry.color)
                                        }

                                        Spacer(minLength: 4)

                                        Text(Self.formatMinutes(entry.minutes))
                                            .font(.system(size: 14.5, weight: .bold, design: .rounded).monospacedDigit())
                                            .foregroundStyle(CadenceStudioPalette.ink)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.82)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.bottom, 7)
                                    .transition(.opacity)
                                } else if !hasActiveFocus {
                                    if blockW >= 68 {
                                        HStack(spacing: 4) {
                                            Text(entry.title)
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(CadenceStudioPalette.ink.opacity(dark ? 0.90 : 0.86))
                                            Text("\(pct)%")
                                                .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
                                                .foregroundStyle(entry.color)
                                                .studioNumericBlur(trigger: numericTrigger, reduced: reduceMotion)
                                        }
                                        .padding(.horizontal, 4)
                                        .padding(.bottom, 7)
                                        .lineLimit(1)
                                    } else {
                                        Text("\(pct)%")
                                            .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
                                            .foregroundStyle(entry.color)
                                            .studioNumericBlur(trigger: numericTrigger, reduced: reduceMotion)
                                            .padding(.horizontal, 2)
                                            .padding(.bottom, 7)
                                            .lineLimit(1)
                                    }
                                } else {
                                    Circle()
                                        .fill(entry.color.opacity(0.82))
                                        .frame(width: 5.5, height: 5.5)
                                        .padding(.bottom, 7)
                                }
                            }
                            .frame(width: blockW, height: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(entry.title)，\(Self.formatMinutes(entry.minutes))，\(pct)%")
                    }
                }
            }
        }
        .frame(height: 48)
        .animation(reduceMotion ? nil : .spring(response: 0.44, dampingFraction: 0.82), value: selectedZone)
        .animation(reduceMotion ? nil : .spring(response: 0.46, dampingFraction: 0.80), value: dayID)
    }
}

// MARK: - Memoized Stress Hero Plot Geometry & 120Hz Coupled Spring Physics

private struct StressHeroDataSignature: Equatable {
    let dayID: String
    let dayStart: Date?
    let isToday: Bool
    let pointsCount: Int
    let firstTime: Date?
    let lastTime: Date?
    let lastScore: Int?
    let sleepCount: Int
    let sleepFirstStart: Date?
    let sleepAverageScore: Int?
}

@MainActor
private struct StressHeroPreparedData {
    let signature: StressHeroDataSignature
    let scoredPoints: [StressTrendPoint]
    let domainStart: Date
    let domainEnd: Date
    let domainSpan: TimeInterval
    let xFractions: [Double]
    let scores: [Int]
    let zones: [StressZoneBand]
    let tints: [Color]
    let runs: [[Int]]
    let activityXFractions: [CGFloat]
    let sleepBandFractions: [(startFrac: CGFloat, endFrac: CGFloat)]
    let curveSleepAverage: Int?
    let axisLabels: [String]
    let zoneMinutes: [(zone: StressZoneBand, minutes: Int)]

    func normalizedX(for date: Date) -> Double {
        min(1.0, max(0.0, date.timeIntervalSince(domainStart) / domainSpan))
    }

    func index(ofExactTime target: Date) -> Int? {
        var lo = 0
        var hi = scoredPoints.count - 1
        while lo <= hi {
            let mid = (lo + hi) >> 1
            let t = scoredPoints[mid].time
            if t == target { return mid }
            if t < target { lo = mid + 1 } else { hi = mid - 1 }
        }
        return nil
    }

    func nearestIndex(to fractionX: Double) -> Int? {
        guard !xFractions.isEmpty else { return nil }
        var lo = 0
        var hi = xFractions.count
        while lo < hi {
            let mid = (lo + hi) >> 1
            if xFractions[mid] < fractionX {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        if lo == 0 { return 0 }
        if lo >= xFractions.count { return xFractions.count - 1 }
        let prev = lo - 1
        return abs(xFractions[prev] - fractionX) <= abs(xFractions[lo] - fractionX) ? prev : lo
    }

    static func build(
        signature: StressHeroDataSignature,
        points: [StressTrendPoint],
        sleepIntervals: [StressSleepInterval],
        sleepAverageScore: Int?,
        dayStart: Date?,
        isToday: Bool
    ) -> StressHeroPreparedData {
        // Check if points are already monotonically sorted to avoid O(N log N) sort when already ordered
        var filtered: [StressTrendPoint] = []
        var activityTimes: [Date] = []
        filtered.reserveCapacity(points.count)
        var alreadySorted = true
        var lastT: Date = .distantPast
        for pt in points {
            if pt.score != nil {
                if pt.time < lastT { alreadySorted = false }
                lastT = pt.time
                filtered.append(pt)
            } else if pt.isActivityExcluded {
                activityTimes.append(pt.time)
            }
        }
        let scored = alreadySorted ? filtered : filtered.sorted { $0.time < $1.time }
        let sortedActivityTimes = activityTimes.sorted()

        let dStart: Date
        let dEnd: Date
        let labels: [String]
        let cal = Calendar.current
        if let dayStart {
            dStart = dayStart
            let noon = cal.date(byAdding: .hour, value: 12, to: dayStart) ?? dayStart.addingTimeInterval(43_200)
            let endOfDay = cal.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
            let latestRef = max(scored.last?.time ?? dayStart, sortedActivityTimes.last ?? dayStart)
            if isToday && latestRef <= noon {
                // Morning calendar-day window (00:00 -> 12:00) aligned 1:1 with StressWatch PRO
                dEnd = noon
                labels = ["00:00", "03:00", "06:00", "09:00", "12:00"]
            } else {
                dEnd = endOfDay
                labels = ["00:00", "06:00", "12:00", "18:00", "24:00"]
            }
        } else {
            let latest = scored.last?.time ?? points.last?.time ?? Date()
            let earliest = scored.first?.time ?? latest.addingTimeInterval(-86_400)
            let rawSpan = latest.timeIntervalSince(earliest)
            if rawSpan >= 6 * 3600 {
                dStart = max(latest.addingTimeInterval(-86_400), earliest.addingTimeInterval(-1200))
                dEnd = latest
            } else {
                dStart = latest.addingTimeInterval(-6 * 3600)
                dEnd = latest
            }
            let spanTmp = max(1.0, dEnd.timeIntervalSince(dStart))
            labels = (0...4).map { i in
                if i == 4 { return "现在" }
                let dt = dStart.addingTimeInterval(spanTmp * Double(i) / 4.0)
                return StudioDateFormatters.hourMinute.string(from: dt)
            }
        }
        let span = max(1.0, dEnd.timeIntervalSince(dStart))

        var xFracs: [Double] = []
        var pointScores: [Int] = []
        var pointZones: [StressZoneBand] = []
        var pointTints: [Color] = []
        xFracs.reserveCapacity(scored.count)
        pointScores.reserveCapacity(scored.count)
        pointZones.reserveCapacity(scored.count)
        pointTints.reserveCapacity(scored.count)

        var contiguousRuns: [[Int]] = []
        var currentRun: [Int] = []
        var actCursor = 0

        for (idx, pt) in scored.enumerated() {
            let s = pt.score ?? 26
            xFracs.append(min(1.0, max(0.0, pt.time.timeIntervalSince(dStart) / span)))
            pointScores.append(s)
            pointZones.append(StressZoneBand.from(score: s))
            pointTints.append(CadencePulseCompanionView.companionTint(for: StressGrade.from(score: s)))

            if idx > 0 {
                let prev = scored[idx - 1]
                let gap = pt.time.timeIntervalSince(prev.time)
                let maxBridge = max(prev.lifetime * 2.4, 48 * 60)
                // Break curve cleanly across activity-excluded slots so walking/exercise gaps never draw fake bridges
                while actCursor < sortedActivityTimes.count && sortedActivityTimes[actCursor] <= prev.time {
                    actCursor += 1
                }
                let hasActivityBetween = actCursor < sortedActivityTimes.count && sortedActivityTimes[actCursor] < pt.time
                if gap > maxBridge || hasActivityBetween {
                    contiguousRuns.append(currentRun)
                    currentRun = []
                }
            }
            currentRun.append(idx)
        }
        if !currentRun.isEmpty {
            contiguousRuns.append(currentRun)
        }

        let activityFracs: [CGFloat] = sortedActivityTimes.compactMap { t in
            guard t >= dStart && t <= dEnd else { return nil }
            return CGFloat(min(1.0, max(0.0, t.timeIntervalSince(dStart) / span)))
        }

        let rawBands: [(start: Date, end: Date)] = {
            let explicit: [(start: Date, end: Date)] = sleepIntervals.compactMap { seg in
                guard seg.isAsleep else { return nil }
                let s = max(dStart, seg.startDate)
                let e = min(dEnd, seg.endDate)
                guard e.timeIntervalSince(s) >= 120 else { return nil }
                return (s, e)
            }
            if !explicit.isEmpty { return explicit }

            let sleepingPts = scored.filter(\.isSleeping)
            guard !sleepingPts.isEmpty else { return [] }
            var bands: [(start: Date, end: Date)] = []
            var curStart = sleepingPts[0].time.addingTimeInterval(-180)
            var curEnd = sleepingPts[0].time.addingTimeInterval(180)
            for pt in sleepingPts.dropFirst() {
                if pt.time.timeIntervalSince(curEnd) <= 30 * 60 {
                    curEnd = pt.time.addingTimeInterval(180)
                } else {
                    bands.append((max(dStart, curStart), min(dEnd, curEnd)))
                    curStart = pt.time.addingTimeInterval(-180)
                    curEnd = pt.time.addingTimeInterval(180)
                }
            }
            bands.append((max(dStart, curStart), min(dEnd, curEnd)))
            return bands.filter { $0.end > $0.start }
        }()

        let bandFracs: [(startFrac: CGFloat, endFrac: CGFloat)] = rawBands.map { b in
            (
                CGFloat(min(1.0, max(0.0, b.start.timeIntervalSince(dStart) / span))),
                CGFloat(min(1.0, max(0.0, b.end.timeIntervalSince(dStart) / span)))
            )
        }

        let resolvedSleepAvg: Int? = {
            if let sleepAverageScore { return sleepAverageScore }
            var sum = 0
            var count = 0
            for pt in scored where pt.isSleeping {
                if let s = pt.score { sum += s; count += 1 }
            }
            guard count > 0 else { return nil }
            return Int((Double(sum) / Double(count)).rounded())
        }()

        let cadenceMin = max(1, Int(StressRealtimeEngine.cadence / 60))
        let hasAwake = scored.contains { !$0.isSleeping }
        var countsByZone: [StressZoneBand: Int] = [:]
        for (idx, pt) in scored.enumerated() {
            if hasAwake && pt.isSleeping { continue }
            countsByZone[pointZones[idx], default: 0] += 1
        }
        let zMinutes: [(zone: StressZoneBand, minutes: Int)] = StressZoneBand.allCases.compactMap { zone in
            guard let c = countsByZone[zone], c > 0 else { return nil }
            return (zone, c * cadenceMin)
        }

        return StressHeroPreparedData(
            signature: signature,
            scoredPoints: scored,
            domainStart: dStart,
            domainEnd: dEnd,
            domainSpan: span,
            xFractions: xFracs,
            scores: pointScores,
            zones: pointZones,
            tints: pointTints,
            runs: contiguousRuns,
            activityXFractions: activityFracs,
            sleepBandFractions: bandFracs,
            curveSleepAverage: resolvedSleepAvg,
            axisLabels: labels,
            zoneMinutes: zMinutes
        )
    }
}

@MainActor
private final class StressHeroPlotMemo {
    private var cached: StressHeroPreparedData?

    func resolve(
        dayID: String,
        dayStart: Date?,
        isToday: Bool,
        points: [StressTrendPoint],
        sleepIntervals: [StressSleepInterval],
        sleepAverageScore: Int?
    ) -> StressHeroPreparedData {
        let sig = StressHeroDataSignature(
            dayID: dayID,
            dayStart: dayStart,
            isToday: isToday,
            pointsCount: points.count,
            firstTime: points.first?.time,
            lastTime: points.last?.time,
            lastScore: points.last?.score,
            sleepCount: sleepIntervals.count,
            sleepFirstStart: sleepIntervals.first?.startDate,
            sleepAverageScore: sleepAverageScore
        )
        if let existing = cached, existing.signature == sig {
            return existing
        }
        let built = StressHeroPreparedData.build(
            signature: sig,
            points: points,
            sleepIntervals: sleepIntervals,
            sleepAverageScore: sleepAverageScore,
            dayStart: dayStart,
            isToday: isToday
        )
        cached = built
        return built
    }
}

private final class StressWaveFieldSimulation {
    struct NodeParticle {
        var focus: Double = 0.0
        var vFocus: Double = 0.0
        var alpha: Double = 0.96
        var vAlpha: Double = 0.0
        var scale: Double = 1.0
        var vScale: Double = 0.0
        var liftY: Double = 0.0
        var vLiftY: Double = 0.0
    }

    struct Ripple {
        let originFrac: Double
        let startTime: TimeInterval
        let amplitude: Double
    }

    var particles: [NodeParticle] = []
    var ripples: [Ripple] = []

    private(set) var beamX: Double = 0.5
    private var vBeamX: Double = 0.0

    private(set) var beamYNorm: Double = 0.42
    private var vBeamYNorm: Double = 0.0

    private(set) var beamPresence: Double = 0.0
    private var vBeamPresence: Double = 0.0

    private(set) var beamR: Double = 0.36
    private var vBeamR: Double = 0.0
    private(set) var beamG: Double = 0.64
    private var vBeamG: Double = 0.0
    private(set) var beamB: Double = 1.00
    private var vBeamB: Double = 0.0

    private var syncedSignature: String = ""
    private var lastStepTime: TimeInterval = 0

    func ensureSynced(dayID: String, count: Int, dark: Bool) {
        let sig = "\(dayID)#\(count)"
        if syncedSignature != sig || particles.count != count {
            syncedSignature = sig
            particles = Array(repeating: NodeParticle(), count: count)
            ripples.removeAll()
            beamPresence = 0
            vBeamPresence = 0
            let rgb = StressZonePalette.rgb(for: .daily, dark: dark)
            beamR = rgb.0; beamG = rgb.1; beamB = rgb.2
            vBeamR = 0; vBeamG = 0; vBeamB = 0
            lastStepTime = 0
        }
    }

    func snapBeamIfEntering(to frac: Double, score: Int, dark: Bool) {
        if beamPresence < 0.06 {
            beamX = frac
            vBeamX = 0
            beamYNorm = min(1.0, max(0.0, Double(score) / 100.0))
            vBeamYNorm = 0
            let rgb = StressZonePalette.rgb(for: StressZoneBand.from(score: score), dark: dark)
            beamR = rgb.0; beamG = rgb.1; beamB = rgb.2
            vBeamR = 0; vBeamG = 0; vBeamB = 0
        }
    }

    func emitRipple(at frac: Double, now: TimeInterval, amplitude: Double = 0.44) {
        ripples.removeAll { now - $0.startTime > 0.65 }
        if ripples.count >= 5 { ripples.removeFirst() }
        ripples.append(Ripple(originFrac: min(1, max(0, frac)), startTime: now, amplitude: amplitude))
    }

    func advance(
        to now: TimeInterval,
        dayID: String,
        prepared: StressHeroPreparedData,
        focusedIndex: Int?,
        highlightedZone: StressZoneBand?,
        dark: Bool,
        reducedMotion: Bool
    ) {
        let n = prepared.scoredPoints.count
        ensureSynced(dayID: dayID, count: n, dark: dark)
        guard n > 0 else { return }

        let isInspecting = focusedIndex != nil
        let targetPresence: Double = isInspecting ? 1.0 : 0.0

        let targetBeamX: Double
        let targetBeamYNorm: Double
        let targetZone: StressZoneBand
        if let fIdx = focusedIndex, fIdx >= 0 && fIdx < n {
            targetBeamX = prepared.xFractions[fIdx]
            targetBeamYNorm = min(1.0, max(0.0, Double(prepared.scores[fIdx]) / 100.0))
            targetZone = prepared.zones[fIdx]
        } else {
            targetBeamX = beamX
            targetBeamYNorm = beamYNorm
            targetZone = highlightedZone ?? .daily
        }
        let targetRGB = StressZonePalette.rgb(for: targetZone, dark: dark)

        if reducedMotion || lastStepTime == 0 {
            lastStepTime = now
            if reducedMotion {
                beamX = targetBeamX
                beamYNorm = targetBeamYNorm
                beamPresence = targetPresence
                beamR = targetRGB.0; beamG = targetRGB.1; beamB = targetRGB.2
                for i in 0..<n {
                    let isHit = focusedIndex == i
                    let matchesZone = highlightedZone == prepared.zones[i]
                    particles[i].focus = isHit ? 1.0 : (matchesZone ? 0.72 : 0.0)
                    particles[i].scale = isHit ? 1.32 : 1.0
                    particles[i].liftY = isHit ? -2.2 : 0.0
                    if isInspecting {
                        particles[i].alpha = isHit ? 1.0 : 0.36
                    } else if highlightedZone != nil {
                        particles[i].alpha = matchesZone ? 1.0 : 0.24
                    } else {
                        particles[i].alpha = 0.96
                    }
                }
                return
            }
        }

        let rawDt = now - lastStepTime
        lastStepTime = now
        guard rawDt > 0.0001 else { return }
        let clampedDt = min(rawDt, 1.0 / 28.0)
        let subSteps = max(1, Int(ceil(clampedDt / (1.0 / 120.0))))
        let dt = clampedDt / Double(subSteps)

        ripples.removeAll { now - $0.startTime > 0.65 }
        let hasRipples = !ripples.isEmpty
        let invBeamSigma2 = 1.0 / (0.068 * 0.068)
        let invRippleSigma2 = 1.0 / (0.065 * 0.065)

        for _ in 0..<subSteps {
            let ax = 420.0 * (targetBeamX - beamX) - 34.0 * vBeamX
            vBeamX += ax * dt
            beamX += vBeamX * dt

            let ay = 380.0 * (targetBeamYNorm - beamYNorm) - 32.0 * vBeamYNorm
            vBeamYNorm += ay * dt
            beamYNorm += vBeamYNorm * dt

            let ap = 300.0 * (targetPresence - beamPresence) - 28.0 * vBeamPresence
            vBeamPresence += ap * dt
            beamPresence = min(1.15, max(0.0, beamPresence + vBeamPresence * dt))

            let ar = 260.0 * (targetRGB.0 - beamR) - 28.0 * vBeamR
            let ag = 260.0 * (targetRGB.1 - beamG) - 28.0 * vBeamG
            let ab = 260.0 * (targetRGB.2 - beamB) - 28.0 * vBeamB
            vBeamR += ar * dt; beamR += vBeamR * dt
            vBeamG += ag * dt; beamG += vBeamG * dt
            vBeamB += ab * dt; beamB += vBeamB * dt

            let hasBeam = beamPresence > 0.002

            for i in 0..<n {
                let xFrac = prepared.xFractions[i]
                let proximity: Double
                if hasBeam {
                    let dist = xFrac - beamX
                    proximity = beamPresence * exp(-(dist * dist) * invBeamSigma2)
                } else {
                    proximity = 0.0
                }

                var rippleWave = 0.0
                if hasRipples {
                    for rp in ripples {
                        let age = max(0.0, now - rp.startTime)
                        let d = abs(xFrac - rp.originFrac) - age * 1.85
                        rippleWave += exp(-(d * d) * invRippleSigma2 - age * 4.4) * rp.amplitude
                    }
                }

                let isHit = isInspecting && (focusedIndex == i)
                let matchesZone = highlightedZone == prepared.zones[i]

                let tgtFocus: Double = {
                    if isInspecting { return isHit ? 1.0 : min(0.45, proximity * 0.45) }
                    if highlightedZone != nil { return matchesZone ? 0.78 : 0.0 }
                    return 0.0
                }()

                let tgtAlpha: Double = {
                    if isInspecting { return isHit ? 1.0 : (0.36 + 0.34 * proximity) }
                    if highlightedZone != nil { return matchesZone ? 1.0 : 0.24 }
                    return 0.96
                }()

                let tgtScale: Double = {
                    let base: Double
                    if isInspecting {
                        base = isHit ? 1.34 : (0.94 + 0.20 * proximity)
                    } else if highlightedZone != nil {
                        base = matchesZone ? 1.15 : 0.90
                    } else {
                        base = 1.0
                    }
                    return base + rippleWave * 0.18
                }()

                let tgtLiftY: Double = (isHit ? -2.4 : (-0.9 * proximity)) - rippleWave * 2.4

                var p = particles[i]
                let af = 310.0 * (tgtFocus - p.focus) - 23.0 * p.vFocus
                p.vFocus += af * dt
                p.focus = max(0.0, p.focus + p.vFocus * dt)

                let aa = 260.0 * (tgtAlpha - p.alpha) - 28.0 * p.vAlpha
                p.vAlpha += aa * dt
                p.alpha = min(1.0, max(0.12, p.alpha + p.vAlpha * dt))

                let asc = 300.0 * (tgtScale - p.scale) - 20.5 * p.vScale
                p.vScale += asc * dt
                p.scale = max(0.65, p.scale + p.vScale * dt)

                let aly = 290.0 * (tgtLiftY - p.liftY) - 20.0 * p.vLiftY
                p.vLiftY += aly * dt
                p.liftY += p.vLiftY * dt

                particles[i] = p
            }
        }
    }

    func isSettled(now: TimeInterval, isInspecting: Bool) -> Bool {
        if !ripples.allSatisfy({ now - $0.startTime > 0.62 }) { return false }
        let tgtPres = isInspecting ? 1.0 : 0.0
        if abs(beamPresence - tgtPres) > 0.004 || abs(vBeamPresence) > 0.004 || abs(vBeamX) > 0.004 || abs(vBeamYNorm) > 0.004 {
            return false
        }
        for p in particles {
            if abs(p.vFocus) > 0.005 || abs(p.vScale) > 0.005 || abs(p.vAlpha) > 0.005 || abs(p.vLiftY) > 0.02 {
                return false
            }
        }
        return true
    }
}

private struct StressOpenCanvasHero: View {
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let reading: StressFocusedReading
    let points: [StressTrendPoint]
    let sleepIntervals: [StressSleepInterval]
    let sleepAverageScore: Int?
    let dayID: String
    let dayStart: Date?
    var isToday: Bool = false
    let selectedTime: Date?
    @Binding var highlightedZone: StressZoneBand?
    @Binding var isBreathingMode: Bool
    let orbFocusPoint: CGPoint
    let numericRollRevealed: Bool
    let numericTrigger: Int
    var dayNumericTrigger: Int = 0
    let isActive: Bool
    let entranceToken: Int
    let animationToken: Int
    let dark: Bool
    let onScrubHaptic: () -> Void
    let onPressHaptic: () -> Void
    let onSelectPoint: (StressTrendPoint?, Double) -> Void
    let onResetFocus: () -> Void

    @State private var plotMemo = StressHeroPlotMemo()
    @State private var sim = StressWaveFieldSimulation()
    @State private var isSimulating = false
    @State private var simWakeToken = 0
    @State private var revealStartTime: TimeInterval = 0
    @State private var isRevealAnimating = false
    @State private var lastScrubbedTime: Date? = nil

    private let revealTotalDuration: TimeInterval = 0.88

    private var isInspecting: Bool {
        selectedTime != nil
    }

    private var activeZoneBand: StressZoneBand {
        if let hz = highlightedZone { return hz }
        if let score = reading.score { return StressZoneBand.from(score: score) }
        return .daily
    }

    private var activeAuraPrimaryColor: Color {
        if isBreathingMode { return CadenceStudioPalette.electricViolet }
        return StressZonePalette.color(for: activeZoneBand, dark: dark)
    }

    private var activeAuraSecondaryColor: Color {
        if isBreathingMode { return CadenceStudioPalette.mintCalm }
        switch activeZoneBand {
        case .relaxed: return CadenceStudioPalette.skyBalance
        case .daily: return CadenceStudioPalette.mintCalm
        case .elevated: return CadenceStudioPalette.skyBalance
        case .overload: return CadenceStudioPalette.tangerine
        }
    }

    private func wakeSimulation() {
        isSimulating = true
        simWakeToken &+= 1
    }

    private func triggerReveal() {
        guard !reduceMotion, isActive else {
            isRevealAnimating = false
            return
        }
        revealStartTime = Date.timeIntervalSinceReferenceDate
        isRevealAnimating = true
    }

    private func handleTap(at pt: CGPoint, width w: CGFloat, prepared: StressHeroPreparedData) {
        guard !prepared.scoredPoints.isEmpty else { return }
        if highlightedZone != nil {
            highlightedZone = nil
        }
        let frac = min(1.0, max(0.0, Double(pt.x / max(1, w))))
        guard let hitIdx = prepared.nearestIndex(to: frac) else { return }
        let hit = prepared.scoredPoints[hitIdx]
        let hitFrac = prepared.xFractions[hitIdx]
        if selectedTime == hit.time {
            lastScrubbedTime = nil
            sim.emitRipple(at: hitFrac, now: Date.timeIntervalSinceReferenceDate, amplitude: 0.36)
            onScrubHaptic()
            onSelectPoint(nil, 0.5)
            wakeSimulation()
            return
        }
        sim.ensureSynced(dayID: dayID, count: prepared.scoredPoints.count, dark: dark)
        sim.snapBeamIfEntering(to: hitFrac, score: prepared.scores[hitIdx], dark: dark)
        sim.emitRipple(at: hitFrac, now: Date.timeIntervalSinceReferenceDate, amplitude: 0.52)
        lastScrubbedTime = hit.time
        onScrubHaptic()
        onSelectPoint(hit, hitFrac)
        wakeSimulation()
    }

    private func handleScrub(at pt: CGPoint, width w: CGFloat, prepared: StressHeroPreparedData) {
        guard isInspecting, !prepared.scoredPoints.isEmpty else { return }
        let frac = min(1.0, max(0.0, Double(pt.x / max(1, w))))
        guard let hitIdx = prepared.nearestIndex(to: frac) else { return }
        let hit = prepared.scoredPoints[hitIdx]
        guard hit.time != lastScrubbedTime else { return }
        let hitFrac = prepared.xFractions[hitIdx]
        lastScrubbedTime = hit.time
        sim.emitRipple(at: hitFrac, now: Date.timeIntervalSinceReferenceDate, amplitude: 0.42)
        onScrubHaptic()
        onSelectPoint(hit, hitFrac)
        wakeSimulation()
    }

    private func exitInspect(haptic: Bool, prepared: StressHeroPreparedData) {
        guard isInspecting else { return }
        if haptic { onScrubHaptic() }
        if let t = selectedTime {
            sim.emitRipple(at: prepared.normalizedX(for: t), now: Date.timeIntervalSinceReferenceDate, amplitude: 0.34)
        }
        lastScrubbedTime = nil
        onSelectPoint(nil, 0.5)
        wakeSimulation()
    }

    var body: some View {
        let prepared = plotMemo.resolve(
            dayID: dayID,
            dayStart: dayStart,
            isToday: isToday,
            points: points,
            sleepIntervals: sleepIntervals,
            sleepAverageScore: sleepAverageScore
        )
        let focusedIdx = selectedTime.flatMap { prepared.index(ofExactTime: $0) }
        let labelGutter: CGFloat = 28
        let waveHeight: CGFloat = 188
        let activeNormX: CGFloat = focusedIdx.map { CGFloat(prepared.xFractions[$0] - 0.5) * 0.72 } ?? 0.14
        let tint = isBreathingMode
            ? CadenceStudioPalette.electricViolet
            : CadencePulseCompanionView.companionTint(for: reading.grade)

        ZStack {
            // 0. Dual-Layer Diffused Aura Backdrop (Single-pass RadialGradient — zero offscreen Gaussian blur!)
            GeometryReader { auraGeo in
                let w = auraGeo.size.width
                let h = auraGeo.size.height
                ZStack {
                    Ellipse()
                        .fill(
                            RadialGradient(
                                stops: [
                                    .init(color: activeAuraPrimaryColor.opacity(dark ? 0.26 : 0.15), location: 0.0),
                                    .init(color: activeAuraPrimaryColor.opacity(dark ? 0.13 : 0.075), location: 0.44),
                                    .init(color: activeAuraPrimaryColor.opacity(dark ? 0.04 : 0.02), location: 0.75),
                                    .init(color: .clear, location: 1.0),
                                ],
                                center: .center,
                                startRadius: 0,
                                endRadius: max(w, h) * 0.48
                            )
                        )
                        .frame(width: w * 0.96, height: h * 0.88)
                        .offset(x: isBreathingMode ? 0 : activeNormX * w, y: -8)

                    Ellipse()
                        .fill(
                            RadialGradient(
                                stops: [
                                    .init(color: activeAuraSecondaryColor.opacity(dark ? 0.17 : 0.10), location: 0.0),
                                    .init(color: activeAuraSecondaryColor.opacity(dark ? 0.08 : 0.045), location: 0.48),
                                    .init(color: .clear, location: 1.0),
                                ],
                                center: .center,
                                startRadius: 0,
                                endRadius: max(w, h) * 0.38
                            )
                        )
                        .frame(width: w * 0.76, height: h * 0.72)
                        .offset(x: isBreathingMode ? 18 : (-activeNormX * w * 0.65 - 24), y: 24)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(reduceMotion ? nil : .spring(response: 0.62, dampingFraction: 0.78), value: isBreathingMode)
                .animation(reduceMotion ? nil : .spring(response: 0.62, dampingFraction: 0.78), value: activeZoneBand)
            }
            .allowsHitTesting(false)

            if isBreathingMode {
                // Open-Canvas 4-1-4 Breathing Stage (~344pt, Zero Box!)
                VStack(spacing: 14) {
                    HStack {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(CadenceStudioPalette.electricViolet)
                                .frame(width: 6.5, height: 6.5)
                            Text("呼吸引导")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                        }
                        Spacer()
                        subtleBreathingPill
                    }

                    Spacer(minLength: 0)

                    CadencePulseCompanionView(
                        grade: reading.grade,
                        breathingActive: true,
                        focusTarget: .zero,
                        size: 148,
                        isActive: isActive,
                        entranceToken: entranceToken,
                        onTapCompanion: onPressHaptic
                    )

                    Text("4 秒吸 · 1 秒屏 · 4 秒呼")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)

                    Spacer(minLength: 0)
                }
                .frame(minHeight: 342)
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
            } else {
                VStack(spacing: 12) {
                    // 1. Open-Canvas Floating Readout + 3D Tactile Companion (Zero Card Box!)
                    HStack(alignment: .center, spacing: 8) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                if reading.isSleeping {
                                    Image(systemName: "moon.fill")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                                } else {
                                    Circle()
                                        .fill(tint)
                                        .frame(width: 6.5, height: 6.5)
                                }
                                Text(reading.grade?.label ?? "状态")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundStyle(reading.grade == nil ? CadenceStudioPalette.secondaryInk : tint)
                                Text("·")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.5))
                                Text(
                                    selectedTime.map { StudioDateFormatters.hourMinute.string(from: $0) + " · " + reading.source }
                                        ?? reading.source
                                )
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                .lineLimit(1)
                            }

                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                if let score = reading.score {
                                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                                        Text(numericRollRevealed ? "\(score)" : "0")
                                            .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                                            .foregroundStyle(CadenceStudioPalette.ink)
                                            .contentTransition(.numericText())
                                            .studioNumericBlur(trigger: numericTrigger, reduced: reduceMotion)
                                        Text("%")
                                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                    }
                                } else {
                                    Text("—")
                                        .font(.system(size: 36, weight: .bold, design: .rounded))
                                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                }

                                if isInspecting || highlightedZone != nil {
                                    Button {
                                        onResetFocus()
                                    } label: {
                                        HStack(spacing: 4) {
                                            Text("还原")
                                                .font(.system(size: 11, weight: .bold))
                                            Image(systemName: "xmark")
                                                .font(.system(size: 8.5, weight: .bold))
                                        }
                                        .foregroundStyle(CadenceStudioPalette.ink)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4.5)
                                        .background(.ultraThinMaterial, in: Capsule())
                                        .overlay {
                                            Capsule().strokeBorder(tint.opacity(0.42), lineWidth: 0.85)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                                } else {
                                    subtleBreathingPill
                                }
                            }
                        }

                        Spacer(minLength: 4)

                        CadencePulseCompanionView(
                            grade: reading.grade,
                            breathingActive: false,
                            focusTarget: orbFocusPoint,
                            size: 74,
                            isActive: isActive,
                            entranceToken: entranceToken,
                            onTapCompanion: {
                                onPressHaptic()
                                if isInspecting || highlightedZone != nil {
                                    onResetFocus()
                                }
                            }
                        )
                        .frame(width: 96, height: 80)
                    }

                    // 2. Heroic Unboxed 120Hz Stress Waveform Field (Zero offscreen drawLayer allocations!)
                    if !prepared.scoredPoints.isEmpty {
                        VStack(spacing: 8) {
                            HStack(alignment: .top, spacing: 6) {
                                VStack(spacing: 0) {
                                    ForEach(
                                        [
                                            (zone: StressZoneBand.overload, label: "高压"),
                                            (zone: StressZoneBand.elevated, label: "偏高"),
                                            (zone: StressZoneBand.daily, label: "日常"),
                                            (zone: StressZoneBand.relaxed, label: "放松"),
                                        ],
                                        id: \.zone
                                    ) { row in
                                        let matched = activeZoneBand == row.zone && (isInspecting || highlightedZone != nil)
                                        let c = StressZonePalette.color(for: row.zone, dark: dark)
                                        Text(row.label)
                                            .font(.system(size: 10.5, weight: matched ? .bold : .semibold, design: .rounded))
                                            .foregroundStyle(matched ? c : CadenceStudioPalette.secondaryInk.opacity(0.72))
                                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                                    }
                                }
                                .frame(width: labelGutter, height: waveHeight)

                                TimelineView(.animation(minimumInterval: 1.0 / 120.0, paused: (!isRevealAnimating && !isSimulating) || !isActive || reduceMotion)) { context in
                                    let now = context.date.timeIntervalSinceReferenceDate
                                    let elapsed = isRevealAnimating ? max(0.0, now - revealStartTime) : revealTotalDuration
                                    let revealProgress: CGFloat = isRevealAnimating && !reduceMotion
                                        ? CGFloat(min(1.0, max(0.0, 1.0 - pow(1.0 - min(1.0, elapsed / revealTotalDuration), 3.0))))
                                        : 1.0

                                    GeometryReader { geo in
                                        let w = geo.size.width

                                        Canvas { ctx, sz in
                                            let useSim = isSimulating || isInspecting || highlightedZone != nil
                                            if useSim {
                                                sim.advance(
                                                    to: now,
                                                    dayID: dayID,
                                                    prepared: prepared,
                                                    focusedIndex: focusedIdx,
                                                    highlightedZone: highlightedZone,
                                                    dark: dark,
                                                    reducedMotion: reduceMotion
                                                )
                                            }

                                            let topPad: CGFloat = 10
                                            let bottomPad: CGFloat = 8
                                            let plotW = max(1, sz.width)
                                            let plotH = max(1, sz.height - topPad - bottomPad)
                                            let baselineY = topPad + plotH

                                            func yPos(_ score: Double) -> CGFloat {
                                                let norm = CGFloat(min(100, max(0, score)) / 100.0)
                                                return topPad + (1.0 - norm) * plotH
                                            }

                                            // Edge-dissolved horizontal physiological guides (25, 50, 75 — industry standard)
                                            let guidePeak = dark ? Color.white.opacity(0.075) : CadenceStudioPalette.charcoal.opacity(0.065)
                                            let guideGrad = Gradient(stops: [
                                                .init(color: .clear, location: 0.0),
                                                .init(color: guidePeak, location: 0.10),
                                                .init(color: guidePeak, location: 0.90),
                                                .init(color: .clear, location: 1.0),
                                            ])
                                            for level in [75.0, 50.0, 25.0] {
                                                let gy = yPos(level)
                                                var guide = Path()
                                                guide.move(to: CGPoint(x: 0, y: gy))
                                                guide.addLine(to: CGPoint(x: plotW, y: gy))
                                                ctx.stroke(
                                                    guide,
                                                    with: .linearGradient(guideGrad, startPoint: CGPoint(x: 0, y: gy), endPoint: CGPoint(x: plotW, y: gy)),
                                                    lineWidth: 0.8
                                                )
                                            }

                                            // In-place scissor clip ONLY during the 0.88s entrance reveal (zero offscreen bitmap allocation!)
                                            var waveCtx = ctx
                                            if revealProgress < 0.999 {
                                                waveCtx.clip(to: Path(CGRect(x: 0, y: 0, width: plotW * revealProgress + 6, height: sz.height)))
                                            }

                                            // Subtle muted-grey vertical markers for activity/motion-excluded time slots (aligns with StressWatch PRO)
                                            if !prepared.activityXFractions.isEmpty {
                                                let actW = max(3.0, min(5.0, plotW / 86.0))
                                                let actH = plotH * 0.44 * revealProgress
                                                let actTop = baselineY - actH
                                                let actColor = CadenceStudioPalette.secondaryInk
                                                for frac in prepared.activityXFractions {
                                                    let ax = frac * plotW
                                                    let rect = CGRect(x: ax - actW * 0.5, y: actTop, width: actW, height: max(2, actH))
                                                    waveCtx.fill(
                                                        Path(roundedRect: rect, cornerRadius: actW * 0.5),
                                                        with: .linearGradient(
                                                            Gradient(colors: [
                                                                actColor.opacity(dark ? 0.24 : 0.17),
                                                                actColor.opacity(dark ? 0.06 : 0.04),
                                                            ]),
                                                            startPoint: CGPoint(x: ax, y: actTop),
                                                            endPoint: CGPoint(x: ax, y: baselineY)
                                                        )
                                                    )
                                                }
                                            }

                                            // Soft edge-feathered nocturnal sleep backdrop band + moon glyph behind grade-colored curve
                                            let sleepTint = CadenceStudioPalette.violetAdaptive
                                            let bandPeak = dark ? 0.145 : 0.088
                                            let bandMid = dark ? 0.105 : 0.064
                                            let edgeStroke = dark ? 0.22 : 0.14
                                            for band in prepared.sleepBandFractions {
                                                let x0 = band.startFrac * plotW
                                                let x1 = band.endFrac * plotW
                                                let bw = x1 - x0
                                                guard bw >= 2.5 else { continue }
                                                let bandRect = CGRect(x: x0, y: topPad - 2, width: bw, height: plotH + 4)
                                                waveCtx.fill(
                                                    Path(roundedRect: bandRect, cornerRadius: min(10, bw * 0.35)),
                                                    with: .linearGradient(
                                                        Gradient(stops: [
                                                            .init(color: .clear, location: 0.0),
                                                            .init(color: sleepTint.opacity(bandPeak), location: 0.16),
                                                            .init(color: sleepTint.opacity(bandMid), location: 0.80),
                                                            .init(color: .clear, location: 1.0),
                                                        ]),
                                                        startPoint: CGPoint(x: x0, y: topPad - 2),
                                                        endPoint: CGPoint(x: x0, y: baselineY + 2)
                                                    )
                                                )

                                                for edgeX in [x0, x1] where edgeX > 2.5 && edgeX < plotW - 2.5 {
                                                    var boundary = Path()
                                                    boundary.move(to: CGPoint(x: edgeX, y: topPad + 4))
                                                    boundary.addLine(to: CGPoint(x: edgeX, y: baselineY - 4))
                                                    waveCtx.stroke(
                                                        boundary,
                                                        with: .linearGradient(
                                                            Gradient(stops: [
                                                                .init(color: .clear, location: 0.0),
                                                                .init(color: sleepTint.opacity(edgeStroke), location: 0.25),
                                                                .init(color: sleepTint.opacity(edgeStroke), location: 0.75),
                                                                .init(color: .clear, location: 1.0),
                                                            ]),
                                                            startPoint: CGPoint(x: edgeX, y: topPad),
                                                            endPoint: CGPoint(x: edgeX, y: baselineY)
                                                        ),
                                                        style: StrokeStyle(lineWidth: 0.75, dash: [2.5, 2.5])
                                                    )
                                                }

                                                if bw >= 18 {
                                                    let moonX = min(x1 - 9, x0 + 10)
                                                    waveCtx.draw(
                                                        Text(Image(systemName: "moon.stars.fill"))
                                                            .font(.system(size: 8.5, weight: .semibold))
                                                            .foregroundStyle(sleepTint.opacity(dark ? 0.78 : 0.62)),
                                                        at: CGPoint(x: moonX, y: topPad + 7)
                                                    )
                                                }
                                            }

                                            // Single-pass spline computation shared by both aurora area fill and per-segment curve stroke!
                                            let peakAlpha: Double = (highlightedZone != nil || isInspecting)
                                                ? (dark ? 0.22 : 0.15)
                                                : (dark ? 0.30 : 0.20)
                                            let midAlpha: Double = dark ? 0.13 : 0.09
                                            let areaShading: GraphicsContext.Shading = .linearGradient(
                                                Gradient(stops: [
                                                    .init(color: CadenceStudioPalette.coralOverload.opacity(peakAlpha), location: 0.0),
                                                    .init(color: CadenceStudioPalette.tangerine.opacity(peakAlpha * 0.85), location: 0.34),
                                                    .init(color: CadenceStudioPalette.skyBalance.opacity(midAlpha), location: 0.64),
                                                    .init(color: CadenceStudioPalette.mintCalm.opacity(midAlpha * 0.60), location: 0.88),
                                                    .init(color: .clear, location: 1.0),
                                                ]),
                                                startPoint: CGPoint(x: 0, y: topPad),
                                                endPoint: CGPoint(x: 0, y: baselineY)
                                            )

                                            for runIndices in prepared.runs {
                                                let coords: [CGPoint] = runIndices.map { i in
                                                    let x = CGFloat(prepared.xFractions[i]) * plotW
                                                    let lift = (useSim && i < sim.particles.count) ? CGFloat(sim.particles[i].liftY) : 0
                                                    let targetY = yPos(Double(prepared.scores[i])) + lift
                                                    let liveY = revealProgress < 0.999
                                                        ? (baselineY + (targetY - baselineY) * revealProgress)
                                                        : targetY
                                                    return CGPoint(x: x, y: liveY)
                                                }
                                                guard !coords.isEmpty else { continue }

                                                if coords.count == 1 {
                                                    let onlyIdx = runIndices[0]
                                                    let pAlpha = (useSim && onlyIdx < sim.particles.count) ? sim.particles[onlyIdx].alpha : 0.96
                                                    let c = prepared.tints[onlyIdx]
                                                    var stem = Path()
                                                    stem.move(to: coords[0])
                                                    stem.addLine(to: CGPoint(x: coords[0].x, y: baselineY))
                                                    waveCtx.stroke(
                                                        stem,
                                                        with: .linearGradient(
                                                            Gradient(colors: [c.opacity(0.65 * pAlpha), .clear]),
                                                            startPoint: coords[0],
                                                            endPoint: CGPoint(x: coords[0].x, y: baselineY)
                                                        ),
                                                        style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                                                    )
                                                    continue
                                                }

                                                let segs = SmoothCurveGeometry.segments(through: coords)
                                                let area = SmoothCurveGeometry.areaPath(segments: segs, baselineY: baselineY)
                                                waveCtx.fill(area, with: areaShading)

                                                for (localIdx, seg) in segs.enumerated() {
                                                    let iA = runIndices[localIdx]
                                                    let iB = runIndices[localIdx + 1]
                                                    let ptA = prepared.scoredPoints[iA]
                                                    let ptB = prepared.scoredPoints[iB]
                                                    let pAAlpha = (useSim && iA < sim.particles.count) ? sim.particles[iA].alpha : 0.96
                                                    let pBAlpha = (useSim && iB < sim.particles.count) ? sim.particles[iB].alpha : 0.96
                                                    let pAFocus = (useSim && iA < sim.particles.count) ? sim.particles[iA].focus : 0.0
                                                    let pBFocus = (useSim && iB < sim.particles.count) ? sim.particles[iB].focus : 0.0
                                                    let segAlpha = max(pAAlpha, pBAlpha)
                                                    let focusBoost = max(pAFocus, pBFocus)
                                                    let isHeartOnly = ptA.kind == .heart || ptB.kind == .heart
                                                    let effAlpha = segAlpha * (isHeartOnly ? (dark ? 0.80 : 0.74) : 0.98)

                                                    let cA = prepared.tints[iA].opacity(effAlpha)
                                                    let cB = prepared.tints[iB].opacity(effAlpha)

                                                    var segPath = Path()
                                                    segPath.move(to: seg.from)
                                                    segPath.addCurve(to: seg.to, control1: seg.c1, control2: seg.c2)
                                                    waveCtx.stroke(
                                                        segPath,
                                                        with: .linearGradient(
                                                            Gradient(colors: [cA, cB]),
                                                            startPoint: seg.from,
                                                            endPoint: seg.to
                                                        ),
                                                        style: StrokeStyle(
                                                            lineWidth: (isHeartOnly ? 2.0 : 2.4) + CGFloat(focusBoost) * 0.7,
                                                            lineCap: .round,
                                                            dash: isHeartOnly ? [4.5, 3.5] : []
                                                        )
                                                    )
                                                }
                                            }

                                            // Luminous spring-driven pearl anchors for HRV measured points
                                            for (i, pt) in prepared.scoredPoints.enumerated() where pt.kind == .measured {
                                                let hasP = useSim && i < sim.particles.count
                                                let pAlpha = hasP ? sim.particles[i].alpha : 0.96
                                                let pFocus = hasP ? sim.particles[i].focus : 0.0
                                                let pScale = hasP ? CGFloat(sim.particles[i].scale) : 1.0
                                                let pLift = hasP ? CGFloat(sim.particles[i].liftY) : 0.0

                                                let x = CGFloat(prepared.xFractions[i]) * plotW
                                                let targetY = yPos(Double(prepared.scores[i])) + pLift
                                                let y = revealProgress < 0.999
                                                    ? (baselineY + (targetY - baselineY) * revealProgress)
                                                    : targetY
                                                let color = prepared.tints[i]

                                                let haloR = (5.6 + CGFloat(pFocus) * 3.8) * pScale
                                                waveCtx.fill(
                                                    Path(ellipseIn: CGRect(x: x - haloR, y: y - haloR, width: haloR * 2, height: haloR * 2)),
                                                    with: .color(color.opacity((dark ? 0.28 : 0.18) * pAlpha + 0.16 * pFocus))
                                                )
                                                let coreR = 3.4 * pScale
                                                waveCtx.fill(
                                                    Path(ellipseIn: CGRect(x: x - coreR, y: y - coreR, width: coreR * 2, height: coreR * 2)),
                                                    with: .color(color.opacity(pAlpha))
                                                )
                                                let innerR = 1.4 * pScale
                                                waveCtx.fill(
                                                    Path(ellipseIn: CGRect(x: x - innerR, y: y - innerR, width: innerR * 2, height: innerR * 2)),
                                                    with: .color(CadenceStudioPalette.canvas)
                                                )
                                            }

                                            // 120Hz Elastic Vertical Optical Needle + RGB-Blended Luminous Bead
                                            let pres = useSim ? min(1.0, max(0.0, sim.beamPresence)) : 0.0
                                            if pres > 0.015 {
                                                let sx = max(1, min(plotW - 1, CGFloat(sim.beamX) * plotW))
                                                let sy = topPad + (1.0 - CGFloat(min(1.0, max(0.0, sim.beamYNorm)))) * plotH
                                                let beamColor = Color(
                                                    red: min(1, max(0, sim.beamR)),
                                                    green: min(1, max(0, sim.beamG)),
                                                    blue: min(1, max(0, sim.beamB))
                                                )

                                                var cursor = Path()
                                                cursor.move(to: CGPoint(x: sx, y: 0))
                                                cursor.addLine(to: CGPoint(x: sx, y: sz.height))

                                                ctx.stroke(
                                                    cursor,
                                                    with: .linearGradient(
                                                        Gradient(stops: [
                                                            .init(color: .clear, location: 0.0),
                                                            .init(color: beamColor.opacity(0.22 * pres), location: 0.18),
                                                            .init(color: beamColor.opacity(0.22 * pres), location: 0.82),
                                                            .init(color: .clear, location: 1.0),
                                                        ]),
                                                        startPoint: CGPoint(x: sx, y: 0),
                                                        endPoint: CGPoint(x: sx, y: sz.height)
                                                    ),
                                                    style: StrokeStyle(lineWidth: 5.5, lineCap: .round)
                                                )

                                                ctx.stroke(
                                                    cursor,
                                                    with: .linearGradient(
                                                        Gradient(stops: [
                                                            .init(color: .clear, location: 0.0),
                                                            .init(color: beamColor.opacity(0.92 * pres), location: 0.14),
                                                            .init(color: beamColor.opacity(0.92 * pres), location: 0.86),
                                                            .init(color: .clear, location: 1.0),
                                                        ]),
                                                        startPoint: CGPoint(x: sx, y: 0),
                                                        endPoint: CGPoint(x: sx, y: sz.height)
                                                    ),
                                                    style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
                                                )

                                                let glowR: CGFloat = 10.0 * CGFloat(pres)
                                                ctx.fill(
                                                    Path(ellipseIn: CGRect(x: sx - glowR, y: sy - glowR, width: glowR * 2, height: glowR * 2)),
                                                    with: .color(beamColor.opacity(0.24 * pres))
                                                )
                                                let beadR: CGFloat = 4.6 * CGFloat(pres)
                                                let beadRect = CGRect(x: sx - beadR, y: sy - beadR, width: beadR * 2, height: beadR * 2)
                                                ctx.fill(Path(ellipseIn: beadRect), with: .color(Color.white.opacity(0.95 * pres)))
                                                ctx.stroke(Path(ellipseIn: beadRect), with: .color(beamColor.opacity(pres)), lineWidth: 2.0)
                                            }
                                        }
                                        .overlay {
                                            StudioTapToInspectScrubOverlay(
                                                isInspecting: isInspecting,
                                                onTap: { pt in handleTap(at: pt, width: w, prepared: prepared) },
                                                onScrub: { pt in handleScrub(at: pt, width: w, prepared: prepared) },
                                                onVerticalScrollExit: { exitInspect(haptic: false, prepared: prepared) }
                                            )
                                        }
                                    }
                                }
                                .frame(height: waveHeight)
                            }

                            HStack {
                                ForEach(Array(prepared.axisLabels.enumerated()), id: \.offset) { idx, label in
                                    if idx > 0 { Spacer() }
                                    Text(label)
                                        .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.68))
                                }
                            }
                            .padding(.leading, labelGutter + 6)

                            // Whisper-subtle Open-Canvas Legend (Moon Sleep Band + HRV Measured + HR Estimate)
                            HStack(spacing: 12) {
                                HStack(spacing: 4.5) {
                                    Image(systemName: "moon.fill")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                        .fill(CadenceStudioPalette.violetAdaptive.opacity(dark ? 0.28 : 0.18))
                                        .frame(width: 9, height: 7)
                                    Text(prepared.curveSleepAverage.map { "睡眠 · 均 \($0)%" } ?? "睡眠时段")
                                        .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(
                                            !prepared.sleepBandFractions.isEmpty
                                                ? CadenceStudioPalette.ink.opacity(dark ? 0.82 : 0.76)
                                                : CadenceStudioPalette.secondaryInk.opacity(0.66)
                                        )
                                }

                                Spacer(minLength: 4)

                                HStack(spacing: 10) {
                                    if !prepared.activityXFractions.isEmpty {
                                        HStack(spacing: 4) {
                                            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                                .fill(CadenceStudioPalette.secondaryInk.opacity(dark ? 0.42 : 0.34))
                                                .frame(width: 4, height: 8)
                                            Text("活动中")
                                                .font(.system(size: 10, weight: .medium))
                                                .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.74))
                                        }
                                    }

                                    HStack(spacing: 4) {
                                        Circle()
                                            .fill(CadenceStudioPalette.skyBalance)
                                            .frame(width: 5.5, height: 5.5)
                                        Text("HRV 实测")
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.74))
                                    }

                                    HStack(spacing: 4) {
                                        HStack(spacing: 1.5) {
                                            Capsule().fill(CadenceStudioPalette.secondaryInk.opacity(0.62)).frame(width: 3.5, height: 1.6)
                                            Capsule().fill(CadenceStudioPalette.secondaryInk.opacity(0.62)).frame(width: 3.5, height: 1.6)
                                        }
                                        Text("心率估算")
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.74))
                                    }
                                }
                            }
                            .padding(.leading, labelGutter + 6)
                            .padding(.top, 1)
                        }

                        // 3. Seamless Connected 4-Zone Chromatic Dispersion & Feathered Horizon Strip
                        StressZoneSqueezeBar(
                            zoneMinutes: prepared.zoneMinutes,
                            dayID: dayID,
                            selectedZone: Binding(
                                get: { highlightedZone },
                                set: { next in
                                    if isInspecting {
                                        lastScrubbedTime = nil
                                        onSelectPoint(nil, 0.5)
                                    }
                                    highlightedZone = next
                                    sim.emitRipple(at: 0.5, now: Date.timeIntervalSinceReferenceDate, amplitude: 0.36)
                                    wakeSimulation()
                                }
                            ),
                            numericRollRevealed: numericRollRevealed,
                            numericTrigger: dayNumericTrigger,
                            dark: dark,
                            onSelectHaptic: onScrubHaptic
                        )
                    }
                }
                .transition(.opacity)
            }
        }
        .padding(.vertical, 2)
        .onAppear {
            sim.ensureSynced(dayID: dayID, count: prepared.scoredPoints.count, dark: dark)
            triggerReveal()
        }
        .onChange(of: animationToken) { _, _ in triggerReveal() }
        .onChange(of: highlightedZone) { _, _ in wakeSimulation() }
        .onChange(of: dayID) { _, _ in
            lastScrubbedTime = nil
            sim.ensureSynced(dayID: dayID, count: prepared.scoredPoints.count, dark: dark)
            triggerReveal()
            wakeSimulation()
        }
        .onChange(of: isActive) { _, active in
            if !active {
                exitInspect(haptic: false, prepared: prepared)
            }
        }
        .task(id: revealStartTime) {
            guard isRevealAnimating else { return }
            try? await Task.sleep(for: .milliseconds(Int(revealTotalDuration * 1000) + 60))
            if !Task.isCancelled {
                isRevealAnimating = false
            }
        }
        .task(id: simWakeToken) {
            guard isSimulating else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(160))
                let now = Date.timeIntervalSinceReferenceDate
                if !isRevealAnimating && sim.isSettled(now: now, isInspecting: isInspecting) {
                    isSimulating = false
                    break
                }
            }
        }
    }

    private var subtleBreathingPill: some View {
        Button {
            onPressHaptic()
            CadenceMotion.run(.spring(response: 0.44, dampingFraction: 0.78), reduced: reduceMotion) {
                isBreathingMode.toggle()
                if isBreathingMode { highlightedZone = nil }
            }
        } label: {
            HStack(spacing: 4) {
                CadenceMorphIcon(
                    isBreathingMode ? .xmark : .wind,
                    size: 11.5,
                    strokeWidth: 2.0,
                    spring: .snappy
                )
                Text(isBreathingMode ? "结束" : "呼吸")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(isBreathingMode ? CadenceStudioPalette.ink : CadenceStudioPalette.violetAdaptive)
            .padding(.horizontal, 10)
            .padding(.vertical, 4.5)
            .background(CadenceStudioPalette.stageWell, in: Capsule())
            .overlay {
                Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
            }
        }
        .buttonStyle(CadencePressStyle(scale: 0.94))
    }
}

// MARK: - Multi-Day Stress Trend Card with AppleCameraModeDial (Matches Running & Sleep 1:1)

private struct StressTrendCurvePoint: Identifiable, Equatable {
    var id: String { day.id }
    let day: StressDaySummary
    let dateLabel: String
    let value: Double
}

private struct StressMultiDayTrendCard: View {
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let days: [StressDaySummary]
    let selectedDayID: String?
    @Binding var selectedMetric: StressTrendMetric
    let isActive: Bool
    let animationToken: Int
    let dark: Bool
    let onTickHaptic: () -> Void
    let onActivateDay: (StressDaySummary) -> Void

    @State private var inspectedID: String? = nil
    @State private var revealProgress: CGFloat = 1.0

    private var points: [StressTrendCurvePoint] {
        days.reversed().compactMap { day in
            guard let v = selectedMetric.value(for: day), v.isFinite else { return nil }
            return StressTrendCurvePoint(
                day: day,
                dateLabel: StudioDateFormatters.monthDay.string(from: day.dayStart),
                value: v
            )
        }
    }

    private var inspectedPoint: StressTrendCurvePoint? {
        guard let id = inspectedID else { return nil }
        return points.first(where: { $0.id == id })
    }

    private var referenceLineValue: Double? {
        switch selectedMetric {
        case .average, .peak:
            return 60.0
        case .hrv:
            return days.compactMap(\.hrvBaseline).first
        case .restingHR:
            return days.compactMap(\.restingHRBaseline).first
        }
    }

    private var yBounds: (min: Double, max: Double) {
        let vals = points.map(\.value)
        guard let rawMin = vals.min(), let rawMax = vals.max() else {
            return (0, 100)
        }
        switch selectedMetric {
        case .average, .peak:
            let lo = max(0, floor((rawMin - 10.0) / 10.0) * 10.0)
            let hi = min(100, ceil((rawMax + 10.0) / 10.0) * 10.0)
            return (lo, max(lo + 25.0, hi))
        case .hrv, .restingHR:
            let ref = referenceLineValue
            let loRaw = min(rawMin, ref ?? rawMin)
            let hiRaw = max(rawMax, ref ?? rawMax)
            let pad = max(6.0, (hiRaw - loRaw) * 0.20)
            let lo = max(0, floor(loRaw - pad))
            let hi = ceil(hiRaw + pad)
            return (lo, max(lo + 12.0, hi))
        }
    }

    private func exitInspect(haptic: Bool) {
        guard inspectedID != nil else { return }
        if haptic { onTickHaptic() }
        CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
            inspectedID = nil
        }
    }

    private func nearestPoint(at x: CGFloat, leftPad: CGFloat, plotW: CGFloat, pts: [StressTrendCurvePoint]) -> StressTrendCurvePoint? {
        guard !pts.isEmpty else { return nil }
        if pts.count == 1 { return pts[0] }
        let frac = min(1.0, max(0.0, Double((x - leftPad) / max(1, plotW))))
        let idx = min(pts.count - 1, max(0, Int(round(frac * Double(pts.count - 1)))))
        return pts[idx]
    }

    private func xLabelIndices(count: Int) -> [Int] {
        guard count > 0 else { return [] }
        if count <= 7 { return Array(0..<count) }
        let step = Int(ceil(Double(count) / 5.0))
        var idxs = Array(stride(from: count - 1, through: 0, by: -step)).reversed().map { $0 }
        if idxs.first != 0, let first = idxs.first, first > step / 2 { idxs.insert(0, at: 0) }
        return idxs
    }

    var body: some View {
        let pts = points
        let bounds = yBounds
        let accent = selectedMetric.accent

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("近 \(days.count) 天趋势")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(CadenceStudioPalette.ink)

                Spacer(minLength: 4)

                if let focused = inspectedPoint {
                    HStack(spacing: 5) {
                        Button {
                            onActivateDay(focused.day)
                            exitInspect(haptic: false)
                        } label: {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(accent)
                                    .frame(width: 6.5, height: 6.5)
                                Text("\(focused.dateLabel) · \(selectedMetric.formatReadout(for: focused.day, value: focused.value))")
                                    .font(.caption2.monospacedDigit().weight(.bold))
                                    .foregroundStyle(CadenceStudioPalette.ink)
                                if focused.day.id != selectedDayID {
                                    Text("切换")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(accent)
                                }
                            }
                        }
                        .buttonStyle(.plain)

                        Button {
                            exitInspect(haptic: true)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                .padding(.leading, 2)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(CadenceStudioPalette.canvas, in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(accent.opacity(dark ? 0.50 : 0.38), lineWidth: 0.9)
                    }
                } else if !pts.isEmpty {
                    let avg = pts.reduce(0.0) { $0 + $1.value } / Double(pts.count)
                    let avgLabel: String = {
                        switch selectedMetric {
                        case .average, .peak: return "均值 \(Int(avg.rounded()))%"
                        case .hrv: return "均值 \(avg.formatted(.number.precision(.fractionLength(1)))) ms"
                        case .restingHR: return "均值 \(Int(avg.rounded())) bpm"
                        }
                    }()
                    Text(avgLabel)
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }
            }

            if pts.isEmpty {
                Text("暂无\(selectedMetric.label)多日样本")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    .frame(maxWidth: .infinity, minHeight: 112, alignment: .center)
            } else {
                GeometryReader { geo in
                    let leftPad: CGFloat = 8
                    let rightPad: CGFloat = 34
                    let plotW = max(1, geo.size.width - leftPad - rightPad)

                    StressMultiDayCurvePlot(
                        points: pts,
                        activeDayID: selectedDayID,
                        inspectedID: inspectedID,
                        referenceValue: referenceLineValue,
                        yMin: bounds.min,
                        yMax: bounds.max,
                        formatTick: { selectedMetric.formatTick($0) },
                        accent: accent,
                        dark: dark,
                        progress: revealProgress
                    )
                    .overlay {
                        StudioTapToInspectScrubOverlay(
                            isInspecting: inspectedID != nil,
                            onTap: { pt in
                                guard let hit = nearestPoint(at: pt.x, leftPad: leftPad, plotW: plotW, pts: pts) else { return }
                                if inspectedID == hit.id {
                                    onActivateDay(hit.day)
                                    exitInspect(haptic: false)
                                } else {
                                    onTickHaptic()
                                    CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                                        inspectedID = hit.id
                                    }
                                }
                            },
                            onScrub: { pt in
                                guard inspectedID != nil,
                                      let hit = nearestPoint(at: pt.x, leftPad: leftPad, plotW: plotW, pts: pts) else { return }
                                if hit.id != inspectedID {
                                    inspectedID = hit.id
                                    onTickHaptic()
                                }
                            },
                            onVerticalScrollExit: {
                                exitInspect(haptic: false)
                            }
                        )
                    }
                }
                .frame(height: 150)

                let indices = xLabelIndices(count: pts.count)
                GeometryReader { geo in
                    let leftPad: CGFloat = 8
                    let rightPad: CGFloat = 34
                    let plotW = max(1, geo.size.width - leftPad - rightPad)
                    ZStack {
                        ForEach(indices, id: \.self) { idx in
                            let pt = pts[idx]
                            let highlighted = (inspectedID ?? selectedDayID) == pt.id
                            let frac: CGFloat = pts.count > 1 ? CGFloat(idx) / CGFloat(pts.count - 1) : 0.5
                            Button {
                                onActivateDay(pt.day)
                            } label: {
                                Text(pt.dateLabel)
                                    .font(.system(size: 10, weight: highlighted ? .bold : .medium, design: .rounded).monospacedDigit())
                                    .foregroundStyle(highlighted ? accent : CadenceStudioPalette.secondaryInk)
                                    .fixedSize()
                            }
                            .buttonStyle(.plain)
                            .position(x: leftPad + frac * plotW, y: 7)
                        }
                    }
                }
                .frame(height: 15)
            }

            Rectangle()
                .fill(CadenceStudioPalette.hairline)
                .frame(height: 0.75)
                .padding(.top, 2)

            AppleCameraModeDial(
                items: StressTrendMetric.allCases,
                selection: $selectedMetric,
                label: \.label,
                accent: accent,
                itemWidth: 66,
                onTick: onTickHaptic
            )
        }
        .padding(14)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    inspectedID != nil ? accent.opacity(dark ? 0.52 : 0.40) : CadenceStudioPalette.hairline,
                    lineWidth: inspectedID != nil ? 1.15 : 0.75
                )
        }
        .onAppear { replayCurveReveal() }
        .onChange(of: animationToken) { _, _ in
            inspectedID = nil
            replayCurveReveal()
        }
        .onChange(of: selectedMetric) { _, _ in
            inspectedID = nil
            replayCurveReveal()
        }
        .onChange(of: isActive) { _, active in
            if !active { exitInspect(haptic: false) }
        }
    }

    private func replayCurveReveal() {
        guard !reduceMotion, isActive else {
            revealProgress = 1.0
            return
        }
        revealProgress = 0.0
        withAnimation(.easeOut(duration: 0.72)) {
            revealProgress = 1.0
        }
    }
}

private struct StressMultiDayCurvePlot: View, Animatable {
    let points: [StressTrendCurvePoint]
    let activeDayID: String?
    let inspectedID: String?
    let referenceValue: Double?
    let yMin: Double
    let yMax: Double
    let formatTick: (Double) -> String
    let accent: Color
    let dark: Bool
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { ctx, sz in
            let topPad: CGFloat = 10
            let bottomPad: CGFloat = 8
            let leftPad: CGFloat = 8
            let rightPad: CGFloat = 34
            let plotW = max(1, sz.width - leftPad - rightPad)
            let plotH = max(1, sz.height - topPad - bottomPad)
            let baselineY = topPad + plotH
            let span = max(0.001, yMax - yMin)

            func yPos(for value: Double) -> CGFloat {
                let norm = CGFloat(min(1, max(0, (value - yMin) / span)))
                return topPad + (1.0 - norm) * plotH
            }

            let ticks = [yMin, (yMin + yMax) * 0.5, yMax]
            for val in ticks {
                let y = yPos(for: val)
                var line = Path()
                line.move(to: CGPoint(x: leftPad, y: y))
                line.addLine(to: CGPoint(x: leftPad + plotW, y: y))
                ctx.stroke(
                    line,
                    with: .color(dark ? Color.white.opacity(0.065) : CadenceStudioPalette.charcoal.opacity(0.06)),
                    style: StrokeStyle(lineWidth: 0.75, dash: [3, 4])
                )
                ctx.draw(
                    Text(formatTick(val))
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.75)),
                    at: CGPoint(x: leftPad + plotW + 6, y: y),
                    anchor: .leading
                )
            }

            if let ref = referenceValue, ref >= yMin, ref <= yMax {
                let ry = yPos(for: ref)
                var rLine = Path()
                rLine.move(to: CGPoint(x: leftPad, y: ry))
                rLine.addLine(to: CGPoint(x: leftPad + plotW, y: ry))
                ctx.stroke(
                    rLine,
                    with: .color(accent.opacity(dark ? 0.35 : 0.30)),
                    style: StrokeStyle(lineWidth: 1.0, dash: [4, 3])
                )
            }

            let coords: [CGPoint] = points.enumerated().map { idx, pt in
                let frac: CGFloat = points.count > 1 ? CGFloat(idx) / CGFloat(points.count - 1) : 0.5
                return CGPoint(x: leftPad + frac * plotW, y: yPos(for: pt.value))
            }

            let clipRect = CGRect(x: 0, y: 0, width: leftPad + plotW * max(0, min(1, progress)) + 10, height: sz.height)
            ctx.drawLayer { layer in
                layer.clip(to: Path(clipRect))

                if coords.count >= 2 {
                    let segs = SmoothCurveGeometry.segments(through: coords)
                    let area = SmoothCurveGeometry.areaPath(segments: segs, baselineY: baselineY)
                    layer.fill(
                        area,
                        with: .linearGradient(
                            Gradient(colors: [
                                accent.opacity(dark ? 0.28 : 0.19),
                                accent.opacity(0.0),
                            ]),
                            startPoint: CGPoint(x: 0, y: topPad),
                            endPoint: CGPoint(x: 0, y: baselineY)
                        )
                    )

                    var curve = Path()
                    curve.move(to: segs[0].from)
                    for seg in segs {
                        curve.addCurve(to: seg.to, control1: seg.c1, control2: seg.c2)
                    }
                    layer.stroke(
                        curve,
                        with: .color(accent.opacity(0.95)),
                        style: StrokeStyle(lineWidth: 2.3, lineCap: .round)
                    )
                }

                let focusID = inspectedID ?? activeDayID
                for (idx, pt) in points.enumerated() {
                    let p = coords[idx]
                    let isFocused = pt.id == focusID
                    if isFocused {
                        var cursor = Path()
                        cursor.move(to: CGPoint(x: p.x, y: topPad))
                        cursor.addLine(to: CGPoint(x: p.x, y: baselineY))
                        layer.stroke(
                            cursor,
                            with: .color(accent.opacity(inspectedID != nil ? 0.55 : 0.28)),
                            style: StrokeStyle(lineWidth: 1.2, dash: [3, 3])
                        )
                        layer.fill(
                            Path(ellipseIn: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18)),
                            with: .color(accent.opacity(0.22))
                        )
                        layer.fill(
                            Path(ellipseIn: CGRect(x: p.x - 4.8, y: p.y - 4.8, width: 9.6, height: 9.6)),
                            with: .color(accent)
                        )
                        layer.stroke(
                            Path(ellipseIn: CGRect(x: p.x - 4.8, y: p.y - 4.8, width: 9.6, height: 9.6)),
                            with: .color(CadenceStudioPalette.stageWell),
                            lineWidth: 1.9
                        )
                    } else {
                        layer.fill(
                            Path(ellipseIn: CGRect(x: p.x - 2.8, y: p.y - 2.8, width: 5.6, height: 5.6)),
                            with: .color(accent.opacity(0.80))
                        )
                        layer.stroke(
                            Path(ellipseIn: CGRect(x: p.x - 2.8, y: p.y - 2.8, width: 5.6, height: 5.6)),
                            with: .color(CadenceStudioPalette.stageWell),
                            lineWidth: 1.0
                        )
                    }
                }
            }
        }
    }
}

// MARK: - Stress Metric Detail Sheet (Matches SleepMetricDetailSheet 1:1)

private enum StressDetailRange: Int, CaseIterable, Identifiable {
    case intraday = 1
    case sevenDays = 7
    case thirtyDays = 30

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .intraday: "当日"
        case .sevenDays: "近 7 天"
        case .thirtyDays: "近 30 天"
        }
    }
}

private struct StressIntradayLoadSlot: Identifiable, Equatable {
    let id: Int
    let startHour: Int
    let endHour: Int
    let elevatedMinutes: Int
    let calmMinutes: Int
    let sampleCount: Int

    var label: String {
        String(format: "%02d:00–%02d:00", startHour, endHour)
    }
}

private struct StressIntradayHRSample: Identifiable, Equatable {
    let id: String
    let time: Date
    let bpm: Double
    let stressScore: Int?
}

private struct StressMetricDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let metric: StressInspectedMetric
    let snapshot: StressScoreSnapshot
    let activeDay: StressDaySummary?
    let allDays: [StressDaySummary]
    let onHaptic: () -> Void
    var onSelectDay: ((StressDaySummary) -> Void)? = nil

    @State private var rangeMode: StressDetailRange = .sevenDays
    @State private var didInitRange = false
    @State private var scrubbedDayID: String? = nil
    @State private var scrubbedIntradayIndex: Int? = nil
    @State private var metricChoice: StressHRVMetric? = nil
    @State private var scrubbedHRVSampleID: String? = nil
    @State private var scrubbedBucket: StressCircadianBucket? = nil
    @State private var revealProgress: CGFloat = 0
    @State private var contentAppeared = false
    @Namespace private var rangeNamespace

    private var dark: Bool { colorScheme == .dark }

    private var sheetTitle: String {
        switch metric {
        case .dailyLoad: "日均压力"
        case .loadBalance: "高压与放松"
        case .hrvCorridor: "心率变异性"
        case .restingHR: "静息心率"
        case .circadianRhythm: "全天节律"
        case .stressRange: "全天起伏"
        }
    }

    private var guideAccent: Color {
        switch metric {
        case .dailyLoad, .circadianRhythm: CadenceStudioPalette.skyBalance
        case .loadBalance: CadenceStudioPalette.tangerine
        case .hrvCorridor: CadenceStudioPalette.violetAdaptive
        case .restingHR: CadenceStudioPalette.coralOverload
        case .stressRange: CadenceStudioPalette.highLoad
        }
    }

    private var chronologicalDays: [StressDaySummary] {
        guard !allDays.isEmpty else {
            return activeDay.map { [$0] } ?? []
        }
        let count = max(1, rangeMode.rawValue)
        if count == 1 {
            return (activeDay ?? allDays.first).map { [$0] } ?? []
        }
        if let activeDay, let idx = allDays.firstIndex(where: { $0.id == activeDay.id }), idx >= count {
            let start = max(0, idx - (count - 1))
            let end = min(allDays.count, start + count)
            return Array(allDays[start..<end].reversed())
        }
        return Array(allDays.prefix(count).reversed())
    }

    private var anchorDay: StressDaySummary? {
        activeDay ?? allDays.first
    }

    private var focusedDay: StressDaySummary? {
        if rangeMode != .intraday,
           let id = scrubbedDayID,
           let match = chronologicalDays.first(where: { $0.id == id }) {
            return match
        }
        return anchorDay
    }

    private var isInspecting: Bool {
        scrubbedDayID != nil
            || scrubbedIntradayIndex != nil
            || scrubbedHRVSampleID != nil
            || scrubbedBucket != nil
    }

    private func exitInspect(haptic: Bool) {
        guard isInspecting else { return }
        if haptic { onHaptic() }
        CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
            scrubbedDayID = nil
            scrubbedIntradayIndex = nil
            scrubbedHRVSampleID = nil
            scrubbedBucket = nil
        }
    }

    private func intradaySeries(for day: StressDaySummary?) -> [(time: Date, score: Int, kind: StressTrendPoint.Kind, isSleeping: Bool)] {
        let rawPoints: [StressTrendPoint] = {
            if let pts = day?.intradayPoints, !pts.isEmpty {
                return pts
            }
            if let day, Calendar.current.isDateInToday(day.dayStart), let rt = snapshot.realtime {
                return rt
            }
            if day == nil, let rt = snapshot.realtime {
                return rt
            }
            return []
        }()

        let valid = rawPoints.compactMap { pt -> (time: Date, score: Int, kind: StressTrendPoint.Kind, isSleeping: Bool)? in
            guard pt.kind != .gap, let s = pt.score else { return nil }
            return (pt.time, min(100, max(0, s)), pt.kind, pt.isSleeping)
        }.sorted { $0.time < $1.time }

        if !valid.isEmpty { return valid }

        let fallbackMeasured = (day?.measuredResults ?? snapshot.recentScored).compactMap { res -> (time: Date, score: Int, kind: StressTrendPoint.Kind, isSleeping: Bool)? in
            guard let t = res.measuredAt, let s = res.score else { return nil }
            if let day, !Calendar.current.isDate(t, inSameDayAs: day.dayStart) { return nil }
            return (t, min(100, max(0, s)), .measured, res.isSleeping)
        }.sorted { $0.time < $1.time }
        return fallbackMeasured
    }

    private func intradayLoadSlots(for day: StressDaySummary?) -> [StressIntradayLoadSlot] {
        let cal = Calendar.current
        let baseStart = day?.dayStart ?? cal.startOfDay(for: snapshot.evaluatedAt)
        let allPts = intradaySeries(for: day)
        let awakePts = allPts.filter { !$0.isSleeping }
        let pts = awakePts.isEmpty ? allPts : awakePts
        // Estimate minutes per sample dynamically from total counts vs day's summary minutes
        let elevatedCountTotal = pts.filter { $0.score >= 50 }.count
        let calmCountTotal = pts.filter { $0.score < 25 }.count
        let elevUnit: Double = elevatedCountTotal > 0 && (day?.elevatedMinutes ?? 0) > 0
            ? Double(day?.elevatedMinutes ?? 0) / Double(elevatedCountTotal)
            : 15.0
        let calmUnit: Double = calmCountTotal > 0 && (day?.calmMinutes ?? 0) > 0
            ? Double(day?.calmMinutes ?? 0) / Double(calmCountTotal)
            : 15.0

        return (0..<12).map { slotIdx in
            let sHour = slotIdx * 2
            let eHour = sHour + 2
            let sTime = baseStart.addingTimeInterval(Double(sHour) * 3600.0)
            let eTime = baseStart.addingTimeInterval(Double(eHour) * 3600.0)
            let slotPts = pts.filter { $0.time >= sTime && $0.time < eTime }
            let eCnt = slotPts.filter { $0.score >= 50 }.count
            let cCnt = slotPts.filter { $0.score < 25 }.count
            let eMins = min(120, Int((Double(eCnt) * elevUnit).rounded()))
            let cMins = min(120, Int((Double(cCnt) * calmUnit).rounded()))
            return StressIntradayLoadSlot(
                id: slotIdx,
                startHour: sHour,
                endHour: eHour,
                elevatedMinutes: eMins,
                calmMinutes: cMins,
                sampleCount: slotPts.count
            )
        }
    }

    private func intradayHRSamples(for day: StressDaySummary?) -> [StressIntradayHRSample] {
        let cal = Calendar.current
        let source = (day?.measuredResults.isEmpty == false)
            ? (day?.measuredResults ?? [])
            : snapshot.recentScored.filter { res in
                guard let t = res.measuredAt else { return false }
                guard let day else { return cal.isDateInToday(t) }
                return cal.isDate(t, inSameDayAs: day.dayStart)
            }
        return source.enumerated().compactMap { idx, res in
            guard let t = res.measuredAt, let bpm = res.pairedHeartRateBPM, bpm > 25 else { return nil }
            let id = res.hrvSampleID ?? "\(Int(t.timeIntervalSince1970))-\(idx)"
            return StressIntradayHRSample(id: id, time: t, bpm: bpm, stressScore: res.score)
        }.sorted { $0.time < $1.time }
    }

    private func zoneCounts(for day: StressDaySummary) -> [(zone: StressZoneBand, count: Int)] {
        [
            (.relaxed, day.lowCount),
            (.daily, day.dailyCount),
            (.elevated, day.slightlyHighCount),
            (.overload, day.highCount + day.veryHighCount),
        ]
    }

    private func formatDuration(_ minutes: Int) -> String {
        if minutes < 120 { return "\(minutes) 分钟" }
        let h = Double(minutes) / 60.0
        return h.formatted(.number.precision(.fractionLength(1))) + " 小时"
    }

    private func formatDurationPair(_ minutes: Int) -> (String, String) {
        if minutes < 120 { return ("\(minutes)", "分钟") }
        let h = Double(minutes) / 60.0
        return (h.formatted(.number.precision(.fractionLength(1))), "小时")
    }

    private func circadianName(_ bucket: StressCircadianBucket) -> String {
        switch bucket {
        case .overnight: "夜间"
        case .morning: "上午"
        case .daytime: "午后"
        case .evening: "晚间"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    rangeSwitcherBar

                    switch metric {
                    case .dailyLoad:
                        dailyLoadContent
                    case .loadBalance:
                        loadBalanceContent
                    case .hrvCorridor:
                        hrvCorridorContent
                    case .restingHR:
                        restingHRContent
                    case .circadianRhythm:
                        circadianContent
                    case .stressRange:
                        stressRangeContent
                    }

                    StudioMetricGuideCard(
                        guide: StudioHealthEditorial.stressGuide(for: metric),
                        accent: guideAccent
                    )
                    .opacity(contentAppeared ? 1 : 0)
                    .offset(y: contentAppeared ? 0 : 14)

                    if rangeMode != .intraday,
                       let scrubbedID = scrubbedDayID,
                       let chosen = chronologicalDays.first(where: { $0.id == scrubbedID }),
                       chosen.id != anchorDay?.id,
                       let onSelectDay {
                        Button {
                            onHaptic()
                            onSelectDay(chosen)
                            dismiss()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "calendar.day.timeline.left")
                                    .font(.system(size: 12, weight: .bold))
                                Text("切换至 \(StudioDateFormatters.monthDayCN.string(from: chosen.dayStart))")
                                    .font(.caption.weight(.bold))
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 10, weight: .bold))
                            }
                            .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(CadenceStudioPalette.violetAdaptive.opacity(dark ? 0.36 : 0.24), lineWidth: 0.85)
                            }
                        }
                        .buttonStyle(CadencePressStyle(scale: 0.97))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 32)
            }
            .background(CadenceStudioPalette.canvas.ignoresSafeArea())
            .navigationTitle(sheetTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .onAppear {
                if !didInitRange {
                    didInitRange = true
                    if allDays.count <= 1 && metric != .hrvCorridor {
                        rangeMode = .intraday
                    } else if metric == .circadianRhythm {
                        rangeMode = .intraday
                    }
                }
            }
            .onSheetPresentationSettled(reduceMotion: reduceMotion) {
                triggerEntrance()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(CadenceStudioPalette.canvas)
    }

    private func triggerEntrance() {
        guard !reduceMotion else {
            revealProgress = 1.0
            contentAppeared = true
            return
        }
        revealProgress = 0.0
        contentAppeared = false
        withAnimation(.spring(response: 0.68, dampingFraction: 0.84)) {
            revealProgress = 1.0
        }
        withAnimation(.spring(response: 0.54, dampingFraction: 0.86).delay(0.06)) {
            contentAppeared = true
        }
    }

    private func replayChartReveal() {
        guard !reduceMotion else {
            revealProgress = 1.0
            return
        }
        revealProgress = 0.0
        withAnimation(.spring(response: 0.62, dampingFraction: 0.84)) {
            revealProgress = 1.0
        }
    }

    private var rangeSwitcherBar: some View {
        HStack(spacing: 4) {
            ForEach(StressDetailRange.allCases) { item in
                let active = rangeMode == item
                Button {
                    guard rangeMode != item else { return }
                    onHaptic()
                    CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                        rangeMode = item
                        scrubbedDayID = nil
                        scrubbedIntradayIndex = nil
                        scrubbedHRVSampleID = nil
                        scrubbedBucket = nil
                    }
                    replayChartReveal()
                } label: {
                    Text(item.label)
                        .font(.system(size: 13, weight: active ? .bold : .semibold, design: .rounded))
                        .foregroundStyle(active ? CadenceStudioPalette.ink : CadenceStudioPalette.secondaryInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background {
                            if active {
                                Capsule()
                                    .fill(CadenceStudioPalette.stageWell)
                                    .overlay {
                                        Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                                    }
                                    .matchedGeometryEffect(id: "stress.detail.range", in: rangeNamespace)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(CadenceStudioPalette.ink.opacity(dark ? 0.09 : 0.055), in: Capsule())
    }

    // MARK: 1. Daily Stress Load Detail

    @ViewBuilder
    private var dailyLoadContent: some View {
        let day = focusedDay
        let dayPoints = intradaySeries(for: anchorDay)
        let scrubbedPt: (time: Date, score: Int, kind: StressTrendPoint.Kind, isSleeping: Bool)? = {
            guard rangeMode == .intraday,
                  let idx = scrubbedIntradayIndex,
                  dayPoints.indices.contains(idx) else { return nil }
            return dayPoints[idx]
        }()

        let days = chronologicalDays
        let windowScores = days.compactMap(\.averageScore)
        let avgWindow: Int? = windowScores.isEmpty
            ? (day?.averageScore ?? snapshot.latest.score)
            : Int((Double(windowScores.reduce(0, +)) / Double(windowScores.count)).rounded())

        let displayScore: Int? = scrubbedPt?.score ?? day?.averageScore ?? snapshot.latest.score
        let grade = displayScore.map { StressGrade.from(score: $0) }
        let accent = CadencePulseCompanionView.companionTint(for: grade)

        let eyebrowText: String = {
            if let pt = scrubbedPt {
                let dStr = StudioDateFormatters.monthDayCN.string(from: pt.time)
                let tStr = StudioDateFormatters.hourMinute.string(from: pt.time)
                return pt.isSleeping ? "\(dStr) \(tStr) · 睡眠" : "\(dStr) \(tStr)"
            }
            if let day {
                let base = StudioDateFormatters.headerDateCN.string(from: day.dayStart)
                return day.sleepAverageScore != nil ? "\(base) · 清醒统计" : base
            }
            return "今日"
        }()

        let ringArcs: [(Double, Color)] = {
            guard let day, day.totalZoneCount > 0 else { return [(1.0, accent)] }
            let total = Double(day.totalZoneCount)
            return zoneCounts(for: day).compactMap { item in
                guard item.count > 0 else { return nil }
                return (max(0.04, Double(item.count) / total), StressZonePalette.color(for: item.zone, dark: dark))
            }
        }()

        primaryChartCard(
            eyebrow: eyebrowText,
            value: displayScore.map { "\($0)" } ?? "—",
            unit: displayScore == nil ? "" : "%",
            badge: grade?.label ?? "等待",
            accent: accent,
            idleRightView: AnyView(
                HStack(spacing: 10) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(rangeMode == .intraday ? "当日峰值" : "\(rangeMode.label)均值")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                        Text(
                            rangeMode == .intraday
                                ? (day?.peakScore.map { "\($0)%" } ?? "—")
                                : (avgWindow.map { "\($0)%" } ?? "—")
                        )
                        .font(.subheadline.monospacedDigit().weight(.bold))
                        .foregroundStyle(CadenceStudioPalette.ink)
                    }
                    SleepMultiArcScoreRing(
                        arcs: ringArcs,
                        trackOpacity: dark ? 0.14 : 0.09,
                        revealProgress: Double(revealProgress)
                    )
                        .frame(width: 42, height: 42)
                }
            )
        ) {
            if rangeMode == .intraday {
                if !dayPoints.isEmpty {
                    StressIntradaySplineScrubPlot(
                        dayStart: anchorDay?.dayStart ?? Calendar.current.startOfDay(for: dayPoints[0].time),
                        points: dayPoints,
                        sleepIntervals: anchorDay?.sleepIntervals ?? [],
                        scrubbedIndex: $scrubbedIntradayIndex,
                        averageScore: anchorDay?.averageScore,
                        highlightExtrema: false,
                        dark: dark,
                        revealProgress: revealProgress,
                        onHaptic: onHaptic
                    )
                    legendRow([
                        (CadenceStudioPalette.violetAdaptive, anchorDay?.sleepAverageScore.map { "睡眠平均 \($0)%" } ?? "睡眠时段", true),
                        (CadenceStudioPalette.secondaryInk, "白天平均", false),
                    ])
                } else {
                    emptyPlotPlaceholder("当日暂无记录")
                }
            } else if !days.isEmpty {
                StressDetailScrubContainer(
                    days: days,
                    activeDayID: anchorDay?.id ?? "",
                    scrubbedDayID: $scrubbedDayID,
                    accent: accent,
                    height: 168,
                    onHaptic: onHaptic
                ) { plotDays, focusedID, leftPad, rightPad in
                    StressDailyBarsCanvas(
                        days: plotDays,
                        activeDayID: anchorDay?.id ?? "",
                        scrubbedDayID: focusedID,
                        averageScore: avgWindow.map(Double.init),
                        leftPad: leftPad,
                        rightPad: rightPad,
                        dark: dark,
                        revealProgress: revealProgress
                    )
                }
            }
        }

        if let day, day.totalZoneCount > 0 {
            let total = Double(day.totalZoneCount)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(day.sleepAverageScore != nil ? "清醒区间占比" : "区间占比")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    Spacer()
                    Text(StudioDateFormatters.monthDayCN.string(from: day.dayStart))
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }

                ForEach(zoneCounts(for: day), id: \.zone) { item in
                    if item.count > 0 {
                        let pct = Double(item.count) / total * 100.0
                        let tint = StressZonePalette.color(for: item.zone, dark: dark)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                HStack(spacing: 6) {
                                    Circle().fill(tint).frame(width: 7, height: 7)
                                    Text(item.zone.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(CadenceStudioPalette.ink)
                                }
                                Spacer()
                                Text("\(Int(pct.rounded()))%")
                                    .font(.subheadline.monospacedDigit().weight(.bold))
                                    .foregroundStyle(CadenceStudioPalette.ink)
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(CadenceStudioPalette.canvas)
                                    Capsule()
                                        .fill(tint)
                                        .frame(width: max(6, geo.size.width * CGFloat(pct / 100.0) * revealProgress))
                                }
                            }
                            .frame(height: 6.5)
                        }
                    }
                }
            }
            .padding(16)
            .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
            }
        }

        twoByTwoFacts([
            ("白天平均", day?.averageScore.map { "\($0)%" } ?? "—"),
            ("睡眠平均", day?.sleepAverageScore.map { "\($0)%" } ?? "—"),
            ("当日最高", day?.peakScore.map { s in
                if let t = day?.peakTime { return "\(s)% · \(StudioDateFormatters.hourMinute.string(from: t))" }
                return "\(s)%"
            } ?? "—"),
            ("偏高时长", day.map { formatDuration($0.elevatedMinutes) } ?? "—"),
        ])
    }

    // MARK: 2. Elevated vs Calm Balance Detail

    @ViewBuilder
    private var loadBalanceContent: some View {
        let days = chronologicalDays
        let day = focusedDay
        let slots = intradayLoadSlots(for: anchorDay)
        let scrubbedSlot: StressIntradayLoadSlot? = {
            guard rangeMode == .intraday,
                  let idx = scrubbedIntradayIndex,
                  slots.indices.contains(idx) else { return nil }
            return slots[idx]
        }()

        let elev = scrubbedSlot?.elevatedMinutes ?? day?.elevatedMinutes ?? 0
        let calm = scrubbedSlot?.calmMinutes ?? day?.calmMinutes ?? 0
        let showCalmPrimary = (scrubbedSlot != nil && elev == 0 && calm > 0)
        let primaryMinutes = showCalmPrimary ? calm : elev
        let pair = formatDurationPair(primaryMinutes)
        let accent: Color = showCalmPrimary
            ? CadenceStudioPalette.mintCalm
            : (elev >= 90 ? CadenceStudioPalette.coralOverload : (elev >= 30 ? CadenceStudioPalette.tangerine : CadenceStudioPalette.mintCalm))

        let totalElev = days.reduce(0) { $0 + $1.elevatedMinutes }
        let totalCalm = days.reduce(0) { $0 + $1.calmMinutes }

        let hasData = scrubbedSlot != nil
            ? (scrubbedSlot!.sampleCount > 0)
            : ((day?.totalZoneCount ?? 0) > 0)

        primaryChartCard(
            eyebrow: scrubbedSlot?.label ?? (day.map { StudioDateFormatters.headerDateCN.string(from: $0.dayStart) } ?? "今日"),
            value: hasData ? pair.0 : "—",
            unit: hasData ? pair.1 : "",
            badge: showCalmPrimary ? "放松时段" : "偏高时段",
            accent: accent,
            idleRightView: AnyView(
                VStack(alignment: .trailing, spacing: 2) {
                    Text("当日放松")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    Text(formatDuration(day?.calmMinutes ?? 0))
                        .font(.subheadline.monospacedDigit().weight(.bold))
                        .foregroundStyle(CadenceStudioPalette.mintCalm)
                }
            )
        ) {
            if rangeMode == .intraday {
                if slots.contains(where: { $0.sampleCount > 0 }) {
                    StressIntradayLoadBalancePlot(
                        slots: slots,
                        scrubbedIndex: $scrubbedIntradayIndex,
                        dark: dark,
                        revealProgress: revealProgress,
                        onHaptic: onHaptic
                    )
                    legendRow([
                        (CadenceStudioPalette.tangerine, "偏高", true),
                        (CadenceStudioPalette.mintCalm, "放松", true),
                        (CadenceStudioPalette.tangerine, "净趋势", false),
                    ])
                } else {
                    emptyPlotPlaceholder("当日暂无记录")
                }
            } else if !days.isEmpty {
                StressDetailScrubContainer(
                    days: days,
                    activeDayID: anchorDay?.id ?? "",
                    scrubbedDayID: $scrubbedDayID,
                    accent: accent,
                    height: 168,
                    onHaptic: onHaptic
                ) { plotDays, focusedID, leftPad, rightPad in
                    StressLoadBalanceCanvas(
                        days: plotDays,
                        activeDayID: anchorDay?.id ?? "",
                        scrubbedDayID: focusedID,
                        leftPad: leftPad,
                        rightPad: rightPad,
                        dark: dark,
                        revealProgress: revealProgress
                    )
                }

                legendRow([
                    (CadenceStudioPalette.tangerine, "偏高时长", true),
                    (CadenceStudioPalette.mintCalm, "放松时长", true),
                    (CadenceStudioPalette.tangerine, "净趋势", false),
                ])
            }
        }

        twoByTwoFacts([
            ("当日偏高", formatDuration(day?.elevatedMinutes ?? 0)),
            ("当日放松", formatDuration(day?.calmMinutes ?? 0)),
            (rangeMode == .intraday ? "近 7 天偏高" : "\(rangeMode.label)偏高", formatDuration(rangeMode == .intraday ? allDays.prefix(7).reduce(0) { $0 + $1.elevatedMinutes } : totalElev)),
            (rangeMode == .intraday ? "近 7 天放松" : "\(rangeMode.label)放松", formatDuration(rangeMode == .intraday ? allDays.prefix(7).reduce(0) { $0 + $1.calmMinutes } : totalCalm)),
        ])
    }

    // MARK: 3. HRV Personal Baseline Corridor Detail

    @ViewBuilder
    private var hrvCorridorContent: some View {
        let rows = snapshot.rawReadings ?? []
        let metrics = [StressHRVMetric.recoveryRMSSD, .rmssd, .sdnn].filter { m in
            rows.contains { $0.metric == m }
        }
        let chosenMetric = metricChoice.flatMap { metrics.contains($0) ? $0 : nil }
            ?? anchorDay?.hrvMetric
            ?? rows.last?.metric
            ?? .sdnn

        let cal = Calendar.current
        let samples: [StressHRVSample] = {
            let metricRows = rows.filter { $0.metric == chosenMetric }.sorted { $0.endDate < $1.endDate }
            if rangeMode == .intraday {
                let targetStart = anchorDay?.dayStart ?? cal.startOfDay(for: metricRows.last?.endDate ?? snapshot.evaluatedAt)
                let targetEnd = targetStart.addingTimeInterval(86_400)
                let inDay = metricRows.filter { $0.endDate >= targetStart && $0.endDate < targetEnd }
                if !inDay.isEmpty { return inDay }
                // Fallback to latest 24h window if activeDay had no passive HRV sample
                if let lastEnd = metricRows.last?.endDate {
                    return metricRows.filter { $0.endDate >= lastEnd.addingTimeInterval(-86_400) }
                }
                return []
            } else {
                let referenceEnd = metricRows.last?.endDate ?? snapshot.evaluatedAt
                let cutoff = cal.date(byAdding: .day, value: -(rangeMode.rawValue - 1), to: cal.startOfDay(for: referenceEnd))
                    ?? referenceEnd.addingTimeInterval(-Double(rangeMode.rawValue) * 86_400)
                return metricRows.filter { $0.endDate >= cutoff }
            }
        }()

        let focusedSample = scrubbedHRVSampleID.flatMap { id in samples.first { $0.id == id } } ?? samples.last
        let baseline = focusedSample.flatMap { snapshot.rawBaselines?[$0.id] }
            ?? samples.last.flatMap { snapshot.rawBaselines?[$0.id] }
            ?? anchorDay?.hrvBaseline
        let avgHRV: Double? = samples.isEmpty ? nil : samples.reduce(0.0) { $0 + $1.milliseconds } / Double(samples.count)

        let deltaBadge: (String, Color) = {
            if let f = focusedSample, let b = baseline, b > 0 {
                let ratio = (f.milliseconds - b) / b
                if ratio > 0.10 { return ("高于平时", CadenceStudioPalette.mintCalm) }
                if ratio < -0.10 { return ("低于平时", CadenceStudioPalette.tangerine) }
                return ("接近平时", CadenceStudioPalette.mintCalm)
            }
            return (chosenMetric.label, CadenceStudioPalette.violetAdaptive)
        }()

        if metrics.count > 1 {
            HStack {
                Text("测量方式")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                Spacer()
                Menu {
                    Picker("测量方式", selection: Binding(get: { chosenMetric }, set: {
                        scrubbedHRVSampleID = nil
                        metricChoice = $0
                        replayChartReveal()
                    })) {
                        ForEach(metrics, id: \.self) { Text($0.label).tag($0) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(chosenMetric.label)
                        CadenceMorphIcon(.chevronsUpDown, size: 11.5, strokeWidth: 2.0, spring: .snappy)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(CadenceStudioPalette.ink)
                    .padding(.horizontal, 11)
                    .frame(minHeight: 28)
                    .background(CadenceStudioPalette.stageWell, in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                    }
                }
            }
        }

        primaryChartCard(
            eyebrow: focusedSample.map {
                cal.isDateInToday($0.endDate)
                    ? "今天 " + StudioDateFormatters.hourMinute.string(from: $0.endDate)
                    : StudioDateFormatters.monthDayTime.string(from: $0.endDate)
            } ?? chosenMetric.label,
            value: focusedSample.map { "\(Int($0.milliseconds.rounded()))" } ?? "—",
            unit: focusedSample == nil ? "" : "ms",
            badge: deltaBadge.0,
            accent: deltaBadge.1,
            idleRightView: AnyView(
                VStack(alignment: .trailing, spacing: 2) {
                    Text("平时参考")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    Text(baseline.map { "\(Int($0.rounded())) ms" } ?? "积累中")
                        .font(.subheadline.monospacedDigit().weight(.bold))
                        .foregroundStyle(CadenceStudioPalette.ink)
                }
            )
        ) {
            if !samples.isEmpty {
                StressHRVRawScrubPlot(
                    samples: samples,
                    focusedID: focusedSample?.id ?? "",
                    scrubbedID: $scrubbedHRVSampleID,
                    baseline: baseline,
                    isIntraday: rangeMode == .intraday,
                    dark: dark,
                    revealProgress: revealProgress,
                    onHaptic: onHaptic
                )

                legendRow([
                    (CadenceStudioPalette.violetAdaptive, "平时范围", true),
                    (CadenceStudioPalette.mintCalm, "高于平时", false),
                    (CadenceStudioPalette.tangerine, "低于平时", false),
                ])
            } else {
                emptyPlotPlaceholder("该时段暂无记录")
            }
        }

        twoByTwoFacts([
            ("平时参考", baseline.map { "\(Int($0.rounded())) ms" } ?? "积累中"),
            ("\(rangeMode.label)平均", avgHRV.map { "\(Int($0.rounded())) ms" } ?? "—"),
            ("记录条数", "\(samples.count) 条"),
            ("测量方式", chosenMetric.label),
        ])
    }

    // MARK: 4. Resting & Quiet Heart Rate Capsule/Corridor Detail

    @ViewBuilder
    private var restingHRContent: some View {
        let days = chronologicalDays
        let day = focusedDay
        let hrSamples = intradayHRSamples(for: anchorDay)
        let scrubbedSample: StressIntradayHRSample? = {
            guard rangeMode == .intraday,
                  let idx = scrubbedIntradayIndex,
                  hrSamples.indices.contains(idx) else { return nil }
            return hrSamples[idx]
        }()

        let hr = scrubbedSample?.bpm ?? day?.medianRestingHR ?? snapshot.latest.pairedHeartRateBPM
        let base = day?.restingHRBaseline ?? snapshot.latest.baseline?.medianHR
        let windowHRs = days.compactMap(\.medianRestingHR)
        let avgHR: Double? = windowHRs.isEmpty ? hr : windowHRs.reduce(0, +) / Double(windowHRs.count)

        let dayMinHR = hrSamples.map(\.bpm).min()
        let dayMaxHR = hrSamples.map(\.bpm).max()
        let rangeText: String = {
            if let lo = dayMinHR, let hi = dayMaxHR {
                let loI = Int(lo.rounded())
                let hiI = Int(hi.rounded())
                return loI == hiI ? "\(loI) bpm" : "\(loI)–\(hiI) bpm"
            }
            return hr.map { "\(Int($0.rounded())) bpm" } ?? "—"
        }()

        let badgePair: (String, Color) = {
            if let hr, let base {
                let d = Int((hr - base).rounded())
                if abs(d) <= 2 { return ("接近平时", CadenceStudioPalette.skyBalance) }
                return (String(format: "%+d bpm", d), d > 2 ? CadenceStudioPalette.coralOverload : CadenceStudioPalette.mintCalm)
            }
            return ("安静状态", CadenceStudioPalette.coralOverload)
        }()

        let eyebrowText: String = {
            if let s = scrubbedSample {
                return "\(StudioDateFormatters.monthDayCN.string(from: s.time)) \(StudioDateFormatters.hourMinute.string(from: s.time))"
            }
            return day.map { StudioDateFormatters.headerDateCN.string(from: $0.dayStart) } ?? "今日"
        }()

        primaryChartCard(
            eyebrow: eyebrowText,
            value: hr.map { "\(Int($0.rounded()))" } ?? "—",
            unit: hr == nil ? "" : "bpm",
            badge: badgePair.0,
            accent: badgePair.1,
            idleRightView: AnyView(
                VStack(alignment: .trailing, spacing: 2) {
                    Text("平时参考")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    Text(base.map { "\(Int($0.rounded())) bpm" } ?? "积累中")
                        .font(.subheadline.monospacedDigit().weight(.bold))
                        .foregroundStyle(CadenceStudioPalette.ink)
                }
            )
        ) {
            if rangeMode == .intraday {
                if !hrSamples.isEmpty {
                    StressIntradayHRCapsulePlot(
                        dayStart: anchorDay?.dayStart ?? Calendar.current.startOfDay(for: hrSamples[0].time),
                        samples: hrSamples,
                        scrubbedIndex: $scrubbedIntradayIndex,
                        baselineBPM: base,
                        dark: dark,
                        revealProgress: revealProgress,
                        onHaptic: onHaptic
                    )
                    legendRow([
                        (CadenceStudioPalette.skyBalance, "平时范围 (±3 bpm)", true),
                        (CadenceStudioPalette.coralOverload, "安静心率", false),
                    ])
                } else {
                    emptyPlotPlaceholder("当日暂无记录")
                }
            } else if !days.isEmpty {
                StressDetailScrubContainer(
                    days: days,
                    activeDayID: anchorDay?.id ?? "",
                    scrubbedDayID: $scrubbedDayID,
                    accent: badgePair.1,
                    height: 168,
                    onHaptic: onHaptic
                ) { plotDays, focusedID, leftPad, rightPad in
                    StressRestingHRCorridorCanvas(
                        days: plotDays,
                        activeDayID: anchorDay?.id ?? "",
                        scrubbedDayID: focusedID,
                        baselineBPM: base,
                        leftPad: leftPad,
                        rightPad: rightPad,
                        dark: dark,
                        revealProgress: revealProgress
                    )
                }

                legendRow([
                    (CadenceStudioPalette.skyBalance, "平时范围", true),
                    (CadenceStudioPalette.coralOverload.opacity(0.45), "波动区间", true),
                    (CadenceStudioPalette.coralOverload, "中位心率", false),
                ])
            }
        }

        twoByTwoFacts([
            ("安静心率", (day?.medianRestingHR ?? hr).map { "\(Int($0.rounded())) bpm" } ?? "—"),
            ("平时参考", base.map { "\(Int($0.rounded())) bpm" } ?? "积累中"),
            (rangeMode == .intraday ? "波动区间" : "\(rangeMode.label)平均", rangeMode == .intraday ? rangeText : (avgHR.map { "\(Int($0.rounded())) bpm" } ?? "—")),
            ("相对平时", (hr != nil && base != nil) ? String(format: "%+d bpm", Int((hr! - base!).rounded())) : "—"),
        ])
    }

    // MARK: 5. Circadian Rhythm Detail

    @ViewBuilder
    private var circadianContent: some View {
        let days = chronologicalDays
        let refDays = rangeMode == .intraday ? Array(allDays.prefix(7)) : days
        let day = focusedDay
        let dayBuckets: [(bucket: StressCircadianBucket, dayAvg: Int?, windowAvg: Int?)] = StressCircadianBucket.allCases.map { bucket in
            let dAvg = day?.circadianAverage(for: bucket)
            let wVals = refDays.compactMap { $0.circadianAverage(for: bucket) }
            let wAvg = wVals.isEmpty ? nil : Int((Double(wVals.reduce(0, +)) / Double(wVals.count)).rounded())
            return (bucket, dAvg, wAvg)
        }

        let focusedBucketItem: (StressCircadianBucket, Int?)? = {
            if rangeMode == .intraday, let b = scrubbedBucket {
                let found = dayBuckets.first(where: { $0.bucket == b })
                return (b, found?.dayAvg ?? found?.windowAvg)
            }
            if let peak = dayBuckets.compactMap({ item -> (StressCircadianBucket, Int)? in
                guard let v = item.dayAvg ?? item.windowAvg else { return nil }
                return (item.bucket, v)
            }).max(by: { $0.1 < $1.1 }) {
                return (peak.0, peak.1)
            }
            return nil
        }()

        let accent = focusedBucketItem?.1.map { CadencePulseCompanionView.companionTint(for: StressGrade.from(score: $0)) }
            ?? CadenceStudioPalette.skyBalance

        let eyebrowText: String = {
            if rangeMode == .intraday, let b = scrubbedBucket {
                return "\(day.map { StudioDateFormatters.monthDayCN.string(from: $0.dayStart) } ?? "当日") · \(b.label)"
            }
            return day.map { StudioDateFormatters.headerDateCN.string(from: $0.dayStart) } ?? "全天节律"
        }()

        primaryChartCard(
            eyebrow: eyebrowText,
            value: focusedBucketItem.map { circadianName($0.0) } ?? "—",
            unit: "",
            badge: focusedBucketItem?.1.map { "均 \($0)%" } ?? "4 时段",
            accent: accent,
            idleRightView: AnyView(
                VStack(alignment: .trailing, spacing: 2) {
                    Text("峰值时刻")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    Text(day?.peakTime.map { StudioDateFormatters.hourMinute.string(from: $0) } ?? "—")
                        .font(.subheadline.monospacedDigit().weight(.bold))
                        .foregroundStyle(CadenceStudioPalette.ink)
                }
            )
        ) {
            if rangeMode == .intraday {
                StressCircadianProfilePlot(
                    buckets: dayBuckets.map { ($0.bucket, $0.dayAvg, $0.windowAvg) },
                    scrubbedBucket: $scrubbedBucket,
                    dark: dark,
                    revealProgress: revealProgress,
                    onHaptic: onHaptic
                )

                legendRow([
                    (CadenceStudioPalette.skyBalance, "当日时段均值", true),
                    (CadenceStudioPalette.ink.opacity(0.65), "近 7 天参考线", false),
                ])
            } else if !days.isEmpty {
                StressDetailScrubContainer(
                    days: days,
                    activeDayID: anchorDay?.id ?? "",
                    scrubbedDayID: $scrubbedDayID,
                    accent: accent,
                    height: 168,
                    onHaptic: onHaptic
                ) { plotDays, focusedID, leftPad, rightPad in
                    StressCircadianMultiDayCanvas(
                        days: plotDays,
                        activeDayID: anchorDay?.id ?? "",
                        scrubbedDayID: focusedID,
                        leftPad: leftPad,
                        rightPad: rightPad,
                        dark: dark,
                        revealProgress: revealProgress
                    )
                }

                legendRow([
                    (CadenceStudioPalette.tangerine, "午后与晚间", false),
                    (CadenceStudioPalette.mintCalm, "夜间与上午", false),
                ])
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("各时段压力")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                Spacer()
                if let day {
                    Text(StudioDateFormatters.monthDayCN.string(from: day.dayStart))
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }
            }

            ForEach(dayBuckets, id: \.bucket) { item in
                let val = item.dayAvg ?? item.windowAvg
                let isSelected = (rangeMode == .intraday && scrubbedBucket == item.bucket)
                let tint = val.map { CadencePulseCompanionView.companionTint(for: StressGrade.from(score: $0)) } ?? CadenceStudioPalette.mistNeutral
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(circadianName(item.bucket))
                            .font(.subheadline.weight(isSelected ? .bold : .semibold))
                            .foregroundStyle(isSelected ? tint : CadenceStudioPalette.ink)
                        Text(item.bucket.label)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    }
                    .frame(width: 48, alignment: .leading)

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(CadenceStudioPalette.canvas)
                            if let v = val {
                                Capsule()
                                    .fill(tint)
                                    .frame(width: max(6, geo.size.width * CGFloat(min(100, max(0, v))) / 100.0 * revealProgress))
                            }
                        }
                    }
                    .frame(height: 7)

                    Text(item.dayAvg.map { "\($0)%" } ?? "—")
                        .font(.subheadline.monospacedDigit().weight(.bold))
                        .foregroundStyle(CadenceStudioPalette.ink)
                        .frame(width: 38, alignment: .trailing)

                    if let w = item.windowAvg {
                        Text("均 \(w)%")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                            .frame(width: 42, alignment: .trailing)
                    }
                }
            }
        }
        .padding(16)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
    }

    // MARK: 6. Stress Range & Amplitude Detail (Replaces Plain-Text Baseline Log)

    @ViewBuilder
    private var stressRangeContent: some View {
        let days = chronologicalDays
        let day = focusedDay
        let dayPoints = intradaySeries(for: anchorDay)
        let scrubbedPt: (time: Date, score: Int, kind: StressTrendPoint.Kind, isSleeping: Bool)? = {
            guard rangeMode == .intraday,
                  let idx = scrubbedIntradayIndex,
                  dayPoints.indices.contains(idx) else { return nil }
            return dayPoints[idx]
        }()

        let lo = day?.minScore
        let hi = day?.peakScore
        let span: Int? = (lo != nil && hi != nil) ? max(0, hi! - lo!) : nil
        let windowSpans = days.compactMap { d -> Int? in
            guard let mn = d.minScore, let mx = d.peakScore else { return nil }
            return max(0, mx - mn)
        }
        let avgSpan: Int? = windowSpans.isEmpty
            ? span
            : Int((Double(windowSpans.reduce(0, +)) / Double(windowSpans.count)).rounded())

        let accent: Color = {
            if let pt = scrubbedPt {
                return CadencePulseCompanionView.companionTint(for: StressGrade.from(score: pt.score))
            }
            if let hi {
                return CadencePulseCompanionView.companionTint(for: StressGrade.from(score: hi))
            }
            return CadenceStudioPalette.highLoad
        }()

        let valueString: String = {
            if let pt = scrubbedPt {
                return "\(pt.score)"
            }
            if let lo, let hi {
                return "\(lo)–\(hi)"
            }
            return hi.map { "\($0)" } ?? "—"
        }()

        let badgeString: String = {
            if let pt = scrubbedPt {
                return StressGrade.from(score: pt.score).label
            }
            if let span {
                return span >= 45 ? "起伏较大" : "起伏平稳"
            }
            return "起伏"
        }()

        let eyebrowText: String = {
            if let pt = scrubbedPt {
                let base = "\(StudioDateFormatters.monthDayCN.string(from: pt.time)) \(StudioDateFormatters.hourMinute.string(from: pt.time))"
                return pt.isSleeping ? "\(base) · 睡眠" : base
            }
            return day.map { StudioDateFormatters.headerDateCN.string(from: $0.dayStart) } ?? "今日"
        }()

        primaryChartCard(
            eyebrow: eyebrowText,
            value: valueString,
            unit: valueString == "—" ? "" : "%",
            badge: badgeString,
            accent: accent,
            valueFontSize: scrubbedPt == nil ? 28 : 32,
            idleRightView: AnyView(
                VStack(alignment: .trailing, spacing: 2) {
                    Text(rangeMode == .intraday ? "最高时刻" : "\(rangeMode.label)平均差")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    Text(
                        rangeMode == .intraday
                            ? (day?.peakTime.map { StudioDateFormatters.hourMinute.string(from: $0) } ?? "—")
                            : (avgSpan.map { "\($0)%" } ?? "—")
                    )
                    .font(.subheadline.monospacedDigit().weight(.bold))
                    .foregroundStyle(CadenceStudioPalette.ink)
                }
            )
        ) {
            if rangeMode == .intraday {
                if !dayPoints.isEmpty {
                    StressIntradaySplineScrubPlot(
                        dayStart: anchorDay?.dayStart ?? Calendar.current.startOfDay(for: dayPoints[0].time),
                        points: dayPoints,
                        sleepIntervals: anchorDay?.sleepIntervals ?? [],
                        scrubbedIndex: $scrubbedIntradayIndex,
                        averageScore: anchorDay?.averageScore,
                        highlightExtrema: true,
                        dark: dark,
                        revealProgress: revealProgress,
                        onHaptic: onHaptic
                    )
                    legendRow([
                        (CadenceStudioPalette.violetAdaptive, "睡眠", true),
                        (CadenceStudioPalette.coralOverload, "最高", false),
                        (CadenceStudioPalette.mintCalm, "最低", false),
                    ])
                } else {
                    emptyPlotPlaceholder("当日暂无记录")
                }
            } else if !days.isEmpty {
                StressDetailScrubContainer(
                    days: days,
                    activeDayID: anchorDay?.id ?? "",
                    scrubbedDayID: $scrubbedDayID,
                    accent: accent,
                    height: 168,
                    onHaptic: onHaptic
                ) { plotDays, focusedID, leftPad, rightPad in
                    StressRangeSpanCanvas(
                        days: plotDays,
                        activeDayID: anchorDay?.id ?? "",
                        scrubbedDayID: focusedID,
                        leftPad: leftPad,
                        rightPad: rightPad,
                        dark: dark,
                        revealProgress: revealProgress
                    )
                }

                legendRow([
                    (CadenceStudioPalette.highLoad, "每日起伏", true),
                    (CadenceStudioPalette.skyBalance, "日均趋势", false),
                ])
            }
        }

        twoByTwoFacts([
            ("当日最高", hi.map { s in
                if let t = day?.peakTime { return "\(s)% · \(StudioDateFormatters.hourMinute.string(from: t))" }
                return "\(s)%"
            } ?? "—"),
            ("当日最低", lo.map { "\($0)%" } ?? "—"),
            ("峰谷差", span.map { "\($0)%" } ?? "—"),
            (rangeMode == .intraday ? "白天平均" : "\(rangeMode.label)平均差", rangeMode == .intraday ? (day?.averageScore.map { "\($0)%" } ?? "—") : (avgSpan.map { "\($0)%" } ?? "—")),
        ])
    }

    // MARK: Shared Sheet Building Blocks

    private func emptyPlotPlaceholder(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(CadenceStudioPalette.secondaryInk)
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .center)
    }

    private func primaryChartCard<ChartBody: View>(
        eyebrow: String,
        value: String,
        unit: String,
        badge: String,
        accent: Color,
        valueFontSize: CGFloat = 32,
        idleRightView: AnyView,
        @ViewBuilder chartBody: () -> ChartBody
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(accent)
                            .frame(width: 6, height: 6)
                        Text(eyebrow)
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(isInspecting ? accent : CadenceStudioPalette.secondaryInk)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(value)
                                .font(.system(size: valueFontSize, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(CadenceStudioPalette.ink)
                                .contentTransition(.numericText())
                            if !unit.isEmpty {
                                Text(unit)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                            }
                        }

                        Text(badge)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(accent.opacity(dark ? 0.18 : 0.11), in: Capsule())
                    }
                }

                Spacer(minLength: 4)

                if isInspecting {
                    Button {
                        exitInspect(haptic: true)
                    } label: {
                        HStack(spacing: 4) {
                            Text("还原")
                                .font(.caption2.weight(.bold))
                            Image(systemName: "xmark")
                                .font(.system(size: 8.5, weight: .bold))
                        }
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(CadenceStudioPalette.canvas, in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                        }
                    }
                    .buttonStyle(CadencePressStyle(scale: 0.94))
                } else {
                    idleRightView
                }
            }

            Rectangle()
                .fill(CadenceStudioPalette.hairline)
                .frame(height: 0.75)

            chartBody()
        }
        .padding(16)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    isInspecting ? accent.opacity(dark ? 0.52 : 0.38) : CadenceStudioPalette.hairline,
                    lineWidth: isInspecting ? 1.15 : 0.75
                )
        }
    }

    private func legendRow(_ items: [(Color, String, Bool)]) -> some View {
        HStack(spacing: 14) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(spacing: 5) {
                    if item.2 {
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(item.0.opacity(0.85))
                            .frame(width: 9, height: 9)
                    } else {
                        Circle()
                            .fill(item.0)
                            .frame(width: 6.5, height: 6.5)
                    }
                    Text(item.1)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func twoByTwoFacts(_ items: [(String, String)]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, pair in
                VStack(alignment: .leading, spacing: 5) {
                    Text(pair.0)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    Text(pair.1)
                        .font(.system(size: 16, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(CadenceStudioPalette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                }
            }
        }
        .opacity(contentAppeared ? 1 : 0)
        .offset(y: contentAppeared ? 0 : 10)
    }
}

// MARK: - Stress Detail Scrub Container & Bespoke Canvas Visualizations

private struct StressDetailScrubContainer<Content: View>: View {
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let days: [StressDaySummary]
    let activeDayID: String
    @Binding var scrubbedDayID: String?
    let accent: Color
    let height: CGFloat
    let onHaptic: () -> Void
    let content: ([StressDaySummary], String?, CGFloat, CGFloat) -> Content

    init(
        days: [StressDaySummary],
        activeDayID: String,
        scrubbedDayID: Binding<String?>,
        accent: Color,
        height: CGFloat,
        onHaptic: @escaping () -> Void,
        @ViewBuilder content: @escaping ([StressDaySummary], String?, CGFloat, CGFloat) -> Content
    ) {
        self.days = days
        self.activeDayID = activeDayID
        self._scrubbedDayID = scrubbedDayID
        self.accent = accent
        self.height = height
        self.onHaptic = onHaptic
        self.content = content
    }

    private var leftPad: CGFloat { SleepDetailChartGeometry.leftPad }
    private var rightPad: CGFloat { SleepDetailChartGeometry.rightPad }

    private func hitIndex(x: CGFloat, width: CGFloat) -> Int? {
        guard !days.isEmpty else { return nil }
        let plotW = max(1, width - leftPad - rightPad)
        let slot = SleepDetailChartGeometry.slotWidth(count: days.count, plotW: plotW)
        let raw = Int(floor((x - leftPad) / max(1, slot)))
        return min(days.count - 1, max(0, raw))
    }

    private var labelIndices: [Int] {
        let n = days.count
        guard n > 0 else { return [] }
        if n <= 8 { return Array(0..<n) }
        let step = Int(ceil(Double(n) / 5.0))
        var idxs = Array(stride(from: n - 1, through: 0, by: -step)).reversed().map { $0 }
        if idxs.first != 0, let first = idxs.first, first > step / 2 { idxs.insert(0, at: 0) }
        return idxs
    }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                content(days, scrubbedDayID, leftPad, rightPad)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .overlay {
                        StudioTapToInspectScrubOverlay(
                            isInspecting: scrubbedDayID != nil,
                            onTap: { pt in
                                guard let idx = hitIndex(x: pt.x, width: geo.size.width) else { return }
                                let hitID = days[idx].id
                                onHaptic()
                                CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                                    scrubbedDayID = (scrubbedDayID == hitID) ? nil : hitID
                                }
                            },
                            onScrub: { pt in
                                guard scrubbedDayID != nil,
                                      let idx = hitIndex(x: pt.x, width: geo.size.width) else { return }
                                let hitID = days[idx].id
                                if hitID != scrubbedDayID {
                                    scrubbedDayID = hitID
                                    onHaptic()
                                }
                            },
                            onVerticalScrollExit: {}
                        )
                    }
            }
            .frame(height: height)

            GeometryReader { geo in
                let plotW = max(1, geo.size.width - leftPad - rightPad)
                let focusID = scrubbedDayID ?? activeDayID
                ZStack {
                    ForEach(labelIndices, id: \.self) { idx in
                        let item = days[idx]
                        let highlighted = item.id == focusID
                        Text(StudioDateFormatters.monthDay.string(from: item.dayStart))
                            .font(.system(size: 9.5, weight: highlighted ? .bold : .medium, design: .rounded).monospacedDigit())
                            .foregroundStyle(highlighted ? accent : CadenceStudioPalette.secondaryInk)
                            .fixedSize()
                            .position(
                                x: SleepDetailChartGeometry.slotX(idx, count: days.count, leftPad: leftPad, plotW: plotW),
                                y: 7
                            )
                    }
                }
            }
            .frame(height: 14)
        }
    }
}

private struct StressDailyBarsCanvas: View, Animatable {
    let days: [StressDaySummary]
    let activeDayID: String
    let scrubbedDayID: String?
    let averageScore: Double?
    let leftPad: CGFloat
    let rightPad: CGFloat
    let dark: Bool
    var revealProgress: CGFloat = 1.0

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    var body: some View {
        Canvas { ctx, sz in
            let topPad = SleepDetailChartGeometry.topPad
            let bottomPad = SleepDetailChartGeometry.bottomPad
            let plotW = max(1, sz.width - leftPad - rightPad)
            let plotH = max(1, sz.height - topPad - bottomPad)
            let baselineY = topPad + plotH
            let prog = min(1.0, max(0.0, revealProgress))
            let focusID = scrubbedDayID ?? activeDayID

            func yPos(_ val: Double) -> CGFloat {
                topPad + (1.0 - CGFloat(min(100, max(0, val)) / 100.0)) * plotH
            }

            for tick in [25.0, 50.0, 75.0] {
                SleepDetailChartGeometry.drawGridLine(&ctx, y: yPos(tick), leftPad: leftPad, plotW: plotW, label: "\(Int(tick))", dark: dark)
            }

            if let avg = averageScore {
                let ay = yPos(avg)
                var line = Path()
                line.move(to: CGPoint(x: leftPad, y: ay))
                line.addLine(to: CGPoint(x: leftPad + plotW, y: ay))
                ctx.stroke(line, with: .color(CadenceStudioPalette.secondaryInk.opacity(0.45)), style: StrokeStyle(lineWidth: 1.0, dash: [4, 3]))
            }

            let slotW = SleepDetailChartGeometry.slotWidth(count: days.count, plotW: plotW)
            let barW = min(18, max(5, slotW * 0.56))

            for (idx, day) in days.enumerated() {
                let cx = SleepDetailChartGeometry.slotX(idx, count: days.count, leftPad: leftPad, plotW: plotW)
                let isFocus = day.id == focusID
                let dimmed = (scrubbedDayID != nil && !isFocus)

                if isFocus && scrubbedDayID != nil {
                    SleepDetailChartGeometry.drawCursor(&ctx, x: cx, top: topPad, bottom: baselineY, color: CadenceStudioPalette.skyBalance)
                }

                guard let avg = day.averageScore else { continue }
                let tint = CadencePulseCompanionView.companionTint(for: StressGrade.from(score: avg))
                let rawTopY = yPos(Double(avg))
                let topY = baselineY - (baselineY - rawTopY) * prog
                let barH = max(5, baselineY - topY)
                let rect = CGRect(x: cx - barW * 0.5, y: topY, width: barW, height: barH)
                ctx.fill(
                    Path(roundedRect: rect, cornerRadius: barW * 0.5),
                    with: .linearGradient(
                        Gradient(colors: [
                            tint.opacity(dimmed ? 0.34 : (isFocus ? 1.0 : 0.84)),
                            tint.opacity(dimmed ? 0.14 : (isFocus ? 0.44 : 0.30)),
                        ]),
                        startPoint: CGPoint(x: cx, y: topY),
                        endPoint: CGPoint(x: cx, y: baselineY)
                    )
                )

                if let peak = day.peakScore, peak > avg + 5, prog > 0.35 {
                    let rawPy = yPos(Double(peak))
                    let py = baselineY - (baselineY - rawPy) * prog
                    let pColor = CadencePulseCompanionView.companionTint(for: StressGrade.from(score: peak))
                    let dotR: CGFloat = isFocus ? 3.4 : 2.3
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: cx - dotR, y: py - dotR, width: dotR * 2, height: dotR * 2)),
                        with: .color(pColor.opacity(dimmed ? 0.35 : 0.90))
                    )
                }
            }
        }
    }
}

private struct StressLoadBalanceCanvas: View, Animatable {
    let days: [StressDaySummary]
    let activeDayID: String
    let scrubbedDayID: String?
    let leftPad: CGFloat
    let rightPad: CGFloat
    let dark: Bool
    var revealProgress: CGFloat = 1.0

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    var body: some View {
        Canvas { ctx, sz in
            let topPad = SleepDetailChartGeometry.topPad
            let bottomPad = SleepDetailChartGeometry.bottomPad
            let plotW = max(1, sz.width - leftPad - rightPad)
            let plotH = max(1, sz.height - topPad - bottomPad)
            let midY = topPad + plotH * 0.5
            let halfH = plotH * 0.46
            let prog = min(1.0, max(0.0, revealProgress))
            let focusID = scrubbedDayID ?? activeDayID

            let maxMin = max(60.0, Double(days.map { max($0.elevatedMinutes, $0.calmMinutes) }.max() ?? 60))
            let scaleMax = ceil(maxMin / 30.0) * 30.0

            SleepDetailChartGeometry.drawGridLine(&ctx, y: topPad, leftPad: leftPad, plotW: plotW, label: "\(Int(scaleMax))m", dark: dark)
            SleepDetailChartGeometry.drawGridLine(&ctx, y: midY, leftPad: leftPad, plotW: plotW, label: "0", dark: dark, solid: true)
            SleepDetailChartGeometry.drawGridLine(&ctx, y: topPad + plotH, leftPad: leftPad, plotW: plotW, label: "\(Int(scaleMax))m", dark: dark)

            let slotW = SleepDetailChartGeometry.slotWidth(count: days.count, plotW: plotW)
            let barW = min(16, max(5, slotW * 0.54))
            var netPts: [(id: String, pt: CGPoint)] = []

            for (idx, day) in days.enumerated() {
                let cx = SleepDetailChartGeometry.slotX(idx, count: days.count, leftPad: leftPad, plotW: plotW)
                let isFocus = day.id == focusID
                let dimmed = (scrubbedDayID != nil && !isFocus)

                if isFocus && scrubbedDayID != nil {
                    SleepDetailChartGeometry.drawCursor(&ctx, x: cx, top: topPad, bottom: topPad + plotH, color: CadenceStudioPalette.tangerine)
                }

                if day.elevatedMinutes > 0 {
                    let h = max(3, CGFloat(Double(day.elevatedMinutes) / scaleMax) * halfH * prog)
                    let rect = CGRect(x: cx - barW * 0.5, y: midY - h - 1.5, width: barW, height: h)
                    let tint = day.elevatedMinutes >= 90 ? CadenceStudioPalette.coralOverload : CadenceStudioPalette.tangerine
                    ctx.fill(Path(roundedRect: rect, cornerRadius: barW * 0.45), with: .color(tint.opacity(dimmed ? 0.30 : (isFocus ? 0.96 : 0.78))))
                }

                if day.calmMinutes > 0 {
                    let h = max(3, CGFloat(Double(day.calmMinutes) / scaleMax) * halfH * prog)
                    let rect = CGRect(x: cx - barW * 0.5, y: midY + 1.5, width: barW, height: h)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: barW * 0.45), with: .color(CadenceStudioPalette.mintCalm.opacity(dimmed ? 0.30 : (isFocus ? 0.94 : 0.76))))
                }

                let netVal = Double(day.elevatedMinutes - day.calmMinutes) * 0.65
                let clampedNet = min(scaleMax, max(-scaleMax, netVal))
                let netY = midY - CGFloat(clampedNet / scaleMax) * halfH
                netPts.append((day.id, CGPoint(x: cx, y: netY)))
            }

            ctx.drawLayer { layer in
                layer.clip(to: Path(CGRect(x: leftPad - 6, y: 0, width: (plotW + 12) * prog, height: sz.height)))
                if netPts.count >= 2 {
                    let segs = SmoothCurveGeometry.segments(through: netPts.map(\.pt))
                    var curve = Path()
                    curve.move(to: segs[0].from)
                    for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
                    layer.stroke(curve, with: .color(CadenceStudioPalette.tangerine.opacity(0.92)), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
                }
                for item in netPts {
                    let focused = item.id == focusID
                    if focused {
                        layer.fill(Path(ellipseIn: CGRect(x: item.pt.x - 8, y: item.pt.y - 8, width: 16, height: 16)), with: .color(CadenceStudioPalette.tangerine.opacity(0.22)))
                    }
                    SleepDetailChartGeometry.drawDot(&layer, at: item.pt, radius: focused ? 4.5 : 2.6, color: CadenceStudioPalette.tangerine, ringWidth: focused ? 1.9 : 1.2)
                }
            }
        }
    }
}

private struct StressIntradaySplineScrubPlot: View, Animatable {
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let dayStart: Date
    let points: [(time: Date, score: Int, kind: StressTrendPoint.Kind, isSleeping: Bool)]
    var sleepIntervals: [StressSleepInterval] = []
    @Binding var scrubbedIndex: Int?
    let averageScore: Int?
    let highlightExtrema: Bool
    let dark: Bool
    var revealProgress: CGFloat = 1.0
    let onHaptic: () -> Void

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    private let leftPad: CGFloat = 4
    private let rightPad: CGFloat = 34

    private func normalizedX(for date: Date) -> CGFloat {
        let secs = date.timeIntervalSince(dayStart)
        return CGFloat(min(1.0, max(0.0, secs / 86_400.0)))
    }

    private func hitIndex(at x: CGFloat, plotW: CGFloat) -> Int? {
        guard !points.isEmpty else { return nil }
        let nx = min(1.0, max(0.0, (x - leftPad) / max(1, plotW)))
        let targetDate = dayStart.addingTimeInterval(Double(nx) * 86_400.0)
        return points.indices.min {
            abs(points[$0].time.timeIntervalSince(targetDate)) < abs(points[$1].time.timeIntervalSince(targetDate))
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let plotW = max(1, geo.size.width - leftPad - rightPad)
                Canvas { ctx, sz in
                    let topPad: CGFloat = 10
                    let bottomPad: CGFloat = 8
                    let pW = max(1, sz.width - leftPad - rightPad)
                    let pH = max(1, sz.height - topPad - bottomPad)
                    let baseY = topPad + pH

                    func yPos(_ score: Double) -> CGFloat {
                        topPad + (1.0 - CGFloat(min(100.0, max(0.0, score)) / 100.0)) * pH
                    }

                    for tick in [25.0, 50.0, 75.0] {
                        SleepDetailChartGeometry.drawGridLine(&ctx, y: yPos(tick), leftPad: leftPad, plotW: pW, label: "\(Int(tick))", dark: dark)
                    }

                    // Soft feathered nocturnal sleep backdrop bands + moon glyph
                    let dayEnd = dayStart.addingTimeInterval(86_400)
                    let resolvedBands: [(start: Date, end: Date)] = {
                        let explicit = sleepIntervals.compactMap { seg -> (Date, Date)? in
                            guard seg.isAsleep else { return nil }
                            let s = max(dayStart, seg.startDate)
                            let e = min(dayEnd, seg.endDate)
                            guard e > s else { return nil }
                            return (s, e)
                        }
                        if !explicit.isEmpty { return explicit }
                        let sPts = points.filter(\.isSleeping)
                        guard !sPts.isEmpty else { return [] }
                        var out: [(Date, Date)] = []
                        var cs = sPts[0].time.addingTimeInterval(-180)
                        var ce = sPts[0].time.addingTimeInterval(180)
                        for pt in sPts.dropFirst() {
                            if pt.time.timeIntervalSince(ce) <= 30 * 60 {
                                ce = pt.time.addingTimeInterval(180)
                            } else {
                                out.append((max(dayStart, cs), min(dayEnd, ce)))
                                cs = pt.time.addingTimeInterval(-180)
                                ce = pt.time.addingTimeInterval(180)
                            }
                        }
                        out.append((max(dayStart, cs), min(dayEnd, ce)))
                        return out
                    }()

                    for band in resolvedBands {
                        let x0 = leftPad + normalizedX(for: band.start) * pW
                        let x1 = leftPad + normalizedX(for: band.end) * pW
                        let bw = x1 - x0
                        guard bw >= 2.5 else { continue }
                        let rect = CGRect(x: x0, y: topPad - 2, width: bw, height: pH + 4)
                        ctx.fill(
                            Path(roundedRect: rect, cornerRadius: min(8, bw * 0.35)),
                            with: .linearGradient(
                                Gradient(stops: [
                                    .init(color: .clear, location: 0.0),
                                    .init(color: CadenceStudioPalette.violetAdaptive.opacity(dark ? 0.14 : 0.09), location: 0.18),
                                    .init(color: CadenceStudioPalette.violetAdaptive.opacity(dark ? 0.10 : 0.065), location: 0.82),
                                    .init(color: .clear, location: 1.0),
                                ]),
                                startPoint: CGPoint(x: x0, y: topPad - 2),
                                endPoint: CGPoint(x: x0, y: baseY + 2)
                            )
                        )
                        if bw >= 16 {
                            ctx.draw(
                                Text(Image(systemName: "moon.stars.fill"))
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .foregroundStyle(CadenceStudioPalette.violetAdaptive.opacity(dark ? 0.78 : 0.62)),
                                at: CGPoint(x: min(x1 - 8, x0 + 9), y: topPad + 7)
                            )
                        }
                    }

                    let scores = points.map(\.score)
                    let minScore = scores.min() ?? 0
                    let maxScore = scores.max() ?? 100

                    if highlightExtrema, maxScore > minScore {
                        let hiY = yPos(Double(maxScore))
                        let loY = yPos(Double(minScore))
                        ctx.fill(
                            Path(roundedRect: CGRect(x: leftPad, y: hiY, width: pW, height: max(4, loY - hiY)), cornerRadius: 6),
                            with: .color(CadenceStudioPalette.skyBalance.opacity(dark ? 0.12 : 0.08))
                        )
                    }

                    if let avg = averageScore {
                        let ay = yPos(Double(avg))
                        var line = Path()
                        line.move(to: CGPoint(x: leftPad, y: ay))
                        line.addLine(to: CGPoint(x: leftPad + pW, y: ay))
                        ctx.stroke(
                            line,
                            with: .color(CadenceStudioPalette.secondaryInk.opacity(0.45)),
                            style: StrokeStyle(lineWidth: 1.0, dash: [4, 3])
                        )
                    }

                    let coords: [CGPoint] = points.map { pt in
                        CGPoint(x: leftPad + normalizedX(for: pt.time) * pW, y: yPos(Double(pt.score)))
                    }
                    let prog = min(1.0, max(0.0, revealProgress))

                    ctx.drawLayer { layer in
                        layer.clip(to: Path(CGRect(x: leftPad - 6, y: 0, width: (pW + 12) * prog, height: sz.height)))
                        if coords.count >= 2 {
                            let segs = SmoothCurveGeometry.segments(through: coords)
                            var fillPath = Path()
                            fillPath.move(to: CGPoint(x: segs[0].from.x, y: baseY))
                            fillPath.addLine(to: segs[0].from)
                            for seg in segs {
                                fillPath.addCurve(to: seg.to, control1: seg.c1, control2: seg.c2)
                            }
                            fillPath.addLine(to: CGPoint(x: segs.last!.to.x, y: baseY))
                            fillPath.closeSubpath()

                            let topTint = CadencePulseCompanionView.companionTint(for: StressGrade.from(score: maxScore))
                            layer.fill(
                                fillPath,
                                with: .linearGradient(
                                    Gradient(colors: [topTint.opacity(dark ? 0.26 : 0.18), topTint.opacity(0.0)]),
                                    startPoint: CGPoint(x: leftPad, y: topPad),
                                    endPoint: CGPoint(x: leftPad, y: baseY)
                                )
                            )

                            var strokePath = Path()
                            strokePath.move(to: segs[0].from)
                            for seg in segs {
                                strokePath.addCurve(to: seg.to, control1: seg.c1, control2: seg.c2)
                            }
                            layer.stroke(
                                strokePath,
                                with: .linearGradient(
                                    Gradient(colors: [
                                        CadenceStudioPalette.mintCalm,
                                        CadenceStudioPalette.skyBalance,
                                        topTint,
                                    ]),
                                    startPoint: CGPoint(x: leftPad, y: baseY),
                                    endPoint: CGPoint(x: leftPad, y: topPad)
                                ),
                                style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
                            )
                        }

                        if highlightExtrema {
                            if let peakIdx = points.indices.max(by: { points[$0].score < points[$1].score }) {
                                let p = coords[peakIdx]
                                SleepDetailChartGeometry.drawDot(&layer, at: p, radius: 4.0, color: CadenceStudioPalette.coralOverload, ringWidth: 1.6)
                            }
                            if let minIdx = points.indices.min(by: { points[$0].score < points[$1].score }) {
                                let p = coords[minIdx]
                                SleepDetailChartGeometry.drawDot(&layer, at: p, radius: 4.0, color: CadenceStudioPalette.mintCalm, ringWidth: 1.6)
                            }
                        }

                        let focusIdx = scrubbedIndex ?? (coords.indices.last ?? 0)
                        if coords.indices.contains(focusIdx) {
                            let p = coords[focusIdx]
                            let ptScore = points[focusIdx].score
                            let focusColor = CadencePulseCompanionView.companionTint(for: StressGrade.from(score: ptScore))
                            if scrubbedIndex != nil {
                                SleepDetailChartGeometry.drawCursor(&layer, x: p.x, top: topPad, bottom: baseY, color: focusColor)
                            }
                            layer.fill(
                                Path(ellipseIn: CGRect(x: p.x - 8.5, y: p.y - 8.5, width: 17, height: 17)),
                                with: .color(focusColor.opacity(0.22))
                            )
                            SleepDetailChartGeometry.drawDot(&layer, at: p, radius: 4.8, color: focusColor, ringWidth: 2.0)
                        }
                    }
                }
                .overlay {
                    StudioTapToInspectScrubOverlay(
                        isInspecting: scrubbedIndex != nil,
                        onTap: { pt in
                            guard let idx = hitIndex(at: pt.x, plotW: plotW) else { return }
                            onHaptic()
                            CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                                scrubbedIndex = (scrubbedIndex == idx) ? nil : idx
                            }
                        },
                        onScrub: { pt in
                            guard scrubbedIndex != nil,
                                  let idx = hitIndex(at: pt.x, plotW: plotW) else { return }
                            if idx != scrubbedIndex {
                                scrubbedIndex = idx
                                onHaptic()
                            }
                        },
                        onVerticalScrollExit: {}
                    )
                }
            }
            .frame(height: 168)

            HStack {
                ForEach(["00:00", "06:00", "12:00", "18:00", "24:00"], id: \.self) { label in
                    if label != "00:00" { Spacer() }
                    Text(label)
                        .font(.system(size: 9.5, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }
            }
            .padding(.leading, leftPad)
            .padding(.trailing, rightPad)
        }
    }
}

private struct StressIntradayLoadBalancePlot: View, Animatable {
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let slots: [StressIntradayLoadSlot]
    @Binding var scrubbedIndex: Int?
    let dark: Bool
    var revealProgress: CGFloat = 1.0
    let onHaptic: () -> Void

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    private let leftPad: CGFloat = 4
    private let rightPad: CGFloat = 34

    private func hitSlot(at x: CGFloat, plotW: CGFloat) -> Int? {
        guard !slots.isEmpty else { return nil }
        let slotW = plotW / CGFloat(slots.count)
        let raw = Int(floor((x - leftPad) / max(1, slotW)))
        return min(slots.count - 1, max(0, raw))
    }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let plotW = max(1, geo.size.width - leftPad - rightPad)
                Canvas { ctx, sz in
                    let topPad: CGFloat = 10
                    let bottomPad: CGFloat = 8
                    let pW = max(1, sz.width - leftPad - rightPad)
                    let pH = max(1, sz.height - topPad - bottomPad)
                    let midY = topPad + pH * 0.5
                    let halfH = pH * 0.46

                    let maxVal = max(30.0, Double(slots.map { max($0.elevatedMinutes, $0.calmMinutes) }.max() ?? 30))
                    let scaleMax = min(120.0, ceil(maxVal / 15.0) * 15.0)

                    SleepDetailChartGeometry.drawGridLine(&ctx, y: topPad, leftPad: leftPad, plotW: pW, label: "\(Int(scaleMax))m", dark: dark)
                    SleepDetailChartGeometry.drawGridLine(&ctx, y: midY, leftPad: leftPad, plotW: pW, label: "0", dark: dark, solid: true)
                    SleepDetailChartGeometry.drawGridLine(&ctx, y: topPad + pH, leftPad: leftPad, plotW: pW, label: "\(Int(scaleMax))m", dark: dark)

                    let slotW = pW / CGFloat(max(1, slots.count))
                    let barW = min(15, max(6, slotW * 0.56))
                    let prog = min(1.0, max(0.0, revealProgress))
                    var netPts: [CGPoint] = []

                    for (idx, slot) in slots.enumerated() {
                        let cx = leftPad + (CGFloat(idx) + 0.5) * slotW
                        let isFocus = scrubbedIndex == idx
                        let dimmed = (scrubbedIndex != nil && !isFocus)

                        if isFocus {
                            SleepDetailChartGeometry.drawCursor(&ctx, x: cx, top: topPad, bottom: topPad + pH, color: CadenceStudioPalette.tangerine)
                        }

                        if slot.elevatedMinutes > 0 {
                            let h = max(3, CGFloat(Double(slot.elevatedMinutes) / scaleMax) * halfH * prog)
                            let rect = CGRect(x: cx - barW * 0.5, y: midY - h - 1.5, width: barW, height: h)
                            let tint = slot.elevatedMinutes >= 45 ? CadenceStudioPalette.coralOverload : CadenceStudioPalette.tangerine
                            ctx.fill(
                                Path(roundedRect: rect, cornerRadius: barW * 0.45),
                                with: .color(tint.opacity(dimmed ? 0.32 : (isFocus ? 1.0 : 0.80)))
                            )
                        }

                        if slot.calmMinutes > 0 {
                            let h = max(3, CGFloat(Double(slot.calmMinutes) / scaleMax) * halfH * prog)
                            let rect = CGRect(x: cx - barW * 0.5, y: midY + 1.5, width: barW, height: h)
                            ctx.fill(
                                Path(roundedRect: rect, cornerRadius: barW * 0.45),
                                with: .color(CadenceStudioPalette.mintCalm.opacity(dimmed ? 0.32 : (isFocus ? 1.0 : 0.78)))
                            )
                        }

                        let netVal = min(scaleMax, max(-scaleMax, Double(slot.elevatedMinutes - slot.calmMinutes) * 0.65))
                        netPts.append(CGPoint(x: cx, y: midY - CGFloat(netVal / scaleMax) * halfH))
                    }

                    ctx.drawLayer { layer in
                        layer.clip(to: Path(CGRect(x: leftPad - 6, y: 0, width: (pW + 12) * prog, height: sz.height)))
                        if netPts.count >= 2 {
                            let segs = SmoothCurveGeometry.segments(through: netPts)
                            var curve = Path()
                            curve.move(to: segs[0].from)
                            for s in segs { curve.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
                            layer.stroke(curve, with: .color(CadenceStudioPalette.tangerine.opacity(0.90)), style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
                        }
                    }
                }
                .overlay {
                    StudioTapToInspectScrubOverlay(
                        isInspecting: scrubbedIndex != nil,
                        onTap: { pt in
                            guard let idx = hitSlot(at: pt.x, plotW: plotW) else { return }
                            onHaptic()
                            CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                                scrubbedIndex = (scrubbedIndex == idx) ? nil : idx
                            }
                        },
                        onScrub: { pt in
                            guard scrubbedIndex != nil,
                                  let idx = hitSlot(at: pt.x, plotW: plotW) else { return }
                            if idx != scrubbedIndex {
                                scrubbedIndex = idx
                                onHaptic()
                            }
                        },
                        onVerticalScrollExit: {}
                    )
                }
            }
            .frame(height: 168)

            HStack {
                ForEach(["00:00", "06:00", "12:00", "18:00", "24:00"], id: \.self) { label in
                    if label != "00:00" { Spacer() }
                    Text(label)
                        .font(.system(size: 9.5, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }
            }
            .padding(.leading, leftPad)
            .padding(.trailing, rightPad)
        }
    }
}

private struct StressIntradayHRCapsulePlot: View, Animatable {
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let dayStart: Date
    let samples: [StressIntradayHRSample]
    @Binding var scrubbedIndex: Int?
    let baselineBPM: Double?
    let dark: Bool
    var revealProgress: CGFloat = 1.0
    let onHaptic: () -> Void

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    private let leftPad: CGFloat = 4
    private let rightPad: CGFloat = 34

    private func normalizedX(for date: Date) -> CGFloat {
        let secs = date.timeIntervalSince(dayStart)
        return CGFloat(min(1.0, max(0.0, secs / 86_400.0)))
    }

    private func hitIndex(at x: CGFloat, plotW: CGFloat) -> Int? {
        guard !samples.isEmpty else { return nil }
        let nx = min(1.0, max(0.0, (x - leftPad) / max(1, plotW)))
        let targetDate = dayStart.addingTimeInterval(Double(nx) * 86_400.0)
        return samples.indices.min {
            abs(samples[$0].time.timeIntervalSince(targetDate)) < abs(samples[$1].time.timeIntervalSince(targetDate))
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let plotW = max(1, geo.size.width - leftPad - rightPad)
                Canvas { ctx, sz in
                    let topPad: CGFloat = 10
                    let bottomPad: CGFloat = 8
                    let pW = max(1, sz.width - leftPad - rightPad)
                    let pH = max(1, sz.height - topPad - bottomPad)

                    let bpms = samples.map(\.bpm)
                    let rawMin = min(bpms.min() ?? 52, baselineBPM.map { $0 - 5 } ?? 52)
                    let rawMax = max(bpms.max() ?? 84, baselineBPM.map { $0 + 5 } ?? 84)
                    let pad = max(4.0, (rawMax - rawMin) * 0.22)
                    let yMin = floor(rawMin - pad)
                    let yMax = ceil(rawMax + pad)
                    let span = max(8.0, yMax - yMin)

                    func yPos(_ v: Double) -> CGFloat {
                        topPad + (1.0 - CGFloat((v - yMin) / span)) * pH
                    }

                    for tick in [yMin, (yMin + yMax) * 0.5, yMax] {
                        SleepDetailChartGeometry.drawGridLine(&ctx, y: yPos(tick), leftPad: leftPad, plotW: pW, label: "\(Int(tick.rounded()))", dark: dark)
                    }

                    if let base = baselineBPM {
                        let hiY = yPos(base + 3.0)
                        let loY = yPos(base - 3.0)
                        ctx.fill(
                            Path(roundedRect: CGRect(x: leftPad, y: hiY, width: pW, height: max(4, loY - hiY)), cornerRadius: 6),
                            with: .color(CadenceStudioPalette.skyBalance.opacity(dark ? 0.14 : 0.10))
                        )
                        let by = yPos(base)
                        var bLine = Path()
                        bLine.move(to: CGPoint(x: leftPad, y: by))
                        bLine.addLine(to: CGPoint(x: leftPad + pW, y: by))
                        ctx.stroke(bLine, with: .color(CadenceStudioPalette.skyBalance.opacity(0.55)), style: StrokeStyle(lineWidth: 1.0, dash: [4, 3]))
                    }

                    let coords: [CGPoint] = samples.map { s in
                        CGPoint(x: leftPad + normalizedX(for: s.time) * pW, y: yPos(s.bpm))
                    }
                    let prog = min(1.0, max(0.0, revealProgress))

                    // Deviation capsules from baseline (or +/-2.5 bpm quiet-window capsule)
                    let capW: CGFloat = samples.count > 16 ? 4.5 : 6.5
                    for (idx, sample) in samples.enumerated() {
                        let p = coords[idx]
                        let anchorBPM = baselineBPM ?? sample.bpm
                        let rawTop = min(p.y, yPos(anchorBPM + 1.5))
                        let rawBot = max(p.y, yPos(anchorBPM - 1.5))
                        let midC = (rawTop + rawBot) * 0.5
                        let halfC = (rawBot - rawTop) * 0.5 * prog
                        let capH = max(6, halfC * 2)
                        let tint: Color = {
                            guard let base = baselineBPM else { return CadenceStudioPalette.coralOverload }
                            if sample.bpm > base + 3.0 { return CadenceStudioPalette.coralOverload }
                            if sample.bpm < base - 3.0 { return CadenceStudioPalette.mintCalm }
                            return CadenceStudioPalette.skyBalance
                        }()
                        ctx.fill(
                            Path(roundedRect: CGRect(x: p.x - capW * 0.5, y: midC - capH * 0.5, width: capW, height: capH), cornerRadius: capW * 0.5),
                            with: .color(tint.opacity(dark ? 0.30 : 0.22))
                        )
                    }

                    ctx.drawLayer { layer in
                        layer.clip(to: Path(CGRect(x: leftPad - 6, y: 0, width: (pW + 12) * prog, height: sz.height)))
                        if coords.count >= 2 {
                            let segs = SmoothCurveGeometry.segments(through: coords)
                            var curve = Path()
                            curve.move(to: segs[0].from)
                            for seg in segs {
                                curve.addCurve(to: seg.to, control1: seg.c1, control2: seg.c2)
                            }
                            layer.stroke(curve, with: .color(CadenceStudioPalette.coralOverload.opacity(0.86)), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
                        }

                        let focusIdx = scrubbedIndex ?? (samples.indices.last ?? 0)
                        for (idx, sample) in samples.enumerated() {
                            let p = coords[idx]
                            let dotColor: Color = {
                                guard let base = baselineBPM else { return CadenceStudioPalette.coralOverload }
                                if sample.bpm > base + 3.0 { return CadenceStudioPalette.coralOverload }
                                if sample.bpm < base - 3.0 { return CadenceStudioPalette.mintCalm }
                                return CadenceStudioPalette.skyBalance
                            }()
                            if idx == focusIdx {
                                if scrubbedIndex != nil {
                                    SleepDetailChartGeometry.drawCursor(&layer, x: p.x, top: topPad, bottom: topPad + pH, color: dotColor)
                                }
                                layer.fill(Path(ellipseIn: CGRect(x: p.x - 8.5, y: p.y - 8.5, width: 17, height: 17)), with: .color(dotColor.opacity(0.22)))
                                SleepDetailChartGeometry.drawDot(&layer, at: p, radius: 4.8, color: dotColor, ringWidth: 2.0)
                            } else {
                                SleepDetailChartGeometry.drawDot(&layer, at: p, radius: 3.0, color: dotColor, ringWidth: 1.3)
                            }
                        }
                    }
                }
                .overlay {
                    StudioTapToInspectScrubOverlay(
                        isInspecting: scrubbedIndex != nil,
                        onTap: { pt in
                            guard let idx = hitIndex(at: pt.x, plotW: plotW) else { return }
                            onHaptic()
                            CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                                scrubbedIndex = (scrubbedIndex == idx) ? nil : idx
                            }
                        },
                        onScrub: { pt in
                            guard scrubbedIndex != nil,
                                  let idx = hitIndex(at: pt.x, plotW: plotW) else { return }
                            if idx != scrubbedIndex {
                                scrubbedIndex = idx
                                onHaptic()
                            }
                        },
                        onVerticalScrollExit: {}
                    )
                }
            }
            .frame(height: 168)

            HStack {
                ForEach(["00:00", "06:00", "12:00", "18:00", "24:00"], id: \.self) { label in
                    if label != "00:00" { Spacer() }
                    Text(label)
                        .font(.system(size: 9.5, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }
            }
            .padding(.leading, leftPad)
            .padding(.trailing, rightPad)
        }
    }
}

private struct StressHRVRawScrubPlot: View, Animatable {
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let samples: [StressHRVSample]
    let focusedID: String
    @Binding var scrubbedID: String?
    let baseline: Double?
    let isIntraday: Bool
    let dark: Bool
    var revealProgress: CGFloat = 1.0
    let onHaptic: () -> Void

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    private var yBounds: (min: Double, max: Double) {
        let vals = samples.map(\.milliseconds)
        let rawMin = min(vals.min() ?? 20, baseline.map { $0 * 0.85 } ?? 20)
        let rawMax = max(vals.max() ?? 80, baseline.map { $0 * 1.15 } ?? 80)
        let pad = max(8.0, (rawMax - rawMin) * 0.16)
        return (max(0, floor(rawMin - pad)), ceil(rawMax + pad))
    }

    private func hitSample(at x: CGFloat, leftPad: CGFloat, plotW: CGFloat) -> StressHRVSample? {
        guard let first = samples.first?.endDate, let last = samples.last?.endDate else { return nil }
        let span = max(1, last.timeIntervalSince(first))
        let frac = min(1, max(0, Double((x - leftPad) / max(1, plotW))))
        let target = first.addingTimeInterval(frac * span)
        return samples.min { abs($0.endDate.timeIntervalSince(target)) < abs($1.endDate.timeIntervalSince(target)) }
    }

    var body: some View {
        let bounds = yBounds
        let firstDate = samples.first?.endDate ?? Date().addingTimeInterval(-86_400)
        let lastDate = samples.last?.endDate ?? Date()
        let tSpan = max(1, lastDate.timeIntervalSince(firstDate))
        let leftPad: CGFloat = 4
        let rightPad: CGFloat = 34

        VStack(spacing: 6) {
            GeometryReader { geo in
                let plotW = max(1, geo.size.width - leftPad - rightPad)
                Canvas { ctx, sz in
                    let topPad: CGFloat = 10
                    let bottomPad: CGFloat = 8
                    let pW = max(1, sz.width - leftPad - rightPad)
                    let pH = max(1, sz.height - topPad - bottomPad)
                    let span = max(1, bounds.max - bounds.min)

                    func yPos(_ v: Double) -> CGFloat {
                        topPad + (1 - CGFloat((v - bounds.min) / span)) * pH
                    }

                    func pt(_ s: StressHRVSample) -> CGPoint {
                        let nx = samples.count > 1 ? CGFloat(s.endDate.timeIntervalSince(firstDate) / tSpan) : 0.5
                        return CGPoint(x: leftPad + nx * pW, y: yPos(s.milliseconds))
                    }

                    for tick in [bounds.min, (bounds.min + bounds.max) * 0.5, bounds.max] {
                        SleepDetailChartGeometry.drawGridLine(&ctx, y: yPos(tick), leftPad: leftPad, plotW: pW, label: "\(Int(tick.rounded()))", dark: dark)
                    }

                    if let base = baseline {
                        let hiY = yPos(base * 1.15)
                        let loY = yPos(base * 0.85)
                        let bandRect = CGRect(x: leftPad, y: hiY, width: pW, height: max(4, loY - hiY))
                        ctx.fill(
                            Path(roundedRect: bandRect, cornerRadius: 6),
                            with: .color(CadenceStudioPalette.violetAdaptive.opacity(dark ? 0.14 : 0.09))
                        )
                        let by = yPos(base)
                        var bLine = Path()
                        bLine.move(to: CGPoint(x: leftPad, y: by))
                        bLine.addLine(to: CGPoint(x: leftPad + pW, y: by))
                        ctx.stroke(bLine, with: .color(CadenceStudioPalette.violetAdaptive.opacity(0.55)), style: StrokeStyle(lineWidth: 1.0, dash: [4, 3]))
                    }

                    let coords = samples.map(pt)
                    let prog = min(1.0, max(0.0, revealProgress))
                    let baseY = topPad + pH

                    ctx.drawLayer { layer in
                        layer.clip(to: Path(CGRect(x: leftPad - 6, y: 0, width: (pW + 12) * prog, height: sz.height)))
                        if coords.count >= 2 {
                            let segs = SmoothCurveGeometry.segments(through: coords)
                            let area = SmoothCurveGeometry.areaPath(segments: segs, baselineY: baseY)
                            layer.fill(
                                area,
                                with: .linearGradient(
                                    Gradient(colors: [CadenceStudioPalette.violetAdaptive.opacity(dark ? 0.24 : 0.16), .clear]),
                                    startPoint: CGPoint(x: leftPad, y: topPad),
                                    endPoint: CGPoint(x: leftPad, y: baseY)
                                )
                            )
                            var curve = Path()
                            curve.move(to: segs[0].from)
                            for seg in segs {
                                curve.addCurve(to: seg.to, control1: seg.c1, control2: seg.c2)
                            }
                            layer.stroke(curve, with: .color(CadenceStudioPalette.violetAdaptive.opacity(0.92)), style: StrokeStyle(lineWidth: 2.1, lineCap: .round))
                        }

                        for sample in samples {
                            let p = pt(sample)
                            let dotColor: Color = {
                                guard let base = baseline else { return CadenceStudioPalette.violetAdaptive }
                                return sample.milliseconds >= base ? CadenceStudioPalette.mintCalm : CadenceStudioPalette.tangerine
                            }()
                            if sample.id == focusedID {
                                if scrubbedID != nil {
                                    SleepDetailChartGeometry.drawCursor(&layer, x: p.x, top: topPad, bottom: baseY, color: dotColor)
                                }
                                layer.fill(Path(ellipseIn: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18)), with: .color(dotColor.opacity(0.22)))
                                SleepDetailChartGeometry.drawDot(&layer, at: p, radius: 5.0, color: dotColor, ringWidth: 2.0)
                            } else {
                                let r: CGFloat = samples.count > 24 ? 2.2 : 3.0
                                layer.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(dotColor.opacity(0.80)))
                            }
                        }
                    }
                }
                .overlay {
                    StudioTapToInspectScrubOverlay(
                        isInspecting: scrubbedID != nil,
                        onTap: { pt in
                            guard let hit = hitSample(at: pt.x, leftPad: leftPad, plotW: plotW) else { return }
                            onHaptic()
                            CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                                scrubbedID = (scrubbedID == hit.id) ? nil : hit.id
                            }
                        },
                        onScrub: { pt in
                            guard scrubbedID != nil,
                                  let hit = hitSample(at: pt.x, leftPad: leftPad, plotW: plotW) else { return }
                            if hit.id != scrubbedID {
                                scrubbedID = hit.id
                                onHaptic()
                            }
                        },
                        onVerticalScrollExit: {}
                    )
                }
            }
            .frame(height: 168)

            HStack {
                ForEach(0..<4, id: \.self) { idx in
                    if idx > 0 { Spacer() }
                    let dt = firstDate.addingTimeInterval(tSpan * Double(idx) / 3.0)
                    let label = isIntraday
                        ? StudioDateFormatters.hourMinute.string(from: dt)
                        : StudioDateFormatters.monthDay.string(from: dt)
                    Text(label)
                        .font(.system(size: 9.5, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }
            }
            .padding(.leading, leftPad)
            .padding(.trailing, rightPad)
        }
    }
}

private struct StressRestingHRCorridorCanvas: View, Animatable {
    let days: [StressDaySummary]
    let activeDayID: String
    let scrubbedDayID: String?
    let baselineBPM: Double?
    let leftPad: CGFloat
    let rightPad: CGFloat
    let dark: Bool
    var revealProgress: CGFloat = 1.0

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    var body: some View {
        Canvas { ctx, sz in
            let topPad = SleepDetailChartGeometry.topPad
            let bottomPad = SleepDetailChartGeometry.bottomPad
            let plotW = max(1, sz.width - leftPad - rightPad)
            let plotH = max(1, sz.height - topPad - bottomPad)
            let focusID = scrubbedDayID ?? activeDayID
            let prog = min(1.0, max(0.0, revealProgress))

            let medianVals = days.compactMap(\.medianRestingHR)
            let pairedVals = days.flatMap { $0.measuredResults.compactMap(\.pairedHeartRateBPM) }
            let allVals = medianVals + pairedVals
            let rawMin = min(allVals.min() ?? 52, baselineBPM.map { $0 - 4 } ?? 52)
            let rawMax = max(allVals.max() ?? 82, baselineBPM.map { $0 + 4 } ?? 82)
            let pad = max(4.0, (rawMax - rawMin) * 0.20)
            let yMin = floor(rawMin - pad)
            let yMax = ceil(rawMax + pad)
            let span = max(8.0, yMax - yMin)

            func yPos(_ v: Double) -> CGFloat {
                topPad + (1.0 - CGFloat((v - yMin) / span)) * plotH
            }

            for tick in [yMin, (yMin + yMax) * 0.5, yMax] {
                SleepDetailChartGeometry.drawGridLine(&ctx, y: yPos(tick), leftPad: leftPad, plotW: plotW, label: "\(Int(tick.rounded()))", dark: dark)
            }

            if let base = baselineBPM {
                let hiY = yPos(base + 3.0)
                let loY = yPos(base - 3.0)
                ctx.fill(
                    Path(roundedRect: CGRect(x: leftPad, y: hiY, width: plotW, height: max(4, loY - hiY)), cornerRadius: 6),
                    with: .color(CadenceStudioPalette.skyBalance.opacity(dark ? 0.14 : 0.10))
                )
                let by = yPos(base)
                var line = Path()
                line.move(to: CGPoint(x: leftPad, y: by))
                line.addLine(to: CGPoint(x: leftPad + plotW, y: by))
                ctx.stroke(line, with: .color(CadenceStudioPalette.skyBalance.opacity(0.55)), style: StrokeStyle(lineWidth: 1.0, dash: [4, 3]))
            }

            let slotW = SleepDetailChartGeometry.slotWidth(count: days.count, plotW: plotW)
            let capW = min(11, max(4.5, slotW * 0.36))

            for (idx, day) in days.enumerated() {
                let dayHRs = day.measuredResults.compactMap(\.pairedHeartRateBPM)
                guard let lo = dayHRs.min(), let hi = dayHRs.max(), hi > lo + 0.5 else { continue }
                let cx = SleepDetailChartGeometry.slotX(idx, count: days.count, leftPad: leftPad, plotW: plotW)
                let isFocus = day.id == focusID
                let dimmed = (scrubbedDayID != nil && !isFocus)
                let rawTop = yPos(hi)
                let rawBot = yPos(lo)
                let midC = (rawTop + rawBot) * 0.5
                let halfC = (rawBot - rawTop) * 0.5 * prog
                let rect = CGRect(x: cx - capW * 0.5, y: midC - halfC, width: capW, height: max(6, halfC * 2))
                ctx.fill(
                    Path(roundedRect: rect, cornerRadius: capW * 0.5),
                    with: .color(CadenceStudioPalette.coralOverload.opacity(dimmed ? 0.14 : (dark ? 0.30 : 0.22)))
                )
            }

            var coords: [(idx: Int, day: StressDaySummary, pt: CGPoint, bpm: Double)] = []
            for (idx, day) in days.enumerated() {
                guard let bpm = day.medianRestingHR else { continue }
                let cx = SleepDetailChartGeometry.slotX(idx, count: days.count, leftPad: leftPad, plotW: plotW)
                coords.append((idx, day, CGPoint(x: cx, y: yPos(bpm)), bpm))
            }

            ctx.drawLayer { layer in
                layer.clip(to: Path(CGRect(x: leftPad - 6, y: 0, width: (plotW + 12) * prog, height: sz.height)))
                if coords.count >= 2 {
                    let segs = SmoothCurveGeometry.segments(through: coords.map(\.pt))
                    var path = Path()
                    path.move(to: segs[0].from)
                    for seg in segs {
                        path.addCurve(to: seg.to, control1: seg.c1, control2: seg.c2)
                    }
                    layer.stroke(path, with: .color(CadenceStudioPalette.coralOverload.opacity(0.85)), style: StrokeStyle(lineWidth: 2.1, lineCap: .round))
                }

                for item in coords {
                    let isFocus = item.day.id == focusID
                    let dotColor: Color = {
                        guard let base = baselineBPM else { return CadenceStudioPalette.coralOverload }
                        if item.bpm > base + 3.0 { return CadenceStudioPalette.coralOverload }
                        if item.bpm < base - 3.0 { return CadenceStudioPalette.mintCalm }
                        return CadenceStudioPalette.skyBalance
                    }()
                    if isFocus {
                        if scrubbedDayID != nil {
                            SleepDetailChartGeometry.drawCursor(&layer, x: item.pt.x, top: topPad, bottom: topPad + plotH, color: dotColor)
                        }
                        layer.fill(Path(ellipseIn: CGRect(x: item.pt.x - 9, y: item.pt.y - 9, width: 18, height: 18)), with: .color(dotColor.opacity(0.22)))
                        SleepDetailChartGeometry.drawDot(&layer, at: item.pt, radius: 5.0, color: dotColor, ringWidth: 2.0)
                    } else {
                        SleepDetailChartGeometry.drawDot(&layer, at: item.pt, radius: 3.3, color: dotColor, ringWidth: 1.4)
                    }
                }
            }
        }
    }
}

private struct StressCircadianProfilePlot: View, Animatable {
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let buckets: [(bucket: StressCircadianBucket, dayAvg: Int?, windowAvg: Int?)]
    @Binding var scrubbedBucket: StressCircadianBucket?
    let dark: Bool
    var revealProgress: CGFloat = 1.0
    let onHaptic: () -> Void

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    private let leftPad: CGFloat = 4
    private let rightPad: CGFloat = 34

    private func shortName(_ b: StressCircadianBucket) -> String {
        switch b {
        case .overnight: "夜间"
        case .morning: "上午"
        case .daytime: "午后"
        case .evening: "晚间"
        }
    }

    private func hitBucket(at x: CGFloat, plotW: CGFloat) -> StressCircadianBucket? {
        guard !buckets.isEmpty else { return nil }
        let slotW = plotW / CGFloat(buckets.count)
        let idx = min(buckets.count - 1, max(0, Int(floor((x - leftPad) / max(1, slotW)))))
        return buckets[idx].bucket
    }

    var body: some View {
        GeometryReader { geo in
            let plotW = max(1, geo.size.width - leftPad - rightPad)
            Canvas { ctx, sz in
                let topPad: CGFloat = 12
                let bottomPad: CGFloat = 24
                let pW = max(1, sz.width - leftPad - rightPad)
                let pH = max(1, sz.height - topPad - bottomPad)
                let baselineY = topPad + pH
                let prog = min(1.0, max(0.0, revealProgress))

                func yPos(_ score: Int) -> CGFloat {
                    topPad + (1.0 - CGFloat(min(100, max(0, score))) / 100.0) * pH
                }

                for tick in [30, 60, 100] {
                    SleepDetailChartGeometry.drawGridLine(&ctx, y: yPos(tick), leftPad: leftPad, plotW: pW, label: "\(tick)", dark: dark)
                }

                let count = max(1, buckets.count)
                let slotW = pW / CGFloat(count)
                let barW = min(36, slotW * 0.44)

                var rhythmCenters: [CGPoint] = []
                var peakIndex = 0
                var peakScore = -1
                for (idx, item) in buckets.enumerated() {
                    if let s = item.dayAvg ?? item.windowAvg, s >= peakScore {
                        peakScore = s
                        peakIndex = idx
                    }
                }

                for (idx, item) in buckets.enumerated() {
                    let cx = leftPad + (CGFloat(idx) + 0.5) * slotW
                    let isFocus = scrubbedBucket == item.bucket
                    let dimmed = (scrubbedBucket != nil && !isFocus)
                    let displayScore = item.dayAvg ?? item.windowAvg

                    if isFocus {
                        let cTint = displayScore.map { CadencePulseCompanionView.companionTint(for: StressGrade.from(score: $0)) } ?? CadenceStudioPalette.skyBalance
                        SleepDetailChartGeometry.drawCursor(&ctx, x: cx, top: topPad, bottom: baselineY, color: cTint)
                    }

                    if let score = displayScore {
                        let rawTopY = yPos(score)
                        let topY = baselineY - (baselineY - rawTopY) * prog
                        rhythmCenters.append(CGPoint(x: cx, y: rawTopY))
                        let tint = CadencePulseCompanionView.companionTint(for: StressGrade.from(score: score))
                        let barH = max(6, baselineY - topY)
                        let rect = CGRect(x: cx - barW * 0.5, y: topY, width: barW, height: barH)
                        ctx.fill(
                            Path(roundedRect: rect, cornerRadius: 10),
                            with: .linearGradient(
                                Gradient(colors: [
                                    tint.opacity(dimmed ? 0.30 : (item.dayAvg == nil ? 0.48 : 0.94)),
                                    tint.opacity(dimmed ? 0.10 : 0.26),
                                ]),
                                startPoint: CGPoint(x: cx, y: topY),
                                endPoint: CGPoint(x: cx, y: baselineY)
                            )
                        )
                        if prog > 0.45 {
                            ctx.draw(
                                Text("\(score)%")
                                    .font(.system(size: 10.5, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(CadenceStudioPalette.ink.opacity((dimmed ? 0.45 : 1.0) * Double(prog))),
                                at: CGPoint(x: cx, y: max(topPad + 6, topY - 9))
                            )
                        }
                        if idx == peakIndex && prog > 0.3 {
                            ctx.fill(Path(ellipseIn: CGRect(x: cx - 7, y: topY - 7, width: 14, height: 14)), with: .color(tint.opacity(0.24)))
                            SleepDetailChartGeometry.drawDot(&ctx, at: CGPoint(x: cx, y: topY), radius: 4.0, color: tint, ringWidth: 1.6)
                        }
                    }

                    if let wAvg = item.windowAvg {
                        let wy = yPos(wAvg)
                        var ref = Path()
                        ref.move(to: CGPoint(x: cx - barW * 0.62, y: wy))
                        ref.addLine(to: CGPoint(x: cx + barW * 0.62, y: wy))
                        ctx.stroke(ref, with: .color(CadenceStudioPalette.ink.opacity(dimmed ? 0.30 : 0.68)), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
                    }

                    ctx.draw(
                        Text(shortName(item.bucket))
                            .font(.system(size: 10.5, weight: isFocus ? .bold : .semibold))
                            .foregroundStyle(isFocus ? CadenceStudioPalette.ink : CadenceStudioPalette.secondaryInk),
                        at: CGPoint(x: cx, y: baselineY + 13)
                    )
                }

                if rhythmCenters.count >= 2 {
                    ctx.drawLayer { layer in
                        layer.clip(to: Path(CGRect(x: leftPad - 6, y: 0, width: (pW + 12) * prog, height: sz.height)))
                        let segs = SmoothCurveGeometry.segments(through: rhythmCenters)
                        var curve = Path()
                        curve.move(to: segs[0].from)
                        for seg in segs {
                            curve.addCurve(to: seg.to, control1: seg.c1, control2: seg.c2)
                        }
                        layer.stroke(
                            curve,
                            with: .color(CadenceStudioPalette.skyBalance.opacity(0.65)),
                            style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [3, 3])
                        )
                    }
                }
            }
            .overlay {
                StudioTapToInspectScrubOverlay(
                    isInspecting: scrubbedBucket != nil,
                    onTap: { pt in
                        guard let hit = hitBucket(at: pt.x, plotW: plotW) else { return }
                        onHaptic()
                        CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                            scrubbedBucket = (scrubbedBucket == hit) ? nil : hit
                        }
                    },
                    onScrub: { pt in
                        guard scrubbedBucket != nil,
                              let hit = hitBucket(at: pt.x, plotW: plotW) else { return }
                        if hit != scrubbedBucket {
                            scrubbedBucket = hit
                            onHaptic()
                        }
                    },
                    onVerticalScrollExit: {}
                )
            }
        }
        .frame(height: 168)
    }
}

private struct StressCircadianMultiDayCanvas: View, Animatable {
    let days: [StressDaySummary]
    let activeDayID: String
    let scrubbedDayID: String?
    let leftPad: CGFloat
    let rightPad: CGFloat
    let dark: Bool
    var revealProgress: CGFloat = 1.0

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    private func activeLoad(for day: StressDaySummary) -> Double? {
        let vals = [day.daytimeAvg, day.eveningAvg].compactMap { $0 }
        guard !vals.isEmpty else { return day.averageScore.map(Double.init) }
        return Double(vals.reduce(0, +)) / Double(vals.count)
    }

    private func recoveryLoad(for day: StressDaySummary) -> Double? {
        let vals = [day.overnightAvg, day.morningAvg].compactMap { $0 }
        guard !vals.isEmpty else { return day.minScore.map(Double.init) }
        return Double(vals.reduce(0, +)) / Double(vals.count)
    }

    var body: some View {
        Canvas { ctx, sz in
            let topPad = SleepDetailChartGeometry.topPad
            let bottomPad = SleepDetailChartGeometry.bottomPad
            let plotW = max(1, sz.width - leftPad - rightPad)
            let plotH = max(1, sz.height - topPad - bottomPad)
            let focusID = scrubbedDayID ?? activeDayID
            let prog = min(1.0, max(0.0, revealProgress))

            func yPos(_ score: Double) -> CGFloat {
                topPad + (1.0 - CGFloat(min(100.0, max(0.0, score)) / 100.0)) * plotH
            }

            for tick in [25.0, 50.0, 75.0] {
                SleepDetailChartGeometry.drawGridLine(&ctx, y: yPos(tick), leftPad: leftPad, plotW: plotW, label: "\(Int(tick))", dark: dark)
            }

            var activePts: [(day: StressDaySummary, pt: CGPoint)] = []
            var calmPts: [(day: StressDaySummary, pt: CGPoint)] = []
            let slotW = SleepDetailChartGeometry.slotWidth(count: days.count, plotW: plotW)
            let capW = min(9, max(4, slotW * 0.28))

            for (idx, day) in days.enumerated() {
                let cx = SleepDetailChartGeometry.slotX(idx, count: days.count, leftPad: leftPad, plotW: plotW)
                let aVal = activeLoad(for: day)
                let rVal = recoveryLoad(for: day)
                if let a = aVal { activePts.append((day, CGPoint(x: cx, y: yPos(a)))) }
                if let r = rVal { calmPts.append((day, CGPoint(x: cx, y: yPos(r)))) }

                if let a = aVal, let r = rVal {
                    let rawTop = min(yPos(a), yPos(r))
                    let rawBot = max(yPos(a), yPos(r))
                    let midC = (rawTop + rawBot) * 0.5
                    let halfC = (rawBot - rawTop) * 0.5 * prog
                    let dimmed = (scrubbedDayID != nil && day.id != focusID)
                    ctx.fill(
                        Path(roundedRect: CGRect(x: cx - capW * 0.5, y: midC - halfC, width: capW, height: max(4, halfC * 2)), cornerRadius: capW * 0.5),
                        with: .color(CadenceStudioPalette.skyBalance.opacity(dimmed ? 0.12 : (dark ? 0.22 : 0.16)))
                    )
                }
            }

            ctx.drawLayer { layer in
                layer.clip(to: Path(CGRect(x: leftPad - 6, y: 0, width: (plotW + 12) * prog, height: sz.height)))
                if activePts.count >= 2 {
                    let segs = SmoothCurveGeometry.segments(through: activePts.map(\.pt))
                    var p = Path()
                    p.move(to: segs[0].from)
                    for seg in segs { p.addCurve(to: seg.to, control1: seg.c1, control2: seg.c2) }
                    layer.stroke(p, with: .color(CadenceStudioPalette.tangerine.opacity(0.88)), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
                }

                if calmPts.count >= 2 {
                    let segs = SmoothCurveGeometry.segments(through: calmPts.map(\.pt))
                    var p = Path()
                    p.move(to: segs[0].from)
                    for seg in segs { p.addCurve(to: seg.to, control1: seg.c1, control2: seg.c2) }
                    layer.stroke(p, with: .color(CadenceStudioPalette.mintCalm.opacity(0.86)), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
                }

                for item in activePts {
                    let isFocus = item.day.id == focusID
                    if isFocus && scrubbedDayID != nil {
                        SleepDetailChartGeometry.drawCursor(&layer, x: item.pt.x, top: topPad, bottom: topPad + plotH, color: CadenceStudioPalette.tangerine)
                    }
                    SleepDetailChartGeometry.drawDot(
                        &layer,
                        at: item.pt,
                        radius: isFocus ? 4.6 : 2.8,
                        color: CadenceStudioPalette.tangerine,
                        ringWidth: isFocus ? 1.8 : 1.2
                    )
                }

                for item in calmPts {
                    let isFocus = item.day.id == focusID
                    SleepDetailChartGeometry.drawDot(
                        &layer,
                        at: item.pt,
                        radius: isFocus ? 4.4 : 2.6,
                        color: CadenceStudioPalette.mintCalm,
                        ringWidth: isFocus ? 1.8 : 1.1
                    )
                }
            }
        }
    }
}

private struct StressRangeSpanCanvas: View, Animatable {
    let days: [StressDaySummary]
    let activeDayID: String
    let scrubbedDayID: String?
    let leftPad: CGFloat
    let rightPad: CGFloat
    let dark: Bool
    var revealProgress: CGFloat = 1.0

    var animatableData: CGFloat {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    var body: some View {
        Canvas { ctx, sz in
            let topPad = SleepDetailChartGeometry.topPad
            let bottomPad = SleepDetailChartGeometry.bottomPad
            let plotW = max(1, sz.width - leftPad - rightPad)
            let plotH = max(1, sz.height - topPad - bottomPad)
            let focusID = scrubbedDayID ?? activeDayID
            let prog = min(1.0, max(0.0, revealProgress))

            func yPos(_ score: Double) -> CGFloat {
                topPad + (1.0 - CGFloat(min(100.0, max(0.0, score)) / 100.0)) * plotH
            }

            for tick in [25.0, 50.0, 75.0] {
                SleepDetailChartGeometry.drawGridLine(&ctx, y: yPos(tick), leftPad: leftPad, plotW: plotW, label: "\(Int(tick))", dark: dark)
            }

            let slotW = SleepDetailChartGeometry.slotWidth(count: days.count, plotW: plotW)
            let barW = min(14, max(5, slotW * 0.46))

            var avgCoords: [(day: StressDaySummary, pt: CGPoint)] = []

            for (idx, day) in days.enumerated() {
                let cx = SleepDetailChartGeometry.slotX(idx, count: days.count, leftPad: leftPad, plotW: plotW)
                let isFocus = day.id == focusID
                let dimmed = (scrubbedDayID != nil && !isFocus)

                if isFocus && scrubbedDayID != nil {
                    let cTint = day.peakScore.map { CadencePulseCompanionView.companionTint(for: StressGrade.from(score: $0)) } ?? CadenceStudioPalette.highLoad
                    SleepDetailChartGeometry.drawCursor(&ctx, x: cx, top: topPad, bottom: topPad + plotH, color: cTint)
                }

                if let lo = day.minScore, let hi = day.peakScore {
                    let rawTop = yPos(Double(hi))
                    let rawBot = yPos(Double(lo))
                    let midC = (rawTop + rawBot) * 0.5
                    let halfC = (rawBot - rawTop) * 0.5 * prog
                    let topY = midC - halfC
                    let h = max(6, halfC * 2)
                    let rect = CGRect(x: cx - barW * 0.5, y: topY, width: barW, height: h)
                    let hiTint = CadencePulseCompanionView.companionTint(for: StressGrade.from(score: hi))
                    let loTint = CadencePulseCompanionView.companionTint(for: StressGrade.from(score: lo))
                    ctx.fill(
                        Path(roundedRect: rect, cornerRadius: barW * 0.5),
                        with: .linearGradient(
                            Gradient(colors: [
                                hiTint.opacity(dimmed ? 0.32 : (isFocus ? 0.98 : 0.84)),
                                loTint.opacity(dimmed ? 0.24 : (isFocus ? 0.86 : 0.66)),
                            ]),
                            startPoint: CGPoint(x: cx, y: topY),
                            endPoint: CGPoint(x: cx, y: topY + h)
                        )
                    )
                }

                if let avg = day.averageScore {
                    avgCoords.append((day, CGPoint(x: cx, y: yPos(Double(avg)))))
                }
            }

            ctx.drawLayer { layer in
                layer.clip(to: Path(CGRect(x: leftPad - 6, y: 0, width: (plotW + 12) * prog, height: sz.height)))
                if avgCoords.count >= 2 {
                    let segs = SmoothCurveGeometry.segments(through: avgCoords.map(\.pt))
                    var curve = Path()
                    curve.move(to: segs[0].from)
                    for seg in segs {
                        curve.addCurve(to: seg.to, control1: seg.c1, control2: seg.c2)
                    }
                    layer.stroke(
                        curve,
                        with: .color(CadenceStudioPalette.skyBalance.opacity(0.90)),
                        style: StrokeStyle(lineWidth: 1.9, lineCap: .round)
                    )
                }

                for item in avgCoords {
                    let isFocus = item.day.id == focusID
                    SleepDetailChartGeometry.drawDot(
                        &layer,
                        at: item.pt,
                        radius: isFocus ? 4.4 : 2.8,
                        color: CadenceStudioPalette.skyBalance,
                        ringWidth: isFocus ? 1.9 : 1.2
                    )
                }
            }
        }
    }
}

// MARK: - Minimalist Health States & Permission Sheet

private struct StudioLoadingStrip: View {
    let title: String

    var body: some View {
        HStack(spacing: 12) {
            MitosisOrbitBadge(size: 20, dotColor: CadenceStudioPalette.violetAdaptive, speed: 3.2)
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(CadenceStudioPalette.secondaryInk)
            Spacer()
        }
        .padding(14)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct StudioHealthAuthorizeCard: View {
    @Environment(Store.self) private var store
    let module: HealthModule
    let onAuthorize: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Circle().fill(CadenceStudioPalette.violetAdaptive).frame(width: 8, height: 8)
                Text("Apple 健康 · \(module.title)")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(CadenceStudioPalette.ink)
            }
            Spacer()
            Button {
                store.playHaptic(.submit)
                onAuthorize()
            } label: {
                Text("授权")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(CadenceStudioPalette.ctaInk)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 38)
                    .background(CadenceStudioPalette.ctaFill, in: Capsule())
            }
            .buttonStyle(CadencePressStyle(scale: 0.95))
            .accessibilityIdentifier("health.authorize.\(module.rawValue)")
        }
        .padding(16)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
    }
}

private struct StudioHealthEmptyCard: View {
    @Environment(Store.self) private var store
    let title: String
    let showPermissionCheck: Bool
    let onCheckPermission: () -> Void
    var onRetry: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(CadenceStudioPalette.secondaryInk)
            Spacer(minLength: 4)
            if showPermissionCheck {
                Button {
                    store.playHaptic(.press)
                    onCheckPermission()
                } label: {
                    Text("权限")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(CadenceStudioPalette.ctaInk)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 34)
                        .background(CadenceStudioPalette.ctaFill, in: Capsule())
                }
                .buttonStyle(CadencePressStyle(scale: 0.95))
            }
            if let onRetry {
                Button {
                    store.playHaptic(.press)
                    onRetry()
                } label: {
                    Text("刷新")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(CadenceStudioPalette.ink)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 34)
                        .background(CadenceStudioPalette.canvas, in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                        }
                }
                .buttonStyle(CadencePressStyle(scale: 0.95))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
    }
}

private struct HealthPermissionSheet: View {
    @Environment(Store.self) private var store
    @Environment(HealthStore.self) private var healthStore
    @Environment(\.dismiss) private var dismiss
    let module: HealthModule

    private var dataTypeLabel: String {
        switch module {
        case .running: "体能训练（跑步、心率、步频与路线）"
        case .sleep: "睡眠分期、心率、心率变异性、血氧、呼吸、手腕温度与步数"
        case .stress: "压力评分相关健康数据"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("只读数据类型") {
                    LabeledContent(module.title, value: dataTypeLabel)
                }

                Section {
                    Button("重新授权并刷新") {
                        store.playHaptic(.submit)
                        Task {
                            await healthStore.authorizeAndLoad(module)
                            dismiss()
                        }
                    }
                    Button("系统设置") {
                        store.playHaptic(.press)
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
            }
            .navigationTitle("健康权限")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Editorial Natural-Language Metric Guides & Project-Tailored FAQs

private struct StudioMetricGuide: Equatable {
    let headline: String
    let paragraphs: [String]
}

private struct StudioMetricGuideCard: View {
    let guide: StudioMetricGuide
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(guide.headline)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(CadenceStudioPalette.ink)

            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(guide.paragraphs.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }
}

private enum StudioFAQPaletteKind: Equatable {
    case violet, electric, mint, sky, tangerine, coral

    func color(dark: Bool) -> Color {
        switch self {
        case .violet: CadenceStudioPalette.violetAdaptive
        case .electric: CadenceStudioPalette.electricViolet
        case .mint: CadenceStudioPalette.mintCalm
        case .sky: CadenceStudioPalette.skyBalance
        case .tangerine: CadenceStudioPalette.tangerine
        case .coral: CadenceStudioPalette.coralOverload
        }
    }

    func cardBackdrop(dark: Bool) -> [Color] {
        switch self {
        case .violet:
            return dark
                ? [Color(red: 0.16, green: 0.14, blue: 0.29), Color(red: 0.09, green: 0.09, blue: 0.16)]
                : [Color(red: 0.91, green: 0.90, blue: 0.99), Color(red: 0.96, green: 0.95, blue: 1.00)]
        case .electric:
            return dark
                ? [Color(red: 0.19, green: 0.13, blue: 0.31), Color(red: 0.10, green: 0.08, blue: 0.18)]
                : [Color(red: 0.93, green: 0.89, blue: 0.99), Color(red: 0.97, green: 0.95, blue: 1.00)]
        case .mint:
            return dark
                ? [Color(red: 0.09, green: 0.22, blue: 0.20), Color(red: 0.07, green: 0.13, blue: 0.13)]
                : [Color(red: 0.87, green: 0.97, blue: 0.94), Color(red: 0.94, green: 0.99, blue: 0.97)]
        case .sky:
            return dark
                ? [Color(red: 0.10, green: 0.19, blue: 0.30), Color(red: 0.07, green: 0.11, blue: 0.18)]
                : [Color(red: 0.88, green: 0.94, blue: 1.00), Color(red: 0.94, green: 0.97, blue: 1.00)]
        case .tangerine:
            return dark
                ? [Color(red: 0.25, green: 0.17, blue: 0.10), Color(red: 0.14, green: 0.10, blue: 0.08)]
                : [Color(red: 0.99, green: 0.94, blue: 0.87), Color(red: 1.00, green: 0.97, blue: 0.93)]
        case .coral:
            return dark
                ? [Color(red: 0.26, green: 0.12, blue: 0.16), Color(red: 0.14, green: 0.08, blue: 0.11)]
                : [Color(red: 0.99, green: 0.90, blue: 0.92), Color(red: 1.00, green: 0.95, blue: 0.96)]
        }
    }
}

private enum StudioFAQMotif: Equatable {
    case dotRing
    case watchSensors
    case rhythmBars
    case powerDial
    case recoveryBridge
    case sleepSync
    case divergingBank
    case heartDip
    case thermalStem
    case sourceMerge
    case baselineCorridor
    case activityShield
    case samplingWave
    case nocturnalBand
    case autonomicSpark
    case clinicalGuard
}

private struct StudioHealthFAQItem: Identifiable, Equatable {
    let id: String
    let question: String
    let answer: String
    let systemImage: String
    let palette: StudioFAQPaletteKind
    let motif: StudioFAQMotif
}

/// Bespoke Cadence Precision-Studio geometric cover illustration (uses Cadence icons, Cadence colors, and domain geometry).
private struct StudioFAQCoverArtwork: View {
    @Environment(\.colorScheme) private var colorScheme

    let item: StudioHealthFAQItem
    var height: CGFloat = 124
    var revealProgress: CGFloat = 1.0

    private var dark: Bool { colorScheme == .dark }
    private var tint: Color { item.palette.color(dark: dark) }

    var body: some View {
        let bgColors = item.palette.cardBackdrop(dark: dark)
        let prog = min(1.0, max(0.0, revealProgress))

        let cardContent = ZStack {
            LinearGradient(
                colors: bgColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Canvas { ctx, sz in
                let c = CGPoint(x: sz.width * 0.56, y: sz.height * 0.50)

                // Soft ambient radial glow
                ctx.fill(
                    Path(ellipseIn: CGRect(x: c.x - 56, y: c.y - 56, width: 112, height: 112)),
                    with: .radialGradient(
                        Gradient(colors: [tint.opacity(dark ? 0.28 : 0.20), .clear]),
                        center: c,
                        startRadius: 4,
                        endRadius: 62
                    )
                )

                switch item.motif {
                case .dotRing:
                    for ring in 0..<2 {
                        let r = (24.0 + Double(ring) * 14.0) * Double(0.75 + 0.25 * prog)
                        for step in 0..<18 {
                            let a = Double(step) / 18.0 * .pi * 2.0 - .pi * 0.5
                            let lit = step < Int(13.0 * Double(prog))
                            let pt = CGPoint(x: c.x + CGFloat(cos(a) * r), y: c.y + CGFloat(sin(a) * r))
                            let d: CGFloat = ring == 1 ? 4.4 : 3.4
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: pt.x - d * 0.5, y: pt.y - d * 0.5, width: d, height: d)),
                                with: .color(tint.opacity(lit ? (ring == 1 ? 0.92 : 0.65) : 0.18))
                            )
                        }
                    }

                case .watchSensors, .samplingWave:
                    for i in 1...3 {
                        let r = CGFloat(i) * 15.5 * (0.8 + 0.2 * prog)
                        var arc = Path()
                        arc.addArc(center: c, radius: r, startAngle: .degrees(-52), endAngle: .degrees(52), clockwise: false)
                        ctx.stroke(arc, with: .color(tint.opacity(0.85 - Double(i) * 0.20)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    }
                    var ecg = Path()
                    let y0 = sz.height * 0.68
                    let pts: [(CGFloat, CGFloat)] = [(0.12, 0), (0.30, 0), (0.37, -14), (0.44, 18), (0.51, -24), (0.58, 9), (0.65, 0), (0.88, 0)]
                    for (idx, p) in pts.enumerated() {
                        let pt = CGPoint(x: sz.width * p.0, y: y0 + p.1 * prog)
                        if idx == 0 { ecg.move(to: pt) } else { ecg.addLine(to: pt) }
                    }
                    ctx.stroke(ecg, with: .color(tint.opacity(0.78)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))

                case .rhythmBars:
                    let heights: [CGFloat] = [0.36, 0.58, 0.78, 0.92, 0.84, 0.66, 0.88]
                    let bandRect = CGRect(x: 18, y: sz.height * 0.30, width: sz.width - 36, height: 18)
                    ctx.fill(Path(roundedRect: bandRect, cornerRadius: 6), with: .color(tint.opacity(dark ? 0.18 : 0.12)))
                    for (i, hFrac) in heights.enumerated() {
                        let x = 28 + CGFloat(i) * ((sz.width - 56) / 6.0)
                        let h = sz.height * 0.54 * hFrac * prog
                        let rect = CGRect(x: x - 4.5, y: sz.height * 0.78 - h, width: 9, height: max(6, h))
                        ctx.fill(Path(roundedRect: rect, cornerRadius: 4.5), with: .color(tint.opacity(i == 3 || i == 6 ? 0.92 : 0.44)))
                    }

                case .powerDial:
                    let r = min(sz.width, sz.height) * 0.34
                    let dialC = CGPoint(x: sz.width * 0.58, y: sz.height * 0.60)
                    var trk = Path()
                    trk.addArc(center: dialC, radius: r, startAngle: .degrees(160), endAngle: .degrees(380), clockwise: false)
                    ctx.stroke(trk, with: .color(tint.opacity(0.20)), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    var act = Path()
                    act.addArc(center: dialC, radius: r, startAngle: .degrees(160), endAngle: .degrees(160 + 172 * Double(prog)), clockwise: false)
                    ctx.stroke(act, with: .color(tint.opacity(0.95)), style: StrokeStyle(lineWidth: 7, lineCap: .round))

                case .recoveryBridge, .heartDip:
                    let n = 28
                    var upper = Path()
                    var lower = Path()
                    for i in 0...n {
                        let t = CGFloat(i) / CGFloat(n)
                        let x = 18 + t * (sz.width - 36)
                        let y1 = sz.height * 0.36 + sin(t * .pi * 2.2) * 9 * prog
                        let y2 = sz.height * 0.64 - cos(t * .pi * 2.0) * 10 * prog
                        if i == 0 {
                            upper.move(to: CGPoint(x: x, y: y1))
                            lower.move(to: CGPoint(x: x, y: y2))
                        } else {
                            upper.addLine(to: CGPoint(x: x, y: y1))
                            lower.addLine(to: CGPoint(x: x, y: y2))
                        }
                    }
                    ctx.stroke(upper, with: .color(CadenceStudioPalette.tangerine.opacity(0.55)), style: StrokeStyle(lineWidth: 1.8, dash: [4, 3]))
                    ctx.stroke(lower, with: .color(tint.opacity(0.95)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))

                case .sleepSync, .nocturnalBand:
                    let pills: [(CGFloat, CGFloat, CGFloat, Color)] = [
                        (0.18, 0.28, 0.22, SleepStagePalette.color(for: .core, dark: dark)),
                        (0.38, 0.52, 0.26, SleepStagePalette.color(for: .deep, dark: dark)),
                        (0.60, 0.36, 0.24, SleepStagePalette.color(for: .rem, dark: dark)),
                    ]
                    for p in pills {
                        let rect = CGRect(x: sz.width * p.0, y: sz.height * p.1, width: sz.width * p.2 * prog, height: 11)
                        ctx.fill(Path(roundedRect: rect, cornerRadius: 5.5), with: .color(p.3.opacity(0.88)))
                    }

                case .divergingBank:
                    let midY = sz.height * 0.52
                    var axis = Path()
                    axis.move(to: CGPoint(x: 18, y: midY))
                    axis.addLine(to: CGPoint(x: sz.width - 18, y: midY))
                    ctx.stroke(axis, with: .color(tint.opacity(0.35)), style: StrokeStyle(lineWidth: 1.1, dash: [3, 3]))
                    let deltas: [CGFloat] = [-22, -14, 18, -10, 26, 20]
                    for (i, d) in deltas.enumerated() {
                        let x = 32 + CGFloat(i) * ((sz.width - 64) / 5.0)
                        let h = abs(d) * prog
                        let barC = d >= 0 ? CadenceStudioPalette.mintCalm : CadenceStudioPalette.tangerine
                        let rect = CGRect(x: x - 4.5, y: d >= 0 ? midY - h : midY, width: 9, height: max(3, h))
                        ctx.fill(Path(roundedRect: rect, cornerRadius: 4.5), with: .color(barC.opacity(0.86)))
                    }

                case .thermalStem:
                    let midY = sz.height * 0.52
                    let band = CGRect(x: 16, y: midY - 16, width: sz.width - 32, height: 32)
                    ctx.fill(Path(roundedRect: band, cornerRadius: 7), with: .color(tint.opacity(dark ? 0.16 : 0.11)))
                    let offsets: [CGFloat] = [-8, 6, -4, 12, 24, 5]
                    for (i, off) in offsets.enumerated() {
                        let x = 32 + CGFloat(i) * ((sz.width - 64) / 5.0)
                        let y = midY - off * prog
                        let cSpot = abs(off) > 16 ? CadenceStudioPalette.coralOverload : tint
                        var s = Path()
                        s.move(to: CGPoint(x: x, y: midY))
                        s.addLine(to: CGPoint(x: x, y: y))
                        ctx.stroke(s, with: .color(cSpot.opacity(0.80)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                        ctx.fill(Path(ellipseIn: CGRect(x: x - 3.5, y: y - 3.5, width: 7, height: 7)), with: .color(cSpot))
                    }

                case .sourceMerge, .baselineCorridor, .activityShield, .autonomicSpark, .clinicalGuard:
                    let band = CGRect(x: 16, y: sz.height * 0.34, width: sz.width - 32, height: sz.height * 0.30)
                    ctx.fill(Path(roundedRect: band, cornerRadius: 8), with: .color(tint.opacity(dark ? 0.16 : 0.11)))
                    var wave = Path()
                    for i in 0...32 {
                        let t = CGFloat(i) / 32.0
                        let x = 18 + t * (sz.width - 36)
                        let y = sz.height * 0.50 - sin(t * .pi * 2.6 + 0.4) * 17 * prog
                        if i == 0 { wave.move(to: CGPoint(x: x, y: y)) } else { wave.addLine(to: CGPoint(x: x, y: y)) }
                    }
                    ctx.stroke(wave, with: .color(tint.opacity(0.92)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                }
            }

            // Signature Cadence Corner Emblem Badge (uses our SF Symbols & brand colors)
            VStack {
                Spacer()
                HStack {
                    ZStack {
                        Circle()
                            .fill(dark ? Color.black.opacity(0.42) : Color.white.opacity(0.86))
                            .frame(width: 38, height: 38)
                            .overlay {
                                Circle()
                                    .strokeBorder(tint.opacity(0.45), lineWidth: 1.0)
                            }

                        Image(systemName: item.systemImage)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(tint)
                    }
                    Spacer()
                }
            }
            .padding(12)
        }
        if prog >= 0.999 {
            // Static gallery thumbnail: cache into a single GPU texture so 120Hz scrolling skips Canvas redraws
            cardContent
                .frame(height: height)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(tint.opacity(dark ? 0.26 : 0.18), lineWidth: 0.85)
                }
                .drawingGroup()
        } else {
            cardContent
                .frame(height: height)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(tint.opacity(dark ? 0.26 : 0.18), lineWidth: 0.85)
                }
        }
    }
}

/// Unboxed Horizontal Illustrated FAQ Gallery sitting naturally on the background canvas (Req 1 + Req 5).
private struct StudioHealthFAQSection: View, Equatable {
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let title: String
    let items: [StudioHealthFAQItem]
    let accent: Color
    var resetToken: Int = 0
    let onToggleHaptic: () -> Void

    static func == (lhs: StudioHealthFAQSection, rhs: StudioHealthFAQSection) -> Bool {
        lhs.title == rhs.title && lhs.items == rhs.items && lhs.resetToken == rhs.resetToken
    }

    @State private var selectedItem: StudioHealthFAQItem? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(title)
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(CadenceStudioPalette.ink)
                .padding(.horizontal, 2)

            ScrollViewReader { scrollProxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                            Button {
                                onToggleHaptic()
                                selectedItem = item
                            } label: {
                                VStack(alignment: .leading, spacing: 9) {
                                    StudioFAQCoverArtwork(item: item, height: 124)

                                    Text(item.question)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(CadenceStudioPalette.ink)
                                        .lineSpacing(2.5)
                                        .lineLimit(3)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .padding(.horizontal, 2)
                                }
                                .frame(width: 166, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(CadencePressStyle(scale: 0.96))
                            .id(idx == 0 ? "faq.carousel.first" : item.id)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 2)
                }
                .padding(.horizontal, -16)
                .onChange(of: resetToken) { _, _ in
                    selectedItem = nil
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        scrollProxy.scrollTo("faq.carousel.first", anchor: .leading)
                    }
                }
            }
        }
        .padding(.top, 6)
        .sheet(item: $selectedItem) { item in
            StudioFAQArticleSheet(
                initialItem: item,
                allItems: items,
                onHaptic: onToggleHaptic
            )
        }
    }
}

private struct StudioFAQArticleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let initialItem: StudioHealthFAQItem
    let allItems: [StudioHealthFAQItem]
    let onHaptic: () -> Void

    @State private var currentItem: StudioHealthFAQItem
    @State private var revealProgress: CGFloat = 0
    @State private var textAppeared = false

    init(initialItem: StudioHealthFAQItem, allItems: [StudioHealthFAQItem], onHaptic: @escaping () -> Void) {
        self.initialItem = initialItem
        self.allItems = allItems
        self.onHaptic = onHaptic
        self._currentItem = State(initialValue: initialItem)
    }

    private var dark: Bool { colorScheme == .dark }
    private var tint: Color { currentItem.palette.color(dark: dark) }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        Color.clear
                            .frame(height: 1)
                            .id("faq.article.top")

                        StudioFAQCoverArtwork(
                            item: currentItem,
                            height: 156,
                            revealProgress: revealProgress
                        )

                        VStack(alignment: .leading, spacing: 12) {
                            Text(currentItem.question)
                                .font(.system(size: 21, weight: .bold))
                                .foregroundStyle(CadenceStudioPalette.ink)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)

                            Text(currentItem.answer)
                                .font(.system(size: 15.5, weight: .regular))
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                .lineSpacing(6)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 2)
                        .opacity(textAppeared ? 1 : 0)
                        .offset(y: textAppeared ? 0 : 10)

                        if allItems.count > 1 {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("其他问题")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                    .padding(.top, 8)
                                    .padding(.horizontal, 2)

                                VStack(spacing: 0) {
                                    let others = allItems.filter { $0.id != currentItem.id }
                                    ForEach(Array(others.enumerated()), id: \.element.id) { idx, other in
                                        let otherTint = other.palette.color(dark: dark)
                                        Button {
                                            onHaptic()
                                            currentItem = other
                                            replayEntrance()
                                            Task { @MainActor in
                                                if reduceMotion {
                                                    proxy.scrollTo("faq.article.top", anchor: .top)
                                                } else {
                                                    withAnimation(.easeInOut(duration: 0.26)) {
                                                        proxy.scrollTo("faq.article.top", anchor: .top)
                                                    }
                                                }
                                            }
                                        } label: {
                                            HStack(alignment: .center, spacing: 10) {
                                                Circle()
                                                    .fill(otherTint)
                                                    .frame(width: 6, height: 6)

                                                Text(other.question)
                                                    .font(.system(size: 14.5, weight: .medium))
                                                    .foregroundStyle(CadenceStudioPalette.ink)
                                                    .multilineTextAlignment(.leading)
                                                    .lineSpacing(3)
                                                    .frame(maxWidth: .infinity, alignment: .leading)

                                                Image(systemName: "chevron.right")
                                                    .font(.system(size: 11, weight: .semibold))
                                                    .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.45))
                                            }
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 12)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)

                                        if idx < others.count - 1 {
                                            Divider()
                                                .overlay(CadenceStudioPalette.hairline)
                                                .padding(.leading, 30)
                                        }
                                    }
                                }
                                .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                                }
                            }
                            .opacity(textAppeared ? 1 : 0)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 34)
                }
            }
            .background(CadenceStudioPalette.canvas.ignoresSafeArea())
            .navigationTitle("常见问题")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .onSheetPresentationSettled(reduceMotion: reduceMotion) {
                replayEntrance()
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(CadenceStudioPalette.canvas)
    }

    private func replayEntrance() {
        guard !reduceMotion else {
            revealProgress = 1.0
            textAppeared = true
            return
        }
        revealProgress = 0.0
        textAppeared = false
        withAnimation(.spring(response: 0.64, dampingFraction: 0.84)) {
            revealProgress = 1.0
        }
        withAnimation(.spring(response: 0.50, dampingFraction: 0.86).delay(0.05)) {
            textAppeared = true
        }
    }
}

// MARK: - Structured "关于我们的算法" Directory + Deterministic Topic Reader Sheet

private struct StudioAlgorithmTopic: Identifiable, Equatable {
    let id: String
    let question: String
    let paragraphs: [String]
}

private struct StudioAlgorithmCategory: Identifiable, Equatable {
    let id: String
    let title: String
    let topics: [StudioAlgorithmTopic]
}

/// Structured categorized algorithm Q&A index on the main Health canvas:
/// replaces raw loose underlined sentences with numbered, high-contrast tappable rows.
private struct StudioAlgorithmDirectorySection: View, Equatable {
    @Environment(\.colorScheme) private var colorScheme

    let title: String
    let categories: [StudioAlgorithmCategory]
    let linkColor: Color
    var resetToken: Int = 0
    let onTapHaptic: () -> Void

    static func == (lhs: StudioAlgorithmDirectorySection, rhs: StudioAlgorithmDirectorySection) -> Bool {
        lhs.title == rhs.title && lhs.categories == rhs.categories && lhs.resetToken == rhs.resetToken
    }

    @State private var selectedTopic: StudioAlgorithmTopic? = nil

    private var dark: Bool { colorScheme == .dark }

    private var globalTopicIndices: [String: Int] {
        var map: [String: Int] = [:]
        var seq = 0
        for cat in categories {
            for t in cat.topics {
                seq += 1
                map[t.id] = seq
            }
        }
        return map
    }

    var body: some View {
        let indexMap = globalTopicIndices

        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(CadenceStudioPalette.ink)
                .padding(.horizontal, 2)

            ForEach(categories) { category in
                VStack(alignment: .leading, spacing: 8) {
                    Text(category.title)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                        .padding(.horizontal, 4)

                    VStack(spacing: 0) {
                        ForEach(Array(category.topics.enumerated()), id: \.element.id) { idx, topic in
                            let num = indexMap[topic.id] ?? (idx + 1)
                            Button {
                                onTapHaptic()
                                selectedTopic = topic
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text(String(format: "%02d", num))
                                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(linkColor)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(linkColor.opacity(dark ? 0.16 : 0.10), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                                    Text(topic.question)
                                        .font(.system(size: 14.5, weight: .semibold))
                                        .foregroundStyle(CadenceStudioPalette.ink)
                                        .lineSpacing(3)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.45))
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12.5)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(CadencePressStyle(scale: 0.985))

                            if idx < category.topics.count - 1 {
                                Divider()
                                    .overlay(CadenceStudioPalette.hairline)
                                    .padding(.leading, 46)
                            }
                        }
                    }
                    .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
        .onChange(of: resetToken) { _, _ in
            selectedTopic = nil
        }
        .sheet(item: $selectedTopic) { topic in
            StudioAlgorithmHandbookSheet(
                title: title,
                categories: categories,
                initialTopicID: topic.id,
                linkColor: linkColor,
                onHaptic: onTapHaptic
            )
        }
    }
}

private struct StudioAlgorithmScrollOffsetPreferenceKey: PreferenceKey {
    static var defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct StudioAlgorithmHandbookSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let title: String
    let categories: [StudioAlgorithmCategory]
    let initialTopicID: String
    let linkColor: Color
    let onHaptic: () -> Void

    @State private var activeTopicID: String
    @State private var showDirectoryDrawer = false
    @State private var isProgrammaticScrolling = false

    init(
        title: String,
        categories: [StudioAlgorithmCategory],
        initialTopicID: String,
        linkColor: Color,
        onHaptic: @escaping () -> Void
    ) {
        self.title = title
        self.categories = categories
        self.initialTopicID = initialTopicID
        self.linkColor = linkColor
        self.onHaptic = onHaptic
        self._activeTopicID = State(initialValue: initialTopicID)
    }

    private var dark: Bool { colorScheme == .dark }

    private struct IndexedTopic: Identifiable {
        let index: Int
        let categoryTitle: String
        let topic: StudioAlgorithmTopic
        var id: String { topic.id }
    }

    private var flatTopics: [IndexedTopic] {
        var result: [IndexedTopic] = []
        var seq = 0
        for cat in categories {
            for t in cat.topics {
                seq += 1
                result.append(IndexedTopic(index: seq, categoryTitle: cat.title, topic: t))
            }
        }
        return result
    }

    private func articleAnchorID(_ topicID: String) -> String {
        "algo.article.\(topicID)"
    }

    private func jumpToTopic(_ topicID: String, proxy: ScrollViewProxy, animated: Bool) {
        activeTopicID = topicID
        let anchor = articleAnchorID(topicID)
        isProgrammaticScrolling = true
        Task { @MainActor in
            if animated && !reduceMotion {
                withAnimation(.easeInOut(duration: 0.28)) {
                    proxy.scrollTo(anchor, anchor: .top)
                }
                try? await Task.sleep(for: .milliseconds(340))
            } else {
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    proxy.scrollTo(anchor, anchor: .top)
                }
                try? await Task.sleep(for: .milliseconds(80))
            }
            isProgrammaticScrolling = false
        }
    }

    var body: some View {
        let allIndexed = flatTopics
        let activeEntry = allIndexed.first(where: { $0.id == activeTopicID }) ?? allIndexed.first

        NavigationStack {
            ScrollViewReader { bodyProxy in
                VStack(spacing: 0) {
                    // Sticky Top Topic Indicator + Expandable Directory Drawer (reachable from any scroll position)
                    VStack(spacing: 0) {
                        Button {
                            onHaptic()
                            CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                                showDirectoryDrawer.toggle()
                            }
                        } label: {
                            HStack(spacing: 8) {
                                if let activeEntry {
                                    Text(String(format: "%02d / %02d", activeEntry.index, allIndexed.count))
                                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(linkColor)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(linkColor.opacity(dark ? 0.18 : 0.11), in: Capsule())

                                    Text(activeEntry.topic.question)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(CadenceStudioPalette.ink)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 6)

                                HStack(spacing: 4) {
                                    Image(systemName: "list.bullet")
                                        .font(.system(size: 11, weight: .bold))
                                    Text(showDirectoryDrawer ? "收起目录" : "目录")
                                        .font(.system(size: 12, weight: .bold))
                                    Image(systemName: showDirectoryDrawer ? "chevron.up" : "chevron.down")
                                        .font(.system(size: 9.5, weight: .bold))
                                }
                                .foregroundStyle(linkColor)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(CadenceStudioPalette.stageWell, in: Capsule())
                                .overlay {
                                    Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if showDirectoryDrawer {
                            ScrollView(showsIndicators: true) {
                                VStack(alignment: .leading, spacing: 14) {
                                    ForEach(categories, id: \.id) { category in
                                        VStack(alignment: .leading, spacing: 6) {
                                            Text(category.title)
                                                .font(.system(size: 11.5, weight: .bold))
                                                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                                .padding(.horizontal, 4)

                                            ForEach(category.topics, id: \.id) { topic in
                                                let num = allIndexed.first(where: { $0.id == topic.id })?.index ?? 1
                                                let isCurrent = activeTopicID == topic.id
                                                Button {
                                                    onHaptic()
                                                    CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                                                        showDirectoryDrawer = false
                                                    }
                                                    jumpToTopic(topic.id, proxy: bodyProxy, animated: true)
                                                } label: {
                                                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                                                        Text(String(format: "%02d", num))
                                                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                                                            .foregroundStyle(isCurrent ? CadenceStudioPalette.ctaInk : linkColor)
                                                            .padding(.horizontal, 6)
                                                            .padding(.vertical, 2)
                                                            .background(
                                                                isCurrent ? linkColor : linkColor.opacity(dark ? 0.16 : 0.10),
                                                                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                            )

                                                        Text(topic.question)
                                                            .font(.system(size: 13.5, weight: isCurrent ? .bold : .medium))
                                                            .foregroundStyle(isCurrent ? linkColor : CadenceStudioPalette.ink)
                                                            .multilineTextAlignment(.leading)
                                                            .frame(maxWidth: .infinity, alignment: .leading)
                                                    }
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 8)
                                                    .background(
                                                        isCurrent ? linkColor.opacity(dark ? 0.14 : 0.08) : Color.clear,
                                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                    )
                                                    .contentShape(Rectangle())
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.bottom, 12)
                            }
                            .frame(maxHeight: 290)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                        Rectangle()
                            .fill(CadenceStudioPalette.hairline)
                            .frame(height: 0.75)
                    }
                    .background(CadenceStudioPalette.canvas)

                    // Main Continuous Q&A Reader (Isolated ScrollViewReader, Zero LazyVStack / Duplicate-ID Glitch)
                    ZStack(alignment: .bottomTrailing) {
                        ScrollView(showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 14) {
                                Color.clear
                                    .frame(height: 1)
                                    .id("algo.handbook.top")

                                ForEach(allIndexed) { entry in
                                    let highlighted = activeTopicID == entry.id
                                    VStack(alignment: .leading, spacing: 0) {
                                        // Dedicated 1pt top anchor guarantees exact pixel landing on scrollTo(.top)
                                        Color.clear
                                            .frame(height: 1)
                                            .id(articleAnchorID(entry.id))
                                            .background(
                                                GeometryReader { geo in
                                                    Color.clear.preference(
                                                        key: StudioAlgorithmScrollOffsetPreferenceKey.self,
                                                        value: [entry.id: geo.frame(in: .named("algo.handbook.scroll")).minY]
                                                    )
                                                }
                                            )

                                        VStack(alignment: .leading, spacing: 11) {
                                            HStack(spacing: 7) {
                                                Text(String(format: "%02d", entry.index))
                                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                                    .foregroundStyle(highlighted ? CadenceStudioPalette.ctaInk : linkColor)
                                                    .padding(.horizontal, 6.5)
                                                    .padding(.vertical, 2)
                                                    .background(
                                                        highlighted ? linkColor : linkColor.opacity(dark ? 0.16 : 0.10),
                                                        in: Capsule()
                                                    )

                                                Text(entry.categoryTitle)
                                                    .font(.system(size: 11.5, weight: .semibold))
                                                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                                    .lineLimit(1)
                                            }

                                            Text(entry.topic.question)
                                                .font(.system(size: 17.5, weight: .bold))
                                                .foregroundStyle(CadenceStudioPalette.ink)
                                                .lineSpacing(3)
                                                .fixedSize(horizontal: false, vertical: true)

                                            ForEach(Array(entry.topic.paragraphs.enumerated()), id: \.offset) { _, p in
                                                Text(p)
                                                    .font(.system(size: 14.5, weight: .regular))
                                                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                                    .lineSpacing(5.5)
                                                    .fixedSize(horizontal: false, vertical: true)
                                            }
                                        }
                                        .padding(16)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                                .strokeBorder(
                                                    highlighted ? linkColor.opacity(dark ? 0.58 : 0.44) : CadenceStudioPalette.hairline,
                                                    lineWidth: highlighted ? 1.25 : 0.75
                                                )
                                        }
                                    }
                                }

                                // Generous bottom breathing room so even the final topic (#8 / #10) scrolls cleanly to .top
                                Color.clear
                                    .frame(height: 320)
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, 12)
                        }
                        .coordinateSpace(name: "algo.handbook.scroll")
                        .onPreferenceChange(StudioAlgorithmScrollOffsetPreferenceKey.self) { offsets in
                            guard !isProgrammaticScrolling, !offsets.isEmpty else { return }
                            let candidates = allIndexed.compactMap { entry -> (String, CGFloat)? in
                                guard let y = offsets[entry.id] else { return nil }
                                return (entry.id, y)
                            }
                            if let active = candidates.last(where: { $0.1 <= 90 }) ?? candidates.first {
                                if active.0 != activeTopicID {
                                    activeTopicID = active.0
                                }
                            }
                        }

                        // Floating Scroll-to-Top Button
                        Button {
                            onHaptic()
                            if let firstID = allIndexed.first?.id {
                                jumpToTopic(firstID, proxy: bodyProxy, animated: true)
                            }
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(linkColor)
                                .frame(width: 42, height: 42)
                                .background(CadenceStudioPalette.stageWell, in: Circle())
                                .overlay {
                                    Circle()
                                        .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.85)
                                }
                                .shadow(color: Color.black.opacity(dark ? 0.36 : 0.12), radius: 10, y: 4)
                        }
                        .buttonStyle(CadencePressStyle(scale: 0.92))
                        .padding(.trailing, 18)
                        .padding(.bottom, 18)
                        .accessibilityLabel("回到第一条")
                    }
                }
                .background(CadenceStudioPalette.canvas.ignoresSafeArea())
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { dismiss() }
                            .fontWeight(.semibold)
                    }
                }
                .onAppear {
                    isProgrammaticScrolling = true
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        bodyProxy.scrollTo(articleAnchorID(initialTopicID), anchor: .top)
                    }
                }
                .task(id: initialTopicID) {
                    try? await Task.sleep(for: .milliseconds(40))
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        bodyProxy.scrollTo(articleAnchorID(initialTopicID), anchor: .top)
                    }
                    try? await Task.sleep(for: .milliseconds(80))
                    isProgrammaticScrolling = false
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(CadenceStudioPalette.canvas)
    }
}

private enum StudioHealthEditorial {
    // MARK: Running Metric Guides (6)

    static func runningGuide(for metricID: String) -> StudioMetricGuide {
        switch metricID {
        case "cadence":
            return StudioMetricGuide(
                headline: "关于步频",
                paragraphs: [
                    "步频指跑步时每分钟双脚落地的总次数。常见耐力跑者的步频多在 170–185 步/分，实际数值会随身高、腿长和配速有所不同。",
                    "步频偏低时，每一步落地的冲击往往更大。结合配速看长期变化，能更直观地判断跑姿是否轻松省力。"
                ]
            )
        case "stride":
            return StudioMetricGuide(
                headline: "关于步幅",
                paragraphs: [
                    "步幅是跑步时每一步向前迈出的距离。配速由步频和步幅共同决定，提速或下坡时步幅通常会自然变大。",
                    "更省力的步幅来自向后蹬地推进，而不是刻意向前大跨步。在相近配速下对照以往步幅，能看出双腿的力量和疲劳变化。"
                ]
            )
        case "gct":
            return StudioMetricGuide(
                headline: "关于触地时长",
                paragraphs: [
                    "触地时长指每一步从脚着地到离地的时间，单位为毫秒。日常慢跑多在 220–270 毫秒之间，配速加快时会相应缩短。",
                    "如果在差不多配速下，触地时长比平时明显变长，通常说明双腿弹性下降，或者前几天还没完全恢复。"
                ]
            )
        case "vo":
            return StudioMetricGuide(
                headline: "关于上下起伏",
                paragraphs: [
                    "上下起伏衡量跑步时每一步身体重心的垂直弹跳幅度，多数人落在 6–10 厘米。",
                    "弹跳太高会把不少力气耗在向上跳上。配速稳定时，上下起伏越低且越平稳，跑起来通常越省力。"
                ]
            )
        case "power":
            return StudioMetricGuide(
                headline: "关于跑步功率",
                paragraphs: [
                    "跑步功率以瓦（W）衡量当下的发力强度，综合了速度、体重、坡度和风阻，能直接反映身体正在输出多少力气。",
                    "遇到爬坡或逆风时，配速会明显变慢、心率又反应偏晚，功率则能保持稳定，适合用来控制长距离配速和训练强度。"
                ]
            )
        default:
            return StudioMetricGuide(
                headline: "关于跑步消耗",
                paragraphs: [
                    "跑步消耗记录单次跑步额外消耗的活动热量（千卡），与距离、配速、爬升和体重有关。",
                    "单日运动消耗明显高于平时后，身体需要更多恢复时间，当晚的建议睡眠时长也会随之稍微增加。"
                ]
            )
        }
    }

    // MARK: Sleep Metric Guides (10)

    static func sleepGuide(for metric: SleepInspectedMetric) -> StudioMetricGuide {
        switch metric {
        case .sleepDuration:
            return StudioMetricGuide(
                headline: "关于睡眠时长",
                paragraphs: [
                    "睡眠时长只统计整晚实际睡着的时间（深睡、核心睡眠与 REM），不算躺着没睡和中途醒来的时段。成年人每晚大多需要 7 到 9 小时。",
                    "这里优先使用 Apple Watch 记录的睡眠分期，并自动合并重复来源。如果某一晚首尾识别有偏差，可以点左上角「校准」微调。"
                ]
            )
        case .sleepScore:
            return StudioMetricGuide(
                headline: "关于睡眠质量",
                paragraphs: [
                    "睡眠质量从五个方面综合打分：实际睡眠时长（38%）、入睡效率与连贯度（18%）、深睡和 REM 占比（18%）、夜间心率降幅（14%），以及作息规律与最低心率时间（12%）。",
                    "睡得太短、半夜频繁醒来，或心率整晚没降下来时，分数都会相应收紧，避免只看躺床时间造成虚高。"
                ]
            )
        case .readiness:
            return StudioMetricGuide(
                headline: "关于今日电量",
                paragraphs: [
                    "今日电量用来看起床后的身体恢复状态，综合了夜间 HRV（30%）、昨晚与近 7 晚睡眠储备（25%）、睡眠心率（20%）、近期运动量（15%）以及血氧、腕温和呼吸（10%）。",
                    "各项指标都和你的平时水平相比，状态平稳时大多在 75 分左右。多项体征同时偏离平时时，分数会下调，提醒你今天别太拼。"
                ]
            )
        case .sleepBank:
            return StudioMetricGuide(
                headline: "关于睡眠银行",
                paragraphs: [
                    "睡眠银行按近 7 晚统计累计多睡或少睡了多少小时，越靠近昨晚的记录影响越大，超过 7 天的会自动淡出。",
                    "每晚需求会在你的基础目标上叠加当天运动加时。少睡会按全额记账，多睡和白天 20 分钟以上的小睡则会按比例慢慢补回。"
                ]
            )
        case .bedtime:
            return StudioMetricGuide(
                headline: "关于今晚就寝",
                paragraphs: [
                    "今晚的建议入睡时间根据你最近的起床习惯、基础睡眠目标、当天运动量以及近 7 晚欠睡情况共同推算。",
                    "有欠睡时，每天只会把建议入睡时间温和提前 20 到 45 分钟，避免一下子早睡太多反而睡不着。"
                ]
            )
        case .efficiency:
            return StudioMetricGuide(
                headline: "关于入睡效率",
                paragraphs: [
                    "入睡效率指实际睡着的时间占整个躺床或睡眠时段的比例，健康成年人通常在 85% 以上。",
                    "入睡太慢或半夜醒来太久都会打断睡眠连贯性，就算在床上待够了时间，第二天还是容易觉得累。"
                ]
            )
        case .heartRateDip:
            return StudioMetricGuide(
                headline: "关于心率下降",
                paragraphs: [
                    "睡着后身体进入休息状态，夜间心率通常会比白天静坐时低 10% 到 20%，整晚最低心率也大多出现在前半夜到中段。",
                    "如果睡前吃得太晚、喝了酒，或晚间做了高强度运动，心率可能降得不多，最低点也会推迟到快醒时才出现。"
                ]
            )
        case .nocturnalHRV:
            return StudioMetricGuide(
                headline: "关于心率变异性",
                paragraphs: [
                    "心率变异性（HRV）反映相邻两次心跳间隔的细微变化，数值越高通常说明身体放松与恢复能力越好。这里优先取深睡和核心睡眠里的读数，减少做梦和翻身带来的干扰。",
                    "每个人的 HRV 差异很大，和别人比没有意义，重点看它有没有稳定在自己的平时范围内。"
                ]
            )
        case .regularity:
            return StudioMetricGuide(
                headline: "关于作息规律",
                paragraphs: [
                    "作息规律看的是最近每晚入睡和醒来时间前后差了多少，波动控制在 45 分钟以内就算比较稳定。",
                    "如果工作日和周末相差好几个小时，就像频繁倒时差一样，很容易打乱深睡节奏，白天也更容易犯困。"
                ]
            )
        case .wristTemp:
            return StudioMetricGuide(
                headline: "关于夜间体征",
                paragraphs: [
                    "这里汇总了夜间自动记录的血氧（常见 95%–100%）、手腕温度相对平时的变化（平时多在 ±0.45°C 内）和呼吸频率（常见 12–19 次/分）。",
                    "手腕温度需要在开启睡眠专注模式下连戴 5 晚才会显示参考差值。单晚小幅波动很常见，连续几晚多项同时偏离时更值得留意。"
                ]
            )
        }
    }

    // MARK: Stress Metric Guides (6)

    static func stressGuide(for metric: StressInspectedMetric) -> StudioMetricGuide {
        switch metric {
        case .dailyLoad:
            return StudioMetricGuide(
                headline: "关于日均压力",
                paragraphs: [
                    "压力分反映的是身体承受的生理负荷，根据安静非运动状态下的 HRV 和静息心率相对近 28 天平时水平的变化来计算。",
                    "日均压力只算清醒时段，睡着后的读数单独归入睡眠平均，避免整晚睡眠把白天状态拉平，也方便单独看夜间有没有睡安稳。"
                ]
            )
        case .loadBalance:
            return StudioMetricGuide(
                headline: "关于高压与放松",
                paragraphs: [
                    "这里统计白天清醒时处于偏高负荷（≥50%）和放松状态（<25%）各自持续了多久。专注做事、开会或情绪起伏引起的短时升高都很正常。",
                    "如果一整天都在高位徘徊、很少回落，说明神经一直绷着，抽空休息几分钟或慢呼吸会很有帮助。"
                ]
            )
        case .hrvCorridor:
            return StudioMetricGuide(
                headline: "关于心率变异性",
                paragraphs: [
                    "心率变异性（HRV）记录相邻两次心跳间隔的毫秒级变化。安静时 HRV 接近或高于平时，说明状态不错；明显偏低则常见于疲劳、熬夜或身体不适。",
                    "Apple Watch 平时每隔几小时后台采一次样，想看更细的变化可以在手表上做 3 分钟静息测量，或在系统健康中开启房颤历史记录。"
                ]
            )
        case .restingHR:
            return StudioMetricGuide(
                headline: "关于静息心率",
                paragraphs: [
                    "这里只统计安静坐着、不在运动及运动恢复期的心率，并与过去 28 天的平时范围（±3 bpm）对比。",
                    "除了精神紧张，喝咖啡、吃太饱、缺水、没睡好或刚要感冒，都可能让静息心率比平时高出一截。"
                ]
            )
        case .circadianRhythm:
            return StudioMetricGuide(
                headline: "关于全天节律",
                paragraphs: [
                    "人的心率和神经活跃度本来就有昼夜起伏：深夜和清晨更放松，午后到傍晚稍微偏高，这都属于正常节律。",
                    "把一天分成夜间、上午、午后、晚间分别对照各自时段的平时水平，能避免把正常的午后升高误当成压力过大。"
                ]
            )
        case .stressRange:
            return StudioMetricGuide(
                headline: "关于全天起伏",
                paragraphs: [
                    "全天起伏展示一天里压力从最低到最高的跨度。理想状态是白天忙起来时能提上去，闲下来和睡着后又能稳稳降回低位。",
                    "如果全天都悬在高处、到了晚上也降不下去，往往说明身体一直没真正松下来。"
                ]
            )
        }
    }

    // MARK: Module Bottom FAQs (Unboxed Illustrated Cards — Cadence Icons & Studio Colors)

    static let runningFAQs: [StudioHealthFAQItem] = [
        StudioHealthFAQItem(
            id: "run.ring",
            question: "顶部的圆环怎么看？",
            answer: "圆环对应当月的每一天，从正上方 12 点位置顺时针排到月末，每列亮起的点数代表当天跑量。点任意一列可在中间查看当日里程和配速，再点一次能展开详情，下方刻度盘也可以左右滑动看更早的记录。",
            systemImage: "circle.dotted.circle",
            palette: .violet,
            motif: .dotRing
        ),
        StudioHealthFAQItem(
            id: "run.metrics",
            question: "为什么有些跑步记录缺少跑姿数据？",
            answer: "触地时长、上下起伏和跑步功率需要佩戴升级至 watchOS 9 及以上的 Apple Watch，并用「体能训练」记录跑步才会生成，同时要开启 Apple 健康里对应的读取权限。纯手机记录或较早导入的跑步通常不包含这些数据。",
            systemImage: "applewatch.radiowaves.left.and.right",
            palette: .sky,
            motif: .watchSensors
        ),
        StudioHealthFAQItem(
            id: "run.cadence",
            question: "步频一定要练到 180 步/分吗？",
            answer: "不需要硬凑到 180。170–185 步/分只是常见的参考区间，每个人舒服的步频和身高、配速都有关系。更实用的做法是别迈太大步、避免脚跟重重砸地，在平时基础上稍微加快 5 步左右，就能明显减轻膝盖负担。",
            systemImage: "metronome.fill",
            palette: .mint,
            motif: .rhythmBars
        ),
        StudioHealthFAQItem(
            id: "run.power",
            question: "跑步功率和配速有什么区别？",
            answer: "配速很容易受上下坡和风向影响——比如顶风爬坡时速度变慢，但身体其实很累。功率把速度、体重、坡度和风阻都算了进去，能更直接地反映你实际花了多少力气，在起伏路段控节奏比配速稳得多。",
            systemImage: "bolt.fill",
            palette: .tangerine,
            motif: .powerDial
        ),
        StudioHealthFAQItem(
            id: "run.link",
            question: "跑步会怎么影响今日电量？",
            answer: "我们会对比你近 7 天和近 28 天的跑量变化：循序渐进地训练对状态有帮助，突然加量则会拉低次日恢复评分。另外，当天跑得越多，今晚的建议睡眠时间也会相应多留出一些。",
            systemImage: "battery.100percent.bolt",
            palette: .electric,
            motif: .recoveryBridge
        ),
    ]

    static let sleepFAQs: [StudioHealthFAQItem] = [
        StudioHealthFAQItem(
            id: "sleep.delay",
            question: "刚醒来时，为什么昨晚睡眠还没同步完？",
            answer: "iPhone 锁屏时健康数据是加密的，App 无法在凌晨后台读取；同时 Apple Watch 的睡眠分期通常要在关闭「睡眠专注模式」或起床活动 5–15 分钟后才同步完。如果刚醒来发现还不完整，稍等几分钟下拉刷新一下就好。",
            systemImage: "moon.stars.fill",
            palette: .violet,
            motif: .sleepSync
        ),
        StudioHealthFAQItem(
            id: "sleep.bank",
            question: "为什么欠睡容易，一次补觉却很难还清？",
            answer: "睡眠银行按近 7 晚计算，越靠近昨晚影响越大。少睡的时间会按全额记成欠睡，但多睡回补只按 65% 折算，白天 20 分钟到 3 小时的小睡按 80% 折算。与其指望周末一口气睡很久，不如连着几晚每天早睡半小时。",
            systemImage: "scalemass.fill",
            palette: .tangerine,
            motif: .divergingBank
        ),
        StudioHealthFAQItem(
            id: "sleep.score",
            question: "睡够 8 小时，为什么评分还是偏低？",
            answer: "时长只占睡眠质量的 38%。如果睡前吃得太晚、喝了酒，或者晚上运动太猛，夜间心率可能降不下来、最低心率推迟到快醒时才出现，或者半夜醒来较多——身体前半夜还在消化和散热，没有真正睡踏实，分数就会偏低。",
            systemImage: "heart.text.square.fill",
            palette: .electric,
            motif: .heartDip
        ),
        StudioHealthFAQItem(
            id: "sleep.temp",
            question: "手腕温度为什么前几天没有数值？",
            answer: "Apple Watch Series 8 及以上机型需要在开启「睡眠专注模式」下连戴 5 晚，才会开始显示相对平时的温度变化。女性在黄体期体温自然升高 0.3–0.5°C 属于正常现象，通常只有多项体征同时偏离平时时，才需要格外留意休息。",
            systemImage: "thermometer.medium",
            palette: .sky,
            motif: .thermalStem
        ),
        StudioHealthFAQItem(
            id: "sleep.dedup",
            question: "装了多个睡眠 App，时长会重复算吗？",
            answer: "不会。读取 Apple 健康里的睡眠记录时，我们会优先采用 Apple Watch 原生记录，并自动合并不同来源重叠的时间段，不会重复计算。",
            systemImage: "arrow.triangle.merge",
            palette: .mint,
            motif: .sourceMerge
        ),
        StudioHealthFAQItem(
            id: "sleep.coldstart",
            question: "刚戴手表的前两周，为什么分数波动大？",
            answer: "刚开始佩戴时你的个人历史记录还不多。前 3 晚会先参考常规范围过渡，第 4 到 14 晚逐步加大你自己的数据比重，满两周后就会完全按你近 28–60 天的平时水平来算，曲线也会越来越贴合你。",
            systemImage: "chart.xyaxis.line",
            palette: .violet,
            motif: .baselineCorridor
        ),
    ]

    static let stressFAQs: [StudioHealthFAQItem] = [
        StudioHealthFAQItem(
            id: "stress.overload",
            question: "什么时候会判定压力偏高？",
            answer: "当你安静坐着、没有运动，但 HRV 明显低于过去 28 天同时段的平时水平，同时心率又比平时偏高时，压力分就会超过 50%（偏高）甚至 75%（高压）。如果一直降不下来，可以点页面上的呼吸按钮，跟着做 3 分钟慢呼吸。",
            systemImage: "waveform.path.ecg",
            palette: .coral,
            motif: .samplingWave
        ),
        StudioHealthFAQItem(
            id: "stress.baseline",
            question: "为什么压力评分要对比个人平时水平？",
            answer: "这里看的是身体的生理紧张程度，而不是情绪问卷。不同人的 HRV 天生差很多：有人平时超过 100 ms，也有人常年 30 ms 左右但完全健康。所以不设统一标准线，只拿现在的你和过去 28 天同时段平时的你对比，才最准确。",
            systemImage: "person.crop.circle.badge.checkmark",
            palette: .mint,
            motif: .baselineCorridor
        ),
        StudioHealthFAQItem(
            id: "stress.activity",
            question: "运动或刚吃完饭，会被误判成高压吗？",
            answer: "不会轻易误判。检测到你在运动、步数较多，或处于运动后 30–60 分钟的恢复期时，评分会自动暂停；刚吃完饭心率稍微快一点，但只要 HRV 没明显掉下来，也不会直接报高压。",
            systemImage: "figure.walk.motion",
            palette: .sky,
            motif: .activityShield
        ),
        StudioHealthFAQItem(
            id: "stress.sleep",
            question: "夜间睡眠压力会把白天均值拉低吗？",
            answer: "不会。睡着后心率自然变慢，整晚曲线通常会落在 5%–18% 的绿色放松区间；但如果喝了酒、发烧或没睡好，夜间曲线也会明显抬高。白天的「日均压力」和高低压时长只统计清醒时段，不会被睡眠时间稀释。",
            systemImage: "moon.stars.fill",
            palette: .violet,
            motif: .nocturnalBand
        ),
        StudioHealthFAQItem(
            id: "stress.frequency",
            question: "后台 HRV 隔几小时才更新，怎么变频繁？",
            answer: "Apple Watch 为了省电，默认每 2–4 小时才在后台测一次 HRV。中间空档我们会结合静息心率继续估算；如果你想要大约每 15 分钟一次的更密集记录，可以在 iPhone「健康」中开启「房颤历史记录」，或者随时在手表上做一次 3 分钟静息测压。",
            systemImage: "clock.badge.checkmark",
            palette: .tangerine,
            motif: .watchSensors
        ),
        StudioHealthFAQItem(
            id: "stress.eustress",
            question: "专注工作或很兴奋时，压力也会升高吗？",
            answer: "会的。不管是很投入地工作、看球赛兴奋，还是紧张焦虑，身体都会出现心率加快、HRV 变窄的反应，传感器没法分辨开心还是烦躁。分数高不一定代表坏事，只是提醒你这段时间消耗挺大，忙完记得歇一会。",
            systemImage: "bolt.heart.fill",
            palette: .electric,
            motif: .autonomicSpark
        ),
    ]

    // MARK: "算法说明" Categorized Handbooks for Sleep & Stress

    static let sleepAlgorithmCategories: [StudioAlgorithmCategory] = [
        StudioAlgorithmCategory(
            id: "sleep.algo.scoring",
            title: "睡眠质量与今日电量",
            topics: [
                StudioAlgorithmTopic(
                    id: "sleep.algo.fivepillars",
                    question: "睡眠质量是怎么算出来的？",
                    paragraphs: [
                        "光看睡了多久，很容易忽略半夜常醒或心率偏高的问题。我们把每晚的睡眠质量拆成五个部分来算：实际睡眠时长（38%）、入睡效率与中途清醒（18%）、深睡和 REM 占比（18%）、夜间心率降幅（14%），以及作息规律与最低心率时间（12%）。",
                        "如果睡得比目标短很多，总分也会封顶收紧，避免出现只睡 6 小时却拿到接近满分的情况。"
                    ]
                ),
                StudioAlgorithmTopic(
                    id: "sleep.algo.readiness",
                    question: "今日电量和睡眠质量有什么区别？",
                    paragraphs: [
                        "睡眠质量看的是昨晚睡得好不好，今日电量看的是今天身体恢复得怎么样。今日电量综合了夜间 HRV（30%）、昨晚与近 7 晚的睡眠储备（25%）、睡眠心率（20%）、近期运动量变化（15%）以及夜间血氧、腕温和呼吸（10%）。",
                        "连续几晚状态平稳时，分数大多落在 75 分左右；恢复特别充分会冲上 85 分以上；如果多项体征同时偏离平时或欠睡较多，分数会明显收紧，提醒你优先休息。"
                    ]
                ),
                StudioAlgorithmTopic(
                    id: "sleep.algo.missing",
                    question: "没测到睡眠分期或腕温，会影响评分吗？",
                    paragraphs: [
                        "不会。不同型号手表的传感器不完全一样，比如老款手表没有手腕温度，部分小睡也没有四阶段分期。缺少某一项数据时，我们不会按 0 分拉低总分，而是把它的比重按比例分摊给其余已有的数据，保持评分稳定。"
                    ]
                ),
                StudioAlgorithmTopic(
                    id: "sleep.algo.dedup",
                    question: "多个睡眠来源和白天小睡怎么算？",
                    paragraphs: [
                        "读取 Apple 健康数据时，会优先采信 Apple Watch 原生记录，再参考 iPhone 躺床记录和第三方 App，并自动合并重叠的时间段，避免同一觉被算两次。",
                        "白天 20 分钟到 3 小时的小睡会单独识别，按 80% 折算计入当天回补（每天最多抵扣 1.5 小时欠睡），不会打乱晚上主睡眠的入睡效率和作息统计。"
                    ]
                ),
            ]
        ),
        StudioAlgorithmCategory(
            id: "sleep.algo.baseline",
            title: "睡眠银行与个人基准",
            topics: [
                StudioAlgorithmTopic(
                    id: "sleep.algo.bank",
                    question: "睡眠银行是怎么记账和补回的？",
                    paragraphs: [
                        "昨晚或前晚没睡好，对今天精神的影响远大于一周前，而且欠睡很快、靠一次猛睡却很难完全补回来。所以睡眠银行只看最近 7 晚，越近的夜晚比重越高，7 天前的记录会自动滑出。",
                        "具体记账时，少睡的部分按全额计入欠睡，超出目标的多睡部分按 65% 折算回补；当天如果跑了步，也会根据消耗给当晚多留出一点睡眠需求。"
                    ]
                ),
                StudioAlgorithmTopic(
                    id: "sleep.algo.hrdip",
                    question: "夜间心率下降多少、几点最低才算好？",
                    paragraphs: [
                        "睡得踏实时，夜间中位心率通常会比白天静坐时低 10%–20%，而且整晚最低心率大多出现在睡眠进程的前 35%–65%（也就是前半夜到中段）。",
                        "要是睡前吃了宵夜、喝了酒，或傍晚跑了高强度训练，身体前半夜还得忙着消化或散热，最低心率往往会拖到快起床时才出现，这也是为什么有时睡够了小时数、醒来还是觉得没缓过来。"
                    ]
                ),
                StudioAlgorithmTopic(
                    id: "sleep.algo.hrvstage",
                    question: "夜间 HRV 为什么要按睡眠阶段筛选？",
                    paragraphs: [
                        "做梦（REM）和半夜翻身短暂醒来时，心率和 HRV 本来就会跳动。如果把整晚所有读数直接取平均，很容易被这些瞬间波动带偏。",
                        "所以我们会把 HRV 对齐到睡眠分期时间轴上，优先挑深睡和核心睡眠里的稳定读数，再取中位数来建立你的平时参考范围。"
                    ]
                ),
                StudioAlgorithmTopic(
                    id: "sleep.algo.coldstart",
                    question: "刚戴手表的前两周，基准怎么建立？",
                    paragraphs: [
                        "为了让第一晚就能看到有意义的分数、后期又完全贴合你个人体质，基准会分三步过渡：前 3 晚先用同龄常见范围兜底，第 4 到 14 晚随着记录增多逐步提高你自己的比重，满 15 晚后就完全按你近 28–60 天的个人数据来评估。"
                    ]
                ),
            ]
        ),
    ]

    static let stressAlgorithmCategories: [StudioAlgorithmCategory] = [
        StudioAlgorithmCategory(
            id: "stress.algo.science",
            title: "压力原理与评分方式",
            topics: [
                StudioAlgorithmTopic(
                    id: "stress.algo.what",
                    question: "压力指数测的是什么？",
                    paragraphs: [
                        "它看的是身体的生理负荷，而不是心理问卷。人在紧张或疲惫时，心跳会稍快一些，相邻两次心跳之间微小的间隔变化（HRV）则会变窄。",
                        "通过持续观察你在安静状态下的 HRV 和心率相比平时偏离了多少，就能大致看出身体此刻是不是正绷着劲。"
                    ]
                ),
                StudioAlgorithmTopic(
                    id: "stress.algo.subjective",
                    question: "明明不焦虑，为什么压力分也偏高？",
                    paragraphs: [
                        "这很常见，一般有两种情况：一是投入或兴奋，比如专心写东西、开会演讲、打游戏或看比赛，身体同样处于高活跃状态；二是纯生理消耗，比如喝了咖啡、吃得太饱、有点缺水、前晚没睡够，甚至感冒发烧前一天，身体常常比你的感觉更早发出信号。",
                        "反过来，如果只是短暂烦躁了一会儿但呼吸平稳，生理分数也可能没怎么变。把它当成观察身体消耗的参考就好，不必为某一次高分担心。"
                    ]
                ),
                StudioAlgorithmTopic(
                    id: "stress.algo.lowhrv",
                    question: "HRV 偏低正常吗？能和别人对比吗？",
                    paragraphs: [
                        "HRV 的个体差异非常大，也和年龄有关：有人平时 85 ms，有人常年稳定在 32 ms，两边都可以很健康。单拿绝对数值和别人比没有意义。",
                        "真正有用的是和你自己过去 28 天的平时范围比：如果白天和夜间的 HRV 连续几天低于平时，静息心率又往上走，通常说明近期累过头了，值得放慢一点节奏。"
                    ]
                ),
                StudioAlgorithmTopic(
                    id: "stress.algo.formula",
                    question: "压力评分怎么结合 HRV 和心率计算？",
                    paragraphs: [
                        "因为 HRV 的分布本身偏斜，我们会先对数值取对数，再结合过去 28–60 天的中位数建立你的平时基准，避免偶尔一两条异常读数把标准拉偏。",
                        "打分时以 HRV 变化为主（75%）、安静时的配对心率变化为辅（25%），同时按深夜、上午、午后、晚间四个时段各自对照平时水平，并在运动后留出恢复缓冲，减少白天的误报。"
                    ]
                ),
                StudioAlgorithmTopic(
                    id: "stress.algo.confounders",
                    question: "什么情况下会暂停评分或读数偏高？",
                    paragraphs: [
                        "手腕光学传感器对晃动比较敏感。走路、敲键盘等手腕频繁活动，剧烈运动后 30–60 分钟心率还没降下来，表带戴太松漏光，刚喝完酒、浓茶咖啡或吃得很饱，以及天冷手指发凉，都可能让单次读数偏高或触发自动暂停。",
                        "想测一次最稳的参考值时，安静坐好、手腕平放在手表上做一次主动测量最准确。"
                    ]
                ),
                StudioAlgorithmTopic(
                    id: "stress.algo.applehealth",
                    question: "为什么这里的 HRV 和 Apple 健康日均不同？",
                    paragraphs: [
                        "Apple「健康」默认会把一整天所有后台 HRV（包括刚运动完、做梦或刚醒时的极端值）直接算平均，只要当天有一两条呼吸练习后的超高读数，均值就会被明显拉高。",
                        "这里会先滤掉活动干扰，改用更抗极值的中位数，并把清醒时段和睡眠时段分开统计，更能反映你白天安静时的真实状态。"
                    ]
                ),
            ]
        ),
        StudioAlgorithmCategory(
            id: "stress.algo.watch",
            title: "夜间压力与手表采样",
            topics: [
                StudioAlgorithmTopic(
                    id: "stress.algo.sleepbaseline",
                    question: "睡着时的压力怎么算？会影响白天均值吗？",
                    paragraphs: [
                        "睡着后心率天然更低、HRV 更高。如果和白天混在一起算，要么晚上永远是最低分，要么会把白天的标准拉高。",
                        "因此我们为夜间单独维护一套睡眠基准，只和你过去 28 晚的睡眠常态对比：睡得安稳时曲线呈绿色放松态，饮酒、发烧或睡不安稳时也能看得出来。同时，日均压力只算清醒时段，睡眠均压单独展示，互不干扰。"
                    ]
                ),
                StudioAlgorithmTopic(
                    id: "stress.algo.afib",
                    question: "后台 HRV 更新慢，怎么提高采样频率？",
                    paragraphs: [
                        "默认省电策略下，Apple Watch 只在手腕完全静止时，每隔 2–4 小时在后台采一次 HRV。如果白天一直在走动或打字，实测点会更少。",
                        "想让手表大约每 15 分钟自动采一次样，可以打开 iPhone 自带的「健康」App，搜索并开启「房颤历史记录（AFib History）」。它对续航影响很小，但能让后台 HRV 明显密很多。"
                    ]
                ),
                StudioAlgorithmTopic(
                    id: "stress.algo.hybrid",
                    question: "曲线上的实测点和虚线有什么区别？",
                    paragraphs: [
                        "两次后台 HRV 采样之间常常隔着两三个小时。只要你处于安静未运动状态且有新的静息心率，曲线就会以上一次实测为起点，结合心率相对平时的变化用虚线接着估算；等下一次 HRV 实测进来后，立刻重新对齐。"
                    ]
                ),
                StudioAlgorithmTopic(
                    id: "stress.algo.rmssd",
                    question: "手表主动测压和后台自动测量有什么区别？",
                    paragraphs: [
                        "Apple Watch 后台自动写入的是 1 分钟窗口的 SDNN；而在手表上打开 Cadence 做主动静息测压时，系统若提供了逐拍心跳间隔，我们会直接计算对当下放松变化更敏感的 RMSSD，滤掉偶发干扰后与你的 RMSSD 平时基准比对，即时参考价值更高。"
                    ]
                ),
            ]
        ),
    ]
}
