import CoreMotion
import ObjectiveC
import QuartzCore
import SwiftUI

enum CadenceLaunchPhase: Equatable {
    case portal
    case morphing
    case live
}

private struct CadenceLaunchPhaseKey: EnvironmentKey {
    static let defaultValue: CadenceLaunchPhase = .live
}

private struct CadenceThemeKey: EnvironmentKey {
    static let defaultValue: CadenceModuleTheme = .sentence
}

private struct CadenceReduceMotionKey: EnvironmentKey {
    static let defaultValue = false
}

private struct CadenceModalActiveKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var cadenceLaunchPhase: CadenceLaunchPhase {
        get { self[CadenceLaunchPhaseKey.self] }
        set { self[CadenceLaunchPhaseKey.self] = newValue }
    }

    var cadenceTheme: CadenceModuleTheme {
        get { self[CadenceThemeKey.self] }
        set { self[CadenceThemeKey.self] = newValue }
    }

    var cadenceReduceMotion: Bool {
        get { self[CadenceReduceMotionKey.self] }
        set { self[CadenceReduceMotionKey.self] = newValue }
    }

    var cadenceModalActive: Bool {
        get { self[CadenceModalActiveKey.self] }
        set { self[CadenceModalActiveKey.self] = newValue }
    }
}

struct CadenceStageDotAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGPoint>? = nil
    static func reduce(value: inout Anchor<CGPoint>?, nextValue: () -> Anchor<CGPoint>?) {
        if value == nil { value = nextValue() }
    }
}

struct CadenceComposerAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        if value == nil { value = nextValue() }
    }
}

@main
struct CadenceApp: App {
    @State private var store = Store()
    @State private var scheduleStore = ScheduleStore()
    @State private var healthStore = HealthStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "CadenceStressDisplayMode") == nil,
           let legacy = defaults.object(forKey: "ClauseStressDisplayMode") {
            defaults.set(legacy, forKey: "CadenceStressDisplayMode")
        }
    }

    var body: some Scene {
        WindowGroup {
            CadenceRootView()
                .environment(store)
                .environment(scheduleStore)
                .environment(healthStore)
                .task { store.warmLibrary() }
                .task(id: scenePhase == .active && (store.usesServerModel || store.state.memoAllowed)) {
                    if scenePhase == .active {
                        store.wakeServiceIfNeeded()
                        store.refreshStubbornWordsIfNeeded()
                    }
                }
        }
    }
}

private struct CadenceRootView: View {
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var launchPhase: CadenceLaunchPhase = .portal

    var body: some View {
        let activeTheme = store.activeTheme
        let effectiveReduceMotion = store.reduceMotionEnabled || systemReduceMotion
        WorkspaceView()
            .environment(\.cadenceLaunchPhase, launchPhase)
            .environment(\.cadenceReduceMotion, effectiveReduceMotion)
            .onAppear {
                if effectiveReduceMotion && launchPhase != .live {
                    launchPhase = .live
                }
            }
            .overlayPreferenceValue(CadenceStageDotAnchorKey.self) { dotAnchor in
                GeometryReader { geo in
                    Color.clear
                        .overlayPreferenceValue(CadenceComposerAnchorKey.self) { composerAnchor in
                            if launchPhase != .live {
                                let targetDot = dotAnchor.map { geo[$0] }
                                let targetComposer = composerAnchor.map { geo[$0] }
                                CadenceLaunchPortalView(
                                    theme: activeTheme,
                                    targetDot: targetDot,
                                    targetComposer: targetComposer,
                                    topSafeInset: geo.safeAreaInsets.top,
                                    bottomSafeInset: geo.safeAreaInsets.bottom,
                                    onEnterMorph: {
                                        guard launchPhase == .portal else { return }
                                        CadenceMotion.run(CadenceMotion.focusReveal, reduced: effectiveReduceMotion) {
                                            launchPhase = .morphing
                                        }
                                    },
                                    onFinish: {
                                        guard launchPhase != .live else { return }
                                        launchPhase = .live
                                    }
                                )
                                .environment(\.cadenceReduceMotion, effectiveReduceMotion)
                            }
                        }
                }
                .ignoresSafeArea()
                .allowsHitTesting(launchPhase == .portal)
            }
    }
}

struct WorkspaceView: View {
    @Environment(Store.self) private var store
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @State private var settings: SettingsDestination?

    private enum SettingsDestination: Int, Identifiable {
        case general, model, memo
        var id: Int { rawValue }
    }

    init() {
        CadenceBarChrome.installIfNeeded()
    }

    var body: some View {
        @Bindable var store = store
        let activeTheme = store.activeTheme
        TabView(selection: Binding(get: { store.state.rootTab }, set: { tab in
            if store.state.rootTab == tab {
                store.triggerTabReset(for: tab)
                store.playHaptic(.selection)
                return
            }
            settings = nil
            store.dismissWordLookup()
            store.state.rootTab = tab
            store.triggerTabReset(for: tab)
            store.playHaptic(.selection)
        })) {
            NavigationStack(path: $store.englishExamPath) {
                EnglishWorkspaceView(
                    openModelSettings: { showSettings(.model) },
                    openMemoSettings: { showSettings(.memo) }
                )
                .navigationDestination(for: ExamHit.self) { ExamDetailView(hit: $0) }
                .toolbar { settingsButton(theme: .forEnglishModule(store.state.englishModule)) }
            }
            .environment(\.cadenceTheme, .forEnglishModule(store.state.englishModule))
            .tint(CadenceModuleTheme.forEnglishModule(store.state.englishModule).tint)
            .tabItem { Label("英语", systemImage: "book.pages") }
            .tag(RootTab.english)

            NavigationStack {
                ScheduleView()
                    .toolbar { settingsButton(theme: .schedule) }
            }
            .environment(\.cadenceTheme, .schedule)
            .tint(CadenceModuleTheme.schedule.tint)
            .tabItem { Label("提醒", systemImage: "checklist.checked") }
            .tag(RootTab.schedule)

            NavigationStack {
                HealthView()
                    .toolbar { settingsButton(theme: .health) }
            }
            .environment(\.cadenceTheme, .health)
            .tint(CadenceModuleTheme.health.tint)
            .tabItem { Label("健康", systemImage: "heart.text.square") }
            .tag(RootTab.health)
        }
        .id(store.workspaceRevision)
        .tint(activeTheme.tint)
        .foregroundStyle(Color.cadenceInk)
        .environment(\.cadenceTheme, activeTheme)
        .environment(\.cadenceModalActive, settings != nil || store.activeWord != nil)
        .environment(store)
        .background { DraftAutosaveObserver() }
        .sheet(item: $store.activeWord, onDismiss: { store.wordStack.removeAll() }) { rootSelection in
            NavigationStack(path: $store.wordStack) {
                WordView(selection: rootSelection)
                    .navigationDestination(for: WordSelection.self) { nextSelection in
                        WordView(selection: nextSelection)
                    }
            }
            .tint(activeTheme.tint)
            .environment(\.cadenceTheme, activeTheme)
            .environment(\.cadenceReduceMotion, reduceMotion)
            .environment(store)
        }
        .sheet(item: $settings) { destination in
            NavigationStack {
                switch destination {
                case .general: SettingsView()
                case .model: ModelSettingsView().toolbar { closeSettingsButton }
                case .memo: MemoSettingsView().toolbar { closeSettingsButton }
                }
            }
            .tint(activeTheme.tint)
            .environment(\.cadenceTheme, activeTheme)
            .environment(\.cadenceReduceMotion, reduceMotion)
            .environment(store)
        }
    }

    private func settingsButton(theme: CadenceModuleTheme) -> some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button { showSettings(.general) } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(store.aiAllowed ? theme.tint : Color.secondary.opacity(0.45))
                        .frame(width: 6, height: 6)
                    CadenceMorphIcon(
                        store.aiAllowed ? .slidersActive : .sliders,
                        size: 17,
                        strokeWidth: 1.8,
                        spring: .snappy
                    )
                }
            }
            .accessibilityLabel("设置")
            .accessibilityIdentifier("workspace.settings")
        }
    }

    private func showSettings(_ destination: SettingsDestination) {
        store.playHaptic(.press)
        settings = destination
    }

    private var closeSettingsButton: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("取消") {
                store.playHaptic(.soft)
                settings = nil
            }
        }
    }
}

/// Isolated observer leaf so typing into hot drafts never invalidates `WorkspaceView` or sibling tabs.
private struct DraftAutosaveObserver: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(Store.self) private var store

    private struct Drafts: Equatable {
        let sentence, article, query, examCategory, examYear, kind: String
        let rootTab: RootTab
        let englishModule: EnglishModule
    }

    var body: some View {
        let drafts = Drafts(
            sentence: store.sentence,
            article: store.article,
            query: store.query,
            examCategory: store.state.examCategory,
            examYear: store.state.examYear,
            kind: store.state.examKind,
            rootTab: store.state.rootTab,
            englishModule: store.state.englishModule
        )
        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: drafts) {
                do {
                    try await Task.sleep(for: .milliseconds(450))
                    store.persist()
                } catch is CancellationError {
                    // A newer edit supersedes this pending write.
                } catch {}
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active {
                    store.persist()
                    store.endThinkingHaptics()
                }
            }
    }
}

// MARK: - Telegram-Inspired Motion Primitives

enum CadenceMotion {
    static let snappy = Animation.spring(response: 0.25, dampingFraction: 0.82)
    static let morph = Animation.spring(response: 0.34, dampingFraction: 0.84)
    static let bouncy = Animation.spring(response: 0.28, dampingFraction: 0.72)
    static let expand = Animation.spring(response: 0.30, dampingFraction: 0.86)
    static let focusReveal = Animation.spring(response: 0.40, dampingFraction: 0.88)

    static func run(_ animation: Animation, reduced: Bool, _ body: () -> Void) {
        if reduced { body() } else { withAnimation(animation, body) }
    }
}

struct CadencePressStyle: ButtonStyle {
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    var scale: CGFloat = 0.968
    var pressedOpacity: Double = 0.86

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? pressedOpacity : 1.0)
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1.0)
            .animation(
                reduceMotion ? nil : (configuration.isPressed ? .easeOut(duration: 0.07) : CadenceMotion.bouncy),
                value: configuration.isPressed
            )
    }
}

private struct CadenceStaggerModifier: ViewModifier {
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    let index: Int
    let trigger: Int
    @State private var phase: CGFloat = 0

    private var animateEntry: Bool { !reduceMotion && index < 4 && !ProcessInfo.processInfo.isLowPowerModeEnabled }

    func body(content: Content) -> some View {
        let p = animateEntry ? phase : 1
        content
            .opacity(Double(p))
            .offset(y: (1 - p) * 6)
            .scaleEffect(0.992 + 0.008 * p, anchor: .top)
            .onAppear {
                guard animateEntry else {
                    phase = 1
                    return
                }
                let delay = Double(min(max(index, 0), 3)) * 0.022
                withAnimation(CadenceMotion.focusReveal.delay(delay)) {
                    phase = 1
                }
            }
            .onChange(of: trigger) { _, _ in
                guard animateEntry else {
                    phase = 1
                    return
                }
                guard phase < 0.99 else { return }
                let delay = Double(min(max(index, 0), 3)) * 0.018
                withAnimation(CadenceMotion.focusReveal.delay(delay)) {
                    phase = 1
                }
            }
    }
}

private struct CadenceFocusRevealModifier<Trigger: Equatable>: ViewModifier {
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    let trigger: Trigger
    let yOffset: CGFloat
    @State private var phase: CGFloat = 0

    private var canAnimate: Bool { !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled }

    func body(content: Content) -> some View {
        let p = canAnimate ? phase : 1
        content
            .opacity(Double(p))
            .offset(y: (1 - p) * yOffset)
            .scaleEffect(0.992 + 0.008 * p, anchor: .top)
            .onAppear {
                guard canAnimate else {
                    phase = 1
                    return
                }
                withAnimation(CadenceMotion.focusReveal) {
                    phase = 1
                }
            }
            .onChange(of: trigger) { _, _ in
                guard canAnimate else {
                    phase = 1
                    return
                }
                guard phase < 0.99 else { return }
                withAnimation(CadenceMotion.focusReveal) {
                    phase = 1
                }
            }
    }
}

// MARK: - 120Hz Apple Messages ("信息") Linear-Acceleration Scroll Spring Engine

@MainActor
private final class DisplayLinkProxy: NSObject {
    weak var engine: ScrollPhysicsEngine?

    @objc func tick(_ link: CADisplayLink) {
        guard let engine else {
            link.invalidate()
            return
        }
        engine.step(link)
    }
}

@MainActor
private final class ScrollPhysicsEngine {
    nonisolated(unsafe) static var associatedKey: UInt8 = 0

    private weak var scrollView: UIScrollView?
    private let probes = NSHashTable<SpringProbeView>.weakObjects()
    private var offsetObservation: NSKeyValueObservation?
    private var displayLink: CADisplayLink?
    private let proxy = DisplayLinkProxy()
    private var lastOffsetY: CGFloat = 0
    private var pendingScrollDelta: CGFloat = 0
    private var lastTimestamp: CFTimeInterval = 0
    private var hasInitializedOffset = false

    init(scrollView: UIScrollView) {
        self.scrollView = scrollView
        self.lastOffsetY = scrollView.contentOffset.y
        self.hasInitializedOffset = true
        proxy.engine = self

        let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        self.displayLink = link

        offsetObservation = scrollView.observe(\.contentOffset, options: [.new]) { [weak self] sv, _ in
            MainActor.assumeIsolated {
                self?.handleScrollOffset(sv)
            }
        }
    }

    deinit {
        displayLink?.invalidate()
        offsetObservation?.invalidate()
    }

    func register(_ probe: SpringProbeView) {
        probes.add(probe)
    }

    func unregister(_ probe: SpringProbeView) {
        probes.remove(probe)
    }

    private func handleScrollOffset(_ sv: UIScrollView) {
        if hasActiveTextSelection(in: sv) {
            pauseAndReset()
            return
        }
        let y = sv.contentOffset.y
        guard hasInitializedOffset else {
            lastOffsetY = y
            hasInitializedOffset = true
            return
        }
        let rawDelta = y - lastOffsetY
        lastOffsetY = y
        guard abs(rawDelta) > 0.04 else { return }

        let minY = -sv.adjustedContentInset.top
        let maxY = max(minY, sv.contentSize.height + sv.adjustedContentInset.bottom - sv.bounds.height)
        let overscrolling = y < minY - 1 || y > maxY + 1
        let clamped = min(40, max(-40, rawDelta)) * (overscrolling ? 0.30 : 1.0)
        pendingScrollDelta += clamped

        if displayLink?.isPaused == true {
            lastTimestamp = 0
            displayLink?.isPaused = false
        }
    }

    private func hasActiveTextSelection(in view: UIView) -> Bool {
        if let sv = view as? UIScrollView {
            return CadenceTextSelectionRegistry.hasActiveSelection(in: sv)
        }
        return false
    }

    fileprivate func step(_ link: CADisplayLink) {
        guard let sv = scrollView, sv.window != nil, !hasActiveTextSelection(in: sv) else {
            pauseAndReset()
            return
        }
        let now = link.targetTimestamp
        let rawDt = lastTimestamp > 0 ? (now - lastTimestamp) : (1.0 / 120.0)
        lastTimestamp = now
        let dt = CGFloat(min(1.0 / 35.0, max(1.0 / 240.0, rawDt)))
        let substeps = 4
        let stepDt = dt / CGFloat(substeps)

        let delta = pendingScrollDelta
        pendingScrollDelta = 0
        let scrollVel = delta / dt

        let viewport = sv.superview ?? sv
        let viewportH = max(320, sv.bounds.height)
        let panState = sv.panGestureRecognizer.state
        let isTouching = panState == .began || panState == .changed
        let anchorY: CGFloat = {
            if isTouching {
                return sv.panGestureRecognizer.location(in: viewport).y
            }
            return delta >= 0 ? viewport.bounds.minY : viewport.bounds.maxY
        }()

        let stiffness: CGFloat = 250
        let springDamping: CGFloat = 26.5
        let airDrag = exp(-1.15 * stepDt)
        let surfaceFriction: CGFloat = 14.0
        let restitution: CGFloat = 0.24
        var activeProbes: [SpringProbeView] = []
        activeProbes.reserveCapacity(probes.count)

        for probe in probes.allObjects {
            guard probe.window != nil else { continue }
            let rectInViewport = probe.convert(probe.bounds, to: viewport)
            if rectInViewport.maxY < viewport.bounds.minY - 300 || rectInViewport.minY > viewport.bounds.maxY + 300 {
                if abs(probe.displacement) > 0.01 {
                    probe.displacement = 0
                    probe.velocity = 0
                    probe.emit(0)
                }
                continue
            }
            let rectInScroll = probe.convert(probe.bounds, to: sv)
            probe.restMinY = rectInScroll.minY
            probe.restMaxY = rectInScroll.maxY

            if abs(delta) > 0.01 {
                let dist = abs(rectInViewport.midY - anchorY) / (viewportH * 0.68)
                let linearRank = min(1.35, 0.14 + dist * 0.85)
                let massScale = max(0.82, min(1.18, sqrt(max(44, rectInScroll.height) / 88.0)))
                let nextDisp = probe.displacement + delta * linearRank * 0.18 * massScale
                probe.displacement = 10.0 * CGFloat(tanh(Double(nextDisp / 10.0)))
                probe.velocity += scrollVel * linearRank * 0.025
            }
            activeProbes.append(probe)
        }

        activeProbes.sort { $0.restMinY < $1.restMinY }

        for _ in 0..<substeps {
            for probe in activeProbes {
                let springForce = -stiffness * probe.displacement - springDamping * probe.velocity
                var v = (probe.velocity + springForce * stepDt) * airDrag
                if abs(v) > 0.5 && abs(probe.displacement) > 0.6 {
                    let fric = surfaceFriction * stepDt
                    v = abs(v) <= fric ? 0 : (v - (v > 0 ? fric : -fric))
                }
                probe.velocity = max(-1000, min(1000, v))
                probe.displacement = max(-12, min(12, probe.displacement + probe.velocity * stepDt))
            }

            if activeProbes.count > 1 {
                for i in 0..<(activeProbes.count - 1) {
                    let upper = activeProbes[i]
                    let lower = activeProbes[i + 1]
                    let naturalGap = lower.restMinY - upper.restMaxY
                    guard naturalGap >= -1 && naturalGap < 64 else { continue }
                    let minAllowedGap = max(2.5, naturalGap * 0.36)
                    let currentGap = (lower.restMinY + lower.displacement) - (upper.restMaxY + upper.displacement)
                    if currentGap < minAllowedGap {
                        let overlap = minAllowedGap - currentGap
                        let relVel = lower.velocity - upper.velocity
                        if relVel < 0 {
                            let e: CGFloat = (-relVel) > 22.0 ? restitution : 0.0
                            let impulse = -(1.0 + e) * relVel * 0.5
                            upper.velocity -= impulse
                            lower.velocity += impulse
                        }
                        let corr = min(overlap, 8.0) * 0.48
                        upper.displacement -= corr
                        lower.displacement += corr
                    }
                }
            }
        }

        var anyActive = abs(pendingScrollDelta) > 0.04
        for probe in activeProbes {
            if abs(probe.displacement) < 0.10 && abs(probe.velocity) < 1.0 {
                probe.displacement = 0
                probe.velocity = 0
                probe.emit(0)
            } else {
                anyActive = true
                probe.emit(probe.displacement)
            }
        }

        if !anyActive {
            displayLink?.isPaused = true
            lastTimestamp = 0
        }
    }

    private func pauseAndReset() {
        displayLink?.isPaused = true
        lastTimestamp = 0
        pendingScrollDelta = 0
        for probe in probes.allObjects {
            probe.displacement = 0
            probe.velocity = 0
            probe.emit(0)
        }
    }
}

private final class SpringProbeView: UIView {
    var onOffset: ((CGFloat) -> Void)?
    var displacement: CGFloat = 0
    var velocity: CGFloat = 0
    var restMinY: CGFloat = 0
    var restMaxY: CGFloat = 0
    private var lastEmitted: CGFloat = 0
    private weak var engine: ScrollPhysicsEngine?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { nil }

    func emit(_ value: CGFloat) {
        guard abs(value - lastEmitted) >= 0.10 || (value == 0 && lastEmitted != 0) else { return }
        lastEmitted = value
        onOffset?(value)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        engine?.unregister(self)
        engine = nil
        guard window != nil, let sv = enclosingVerticalScrollView() else {
            displacement = 0
            velocity = 0
            emit(0)
            return
        }
        let attached: ScrollPhysicsEngine
        if let existing = objc_getAssociatedObject(sv, &ScrollPhysicsEngine.associatedKey) as? ScrollPhysicsEngine {
            attached = existing
        } else {
            let created = ScrollPhysicsEngine(scrollView: sv)
            objc_setAssociatedObject(sv, &ScrollPhysicsEngine.associatedKey, created, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            attached = created
        }
        engine = attached
        attached.register(self)
    }

    private func enclosingVerticalScrollView() -> UIScrollView? {
        var cursor = superview
        while let view = cursor {
            if let sv = view as? UIScrollView, sv.bounds.height > 120 || sv.alwaysBounceVertical {
                return sv
            }
            cursor = view.superview
        }
        return nil
    }
}

private struct SpringProbeRepresentable: UIViewRepresentable {
    let onOffset: (CGFloat) -> Void

    func makeUIView(context: Context) -> SpringProbeView {
        let view = SpringProbeView()
        view.onOffset = onOffset
        return view
    }

    func updateUIView(_ view: SpringProbeView, context: Context) {
        view.onOffset = onOffset
    }
}

private struct CadenceScrollSpringModifier: ViewModifier {
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    let enabled: Bool
    @State private var offsetY: CGFloat = 0
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    func body(content: Content) -> some View {
        let active = enabled && !reduceMotion && !lowPower
        content
            .background {
                if active {
                    SpringProbeRepresentable { y in
                        offsetY = y
                    }
                }
            }
            .offset(y: active ? offsetY : 0)
            .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
                .receive(on: RunLoop.main)) { _ in
                lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
                if lowPower { offsetY = 0 }
            }
            .onChange(of: active) { _, nowActive in
                if !nowActive { offsetY = 0 }
            }
    }
}

private struct CadenceLaunchChromeModifier: ViewModifier {
    @Environment(\.cadenceLaunchPhase) private var launchPhase
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let hidden = launchPhase == .portal
        content
            .opacity(hidden ? 0.0 : 1.0)
            .offset(y: hidden && !reduceMotion ? -8 : 0)
    }
}

private struct CadenceAfterglowModifier<Trigger: Equatable>: ViewModifier {
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    let trigger: Trigger
    let resting: CGFloat
    let cornerRadius: CGFloat
    let spread: CGFloat

    @State private var pulse: CGFloat = 0
    @State private var pulseTask: Task<Void, Never>?

    func body(content: Content) -> some View {
        let level = max(resting, pulse)
        content
            .cadenceHalo(
                active: pulse > resting + 0.05,
                restingGlow: level > 0.01,
                intensity: level,
                cornerRadius: cornerRadius,
                spread: spread
            )
            .overlay {
                CadenceLuminousBorder(
                    active: pulse > resting + 0.05,
                    restingGlow: level > 0.01,
                    intensity: level,
                    cornerRadius: cornerRadius
                )
            }
            .onChange(of: trigger) { _, _ in
                pulseTask?.cancel()
                guard !reduceMotion else {
                    pulse = resting
                    return
                }
                withAnimation(.easeOut(duration: 0.18)) {
                    pulse = max(resting, 0.62)
                }
                pulseTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(180))
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeInOut(duration: 0.58)) {
                        pulse = resting
                    }
                }
            }
            .onDisappear {
                pulseTask?.cancel()
            }
    }
}

extension View {
    func cadenceStagger(index: Int, trigger: Int = 0) -> some View {
        modifier(CadenceStaggerModifier(index: index, trigger: trigger))
    }

    func cadenceFocusReveal<T: Equatable>(trigger: T, yOffset: CGFloat = 5) -> some View {
        modifier(CadenceFocusRevealModifier(trigger: trigger, yOffset: yOffset))
    }

    func cadenceScrollSpring(enabled: Bool = true) -> some View {
        modifier(CadenceScrollSpringModifier(enabled: enabled))
    }

    func cadenceLaunchChrome() -> some View {
        modifier(CadenceLaunchChromeModifier())
    }

    func cadenceAfterglow<T: Equatable>(
        trigger: T,
        resting: CGFloat = 0.0,
        cornerRadius: CGFloat = 20,
        spread: CGFloat = 13
    ) -> some View {
        modifier(CadenceAfterglowModifier(trigger: trigger, resting: resting, cornerRadius: cornerRadius, spread: spread))
    }
}

// MARK: - Unified Minimalist Editorial Studio Theme

enum CadencePalette {
    static let mistBlue = CadenceStudioPalette.skyBalance
    static let lightSage = CadenceStudioPalette.stageGrey
    static let creamApricot = CadenceStudioPalette.pureWhite
    static let softPeach = CadenceStudioPalette.tangerine
    static let sageGray = CadenceStudioPalette.hairlineLight
    static let mutedGrayGreen = CadenceStudioPalette.secondaryGrey
    static let deepForest = CadenceStudioPalette.charcoal

    static let inkUI = CadenceStudioPalette.inkUI
    static let secondaryInkUI = CadenceStudioPalette.secondaryInkUI
    static let tickInkUI = CadenceStudioPalette.secondaryInkUI

    static func atmosphericCGColors(dark: Bool) -> [CGColor] {
        if dark {
            // Whisper-deep OLED Obsidian Studio gradient
            return [
                UIColor(red: 10.0 / 255.0, green: 11.0 / 255.0, blue: 15.0 / 255.0, alpha: 1).cgColor,
                UIColor(red: 13.0 / 255.0, green: 16.0 / 255.0, blue: 24.0 / 255.0, alpha: 1).cgColor,
                UIColor(red: 11.0 / 255.0, green: 13.0 / 255.0, blue: 19.0 / 255.0, alpha: 1).cgColor,
                UIColor(red: 10.0 / 255.0, green: 11.0 / 255.0, blue: 15.0 / 255.0, alpha: 1).cgColor,
            ]
        }
        // Spotless Porcelain Gallery ground
        return [
            UIColor(red: 243.0 / 255.0, green: 245.0 / 255.0, blue: 248.0 / 255.0, alpha: 1).cgColor,
            UIColor(red: 246.0 / 255.0, green: 247.0 / 255.0, blue: 250.0 / 255.0, alpha: 1).cgColor,
            UIColor(red: 242.0 / 255.0, green: 244.0 / 255.0, blue: 248.0 / 255.0, alpha: 1).cgColor,
            UIColor(red: 243.0 / 255.0, green: 245.0 / 255.0, blue: 248.0 / 255.0, alpha: 1).cgColor,
        ]
    }

    static let atmosphericLocations: [NSNumber] = [0.00, 0.35, 0.72, 1.00]

    static func atmosphericGradient(dark: Bool) -> LinearGradient {
        LinearGradient(
            stops: zip(atmosphericCGColors(dark: dark), atmosphericLocations).map { cg, loc in
                Gradient.Stop(color: Color(cgColor: cg), location: CGFloat(truncating: loc))
            },
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func shadowColor(dark: Bool) -> Color {
        dark ? Color.black.opacity(0.36) : Color(red: 18.0 / 255.0, green: 21.0 / 255.0, blue: 28.0 / 255.0).opacity(0.05)
    }
}

@MainActor
private enum CadenceBarChrome {
    private static var installed = false

    static func installIfNeeded() {
        guard !installed else { return }
        installed = true

        let selectedColor = CadenceStudioPalette.inkUI
        let normalColor = CadenceStudioPalette.secondaryInkUI
        let hairlineColor = CadenceStudioPalette.hairlineUI
        let barTint = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? CadenceStudioPalette.obsidianCanvasUI.withAlphaComponent(0.86)
                : CadenceStudioPalette.porcelainCanvasUI.withAlphaComponent(0.88)
        }

        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithDefaultBackground()
        tabAppearance.backgroundEffect = UIBlurEffect(style: .systemChromeMaterial)
        tabAppearance.backgroundColor = barTint
        tabAppearance.shadowColor = hairlineColor

        for itemAppearance in [
            tabAppearance.stackedLayoutAppearance,
            tabAppearance.inlineLayoutAppearance,
            tabAppearance.compactInlineLayoutAppearance,
        ] {
            itemAppearance.selected.iconColor = selectedColor
            itemAppearance.selected.titleTextAttributes = [
                .foregroundColor: selectedColor,
                .font: UIFont.systemFont(ofSize: 10.5, weight: .semibold),
            ]
            itemAppearance.normal.iconColor = normalColor
            itemAppearance.normal.titleTextAttributes = [
                .foregroundColor: normalColor,
                .font: UIFont.systemFont(ofSize: 10.5, weight: .medium),
            ]
        }

        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance

        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithTransparentBackground()
        navAppearance.titleTextAttributes = [.foregroundColor: selectedColor]
        navAppearance.largeTitleTextAttributes = [.foregroundColor: selectedColor]

        let scrollNav = UINavigationBarAppearance()
        scrollNav.configureWithDefaultBackground()
        scrollNav.backgroundEffect = UIBlurEffect(style: .systemChromeMaterial)
        scrollNav.backgroundColor = barTint.withAlphaComponent(0.75)
        scrollNav.shadowColor = hairlineColor
        scrollNav.titleTextAttributes = [.foregroundColor: selectedColor]
        scrollNav.largeTitleTextAttributes = [.foregroundColor: selectedColor]

        UINavigationBar.appearance().standardAppearance = scrollNav
        UINavigationBar.appearance().compactAppearance = scrollNav
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
    }
}

enum CadenceThemeID: String, Hashable, CaseIterable {
    case sentence
    case article
    case exams
    case schedule
    case health
}

struct CadenceModuleTheme: Equatable {
    let id: CadenceThemeID

    static let sentence = CadenceModuleTheme(id: .sentence)
    static let article = CadenceModuleTheme(id: .article)
    static let exams = CadenceModuleTheme(id: .exams)
    static let schedule = CadenceModuleTheme(id: .schedule)
    static let health = CadenceModuleTheme(id: .health)

    static func forEnglishModule(_ module: EnglishModule) -> CadenceModuleTheme {
        switch module {
        case .sentence: .sentence
        case .article: .article
        case .exams: .exams
        }
    }

    var tint: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? CadenceStudioPalette.cobaltIndigoDarkUI // #818CF8
                : CadenceStudioPalette.cobaltIndigoLightUI // #4F46E5
        })
    }

    var tintSoft: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? CadenceStudioPalette.cobaltIndigoDarkUI.withAlphaComponent(0.20)
                : CadenceStudioPalette.cobaltIndigoLightUI.withAlphaComponent(0.10)
        })
    }

    var solidButton: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? CadenceStudioPalette.cobaltIndigoDarkFillUI // #5B5CE6
                : UIColor(red: 18.0 / 255.0, green: 21.0 / 255.0, blue: 28.0 / 255.0, alpha: 1) // #12151C
        })
    }

    var card: Color {
        CadenceStudioPalette.stageWell
    }

    var subtleCard: Color {
        CadenceStudioPalette.secondaryPill
    }

    var pillInk: Color {
        CadenceStudioPalette.ink
    }

    var spectrumColors: [Color] {
        [
            CadenceStudioPalette.violetAdaptive,
            CadenceStudioPalette.skyBalance,
            CadenceStudioPalette.mintCalm,
            CadenceStudioPalette.tangerine,
        ]
    }

    func lobeRGBs(dark: Bool) -> [(CGFloat, CGFloat, CGFloat)] {
        if dark {
            return [
                (0.14, 0.16, 0.34),
                (0.10, 0.20, 0.32),
                (0.09, 0.24, 0.22),
                (0.14, 0.15, 0.22),
            ]
        }
        return [
            (0.93, 0.94, 0.99),
            (0.92, 0.96, 0.99),
            (0.92, 0.97, 0.96),
            (0.95, 0.96, 0.98),
        ]
    }

    func canvasUIColor(dark: Bool, kineticStep: Int? = nil) -> UIColor {
        if let kineticStep {
            return UIColor(kineticPalette(step: kineticStep, dark: dark).background)
        }
        return CadenceStudioPalette.canvasUI
    }

    func launchStageColor(dark: Bool) -> Color {
        dark ? Color(uiColor: CadenceStudioPalette.obsidianCanvasUI) : CadenceStudioPalette.charcoal
    }

    func physicsTokenPalette(dark: Bool) -> [(fill: Color, ink: Color, glyph: String)] {
        if dark {
            return [
                (Color(red: 245.0 / 255.0, green: 247.0 / 255.0, blue: 250.0 / 255.0), CadenceStudioPalette.charcoal, "✦"),
                (CadenceStudioPalette.electricViolet, Color.white, "/"),
                (CadenceStudioPalette.mintCalm, CadenceStudioPalette.charcoal, "●"),
                (CadenceStudioPalette.skyBalance, Color.white, "—"),
                (CadenceStudioPalette.tangerine, CadenceStudioPalette.charcoal, "§"),
            ]
        }
        return [
            (CadenceStudioPalette.charcoal, Color.white, "✦"),
            (CadenceStudioPalette.electricViolet, Color.white, "/"),
            (CadenceStudioPalette.mintCalm, Color.white, "●"),
            (CadenceStudioPalette.skyBalance, Color.white, "—"),
            (CadenceStudioPalette.tangerine, CadenceStudioPalette.charcoal, "§"),
        ]
    }

    func linearGradient(start: UnitPoint = .topLeading, end: UnitPoint = .bottomTrailing) -> LinearGradient {
        LinearGradient(colors: spectrumColors, startPoint: start, endPoint: end)
    }

    var buttonGradient: LinearGradient {
        LinearGradient(
            colors: [solidButton, solidButton],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    func subtleWash(opacity: Double = 0.14) -> LinearGradient {
        LinearGradient(
            colors: [
                CadenceStudioPalette.violetAdaptive.opacity(opacity),
                CadenceStudioPalette.skyBalance.opacity(opacity * 0.85),
                CadenceStudioPalette.mintCalm.opacity(opacity * 0.7),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    func kineticPalette(step: Int, dark: Bool) -> CadenceKineticPalette {
        let idx = ((step % 3) + 3) % 3
        if dark {
            switch idx {
            case 0:
                return .init(
                    background: Color(uiColor: CadenceStudioPalette.obsidianCanvasUI),
                    ink: Color(red: 245.0 / 255.0, green: 247.0 / 255.0, blue: 250.0 / 255.0),
                    dot: CadenceStudioPalette.violetAdaptive
                )
            case 1:
                return .init(
                    background: Color(red: 14.0 / 255.0, green: 16.0 / 255.0, blue: 22.0 / 255.0),
                    ink: Color(red: 245.0 / 255.0, green: 247.0 / 255.0, blue: 250.0 / 255.0),
                    dot: CadenceStudioPalette.mintCalm
                )
            default:
                return .init(
                    background: Color(uiColor: CadenceStudioPalette.obsidianCardUI),
                    ink: Color(red: 245.0 / 255.0, green: 247.0 / 255.0, blue: 250.0 / 255.0),
                    dot: CadenceStudioPalette.skyBalance
                )
            }
        }
        switch idx {
        case 0:
            return .init(
                background: Color(uiColor: CadenceStudioPalette.porcelainCanvasUI),
                ink: CadenceStudioPalette.charcoal,
                dot: CadenceStudioPalette.electricViolet
            )
        case 1:
            return .init(
                background: Color(red: 246.0 / 255.0, green: 248.0 / 255.0, blue: 251.0 / 255.0),
                ink: CadenceStudioPalette.charcoal,
                dot: CadenceStudioPalette.mintCalm
            )
        default:
            return .init(
                background: Color.white,
                ink: CadenceStudioPalette.charcoal,
                dot: CadenceStudioPalette.skyBalance
            )
        }
    }
}

// MARK: - Unified Design Tokens & Color Extensions

extension Color {
    static let cadenceInk = CadenceStudioPalette.ink
    static let cadenceSecondaryInk = CadenceStudioPalette.secondaryInk
    static let cadenceTickInk = CadenceStudioPalette.secondaryInk

    static let cadenceTint = CadenceStudioPalette.ink
    static let cadenceButton = CadenceStudioPalette.ctaFill

    static let cadenceTintSoft = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? CadenceStudioPalette.cobaltIndigoDarkUI.withAlphaComponent(0.20)
            : CadenceStudioPalette.cobaltIndigoLightUI.withAlphaComponent(0.10)
    })

    static let cadencePaper = CadenceStudioPalette.canvas
    static let cadenceCard = CadenceStudioPalette.stageWell
    static let cadenceSubtleCard = CadenceStudioPalette.secondaryPill
    static let cadenceLine = CadenceStudioPalette.hairline

    static let cadenceMarker = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 202.0 / 255.0, green: 138.0 / 255.0, blue: 4.0 / 255.0, alpha: 0.30)
            : UIColor(red: 254.0 / 255.0, green: 240.0 / 255.0, blue: 138.0 / 255.0, alpha: 0.55)
    })

    static let cadenceMarkerInk = CadenceStudioPalette.ink

    static let cadenceGoldAccent = CadenceStudioPalette.tangerine
    static let cadenceConnector = CadenceStudioPalette.skyBalance

    static let geminiSky = CadenceStudioPalette.skyBalance
    static let geminiBlue = CadenceStudioPalette.electricViolet
    static let geminiIndigo = CadenceStudioPalette.violetAdaptive
    static let geminiViolet = CadenceStudioPalette.electricViolet
    static let geminiRose = CadenceStudioPalette.tangerine
    static let geminiAmber = CadenceStudioPalette.mintCalm
    static let geminiPillInk = CadenceStudioPalette.ink
}

private extension UIColor {
    static let cadencePaperUI = CadenceStudioPalette.canvasUI
}

// MARK: - Zero-Stutter GPU Core Animation Optical Light Engine

struct GeminiSparkleIcon: View {
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    var size: CGFloat = 18
    var animating = false
    var bright = false

    var body: some View {
        Image(systemName: "sparkle")
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(bright ? AnyShapeStyle(.white) : AnyShapeStyle(theme.linearGradient()))
            .symbolEffect(.pulse, isActive: animating && !reduceMotion && scenePhase == .active)
            .frame(width: size * 1.35, height: size * 1.35)
            .accessibilityHidden(true)
    }
}

@MainActor
private enum OpticalTextureCache {
    private static var sprites: [String: CGImage] = [:]
    private static var haloMasks: [String: CGImage] = [:]
    private static var lattices: [String: CGImage] = [:]
    private static var spotlightMask: CGImage?
    private static let memoryObserver: NSObjectProtocol = NotificationCenter.default.addObserver(
        forName: UIApplication.didReceiveMemoryWarningNotification,
        object: nil,
        queue: .main
    ) { _ in
        MainActor.assumeIsolated {
            sprites.removeAll()
            haloMasks.removeAll()
            lattices.removeAll()
            spotlightMask = nil
        }
    }

    private static func registerMemoryObserver() {
        _ = memoryObserver
    }

    /// Pre-bakes an analytical rounded-rectangle SDF optical falloff mask (zero Gaussian blur pass).
    /// Alpha peaks cleanly at the perimeter (`d = 0`), feathers softly outward to exact `0` before the
    /// bounding edge, and recedes smoothly just inside the surface so text stays completely crisp.
    static func haloMask(size: CGSize, cornerRadius: CGFloat, spread: CGFloat) -> CGImage? {
        registerMemoryObserver()
        guard size.width > 4, size.height > 4, spread > 0 else { return nil }
        let qw = max(24, Int((size.width / 6).rounded()) * 6)
        let qh = max(24, Int((size.height / 6).rounded()) * 6)
        let qr = max(0, Int(cornerRadius.rounded()))
        let qs = max(2, Int(spread.rounded()))
        let key = "\(qw)x\(qh)-r\(qr)-s\(qs)"
        if let cached = haloMasks[key] { return cached }
        if haloMasks.count >= 24 { haloMasks.removeAll() }

        let totalW = CGFloat(qw)
        let totalH = CGFloat(qh)
        let scale = min(0.55, 220.0 / totalW, 180.0 / totalH)
        let pixelW = max(24, Int((totalW * scale).rounded()))
        let pixelH = max(24, Int((totalH * scale).rounded()))
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: pixelW, height: pixelH, bitsPerComponent: 8, bytesPerRow: pixelW * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let raw = ctx.data else { return nil }

        let bytes = raw.assumingMemoryBound(to: UInt8.self)
        let spreadPt = CGFloat(qs)
        let hx = max(1, (totalW - spreadPt * 2) * 0.5)
        let hy = max(1, (totalH - spreadPt * 2) * 0.5)
        let r = min(CGFloat(qr), hx, hy)
        let effectiveSpread = max(1, spreadPt - (1.25 / max(scale, 0.1)))
        let innerFeather = min(5.5, min(hx, hy))
        let invScaleX = totalW / CGFloat(pixelW)
        let invScaleY = totalH / CGFloat(pixelH)
        let halfW = totalW * 0.5
        let halfH = totalH * 0.5

        for py in 0..<pixelH {
            let y = (CGFloat(py) + 0.5) * invScaleY - halfH
            let qy = abs(y) - (hy - r)
            let rowOffset = py * pixelW * 4
            for px in 0..<pixelW {
                let x = (CGFloat(px) + 0.5) * invScaleX - halfW
                let qx = abs(x) - (hx - r)
                let ox = max(qx, 0)
                let oy = max(qy, 0)
                let d = (ox * ox + oy * oy).squareRoot() + min(max(qx, qy), 0) - r

                let alpha: Double
                if d >= effectiveSpread {
                    alpha = 0
                } else if d >= 0 {
                    let t = Double(1.0 - d / effectiveSpread)
                    alpha = 0.68 * pow(t, 1.65) + 0.32 * pow(t, 3.6)
                } else if -d < innerFeather {
                    let s = Double(1.0 + d / innerFeather)
                    alpha = pow(s, 1.55)
                } else {
                    alpha = 0
                }

                let byte = UInt8(clamping: Int((alpha * 255.0).rounded()))
                let idx = rowOffset + px * 4
                bytes[idx] = byte
                bytes[idx + 1] = byte
                bytes[idx + 2] = byte
                bytes[idx + 3] = byte
            }
        }

        let image = ctx.makeImage()
        if let image { haloMasks[key] = image }
        return image
    }

    static func glowSprite(
        key: String,
        rgb: (CGFloat, CGFloat, CGFloat),
        stops: [(CGFloat, CGFloat)]
    ) -> CGImage? {
        registerMemoryObserver()
        if let cached = sprites[key] { return cached }
        let side = 160
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        let cgColors = stops.map { location, alpha in
            CGColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: alpha)
        } as CFArray
        let locations = stops.map(\.0)
        guard let gradient = CGGradient(colorsSpace: space, colors: cgColors, locations: locations) else { return nil }
        let center = CGPoint(x: CGFloat(side) * 0.5, y: CGFloat(side) * 0.5)
        ctx.drawRadialGradient(
            gradient,
            startCenter: center, startRadius: 0,
            endCenter: center, endRadius: CGFloat(side) * 0.5,
            options: [.drawsAfterEndLocation]
        )
        let image = ctx.makeImage()
        if let image { sprites[key] = image }
        return image
    }

    static func spotlight() -> CGImage? {
        registerMemoryObserver()
        if let spotlightMask { return spotlightMask }
        let image = glowSprite(
            key: "lattice-spotlight-mask",
            rgb: (1, 1, 1),
            stops: [(0.00, 1.00), (0.36, 0.84), (0.68, 0.34), (1.00, 0.00)]
        )
        spotlightMask = image
        return image
    }

    /// Pre-bakes staggered optical micro-starlet dome (`✦ / ◆ / ·`) per module theme & color scheme.
    static func microLattice(theme: CadenceThemeID, dark: Bool) -> CGImage? {
        registerMemoryObserver()
        let key = "\(theme.rawValue)-\(dark ? "dark" : "light")"
        if let cached = lattices[key] { return cached }

        let width: CGFloat = 800
        let height: CGFloat = 640
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.translateBy(x: 0, y: height)
        ctx.scaleBy(x: 1, y: -1)

        let rgbs = CadenceModuleTheme(id: theme).lobeRGBs(dark: dark)
        let stops: [(Double, Double, Double)] = rgbs.map { (Double($0.0), Double($0.1), Double($0.2)) }

        let cell: CGFloat = 26
        let rowStep = cell * 0.866
        let cx = width * 0.50
        let cy = height * 1.03
        let rx = width * 0.60
        let ry = height * 0.90

        var row = 0
        var y = height + rowStep * 0.5
        while y > max(0, cy - ry) {
            let dy = (y - cy) / ry
            var x = -cell + (row % 2 == 0 ? 0 : cell * 0.5)
            while x < width + cell {
                let dx = (x - cx) / rx
                let d = (dx * dx + dy * dy).squareRoot()
                if d < 0.98 {
                    let k = pow(Double(1.0 - d), 1.32)
                    let u = min(1.0, max(0.0, Double(x / width)))
                    let scaled = u * Double(stops.count - 1)
                    let idx = min(stops.count - 2, Int(scaled))
                    let frac = scaled - Double(idx)
                    let c0 = stops[idx]
                    let c1 = stops[idx + 1]
                    let red = c0.0 + (c1.0 - c0.0) * frac
                    let green = c0.1 + (c1.1 - c0.1) * frac
                    let blue = c0.2 + (c1.2 - c0.2) * frac
                    let peakAlpha = dark ? 0.84 : (theme == .exams ? 0.74 : 0.58)
                    let alpha = min(0.92, pow(k, 0.88) * peakAlpha)

                    if alpha > 0.04 {
                        ctx.setFillColor(red: red, green: green, blue: blue, alpha: alpha)
                        if k > 0.52 {
                            let r = cell * 0.36 * min(1.0, CGFloat(k) * 1.12)
                            drawStarlet(in: ctx, center: CGPoint(x: x, y: y), radius: r)
                        } else if k > 0.26 {
                            let r = cell * 0.24 * CGFloat(k)
                            drawDiamond(in: ctx, center: CGPoint(x: x, y: y), radius: r)
                        } else {
                            let r = max(1.1, cell * 0.16 * CGFloat(k))
                            ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                        }
                    }
                }
                x += cell
            }
            y -= rowStep
            row += 1
        }

        let image = ctx.makeImage()
        if let image { lattices[key] = image }
        return image
    }

    private static func drawStarlet(in ctx: CGContext, center c: CGPoint, radius r: CGFloat) {
        ctx.beginPath()
        ctx.move(to: CGPoint(x: c.x, y: c.y - r))
        ctx.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: c)
        ctx.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: c)
        ctx.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: c)
        ctx.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: c)
        ctx.closePath()
        ctx.fillPath()
    }

    private static func drawDiamond(in ctx: CGContext, center c: CGPoint, radius r: CGFloat) {
        ctx.beginPath()
        ctx.move(to: CGPoint(x: c.x, y: c.y - r))
        ctx.addLine(to: CGPoint(x: c.x + r, y: c.y))
        ctx.addLine(to: CGPoint(x: c.x, y: c.y + r))
        ctx.addLine(to: CGPoint(x: c.x - r, y: c.y))
        ctx.closePath()
        ctx.fillPath()
    }
}

/// Multi-layered GPU optical light stage backed exclusively by Core Animation (`CALayer` + `CAKeyframeAnimation`).
/// Zero `TimelineView` ticks, zero dynamic Gaussian `.blur()`, zero SwiftUI layout invalidation per frame.
private final class AmbientOpticalView: UIView {
    private let atmosphereGradientLayer = CAGradientLayer()
    private let liftContainer = CALayer()
    private let orbitContainer = CALayer()
    private let sapphireLayer = CALayer()
    private let violetLayer = CALayer()
    private let skyCoreLayer = CALayer()
    private let crestLayer = CALayer()
    private let latticeLayer = CALayer()
    private let latticeMaskLayer = CALayer()

    private var currentTheme: CadenceThemeID = .sentence
    private var currentKineticStep: Int? = nil
    private var currentDark = false
    private var currentActive = false
    private var currentBusy = false
    private var currentAnimating = true
    private var lastBoundsSize = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        isUserInteractionEnabled = false
        layer.masksToBounds = true

        atmosphereGradientLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        atmosphereGradientLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        atmosphereGradientLayer.locations = CadencePalette.atmosphericLocations
        layer.addSublayer(atmosphereGradientLayer)

        liftContainer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        orbitContainer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        orbitContainer.beginTime = CACurrentMediaTime()
        orbitContainer.fillMode = .both
        liftContainer.addSublayer(orbitContainer)
        layer.addSublayer(liftContainer)

        for plume in [sapphireLayer, violetLayer, crestLayer, skyCoreLayer] {
            plume.contentsGravity = .resize
            plume.magnificationFilter = .linear
            orbitContainer.addSublayer(plume)
        }

        latticeLayer.contentsGravity = .resizeAspectFill
        latticeLayer.masksToBounds = true
        latticeMaskLayer.contentsGravity = .resize
        latticeMaskLayer.beginTime = CACurrentMediaTime()
        latticeMaskLayer.fillMode = .both
        latticeLayer.mask = latticeMaskLayer
        layer.addSublayer(latticeLayer)

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: AmbientOpticalView, _) in
            let dark = self.traitCollection.userInterfaceStyle == .dark
            self.currentDark = dark
            self.applyPalette(theme: self.currentTheme, kineticStep: self.currentKineticStep, dark: dark, animated: false)
        }
    }

    required init?(coder: NSCoder) { nil }

    func configure(
        theme: CadenceThemeID,
        kineticStep: Int?,
        dark: Bool,
        active: Bool,
        busy: Bool,
        animating: Bool
    ) {
        let themeChanged = currentTheme != theme
        let stepChanged = currentKineticStep != kineticStep
        let appearanceChanged = currentDark != dark || layer.backgroundColor == nil || sapphireLayer.contents == nil
        let stateChanged = currentActive != active || currentBusy != busy || stepChanged
        let motionChanged = currentAnimating != animating

        currentTheme = theme
        currentKineticStep = kineticStep
        currentDark = dark
        currentActive = active
        currentBusy = busy
        currentAnimating = animating

        let canAnimate = window != nil && lastBoundsSize != .zero && animating
        if themeChanged || appearanceChanged {
            applyPalette(theme: theme, kineticStep: kineticStep, dark: dark, animated: canAnimate && themeChanged && !appearanceChanged)
        } else if stepChanged {
            updateBackgroundCanvas(theme: theme, kineticStep: kineticStep, dark: dark, animated: canAnimate)
        }
        if stateChanged || motionChanged || appearanceChanged || themeChanged {
            applyOpticalState(animated: canAnimate)
        }
        if stateChanged || motionChanged {
            synchronizeMotion()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = bounds.size
        guard size.width > 0, size.height > 0, size != lastBoundsSize else { return }
        lastBoundsSize = size

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        atmosphereGradientLayer.frame = bounds
        liftContainer.bounds = bounds
        liftContainer.position = center
        orbitContainer.bounds = bounds
        orbitContainer.position = center

        sapphireLayer.bounds = CGRect(x: 0, y: 0, width: size.width * 1.36, height: size.height * 0.78)
        sapphireLayer.position = CGPoint(x: size.width * 0.34, y: size.height * 0.90)

        violetLayer.bounds = CGRect(x: 0, y: 0, width: size.width * 1.12, height: size.height * 0.62)
        violetLayer.position = CGPoint(x: size.width * 0.70, y: size.height * 0.78)

        crestLayer.bounds = CGRect(x: 0, y: 0, width: size.width * 1.06, height: size.height * 0.44)
        crestLayer.position = CGPoint(x: size.width * 0.44, y: size.height * 0.16)

        skyCoreLayer.bounds = CGRect(x: 0, y: 0, width: size.width * 0.96, height: size.height * 0.42)
        skyCoreLayer.position = CGPoint(x: size.width * 0.36, y: size.height * 0.96)

        let domeHeight = min(size.height * 0.44, 340)
        latticeLayer.frame = CGRect(x: 0, y: size.height - domeHeight, width: size.width, height: domeHeight)
        latticeMaskLayer.bounds = CGRect(x: 0, y: 0, width: size.width * 1.24, height: domeHeight * 1.35)
        latticeMaskLayer.position = CGPoint(x: size.width * 0.34, y: domeHeight * 0.62)

        CATransaction.commit()

        attachOrbitalPaths(for: size)
        applyOpticalState(animated: false)
        synchronizeMotion()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        synchronizeMotion()
    }

    private func updateBackgroundCanvas(theme: CadenceThemeID, kineticStep: Int?, dark: Bool, animated: Bool) {
        let targetCG = CadenceModuleTheme(id: theme).canvasUIColor(dark: dark, kineticStep: kineticStep).cgColor
        let targetStops = CadencePalette.atmosphericCGColors(dark: dark)
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        if animated { CATransaction.setAnimationDuration(0.54) }
        layer.backgroundColor = targetCG
        atmosphereGradientLayer.colors = targetStops
        atmosphereGradientLayer.opacity = kineticStep == nil ? 1.0 : 0.88
        CATransaction.commit()
    }

    private func applyPalette(theme: CadenceThemeID, kineticStep: Int?, dark: Bool, animated: Bool) {
        let effectiveDark = dark
        let moduleTheme = CadenceModuleTheme(id: theme)
        let rgbs = moduleTheme.lobeRGBs(dark: effectiveDark)
        let prefix = "ambient-\(theme.rawValue)-\(effectiveDark ? "dark" : "light")"

        updateBackgroundCanvas(theme: theme, kineticStep: kineticStep, dark: effectiveDark, animated: animated)

        let isPaperStone = theme == .exams && !effectiveDark
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sapphireLayer.contents = OpticalTextureCache.glowSprite(
            key: "\(prefix)-0",
            rgb: rgbs[0],
            stops: effectiveDark
                ? [(0.00, 0.68), (0.34, 0.38), (0.68, 0.13), (1.00, 0.00)]
                : isPaperStone
                    ? [(0.00, 0.56), (0.36, 0.31), (0.72, 0.10), (1.00, 0.00)]
                    : [(0.00, 0.38), (0.36, 0.20), (0.70, 0.06), (1.00, 0.00)]
        )
        violetLayer.contents = OpticalTextureCache.glowSprite(
            key: "\(prefix)-1",
            rgb: rgbs[1],
            stops: effectiveDark
                ? [(0.00, 0.56), (0.36, 0.28), (0.72, 0.08), (1.00, 0.00)]
                : isPaperStone
                    ? [(0.00, 0.48), (0.38, 0.25), (0.74, 0.08), (1.00, 0.00)]
                    : [(0.00, 0.32), (0.38, 0.15), (0.74, 0.04), (1.00, 0.00)]
        )
        skyCoreLayer.contents = OpticalTextureCache.glowSprite(
            key: "\(prefix)-2",
            rgb: rgbs[2],
            stops: effectiveDark
                ? [(0.00, 0.58), (0.34, 0.28), (0.72, 0.06), (1.00, 0.00)]
                : isPaperStone
                    ? [(0.00, 0.48), (0.38, 0.24), (0.76, 0.07), (1.00, 0.00)]
                    : [(0.00, 0.30), (0.38, 0.14), (0.76, 0.03), (1.00, 0.00)]
        )
        crestLayer.contents = OpticalTextureCache.glowSprite(
            key: "\(prefix)-3",
            rgb: rgbs[3],
            stops: effectiveDark
                ? [(0.00, 0.34), (0.44, 0.13), (1.00, 0.00)]
                : isPaperStone
                    ? [(0.00, 0.38), (0.46, 0.16), (1.00, 0.00)]
                    : [(0.00, 0.24), (0.46, 0.09), (1.00, 0.00)]
        )
        latticeLayer.contents = OpticalTextureCache.microLattice(theme: theme, dark: effectiveDark)
        latticeMaskLayer.contents = OpticalTextureCache.spotlight()
        CATransaction.commit()
    }

    private func attachOrbitalPaths(for size: CGSize) {
        let w = size.width
        let h = size.height
        let domeH = latticeLayer.bounds.height

        sapphireLayer.add(
            orbitAnimation(path: figureEightPath(width: w, height: h, fromX: 0.18, toX: 0.82, yCenter: 0.89, yAmp: 0.065), duration: 12.5),
            forKey: "orbit"
        )
        sapphireLayer.add(breatheAnimation(values: [0.94, 1.07, 0.94], duration: 11.5), forKey: "breathe")
        violetLayer.add(
            orbitAnimation(path: figureEightPath(width: w, height: h, fromX: 0.82, toX: 0.18, yCenter: 0.79, yAmp: 0.085, phase: 0.8), duration: 16.5),
            forKey: "orbit"
        )
        violetLayer.add(breatheAnimation(values: [1.05, 0.93, 1.05], duration: 15.0), forKey: "breathe")
        skyCoreLayer.add(
            orbitAnimation(path: figureEightPath(width: w, height: h, fromX: 0.22, toX: 0.78, yCenter: 0.95, yAmp: 0.035), duration: 12.5),
            forKey: "orbit"
        )
        crestLayer.add(
            orbitAnimation(path: figureEightPath(width: w, height: h, fromX: 0.20, toX: 0.80, yCenter: 0.16, yAmp: 0.055, phase: 1.9), duration: 19.0),
            forKey: "orbit"
        )
        latticeMaskLayer.add(
            orbitAnimation(path: figureEightPath(width: w, height: domeH, fromX: 0.18, toX: 0.82, yCenter: 0.60, yAmp: 0.14), duration: 12.5),
            forKey: "orbit"
        )
    }

    private func orbitAnimation(path: CGPath, duration: CFTimeInterval) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: "position")
        animation.path = path
        animation.duration = duration
        animation.calculationMode = .paced
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        return animation
    }

    private func breatheAnimation(values: [CGFloat], duration: CFTimeInterval) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: "transform.scale")
        animation.values = values
        animation.duration = duration
        animation.calculationMode = .cubic
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        return animation
    }

    private func figureEightPath(
        width: CGFloat,
        height: CGFloat,
        fromX: CGFloat,
        toX: CGFloat,
        yCenter: CGFloat,
        yAmp: CGFloat,
        phase: Double = 0
    ) -> CGPath {
        let path = CGMutablePath()
        let mid = (fromX + toX) * 0.5
        let ampX = (toX - fromX) * 0.5
        let steps = 40
        for step in 0..<steps {
            let theta = (Double(step) / Double(steps)) * (.pi * 2.0) + phase
            let x = width * (mid + ampX * CGFloat(sin(theta)))
            let y = height * (yCenter + yAmp * CGFloat(sin(theta * 2.0)))
            let pt = CGPoint(x: x, y: y)
            if step == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
    }

    private func applyOpticalState(animated: Bool) {
        let h = lastBoundsSize.height
        let inKinetic = currentKineticStep != nil
        let liftY: CGFloat = h * (currentBusy ? -0.17 : currentActive ? -0.10 : inKinetic ? -0.05 : -0.04)
        let targetTransform = CATransform3DMakeTranslation(0, liftY, 0)
        let stageAlpha: Float = currentBusy ? 0.62 : currentActive ? 0.48 : inKinetic ? 0.56 : 0.28
        let crestAlpha: Float = currentBusy ? 0.66 : currentActive ? 0.52 : inKinetic ? 0.42 : 0.26
        let latticeAlpha: Float = currentDark
            ? (currentBusy ? 0.56 : currentActive ? 0.44 : inKinetic ? 0.34 : 0.16)
            : (currentBusy ? 0.48 : currentActive ? 0.38 : inKinetic ? 0.28 : 0.14)

        if animated {
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.68)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
            liftContainer.transform = targetTransform
            liftContainer.opacity = stageAlpha
            crestLayer.opacity = crestAlpha
            latticeLayer.opacity = latticeAlpha
            CATransaction.commit()
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            liftContainer.transform = targetTransform
            liftContainer.opacity = stageAlpha
            crestLayer.opacity = crestAlpha
            latticeLayer.opacity = latticeAlpha
            CATransaction.commit()
        }
    }

    private func synchronizeMotion() {
        let running = window != nil && currentAnimating && lastBoundsSize != .zero
        let targetSpeed: Float = running ? (currentBusy ? 1.15 : currentActive ? 0.85 : currentKineticStep != nil ? 0.72 : 0.45) : 0.0
        setLayerSpeed(orbitContainer, to: targetSpeed)
        setLayerSpeed(latticeMaskLayer, to: targetSpeed)
    }

    /// Preserves local animation phase across speed changes or pause/resume with zero visual jump.
    private func setLayerSpeed(_ target: CALayer, to newSpeed: Float) {
        guard target.speed != newSpeed else { return }
        let now = CACurrentMediaTime()
        let localNow = target.convertTime(now, from: nil)
        let parentNow = target.superlayer?.convertTime(now, from: nil) ?? now
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        target.beginTime = parentNow
        target.timeOffset = localNow
        target.speed = newSpeed
        CATransaction.commit()
    }
}

private struct AmbientOpticalRepresentable: UIViewRepresentable {
    let theme: CadenceThemeID
    let kineticStep: Int?
    let dark: Bool
    let active: Bool
    let busy: Bool
    let animating: Bool

    func makeUIView(context: Context) -> AmbientOpticalView { AmbientOpticalView() }

    func updateUIView(_ view: AmbientOpticalView, context: Context) {
        view.configure(
            theme: theme,
            kineticStep: kineticStep,
            dark: dark,
            active: active,
            busy: busy,
            animating: animating
        )
    }
}

struct CadenceAmbientBackground: View {
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    var active = false
    var busy = false
    var visible = true
    var kineticStep: Int? = nil

    var body: some View {
        Group {
            if !visible || reduceTransparency || (kineticStep == nil && !busy && !active) {
                CadenceStudioPalette.canvas
            } else {
                AmbientOpticalRepresentable(
                    theme: theme.id,
                    kineticStep: kineticStep,
                    dark: colorScheme == .dark,
                    active: active,
                    busy: busy,
                    animating: !reduceMotion && !lowPower && scenePhase == .active
                )
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
            .receive(on: RunLoop.main)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// True Gemini-style diffuse optical halo backed by Core Animation (`CALayer` + `CAKeyframeAnimation`)
/// and an analytical SDF rounded-rect alpha mask. Zero dynamic `.blur()`, zero dashed border line.
private final class GeminiFieldHaloView: UIView {
    private let haloStage = CALayer()
    private let haloMaskLayer = CALayer()
    private let baseAura = CAGradientLayer()
    private let orbitContainer = CALayer()
    private let sapphireLobe = CALayer()
    private let violetLobe = CALayer()
    private let roseLobe = CALayer()
    private let amberLobe = CALayer()

    private var currentTheme: CadenceThemeID = .sentence
    private var currentDark = false
    private var currentActive = false
    private var currentBusy = false
    private var currentResting = false
    private var currentIntensity: CGFloat = 1.0
    private var currentAnimating = true
    private var cornerRadius: CGFloat = 13
    private var spread: CGFloat = 15
    private var lastBoundsSize = CGSize.zero
    private var lastMaskGeometry: (CGSize, CGFloat, CGFloat)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        isUserInteractionEnabled = false
        layer.masksToBounds = false

        haloStage.masksToBounds = false
        haloStage.mask = haloMaskLayer
        haloMaskLayer.contentsGravity = .resize
        haloMaskLayer.magnificationFilter = .linear
        haloMaskLayer.minificationFilter = .linear

        baseAura.startPoint = CGPoint(x: 0.0, y: 0.16)
        baseAura.endPoint = CGPoint(x: 1.0, y: 0.84)
        haloStage.addSublayer(baseAura)

        orbitContainer.beginTime = CACurrentMediaTime()
        orbitContainer.fillMode = .both
        haloStage.addSublayer(orbitContainer)

        for lobe in [sapphireLobe, violetLobe, roseLobe, amberLobe] {
            lobe.contentsGravity = .resize
            lobe.magnificationFilter = .linear
            orbitContainer.addSublayer(lobe)
        }

        layer.addSublayer(haloStage)

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: GeminiFieldHaloView, _) in
            let dark = self.traitCollection.userInterfaceStyle == .dark
            self.currentDark = dark
            self.applyPalette(theme: self.currentTheme, dark: dark)
        }
    }

    required init?(coder: NSCoder) { nil }

    func configure(
        theme: CadenceThemeID,
        dark: Bool,
        active: Bool,
        busy: Bool,
        resting: Bool,
        intensity: CGFloat,
        animating: Bool,
        cornerRadius: CGFloat,
        spread: CGFloat
    ) {
        let themeChanged = currentTheme != theme
        let appearanceChanged = currentDark != dark || sapphireLobe.contents == nil || themeChanged
        let geometryChanged = self.cornerRadius != cornerRadius || self.spread != spread
        let stateChanged = currentActive != active || currentBusy != busy || currentResting != resting || abs(currentIntensity - intensity) > 0.01
        let motionChanged = currentAnimating != animating

        currentTheme = theme
        currentDark = dark
        currentActive = active
        currentBusy = busy
        currentResting = resting
        currentIntensity = intensity
        currentAnimating = animating
        self.cornerRadius = cornerRadius
        self.spread = spread

        if appearanceChanged {
            applyPalette(theme: theme, dark: dark)
        }
        if geometryChanged, lastBoundsSize != .zero {
            updateHaloMask(for: lastBoundsSize)
        }
        if stateChanged || appearanceChanged {
            applyOpticalState(animated: window != nil && lastBoundsSize != .zero)
        }
        if stateChanged || motionChanged {
            synchronizeMotion()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = bounds.size
        guard size.width > 4, size.height > 4 else { return }
        let sizeChanged = size != lastBoundsSize
        lastBoundsSize = size

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        haloStage.frame = bounds
        haloMaskLayer.frame = bounds
        baseAura.frame = bounds
        orbitContainer.frame = bounds

        if sizeChanged {
            sapphireLobe.bounds = CGRect(x: 0, y: 0, width: max(size.width * 0.72, 136), height: max(size.height * 2.25, 130))
            sapphireLobe.position = CGPoint(x: size.width * 0.20, y: size.height * 0.44)

            violetLobe.bounds = CGRect(x: 0, y: 0, width: max(size.width * 0.68, 128), height: max(size.height * 2.15, 124))
            violetLobe.position = CGPoint(x: size.width * 0.50, y: size.height * 0.34)

            roseLobe.bounds = CGRect(x: 0, y: 0, width: max(size.width * 0.66, 124), height: max(size.height * 2.10, 120))
            roseLobe.position = CGPoint(x: size.width * 0.80, y: size.height * 0.56)

            amberLobe.bounds = CGRect(x: 0, y: 0, width: max(size.width * 0.52, 104), height: max(size.height * 1.90, 108))
            amberLobe.position = CGPoint(x: size.width * 0.64, y: size.height * 0.72)
        }
        CATransaction.commit()

        updateHaloMask(for: size)
        if sizeChanged {
            attachOrbitalPaths(for: size)
            applyOpticalState(animated: false)
            synchronizeMotion()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        synchronizeMotion()
    }

    private func updateHaloMask(for size: CGSize) {
        if let last = lastMaskGeometry,
           abs(last.0.width - size.width) < 1,
           abs(last.0.height - size.height) < 1,
           last.1 == cornerRadius,
           last.2 == spread {
            return
        }
        lastMaskGeometry = (size, cornerRadius, spread)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        haloMaskLayer.contents = OpticalTextureCache.haloMask(
            size: size,
            cornerRadius: cornerRadius,
            spread: spread
        )
        CATransaction.commit()
    }

    private func applyPalette(theme: CadenceThemeID, dark: Bool) {
        let effectiveDark = dark
        let moduleTheme = CadenceModuleTheme(id: theme)
        let rgbs = moduleTheme.lobeRGBs(dark: effectiveDark)
        let isPaperStone = theme == .exams && !effectiveDark
        let prefix = "halo-\(theme.rawValue)-\(effectiveDark ? "dark" : "light")"

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        baseAura.colors = moduleTheme.spectrumColors.map { UIColor($0).cgColor }
        baseAura.opacity = effectiveDark ? 0.46 : (isPaperStone ? 0.58 : 0.36)

        let lobes = [sapphireLobe, violetLobe, roseLobe, amberLobe]
        for index in 0..<4 {
            lobes[index].contents = OpticalTextureCache.glowSprite(
                key: "\(prefix)-\(index)",
                rgb: rgbs[index],
                stops: effectiveDark
                    ? [(0.00, 0.92), (0.34, 0.60), (0.70, 0.18), (1.00, 0.00)]
                    : isPaperStone
                        ? [(0.00, 0.94), (0.38, 0.64), (0.74, 0.24), (1.00, 0.00)]
                        : [(0.00, 0.80), (0.36, 0.48), (0.72, 0.14), (1.00, 0.00)]
            )
        }
        CATransaction.commit()
    }

    private func attachOrbitalPaths(for size: CGSize) {
        let w = size.width
        let h = size.height
        sapphireLobe.add(
            orbitAnimation(path: figureEightPath(width: w, height: h, fromX: 0.12, toX: 0.88, yCenter: 0.44, yAmp: 0.34), duration: 8.2),
            forKey: "orbit"
        )
        sapphireLobe.add(breatheAnimation(values: [0.92, 1.12, 0.92], duration: 7.4), forKey: "breathe")

        violetLobe.add(
            orbitAnimation(path: figureEightPath(width: w, height: h, fromX: 0.86, toX: 0.14, yCenter: 0.52, yAmp: 0.36, phase: 1.5), duration: 10.4),
            forKey: "orbit"
        )
        violetLobe.add(breatheAnimation(values: [1.08, 0.90, 1.08], duration: 9.2), forKey: "breathe")

        roseLobe.add(
            orbitAnimation(path: figureEightPath(width: w, height: h, fromX: 0.16, toX: 0.86, yCenter: 0.58, yAmp: 0.34, phase: 3.1), duration: 9.0),
            forKey: "orbit"
        )
        roseLobe.add(breatheAnimation(values: [0.94, 1.10, 0.94], duration: 8.1), forKey: "breathe")

        amberLobe.add(
            orbitAnimation(path: figureEightPath(width: w, height: h, fromX: 0.84, toX: 0.16, yCenter: 0.38, yAmp: 0.38, phase: 4.7), duration: 7.4),
            forKey: "orbit"
        )
    }

    private func orbitAnimation(path: CGPath, duration: CFTimeInterval) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: "position")
        animation.path = path
        animation.duration = duration
        animation.calculationMode = .paced
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        return animation
    }

    private func breatheAnimation(values: [CGFloat], duration: CFTimeInterval) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: "transform.scale")
        animation.values = values
        animation.duration = duration
        animation.calculationMode = .cubic
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        return animation
    }

    private func figureEightPath(
        width: CGFloat,
        height: CGFloat,
        fromX: CGFloat,
        toX: CGFloat,
        yCenter: CGFloat,
        yAmp: CGFloat,
        phase: Double = 0
    ) -> CGPath {
        let path = CGMutablePath()
        let mid = (fromX + toX) * 0.5
        let ampX = (toX - fromX) * 0.5
        let steps = 36
        for step in 0..<steps {
            let theta = (Double(step) / Double(steps)) * (.pi * 2.0) + phase
            let x = width * (mid + ampX * CGFloat(sin(theta)))
            let y = height * (yCenter + yAmp * CGFloat(sin(theta * 2.0)))
            let pt = CGPoint(x: x, y: y)
            if step == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
    }

    private func applyOpticalState(animated: Bool) {
        let lit = currentBusy || currentActive || currentResting
        let effectiveDark = currentDark
        let isPaperStone = currentTheme == .exams && !effectiveDark
        let baseOpacity: Float = {
            guard lit else { return 0 }
            if currentBusy { return effectiveDark ? 0.72 : (isPaperStone ? 0.76 : 0.62) }
            if currentActive { return effectiveDark ? 0.64 : (isPaperStone ? 0.68 : 0.56) }
            return effectiveDark ? 0.26 : (isPaperStone ? 0.32 : 0.20)
        }()
        let targetOpacity = min(1.0, max(0.0, baseOpacity * Float(currentIntensity)))
        if animated {
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.45)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
            haloStage.opacity = targetOpacity
            CATransaction.commit()
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            haloStage.opacity = targetOpacity
            CATransaction.commit()
        }
    }

    private func synchronizeMotion() {
        let lit = currentBusy || currentActive || currentResting
        let running = window != nil && lit && currentAnimating && lastBoundsSize != .zero
        let targetSpeed: Float = running ? (currentBusy ? 1.42 : currentActive ? 1.12 : 0.62) : 0.0
        setLayerSpeed(orbitContainer, to: targetSpeed)
    }

    private func setLayerSpeed(_ target: CALayer, to newSpeed: Float) {
        guard target.speed != newSpeed else { return }
        let now = CACurrentMediaTime()
        let localNow = target.convertTime(now, from: nil)
        let parentNow = target.superlayer?.convertTime(now, from: nil) ?? now
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        target.beginTime = parentNow
        target.timeOffset = localNow
        target.speed = newSpeed
        CATransaction.commit()
    }
}

private struct FieldHalo: UIViewRepresentable {
    let theme: CadenceThemeID
    let dark: Bool
    let active: Bool
    let busy: Bool
    let resting: Bool
    let intensity: CGFloat
    let animating: Bool
    let cornerRadius: CGFloat
    let spread: CGFloat

    func makeUIView(context: Context) -> GeminiFieldHaloView { GeminiFieldHaloView() }

    func updateUIView(_ view: GeminiFieldHaloView, context: Context) {
        view.configure(
            theme: theme,
            dark: dark,
            active: active,
            busy: busy,
            resting: resting,
            intensity: intensity,
            animating: animating,
            cornerRadius: cornerRadius,
            spread: spread
        )
    }
}

struct CadenceFieldHalo: View {
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    var active = false
    var busy = false
    var visible = true
    var restingGlow = false
    var intensity: CGFloat = 1.0
    var cornerRadius: CGFloat = 18
    var spread: CGFloat = 14

    var body: some View {
        let show = visible && !reduceTransparency && (restingGlow || active || busy) && intensity > 0.01
        Group {
            if show {
                FieldHalo(
                    theme: theme.id,
                    dark: colorScheme == .dark,
                    active: active,
                    busy: busy,
                    resting: restingGlow,
                    intensity: intensity,
                    animating: !reduceMotion && !lowPower && scenePhase == .active,
                    cornerRadius: cornerRadius,
                    spread: spread
                )
                .padding(-spread)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
            .receive(on: RunLoop.main)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    func cadenceHalo(
        active: Bool = false,
        busy: Bool = false,
        visible: Bool = true,
        restingGlow: Bool = false,
        intensity: CGFloat = 1.0,
        cornerRadius: CGFloat = 18,
        spread: CGFloat = 14
    ) -> some View {
        background {
            CadenceFieldHalo(
                active: active,
                busy: busy,
                visible: visible,
                restingGlow: restingGlow,
                intensity: intensity,
                cornerRadius: cornerRadius,
                spread: spread
            )
        }
    }
}

struct CadenceLuminousBorder: View {
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    var active = false
    var busy = false
    var visible = true
    var restingGlow = false
    var intensity: CGFloat = 1.0
    var cornerRadius: CGFloat = 20

    var body: some View {
        let lit = visible && (restingGlow || active || busy) && intensity > 0.01
        let base = Color.cadenceLine
        let isPaperStone = theme.id == .exams && colorScheme != .dark
        let rawStrength = busy
            ? (isPaperStone ? 0.76 : 0.64)
            : active
                ? (isPaperStone ? 0.68 : 0.56)
                : isPaperStone ? 0.46 : (colorScheme == .dark ? 0.36 : 0.28)
        let strength = min(0.95, rawStrength * Double(intensity))
        let colors = theme.spectrumColors
        let edge = LinearGradient(stops: [
            .init(color: colors[0].opacity(strength), location: 0.00),
            .init(color: colors[1].opacity(strength), location: 0.34),
            .init(color: colors[2].opacity(strength), location: 0.68),
            .init(color: colors[3].opacity(strength * 0.90), location: 1.00),
        ], startPoint: .topLeading, endPoint: .bottomTrailing)

        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(lit ? AnyShapeStyle(edge) : AnyShapeStyle(base), lineWidth: lit && (active || busy) ? 1.15 : 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - Synchronized Same-Palette Liquid Silk Shimmer & Action Morphing

private final class ShimmerBarView: UIView {
    enum Mode {
        case capsuleWave
        case cardVeil
        case line(accent: Bool)

        fileprivate var key: Int {
            switch self {
            case .capsuleWave: 0
            case .cardVeil: 1
            case .line(false): 2
            case .line(true): 3
            }
        }
    }

    private let gradient = CAGradientLayer()
    private var currentTheme: CadenceThemeID = .sentence
    private var currentModeKey = -1
    private var isDark = false
    private var isAnimating = true
    private var lastWidth: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        isUserInteractionEnabled = false
        gradient.startPoint = CGPoint(x: 0.0, y: 0.28)
        gradient.endPoint = CGPoint(x: 1.0, y: 0.72)
        gradient.locations = [0.00, 0.28, 0.50, 0.72, 1.00]
        layer.addSublayer(gradient)
    }

    required init?(coder: NSCoder) { nil }

    func configure(theme: CadenceThemeID, dark: Bool, mode: Mode, animating: Bool) {
        if currentTheme != theme || isDark != dark || currentModeKey != mode.key || gradient.colors == nil {
            currentTheme = theme
            isDark = dark
            currentModeKey = mode.key
            let c = CadenceModuleTheme(id: theme).spectrumColors.map { UIColor($0) }
            switch mode {
            case .capsuleWave:
                let peak: CGFloat = dark ? 0.34 : 0.24
                let soft: CGFloat = dark ? 0.14 : 0.10
                gradient.colors = [
                    UIColor.clear.cgColor,
                    c[0].withAlphaComponent(soft).cgColor,
                    c[1].withAlphaComponent(peak).cgColor,
                    c[2].withAlphaComponent(soft).cgColor,
                    UIColor.clear.cgColor,
                ]
            case .cardVeil:
                let peak: CGFloat = dark ? 0.15 : 0.11
                let soft: CGFloat = dark ? 0.05 : 0.04
                gradient.colors = [
                    UIColor.clear.cgColor,
                    c[0].withAlphaComponent(soft).cgColor,
                    c[1].withAlphaComponent(peak).cgColor,
                    c[2].withAlphaComponent(soft).cgColor,
                    UIColor.clear.cgColor,
                ]
            case let .line(accent):
                if accent {
                    gradient.colors = [
                        c[0].withAlphaComponent(0.18).cgColor,
                        c[0].withAlphaComponent(0.76).cgColor,
                        c[1].withAlphaComponent(0.88).cgColor,
                        c[2].withAlphaComponent(0.76).cgColor,
                        c[0].withAlphaComponent(0.18).cgColor,
                    ]
                } else {
                    let peak: CGFloat = dark ? 0.22 : 0.16
                    let soft: CGFloat = dark ? 0.08 : 0.06
                    gradient.colors = [
                        UIColor.clear.cgColor,
                        c[0].withAlphaComponent(soft).cgColor,
                        c[1].withAlphaComponent(peak).cgColor,
                        c[2].withAlphaComponent(soft).cgColor,
                        UIColor.clear.cgColor,
                    ]
                }
            }
        }
        if isAnimating != animating {
            isAnimating = animating
            synchronize()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }
        let widthChanged = lastWidth != bounds.width
        lastWidth = bounds.width
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = CGRect(x: -bounds.width * 1.25, y: 0, width: bounds.width * 2.5, height: bounds.height)
        CATransaction.commit()
        if widthChanged { synchronize() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        synchronize()
    }

    private func synchronize() {
        gradient.removeAnimation(forKey: "sweep")
        guard window != nil, isAnimating, lastWidth > 0 else {
            gradient.transform = CATransform3DIdentity
            return
        }
        let sweep = CABasicAnimation(keyPath: "transform.translation.x")
        sweep.fromValue = 0
        sweep.toValue = lastWidth * 2.5
        sweep.duration = 1.72
        // Lock every shimmer view on screen to the exact same global media-time phase.
        sweep.beginTime = 1.0
        sweep.repeatCount = .infinity
        sweep.isRemovedOnCompletion = false
        sweep.timingFunction = CAMediaTimingFunction(controlPoints: 0.36, 0.0, 0.24, 1.0)
        gradient.add(sweep, forKey: "sweep")
    }
}

private struct ShimmerBar: UIViewRepresentable {
    let theme: CadenceThemeID
    let dark: Bool
    let mode: ShimmerBarView.Mode
    let animating: Bool

    func makeUIView(context: Context) -> ShimmerBarView { ShimmerBarView() }

    func updateUIView(_ view: ShimmerBarView, context: Context) {
        view.configure(theme: theme, dark: dark, mode: mode, animating: animating)
    }
}

/// Keeps a constant 50pt silhouette so tapping "Submit" morphs directly in place into a live
/// progress capsule with short stage text, liquid same-palette silk wave, soft diffuse halo, and cancel pill.
struct CadenceActionMorphBar: View {
    @Environment(Store.self) private var store
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    let title: String
    var icon = "sparkles"
    var luminous = true
    var busy = false
    var disabled = false
    var busyStages: [String] = []
    let action: () -> Void
    var cancel: (() -> Void)?

    @State private var stageIndex = 0

    var body: some View {
        ZStack {
            if busy {
                busyCapsule
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .opacity.combined(with: .scale(scale: 0.97)),
                                removal: .opacity.combined(with: .scale(scale: 0.98))
                            )
                    )
            } else {
                StudyAction(title: title, icon: icon, luminous: luminous, action: action)
                    .disabled(disabled)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .opacity.combined(with: .scale(scale: 0.98)),
                                removal: .opacity.combined(with: .scale(scale: 0.96))
                            )
                    )
            }
        }
        .frame(minHeight: 50)
        .animation(reduceMotion ? nil : CadenceMotion.morph, value: busy)
        .task(id: busy) {
            stageIndex = 0
            guard busy, busyStages.count > 1 else { return }
            while !Task.isCancelled && stageIndex < busyStages.count - 1 {
                try? await Task.sleep(for: .milliseconds(1800))
                guard !Task.isCancelled else { return }
                if reduceMotion {
                    stageIndex += 1
                } else {
                    withAnimation(.easeInOut(duration: 0.24)) {
                        stageIndex += 1
                    }
                }
            }
        }
    }

    private var currentStage: String {
        guard !busyStages.isEmpty else { return title }
        return busyStages[min(stageIndex, busyStages.count - 1)]
    }

    private var busyCapsule: some View {
        HStack(spacing: 10) {
            GeminiSparkleIcon(size: 16, animating: true)
            Text(currentStage)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .contentTransition(.opacity)
            Spacer(minLength: 4)
            if let cancel {
                Button("取消") {
                    store.playHaptic(.soft)
                    cancel()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.tint)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(theme.tintSoft, in: Capsule())
                .buttonStyle(CadencePressStyle(scale: 0.93))
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 50)
        .background {
            ZStack {
                theme.subtleCard
                ShimmerBar(
                    theme: theme.id,
                    dark: colorScheme == .dark,
                    mode: .capsuleWave,
                    animating: !reduceMotion && scenePhase == .active
                )
            }
            .clipShape(Capsule())
        }
        .cadenceHalo(busy: true, intensity: 0.85, cornerRadius: 25, spread: 16)
        .overlay { CadenceLuminousBorder(busy: true, intensity: 0.85, cornerRadius: 25) }
    }
}

struct CadenceShimmerLine: View {
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    var widthFraction: CGFloat = 1
    var height: CGFloat = 14
    var cornerRadius: CGFloat = 7
    var accent = false

    var body: some View {
        GeometryReader { proxy in
            let w = max(24, proxy.size.width * widthFraction)
            ZStack {
                theme.subtleCard
                if !reduceMotion {
                    ShimmerBar(
                        theme: theme.id,
                        dark: colorScheme == .dark,
                        mode: .line(accent: accent),
                        animating: scenePhase == .active
                    )
                }
            }
            .frame(width: w, height: height)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct CadenceShimmerCard: View {
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    var title: String?
    var lines = 3

    var body: some View {
        CadenceCard(padding: 16, cornerRadius: 18) {
            if let title {
                HStack(spacing: 8) {
                    GeminiSparkleIcon(size: 14, animating: true)
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(0..<lines, id: \.self) { index in
                    let fraction: CGFloat = index == lines - 1 ? 0.64 : index % 2 == 1 ? 0.90 : 1.0
                    CadenceShimmerLine(widthFraction: fraction, height: index == 0 ? 15 : 13)
                }
            }
        }
        .overlay {
            if !reduceMotion {
                ShimmerBar(
                    theme: theme.id,
                    dark: colorScheme == .dark,
                    mode: .cardVeil,
                    animating: scenePhase == .active
                )
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .allowsHitTesting(false)
            }
        }
    }
}

struct WorkProgress: View {
    @Environment(Store.self) private var store
    let title: String
    var cancel: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            GeminiSparkleIcon(size: 16, animating: true)
            Text(title).font(.subheadline.weight(.medium))
            Spacer()
            if let cancel {
                Button("取消", role: .cancel) {
                    store.playHaptic(.soft)
                    cancel()
                }
                .buttonStyle(.borderless)
                .font(.subheadline)
            }
        }
        .frame(minHeight: 44)
    }
}

// MARK: - Core Shared UI Surfaces & Controls

struct CadenceCard<Content: View>: View {
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    var padding: CGFloat = 16
    var cornerRadius: CGFloat = 22
    var background: Color? = nil
    var luminous = false
    var scrollSpring = true
    @ViewBuilder let content: Content

    var body: some View {
        let resolvedBackground = background ?? CadenceStudioPalette.stageWell
        VStack(alignment: .leading, spacing: 12) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(padding)
        .background(resolvedBackground, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .cadenceHalo(active: luminous, cornerRadius: cornerRadius, spread: 10)
        .overlay {
            if luminous {
                CadenceLuminousBorder(active: true, cornerRadius: cornerRadius)
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
            }
        }
        .studioScrollReveal(reduced: reduceMotion || !scrollSpring)
    }
}

struct CadenceAccordion<Header: View, Content: View>: View {
    @Environment(Store.self) private var store
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Binding var isExpanded: Bool
    @ViewBuilder let header: Header
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                let next = !isExpanded
                store.playHaptic(next ? .expand : .collapse)
                if reduceMotion { isExpanded = next }
                else { withAnimation(CadenceMotion.expand) { isExpanded = next } }
            } label: {
                HStack(spacing: 10) {
                    header
                    Spacer(minLength: 6)
                    CadenceMorphIcon(
                        isExpanded ? .chevronUp : .chevronDown,
                        size: 13,
                        strokeWidth: 2.0,
                        spring: .snappy
                    )
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(theme.subtleCard.opacity(0.78), in: Circle())
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(CadencePressStyle(scale: 0.985))

            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    content
                }
                .padding(.top, 10)
                .transition(
                    reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .move(edge: .top))
                )
            }
        }
        .clipped()
    }
}

struct CadencePill: View {
    enum Tone { case accent, neutral, marker, warning, gemini }
    @Environment(\.cadenceTheme) private var theme
    let text: String
    var tone: Tone = .accent

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 8.5)
            .padding(.vertical, 4)
            .background(backgroundView)
    }

    private var foreground: Color {
        switch tone {
        case .accent: theme.tint
        case .neutral: .secondary
        case .marker: .cadenceMarkerInk
        case .warning: .cadenceGoldAccent
        case .gemini: theme.pillInk
        }
    }

    @ViewBuilder
    private var backgroundView: some View {
        switch tone {
        case .accent: Capsule().fill(theme.tintSoft)
        case .neutral: Capsule().fill(theme.subtleCard)
        case .marker: Capsule().fill(Color.cadenceMarker)
        case .warning: Capsule().fill(Color.cadenceMarker.opacity(0.42))
        case .gemini: Capsule().fill(theme.subtleWash(opacity: 0.17))
        }
    }
}

struct CadenceSlidingTabs<Option: Hashable>: View {
    @Environment(Store.self) private var store
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    let options: [(Option, String)]
    @Binding var selection: Option
    @Namespace private var pillSpace

    var body: some View {
        HStack(spacing: 3) {
            ForEach(options, id: \.0) { value, title in
                let selected = selection == value
                Button {
                    guard selection != value else { return }
                    store.playHaptic(.selection)
                    if reduceMotion { selection = value }
                    else { withAnimation(CadenceMotion.snappy) { selection = value } }
                } label: {
                    Text(title)
                        .font(.subheadline.weight(selected ? .semibold : .medium))
                        .foregroundStyle(selected ? CadenceStudioPalette.ctaInk : CadenceStudioPalette.secondaryInk)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(CadenceStudioPalette.ctaFill)
                                    .matchedGeometryEffect(id: "active-pill", in: pillSpace)
                            }
                        }
                }
                .buttonStyle(CadencePressStyle(scale: 0.96))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(CadenceStudioPalette.stageWell, in: Capsule())
        .overlay {
            Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
    }
}

struct CadenceCopyButton: View {
    @Environment(Store.self) private var store
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    let text: String
    var label = "复制"
    @State private var copied = false
    @State private var resetTask: Task<Void, Never>?

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            store.playHaptic(.copy)
            CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) { copied = true }
            resetTask?.cancel()
            resetTask = Task {
                try? await Task.sleep(for: .milliseconds(1500))
                if !Task.isCancelled {
                    CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) { copied = false }
                }
            }
        } label: {
            Label(copied ? "已复制" : label, systemImage: copied ? "checkmark" : "doc.on.doc")
                .font(.caption.weight(.medium))
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                .foregroundStyle(copied ? theme.tint : Color.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(copied ? theme.tintSoft : theme.subtleCard, in: Capsule())
        }
        .buttonStyle(CadencePressStyle(scale: 0.94))
        .onDisappear { resetTask?.cancel() }
    }
}

struct StudyButtonStyle: ButtonStyle {
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    var prominent = false
    var luminous = false

    func makeBody(configuration: Configuration) -> some View {
        let c = theme.spectrumColors
        configuration.label
            .background {
                if prominent {
                    ZStack {
                        Capsule()
                            .fill(
                                luminous
                                    ? theme.buttonGradient
                                    : LinearGradient(colors: [theme.solidButton, theme.solidButton], startPoint: .leading, endPoint: .trailing)
                            )
                            .opacity(isEnabled ? 1 : 0.44)
                        if luminous && isEnabled {
                            Capsule()
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [.white.opacity(0.34), c[0].opacity(0.45), c[2].opacity(0.42), .white.opacity(0.22)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 1
                                )
                        }
                    }
                }
            }
            .opacity(configuration.isPressed ? 0.88 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.968 : 1)
            .animation(
                reduceMotion ? nil : (configuration.isPressed ? .easeOut(duration: 0.07) : CadenceMotion.bouncy),
                value: configuration.isPressed
            )
    }
}

struct StudyAction: View {
    let title, icon: String
    var luminous = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if icon == "sparkles" {
                    GeminiSparkleIcon(size: 16, animating: false, bright: true)
                } else {
                    Image(systemName: icon)
                }
                Text(title)
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(Color.white)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, 12)
            .contentShape(Capsule())
        }
        .buttonStyle(StudyButtonStyle(prominent: true, luminous: luminous))
    }
}

struct InlineError: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.circle")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .accessibilityLabel(message)
    }
}

struct DraftEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Binding var text: String
    let title: String
    var prompt = "...."
    var maxLines = 5
    let editorFocus: FocusState<Bool>.Binding
    let visible: Bool
    var disabled = false
    var onBook: (() -> Void)? = nil
    var bookActive = false
    var onImage: () -> Void
    var onTextFile: (() -> Void)?
    var onSubmit: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            if let onBook {
                Button {
                    store.playHaptic(.press)
                    onBook()
                } label: {
                    CadenceMorphIcon(
                        bookActive ? .bookOpen : .bookClosed,
                        size: 15.5,
                        strokeWidth: 1.85,
                        spring: .snappy
                    )
                    .foregroundStyle(bookActive ? theme.tint : Color.secondary)
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
                }
                .buttonStyle(CadencePressStyle(scale: 0.90))
                .accessibilityLabel("切换词本")
            }

            TextField(prompt, text: $text, axis: .vertical)
                .font(.system(.body, design: .serif))
                .lineLimit(1...maxLines)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .accessibilityLabel(title)
                .focused(editorFocus)
                .onSubmit { onSubmit?() }

            HStack(spacing: 4) {
                Button {
                    store.playHaptic(.press)
                    onImage()
                } label: {
                    CadenceMorphIcon(.viewfinder, size: 15.5, strokeWidth: 1.8, spring: .snappy)
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(CadencePressStyle(scale: 0.90))
                .accessibilityLabel("图片取字")

                if let onTextFile {
                    Button {
                        store.playHaptic(.press)
                        onTextFile()
                    } label: {
                        CadenceMorphIcon(.filePlus, size: 15.5, strokeWidth: 1.8, spring: .snappy)
                            .foregroundStyle(.secondary)
                            .frame(width: 30, height: 30)
                            .contentShape(Circle())
                    }
                    .buttonStyle(CadencePressStyle(scale: 0.90))
                    .accessibilityLabel("导入文件")
                }

                PasteButton(payloadType: String.self) { items in
                    guard let pasted = items.first else { return }
                    text = [Grammar.clean(text), pasted].filter { !$0.isEmpty }.joined(separator: "\n")
                    store.playHaptic(.copy)
                }
                .labelStyle(.iconOnly)
                .controlSize(.mini)
                .buttonBorderShape(.circle)
                .tint(theme.subtleCard)
                .accessibilityLabel("粘贴文字")

                if !text.isEmpty {
                    Button(role: .destructive) {
                        text = ""
                        store.playHaptic(.delete)
                    } label: {
                        CadenceMorphIcon(.xmarkCircle, size: 16, strokeWidth: 1.75, spring: .snappy)
                            .foregroundStyle(.tertiary)
                            .frame(width: 28, height: 28)
                            .contentShape(Circle())
                    }
                    .buttonStyle(CadencePressStyle(scale: 0.90))
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.85).combined(with: .opacity))
                    .accessibilityLabel("清空\(title)")
                }
            }
            .animation(reduceMotion ? nil : CadenceMotion.snappy, value: text.isEmpty)
        }
        .padding(.leading, onBook == nil ? 14 : 8)
        .padding(.trailing, 8)
        .padding(.vertical, 7)
        .frame(minHeight: 46)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onTapGesture {
            if !disabled { editorFocus.wrappedValue = true }
        }
        .background(
            CadenceStudioPalette.stageWell,
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    editorFocus.wrappedValue ? CadenceStudioPalette.violetAdaptive.opacity(0.75) : CadenceStudioPalette.hairline,
                    lineWidth: editorFocus.wrappedValue ? 1.25 : 0.85
                )
        }
        .anchorPreference(key: CadenceComposerAnchorKey.self, value: .bounds) { anchor in
            visible ? anchor : nil
        }
        .disabled(disabled)
        .onChange(of: editorFocus.wrappedValue) { _, focused in
            store.playHaptic(focused ? .press : .soft)
        }
    }
}

// MARK: - ChatGPT-Inspired Fullscreen Kinetic Stage & Continuous Module Backdrop

struct CadenceKineticItem: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
}

struct CadenceKineticPalette: Equatable {
    let background: Color
    let ink: Color
    let dot: Color
}

struct CadenceKineticBackdrop: View {
    @Environment(Store.self) private var store
    let paletteIndex: Int
    let inKineticMode: Bool
    var active = false
    var busy = false
    var visible = true

    var body: some View {
        CadenceAmbientBackground(
            active: active,
            busy: busy,
            visible: visible,
            kineticStep: inKineticMode ? paletteIndex : nil
        )
        .onChange(of: inKineticMode) { wasKinetic, nowKinetic in
            if wasKinetic && !nowKinetic && visible {
                store.playHaptic(.enterStage)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct KineticWordBounds: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

struct CadenceKineticStage: View {
    @Environment(Store.self) private var store
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.cadenceLaunchPhase) private var launchPhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.cadenceModalActive) private var modalActive
    @Environment(\.scenePhase) private var scenePhase

    let items: [CadenceKineticItem]
    let active: Bool
    @Binding var paletteIndex: Int
    let onSelect: (CadenceKineticItem) -> Void

    @State private var itemIndex = 0
    @State private var typedTitle = ""
    @State private var typedSubtitle = ""
    @State private var dotScale: CGFloat = 1.0

    private struct RunKey: Equatable {
        let hasItems: Bool
        let running: Bool
        let reduceMotion: Bool
    }

    private var current: CadenceKineticItem? {
        guard !items.isEmpty else { return nil }
        return items[itemIndex % items.count]
    }

    var body: some View {
        let palette = theme.kineticPalette(step: paletteIndex, dark: colorScheme == .dark)
        let isLive = launchPhase == .live
        let isRunning = active && !modalActive && isLive && scenePhase == .active && !items.isEmpty

        VStack(spacing: 10) {
            Spacer(minLength: 8)
            Button {
                guard let current else { return }
                onSelect(current)
            } label: {
                ZStack {
                    if typedTitle.isEmpty && typedSubtitle.isEmpty {
                        Circle()
                            .fill(palette.dot)
                            .frame(width: 24, height: 24)
                            .scaleEffect(dotScale)
                            .opacity(isLive ? 1.0 : 0.0)
                            .anchorPreference(key: CadenceStageDotAnchorKey.self, value: .center) { anchor in
                                active ? anchor : nil
                            }
                    } else {
                        kineticText(palette: palette)
                            .multilineTextAlignment(.center)
                            .lineSpacing(8)
                            .padding(.horizontal, 12)
                    }
                }
                .anchorPreference(key: KineticWordBounds.self, value: .bounds) { $0 }
                .frame(maxWidth: .infinity, minHeight: 154)
                .contentShape(Rectangle())
            }
            .buttonStyle(CadencePressStyle(scale: 0.97))
            .allowsHitTesting(current != nil)

            Spacer(minLength: 8)

            if !reduceMotion {
                Color.clear.frame(height: CadenceTactilePhysicsDeck.floorHeight).allowsHitTesting(false)
            }
        }
        .backgroundPreferenceValue(KineticWordBounds.self) { wordBounds in
            GeometryReader { geometry in
                if !reduceMotion, let wordBounds {
                    CadenceTactilePhysicsDeck(
                        theme: theme,
                        active: active && !modalActive && launchPhase != .portal,
                        rippleTrigger: paletteIndex,
                        fadeStartY: geometry[wordBounds].maxY + 8
                    )
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.62), value: paletteIndex)
        .onChange(of: items) { _, updated in
            if updated.isEmpty {
                typedTitle = ""
                typedSubtitle = ""
                itemIndex = 0
            } else if !typedTitle.isEmpty,
                      !updated.contains(where: { $0.title.caseInsensitiveCompare(typedTitle) == .orderedSame }) {
                typedTitle = ""
                typedSubtitle = ""
                itemIndex = 0
            }
        }
        .onChange(of: launchPhase) { _, next in
            if next == .live && !reduceMotion {
                withAnimation(.easeOut(duration: 0.09)) { dotScale = 1.24 }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(95))
                    withAnimation(CadenceMotion.bouncy) { dotScale = 1.0 }
                }
            }
        }
        .task(
            id: RunKey(
                hasItems: !items.isEmpty,
                running: isRunning,
                reduceMotion: reduceMotion
            )
        ) {
            guard !items.isEmpty else {
                typedTitle = ""
                typedSubtitle = ""
                return
            }
            if !isRunning {
                if !isLive {
                    typedTitle = ""
                    typedSubtitle = ""
                } else if let item = current {
                    typedTitle = item.title
                    typedSubtitle = item.subtitle
                }
                return
            }

            if reduceMotion {
                while !Task.isCancelled {
                    let item = items[itemIndex % items.count]
                    typedTitle = item.title
                    typedSubtitle = item.subtitle
                    try? await Task.sleep(for: .milliseconds(5500))
                    guard !Task.isCancelled else { return }
                    itemIndex = (itemIndex + 1) % items.count
                    paletteIndex += 1
                }
                return
            }

            // If resuming from a paused state (e.g. dismissing keyboard or closing lookup sheet) with a
            // word already visible, hold calmly and retract into `●` to advance to the next word instead
            // of wiping to empty and re-typing the same word from character 1.
            if !typedTitle.isEmpty || !typedSubtitle.isEmpty {
                try? await Task.sleep(for: .milliseconds(1400))
                guard !Task.isCancelled else { return }
                let subChars = Array(typedSubtitle)
                if !subChars.isEmpty {
                    var rem = subChars.count
                    while rem > 0 && !Task.isCancelled {
                        rem = max(0, rem - 3)
                        typedSubtitle = rem == 0 ? "" : String(subChars.prefix(rem))
                        try? await Task.sleep(for: .milliseconds(15))
                    }
                }
                let titleChars = Array(typedTitle)
                var tRem = titleChars.count
                while tRem > 0 && !Task.isCancelled {
                    tRem = max(0, tRem - 2)
                    typedTitle = tRem == 0 ? "" : String(titleChars.prefix(tRem))
                    try? await Task.sleep(for: .milliseconds(16))
                }
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.11)) { dotScale = 1.24 }
                itemIndex = (itemIndex + 1) % items.count
                paletteIndex += 1
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
                withAnimation(CadenceMotion.bouncy) { dotScale = 1.0 }
                try? await Task.sleep(for: .milliseconds(220))
                guard !Task.isCancelled else { return }
            } else {
                // Brief breath right after the launch cursor lands so the bounce settles cleanly.
                try? await Task.sleep(for: .milliseconds(140))
                guard !Task.isCancelled else { return }
            }

            while !Task.isCancelled {
                let item = items[itemIndex % items.count]
                let titleChars = Array(item.title)
                let subChars = Array(item.subtitle)

                typedTitle = ""
                typedSubtitle = ""

                if !titleChars.isEmpty {
                    for i in 1...titleChars.count {
                        guard !Task.isCancelled else { return }
                        typedTitle = String(titleChars.prefix(i))
                        try? await Task.sleep(for: .milliseconds(34))
                    }
                }

                if !subChars.isEmpty {
                    try? await Task.sleep(for: .milliseconds(140))
                    for i in 1...subChars.count {
                        guard !Task.isCancelled else { return }
                        typedSubtitle = String(subChars.prefix(i))
                        try? await Task.sleep(for: .milliseconds(26))
                    }
                }

                try? await Task.sleep(for: .milliseconds(6500))
                guard !Task.isCancelled else { return }

                if !subChars.isEmpty {
                    var rem = subChars.count
                    while rem > 0 && !Task.isCancelled {
                        rem = max(0, rem - 3)
                        typedSubtitle = rem == 0 ? "" : String(subChars.prefix(rem))
                        try? await Task.sleep(for: .milliseconds(15))
                    }
                }
                var tRem = titleChars.count
                while tRem > 0 && !Task.isCancelled {
                    tRem = max(0, tRem - 2)
                    typedTitle = tRem == 0 ? "" : String(titleChars.prefix(tRem))
                    try? await Task.sleep(for: .milliseconds(16))
                }

                guard !Task.isCancelled else { return }

                withAnimation(.easeOut(duration: 0.11)) { dotScale = 1.24 }
                itemIndex = (itemIndex + 1) % items.count
                paletteIndex += 1
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
                withAnimation(CadenceMotion.bouncy) { dotScale = 1.0 }
                try? await Task.sleep(for: .milliseconds(220))
            }
        }
    }

    private func kineticText(palette: CadenceKineticPalette) -> Text {
        let titlePart = Text(typedTitle)
            .font(.system(size: 36, weight: .bold, design: .rounded))
            .foregroundColor(palette.ink)
        let dotGlyph = Text(" ") + Text(Image(systemName: "circle.fill"))
            .font(.system(size: typedSubtitle.isEmpty ? 20 : 16, weight: .black))
            .foregroundColor(palette.dot)
        if typedSubtitle.isEmpty {
            return titlePart + dotGlyph
        }
        let subPart = Text("\n" + typedSubtitle)
            .font(.system(size: 22, weight: .bold))
            .foregroundColor(palette.ink.opacity(0.88))
        return titlePart + subPart + dotGlyph
    }
}
