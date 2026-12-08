import SwiftUI
import UIKit

// MARK: - Unified Minimalist Editorial Studio Palette (App-Wide)

enum CadenceStudioPalette {
    // MARK: Porcelain Gallery (Light) & Obsidian Studio (Dark) Anchors
    static let obsidianCanvasUI = UIColor(red: 10.0 / 255.0, green: 11.0 / 255.0, blue: 15.0 / 255.0, alpha: 1) // #0A0B0F
    static let obsidianCardUI = UIColor(red: 20.0 / 255.0, green: 22.0 / 255.0, blue: 30.0 / 255.0, alpha: 1) // #14161E
    static let obsidianPillUI = UIColor(red: 30.0 / 255.0, green: 34.0 / 255.0, blue: 46.0 / 255.0, alpha: 1) // #1E222E

    static let porcelainCanvasUI = UIColor(red: 243.0 / 255.0, green: 245.0 / 255.0, blue: 248.0 / 255.0, alpha: 1) // #F3F5F8
    static let porcelainPillUI = UIColor(red: 236.0 / 255.0, green: 239.0 / 255.0, blue: 244.0 / 255.0, alpha: 1) // #ECEFF4

    static let cobaltIndigoLightUI = UIColor(red: 79.0 / 255.0, green: 70.0 / 255.0, blue: 229.0 / 255.0, alpha: 1) // #4F46E5
    static let cobaltIndigoDarkFillUI = UIColor(red: 91.0 / 255.0, green: 92.0 / 255.0, blue: 230.0 / 255.0, alpha: 1) // #5B5CE6
    static let cobaltIndigoDarkUI = UIColor(red: 129.0 / 255.0, green: 140.0 / 255.0, blue: 248.0 / 255.0, alpha: 1) // #818CF8

    // Static reference tokens
    static let pureWhite = Color.white // #FFFFFF
    static let stageGrey = Color(uiColor: porcelainCanvasUI) // #F3F5F8
    static let pillGrey = Color(uiColor: porcelainPillUI) // #ECEFF4
    static let charcoal = Color(red: 18.0 / 255.0, green: 21.0 / 255.0, blue: 28.0 / 255.0) // #12151C
    static let secondaryGrey = Color(red: 100.0 / 255.0, green: 108.0 / 255.0, blue: 124.0 / 255.0) // #646C7C
    static let hairlineLight = Color(red: 228.0 / 255.0, green: 231.0 / 255.0, blue: 238.0 / 255.0) // #E4E7EE

    // Dedicated nocturnal surface for Sleep hero (deep midnight slate in both modes)
    static let nocturnalCard = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 20.0 / 255.0, green: 24.0 / 255.0, blue: 38.0 / 255.0, alpha: 1) // #141826
            : UIColor(red: 19.0 / 255.0, green: 23.0 / 255.0, blue: 34.0 / 255.0, alpha: 1) // #131722
    })

    // Adaptive Functional & Data Accents (Crisp jewel tones tuned for Light Porcelain & Dark Obsidian)
    static let electricViolet = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? cobaltIndigoDarkFillUI // #5B5CE6
            : cobaltIndigoLightUI // #4F46E5
    })

    static let mintCalm = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 45.0 / 255.0, green: 212.0 / 255.0, blue: 154.0 / 255.0, alpha: 1) // #2DD49A
            : UIColor(red: 24.0 / 255.0, green: 184.0 / 255.0, blue: 126.0 / 255.0, alpha: 1) // #18B87E
    })

    static let skyBalance = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 92.0 / 255.0, green: 164.0 / 255.0, blue: 255.0 / 255.0, alpha: 1) // #5CA4FF
            : UIColor(red: 47.0 / 255.0, green: 134.0 / 255.0, blue: 246.0 / 255.0, alpha: 1) // #2F86F6
    })

    static let tangerine = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 251.0 / 255.0, green: 191.0 / 255.0, blue: 36.0 / 255.0, alpha: 1) // #FBBF24
            : UIColor(red: 245.0 / 255.0, green: 158.0 / 255.0, blue: 11.0 / 255.0, alpha: 1) // #F59E0B
    })

    static let highLoad = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 251.0 / 255.0, green: 146.0 / 255.0, blue: 60.0 / 255.0, alpha: 1) // #FB923C
            : UIColor(red: 249.0 / 255.0, green: 115.0 / 255.0, blue: 22.0 / 255.0, alpha: 1) // #F97316
    })

    static let coralOverload = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 248.0 / 255.0, green: 113.0 / 255.0, blue: 113.0 / 255.0, alpha: 1) // #F87171
            : UIColor(red: 239.0 / 255.0, green: 68.0 / 255.0, blue: 68.0 / 255.0, alpha: 1) // #EF4444
    })

    static let acidLime = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 45.0 / 255.0, green: 212.0 / 255.0, blue: 191.0 / 255.0, alpha: 1) // #2DD4BF
            : UIColor(red: 20.0 / 255.0, green: 184.0 / 255.0, blue: 166.0 / 255.0, alpha: 1) // #14B8A6
    })

    static let mistNeutral = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 139.0 / 255.0, green: 146.0 / 255.0, blue: 165.0 / 255.0, alpha: 0.72)
            : UIColor(red: 196.0 / 255.0, green: 203.0 / 255.0, blue: 216.0 / 255.0, alpha: 1) // #C4CBD8
    })

    // Adaptive Light / Dark Surfaces & Typography
    static let canvasUI = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? obsidianCanvasUI // #0A0B0F
            : porcelainCanvasUI // #F3F5F8
    }

    static let stageWellUI = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? obsidianCardUI // #14161E
            : UIColor.white // #FFFFFF
    }

    static let inkUI = UIColor { traits in
        switch (traits.userInterfaceStyle, traits.accessibilityContrast) {
        case (.dark, .high): UIColor.white
        case (.dark, _): UIColor(red: 245.0 / 255.0, green: 247.0 / 255.0, blue: 250.0 / 255.0, alpha: 1) // #F5F7FA
        case (_, .high): UIColor.black
        default: UIColor(red: 18.0 / 255.0, green: 21.0 / 255.0, blue: 28.0 / 255.0, alpha: 1) // #12151C
        }
    }

    static let secondaryInkUI = UIColor { traits in
        switch (traits.userInterfaceStyle, traits.accessibilityContrast) {
        case (.dark, .high): UIColor(red: 186.0 / 255.0, green: 194.0 / 255.0, blue: 210.0 / 255.0, alpha: 1)
        case (.dark, _): UIColor(red: 139.0 / 255.0, green: 146.0 / 255.0, blue: 165.0 / 255.0, alpha: 1) // #8B92A5
        case (_, .high): UIColor(red: 66.0 / 255.0, green: 73.0 / 255.0, blue: 86.0 / 255.0, alpha: 1)
        default: UIColor(red: 100.0 / 255.0, green: 108.0 / 255.0, blue: 124.0 / 255.0, alpha: 1) // #646C7C
        }
    }

    static let hairlineUI = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1.0, alpha: 0.09)
            : UIColor(red: 228.0 / 255.0, green: 231.0 / 255.0, blue: 238.0 / 255.0, alpha: 1) // #E4E7EE
    }

    static let canvas = Color(uiColor: canvasUI)
    static let stageWell = Color(uiColor: stageWellUI)

    static let secondaryPill = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? obsidianPillUI // #1E222E
            : porcelainPillUI // #ECEFF4
    })

    static let ink = Color(uiColor: inkUI)
    static let secondaryInk = Color(uiColor: secondaryInkUI)
    static let hairline = Color(uiColor: hairlineUI)

    static let ctaFill = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 245.0 / 255.0, green: 247.0 / 255.0, blue: 250.0 / 255.0, alpha: 1) // #F5F7FA
            : UIColor(red: 18.0 / 255.0, green: 21.0 / 255.0, blue: 28.0 / 255.0, alpha: 1) // #12151C
    })

    static let ctaInk = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? obsidianCanvasUI // #0A0B0F
            : UIColor.white
    })

    static let violetAdaptive = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? cobaltIndigoDarkUI // #818CF8
            : cobaltIndigoLightUI // #4F46E5
    })

    static func accentCycle(at index: Int) -> Color {
        let colors: [Color] = [violetAdaptive, skyBalance, mintCalm, tangerine]
        return colors[((index % colors.count) + colors.count) % colors.count]
    }
}

// MARK: - Cached Main-Thread Date Formatters (Zero Per-Frame Allocation)

@MainActor
enum StudioDateFormatters {
    static let monthDayTime: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M/d HH:mm"
        return f
    }()

    static let hourMinute: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    static let monthDay: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M/d"
        return f
    }()

    static let monthDayCN: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日"
        return f
    }()

    static let headerDateCN: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEE"
        return f
    }()

    static let monthShortCN: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月"
        return f
    }()

    static let yearMonthDayTime: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月d日 HH:mm"
        return f
    }()
}

// MARK: - Zero-Hitch Persistent Switch Transitions & Scroll Reveal

enum StudioTransitions {
    static let tabSwitch = Animation.spring(response: 0.34, dampingFraction: 0.86)
    static let moduleSwitch = Animation.spring(response: 0.32, dampingFraction: 0.86)

    /// Directional horizontal glide + subtle depth scale for switching between sibling tabs or modules.
    static func directionalSlide(forward: Bool, reduced: Bool) -> AnyTransition {
        if reduced { return .opacity }
        let insertionEdge: Edge = forward ? .trailing : .leading
        let removalEdge: Edge = forward ? .leading : .trailing
        return .asymmetric(
            insertion: .move(edge: insertionEdge)
                .combined(with: .opacity)
                .combined(with: .scale(scale: 0.985, anchor: .center)),
            removal: .move(edge: removalEdge)
                .combined(with: .opacity)
                .combined(with: .scale(scale: 0.985, anchor: .center))
        )
    }
}

private struct StudioWarmLayerModifier: ViewModifier {
    let isActive: Bool
    let index: Int
    let activeIndex: Int
    let reduced: Bool

    func body(content: Content) -> some View {
        let shift: CGFloat = (reduced || isActive) ? 0 : (index < activeIndex ? -20 : 20)
        let scale: CGFloat = (reduced || isActive) ? 1.0 : 0.988
        content
            .opacity(isActive ? 1.0 : 0.0)
            .offset(x: shift)
            .scaleEffect(scale, anchor: .center)
            .zIndex(isActive ? 1 : 0)
            .allowsHitTesting(isActive)
            .accessibilityHidden(!isActive)
            .animation(reduced ? nil : StudioTransitions.moduleSwitch, value: activeIndex)
    }
}

private struct StudioTabArrivalModifier: ViewModifier {
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    let isActive: Bool
    let forward: Bool

    @State private var settled = true

    func body(content: Content) -> some View {
        let offsetX: CGFloat = (reduceMotion || settled) ? 0 : (forward ? 22 : -22)
        let scale: CGFloat = (reduceMotion || settled) ? 1.0 : 0.988
        let opacity: Double = (reduceMotion || settled) ? 1.0 : 0.72

        content
            .offset(x: offsetX)
            .scaleEffect(scale, anchor: .center)
            .opacity(opacity)
            .onChange(of: isActive) { _, active in
                guard active, !reduceMotion else {
                    settled = true
                    return
                }
                settled = false
                withAnimation(StudioTransitions.tabSwitch) {
                    settled = true
                }
            }
    }
}

private struct StudioNumericBlurModifier<Trigger: Equatable>: ViewModifier {
    let trigger: Trigger
    let reduced: Bool

    @State private var dimOpacity: Double = 1.0
    @State private var fadeTask: Task<Void, Never>?
    @State private var lastPulseTime: TimeInterval = 0

    func body(content: Content) -> some View {
        content
            .contentTransition(reduced ? .identity : .numericText(countsDown: false))
            .opacity(reduced ? 1.0 : dimOpacity)
            .onChange(of: trigger) { _, _ in
                guard !reduced else { return }
                let now = Date.timeIntervalSinceReferenceDate
                // Skip opacity task churn during high-frequency finger scrubbing (>10Hz)
                guard now - lastPulseTime > 0.095 else { return }
                lastPulseTime = now
                fadeTask?.cancel()
                withAnimation(.easeOut(duration: 0.06)) {
                    dimOpacity = 0.76
                }
                fadeTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(75))
                    guard !Task.isCancelled else { return }
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                        dimOpacity = 1.0
                    }
                }
            }
            .onDisappear { fadeTask?.cancel() }
    }
}

extension View {
    /// Apple-style blurred rolling numeric transition triggered on data or module switches.
    func studioNumericBlur<Trigger: Equatable>(trigger: Trigger, reduced: Bool) -> some View {
        modifier(StudioNumericBlurModifier(trigger: trigger, reduced: reduced))
    }

    /// Zero-hitch GPU-composited persistent layer switcher (avoids destroying heavy subviews on tab tap).
    func studioWarmLayer(isActive: Bool, index: Int, activeIndex: Int, reduced: Bool) -> some View {
        modifier(StudioWarmLayerModifier(isActive: isActive, index: index, activeIndex: activeIndex, reduced: reduced))
    }

    /// Directional arrival motion when entering a root tab.
    func studioTabArrival(isActive: Bool, forward: Bool) -> some View {
        modifier(StudioTabArrivalModifier(isActive: isActive, forward: forward))
    }

    /// Subtle minimalist scroll-depth entrance for lower content blocks.
    func studioScrollReveal(reduced: Bool) -> some View {
        self.scrollTransition(.interactive, axis: .vertical) { content, phase in
            let flat = reduced || phase.isIdentity
            return content
                .opacity(flat ? 1.0 : 0.74)
                .scaleEffect(flat ? 1.0 : 0.976, anchor: .center)
                .offset(y: flat ? 0 : (phase.value > 0 ? 12 : -6))
        }
    }
}

// MARK: - Unified Minimalist Top Capsule Switcher (Shared by English, Schedule & Health)

struct CadenceStudioTopSwitcher<Option: Hashable & Identifiable>: View {
    @Environment(Store.self) private var store
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Namespace private var pillNamespace

    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String
    let systemImage: (Option) -> String
    let identifierPrefix: String
    var onDirectionChange: ((Bool) -> Void)? = nil

    private func morphPair(for symbol: String) -> (rest: CadenceMorphGlyph, active: CadenceMorphGlyph)? {
        switch symbol {
        case "figure.run": return (.run, .runActive)
        case "moon.stars.fill", "bed.double.fill": return (.moon, .moonActive)
        case "waveform.path.ecg": return (.pulse, .pulseActive)
        case "text.word.spacing": return (.sentenceLines, .sentenceLinesActive)
        case "character.book.closed": return (.bookClosed, .bookOpen)
        case "doc.text.magnifyingglass": return (.examDoc, .examDocActive)
        case "calendar.day.timeline.left": return (.timelineClock, .timelineClockActive)
        case "checklist.checked": return (.checkboxEmpty, .checkboxChecked)
        case "calendar": return (.calendarGrid, .calendarGridActive)
        case "alarm", "alarm.fill": return (.alarm, .alarmRing)
        case "bell", "bell.fill": return (.bell, .bellRing)
        default: return nil
        }
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(options.enumerated()), id: \.element.id) { idx, option in
                let selected = selection == option
                let symbolName = systemImage(option)
                Button {
                    guard selection != option else { return }
                    let currentIdx = options.firstIndex(of: selection) ?? 0
                    let forward = idx >= currentIdx
                    onDirectionChange?(forward)
                    store.playHaptic(.selection)
                    CadenceMotion.run(StudioTransitions.moduleSwitch, reduced: reduceMotion) {
                        selection = option
                    }
                } label: {
                    HStack(spacing: 5) {
                        if !dynamicTypeSize.isAccessibilitySize {
                            if let pair = morphPair(for: symbolName) {
                                CadenceMorphIcon(
                                    selected ? pair.active : pair.rest,
                                    size: 14,
                                    strokeWidth: 1.85,
                                    spring: .bouncy
                                )
                            } else {
                                Image(systemName: symbolName)
                                    .font(.caption.weight(.semibold))
                                    .accessibilityHidden(true)
                            }
                        }
                        Text(title(option))
                            .font(.subheadline.weight(selected ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundStyle(selected ? CadenceStudioPalette.ctaInk : CadenceStudioPalette.secondaryInk)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .padding(.horizontal, 10)
                    .background {
                        if selected {
                            Capsule()
                                .fill(CadenceStudioPalette.ctaFill)
                                .matchedGeometryEffect(id: "\(identifierPrefix)-active-pill", in: pillNamespace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(CadencePressStyle(scale: 0.96))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("\(identifierPrefix).\(option.id)")
            }
        }
        .padding(3.5)
        .background(CadenceStudioPalette.stageWell, in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .background(CadenceStudioPalette.canvas.opacity(0.94))
    }
}

// MARK: - 3D Tactile Plush Companion (Muse Aura + 3D Perspective Tilt + Telegram Jelly Physics)

struct CadencePulseCompanionView: View {
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    let grade: StressGrade?
    let breathingActive: Bool
    var focusTarget: CGPoint = .zero
    var size: CGFloat = 176
    var isActive: Bool = true
    var entranceToken: Int = 0
    var onTapCompanion: (() -> Void)? = nil

    @State private var dragGaze: CGPoint? = nil
    @State private var squishX: CGFloat = 1.0
    @State private var squishY: CGFloat = 1.0
    @State private var entranceOpacity: Double = 1.0
    @State private var entranceOffsetY: CGFloat = 0
    @State private var calibrationWave: CGFloat = 1.0
    @State private var idlePhase: Bool = false

    private var effectiveGaze: CGPoint {
        let raw = dragGaze ?? focusTarget
        return CGPoint(x: max(-1, min(1, raw.x)), y: max(-1, min(1, raw.y)))
    }

    private var assetName: String {
        if breathingActive { return "StressCompanionBreathing" }
        switch grade {
        case .low: return "StressCompanionElevated"
        case .daily: return "StressCompanionBalanced"
        case .slightlyHigh, .high, .veryHigh: return "StressCompanionLower"
        case nil: return "StressCompanionWaiting"
        }
    }

    static func companionTint(for grade: StressGrade?) -> Color {
        switch grade {
        case .low: CadenceStudioPalette.mintCalm
        case .daily: CadenceStudioPalette.skyBalance
        case .slightlyHigh: CadenceStudioPalette.tangerine
        case .high: CadenceStudioPalette.highLoad
        case .veryHigh: CadenceStudioPalette.coralOverload
        case nil: CadenceStudioPalette.mistNeutral
        }
    }

    static func breathingPhaseLabel(at time: TimeInterval) -> String {
        let cycle = time.truncatingRemainder(dividingBy: 9.0)
        if cycle < 4.0 { return "吸气" }
        if cycle < 5.0 { return "屏息" }
        return "呼气"
    }

    private var auraTint: Color {
        breathingActive ? CadenceStudioPalette.electricViolet : Self.companionTint(for: grade)
    }

    var body: some View {
        let dark = colorScheme == .dark
        let halo = auraTint
        let isHighLoad = (grade == .high || grade == .veryHigh)

        Group {
            if breathingActive {
                // Active 4-1-4 guided breathing mode: smooth TimelineView only while explicitly in breathing session
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isActive || reduceMotion || scenePhase != .active)) { context in
                    let t = reduceMotion ? 0.0 : context.date.timeIntervalSinceReferenceDate
                    let breathCycle = t.truncatingRemainder(dividingBy: 9.0)
                    let breathScale: CGFloat = {
                        if breathCycle < 4.0 {
                            let u = breathCycle / 4.0
                            return 0.92 + 0.16 * CGFloat(0.5 - 0.5 * cos(u * .pi))
                        } else if breathCycle < 5.0 {
                            return 1.08
                        } else {
                            let u = (breathCycle - 5.0) / 4.0
                            return 0.92 + 0.16 * CGFloat(0.5 + 0.5 * cos(u * .pi))
                        }
                    }()
                    let floatY: CGFloat = reduceMotion ? 0 : CGFloat(sin(t * 0.70)) * 6.0
                    let idleRoll: Double = reduceMotion ? 0 : (dragGaze == nil ? sin(t * 0.85) * 2.2 : Double(effectiveGaze.x) * 4.5)

                    companionStage(
                        dark: dark,
                        halo: halo,
                        breathScale: breathScale,
                        floatY: floatY,
                        idleRoll: idleRoll,
                        orbitPhase: t * 0.26,
                        phaseLabel: Self.breathingPhaseLabel(at: t)
                    )
                }
            } else {
                // Passive browsing & scrolling mode: ZERO TimelineView ticks!
                // Gentle levitation runs 100% on CoreAnimation RenderServer at native 120Hz ProMotion with 0% CPU wakeups.
                let floatAmp: CGFloat = reduceMotion ? 0 : (isHighLoad ? 2.2 : 3.8)
                let breathScale: CGFloat = reduceMotion ? 1.0 : (idlePhase ? 1.018 : 0.992)
                let floatY: CGFloat = reduceMotion ? 0 : (idlePhase ? -floatAmp : floatAmp)
                let idleRoll: Double = reduceMotion ? 0 : (dragGaze == nil ? (idlePhase ? 1.6 : -1.6) : Double(effectiveGaze.x) * 4.5)

                companionStage(
                    dark: dark,
                    halo: halo,
                    breathScale: breathScale,
                    floatY: floatY,
                    idleRoll: idleRoll,
                    orbitPhase: 0.35,
                    phaseLabel: nil
                )
            }
        }
        .frame(width: size * 1.46, height: breathingActive ? size * 1.30 : size * 1.12)
        .onAppear {
            syncIdleFloating()
            if entranceToken > 0 { playEntranceCalibration() }
        }
        .onChange(of: isActive) { _, _ in
            syncIdleFloating()
        }
        .onChange(of: breathingActive) { _, _ in
            syncIdleFloating()
        }
        .onChange(of: scenePhase) { _, _ in
            syncIdleFloating()
        }
        .onChange(of: entranceToken) { _, _ in
            playEntranceCalibration()
        }
    }

    @ViewBuilder
    private func companionStage(
        dark: Bool,
        halo: Color,
        breathScale: CGFloat,
        floatY: CGFloat,
        idleRoll: Double,
        orbitPhase: Double,
        phaseLabel: String?
    ) -> some View {
        let gaze = effectiveGaze
        let tiltYaw: Double = reduceMotion ? 0 : Double(gaze.x) * 14.0
        let tiltPitch: Double = reduceMotion ? 0 : Double(-gaze.y) * 10.0
        let hasActive3DTilt = abs(tiltYaw) > 0.15 || abs(tiltPitch) > 0.15
        let shadowScaleX = max(0.65, (1.0 - floatY * 0.018) * breathScale)

        VStack(spacing: 6) {
            ZStack {
                // 1. Muse Soft Harmonic Aura Rings & Orbiting Micro-Motes (static rasterized in passive mode!)
                Canvas { ctx, sz in
                    let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.50)
                    let baseR = min(sz.width, sz.height) * 0.34

                    ctx.fill(
                        Path(ellipseIn: CGRect(x: c.x - baseR * 1.50, y: c.y - baseR * 1.50, width: baseR * 3.0, height: baseR * 3.0)),
                        with: .radialGradient(
                            Gradient(colors: [halo.opacity(dark ? 0.24 : 0.18), halo.opacity(0.0)]),
                            center: c,
                            startRadius: baseR * 0.30,
                            endRadius: baseR * 1.50
                        )
                    )

                    for ring in 0..<2 {
                        let rr = baseR * (1.12 + CGFloat(ring) * 0.18)
                        let alpha = (breathingActive ? 0.24 : 0.13) - Double(ring) * 0.045
                        ctx.stroke(
                            Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                            with: .color(halo.opacity(max(0.03, alpha))),
                            lineWidth: ring == 0 ? 1.1 : 0.8
                        )
                    }

                    for i in 0..<4 {
                        let orbitA = (Double(i) / 4.0) * (.pi * 2.0) + orbitPhase * (i.isMultiple(of: 2) ? 1 : -0.75)
                        let rx = baseR * (1.22 + CGFloat(i % 2) * 0.16)
                        let ry = baseR * (1.00 + CGFloat((i + 1) % 2) * 0.14)
                        let mx = c.x + CGFloat(cos(orbitA)) * rx
                        let my = c.y + CGFloat(sin(orbitA)) * ry
                        let mr: CGFloat = i.isMultiple(of: 2) ? 2.4 : 1.7
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: mx - mr, y: my - mr, width: mr * 2, height: mr * 2)),
                            with: .color(halo.opacity(0.68))
                        )
                    }
                }
                .frame(width: size * 1.46, height: size * 1.12)
                .scaleEffect(breathScale)
                .allowsHitTesting(false)

                if calibrationWave < 0.99 {
                    Circle()
                        .strokeBorder(
                            halo.opacity(Double(1.0 - calibrationWave) * 0.50),
                            lineWidth: 2.0 * (1.0 - calibrationWave) + 0.6
                        )
                        .frame(width: size * 0.72, height: size * 0.72)
                        .scaleEffect(0.85 + calibrationWave * 0.85)
                        .allowsHitTesting(false)
                }

                // 2. Soft Ambient Levitation Contact Shadow (GPU scaleEffect — zero layout recalculation)
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [Color.black.opacity(dark ? 0.42 : 0.14), Color.clear],
                            center: .center,
                            startRadius: 2,
                            endRadius: size * 0.26
                        )
                    )
                    .frame(width: max(32, size * 0.50), height: 12)
                    .scaleEffect(x: shadowScaleX, y: 1.0)
                    .offset(y: size * 0.47)
                    .allowsHitTesting(false)

                // 3. Genuine 3D Tactile Plush Artwork (Zero blur filter; flat affine matrix when idle!)
                Image(assetName)
                    .resizable()
                    .interpolation(.medium)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size, height: size)
                    .id(assetName)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.80), value: assetName)
                    .scaleEffect(breathScale)
                    .scaleEffect(x: squishX, y: squishY, anchor: .center)
                    .rotationEffect(.degrees(idleRoll))
                    .rotation3DEffect(
                        .degrees(hasActive3DTilt ? tiltYaw : 0),
                        axis: (x: 0, y: 1, z: 0),
                        perspective: hasActive3DTilt ? 0.42 : 0
                    )
                    .rotation3DEffect(
                        .degrees(hasActive3DTilt ? tiltPitch : 0),
                        axis: (x: 1, y: 0, z: 0),
                        perspective: hasActive3DTilt ? 0.42 : 0
                    )
                    .offset(x: gaze.x * 6, y: floatY + entranceOffsetY + gaze.y * 4)
                    .opacity(entranceOpacity)
            }
            .contentShape(Circle())
            .onTapGesture {
                triggerTapSquish()
                onTapCompanion?()
            }
            .gesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { value in
                        let half = size * 0.65
                        let nx = (value.location.x - half) / max(1, half)
                        let ny = (value.location.y - half) / max(1, half)
                        CadenceMotion.run(.interactiveSpring(response: 0.24, dampingFraction: 0.68), reduced: reduceMotion) {
                            dragGaze = CGPoint(x: nx, y: ny)
                        }
                    }
                    .onEnded { _ in
                        CadenceMotion.run(.spring(response: 0.46, dampingFraction: 0.62), reduced: reduceMotion) {
                            dragGaze = nil
                        }
                    }
            )

            if let phaseLabel {
                Text(phaseLabel)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 5)
                    .background(CadenceStudioPalette.electricViolet.opacity(dark ? 0.20 : 0.10), in: Capsule())
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
    }

    private func syncIdleFloating() {
        guard isActive, !breathingActive, !reduceMotion, scenePhase == .active else {
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                idlePhase = false
            }
            return
        }
        let isHighLoad = (grade == .high || grade == .veryHigh)
        let cycleDuration = isHighLoad ? 2.8 : 2.3
        withAnimation(.easeInOut(duration: cycleDuration).repeatForever(autoreverses: true)) {
            idlePhase = true
        }
    }

    private func triggerTapSquish() {
        guard !reduceMotion else { return }
        withAnimation(.easeOut(duration: 0.08)) {
            squishX = 1.10
            squishY = 0.90
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(85))
            withAnimation(.spring(response: 0.44, dampingFraction: 0.48)) {
                squishX = 1.0
                squishY = 1.0
            }
        }
    }

    private func playEntranceCalibration() {
        guard !reduceMotion, isActive else {
            squishX = 1.0
            squishY = 1.0
            entranceOpacity = 1.0
            entranceOffsetY = 0
            calibrationWave = 1.0
            return
        }
        squishX = 0.44
        squishY = 0.44
        entranceOpacity = 0.20
        entranceOffsetY = -12
        calibrationWave = 0.0

        withAnimation(.easeOut(duration: 0.68)) {
            calibrationWave = 1.0
        }
        withAnimation(.spring(response: 0.34, dampingFraction: 0.72)) {
            squishX = 1.06
            squishY = 0.94
            entranceOpacity = 1.0
            entranceOffsetY = 2
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(210))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.46, dampingFraction: 0.58)) {
                squishX = 1.0
                squishY = 1.0
                entranceOffsetY = 0
            }
        }
    }
}

// MARK: - Compact Visual Micro-Primitives

struct MitosisOrbitBadge: View {
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    var size: CGFloat = 24
    var dotColor: Color = CadenceStudioPalette.electricViolet
    var speed: Double = 2.6

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: reduceMotion || scenePhase != .active)) { context in
            let t = reduceMotion ? 0.45 : context.date.timeIntervalSinceReferenceDate * speed
            Canvas { ctx, sz in
                let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let split = 0.5 - 0.5 * cos(t)
                let radius = min(sz.width, sz.height) * (0.20 - 0.03 * split)
                let sep = min(sz.width, sz.height) * 0.23 * split
                let angle = t * 0.9 - .pi * 0.25

                let dx = CGFloat(cos(angle)) * sep
                let dy = CGFloat(sin(angle)) * sep
                let p1 = CGPoint(x: c.x - dx, y: c.y - dy)
                let p2 = CGPoint(x: c.x + dx, y: c.y + dy)

                ctx.fill(Path(ellipseIn: CGRect(x: p1.x - radius, y: p1.y - radius, width: radius * 2, height: radius * 2)), with: .color(dotColor))
                ctx.fill(Path(ellipseIn: CGRect(x: p2.x - radius, y: p2.y - radius, width: radius * 2, height: radius * 2)), with: .color(dotColor))

                if split > 0.05 && split < 0.58 {
                    let neckW = radius * CGFloat(1.0 - split * 1.1)
                    if neckW > 0.7 {
                        var bridge = Path()
                        bridge.move(to: p1)
                        bridge.addLine(to: p2)
                        ctx.stroke(bridge, with: .color(dotColor), style: StrokeStyle(lineWidth: neckW * 2, lineCap: .round))
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct KineticPulseRing: View {
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    let trigger: Int
    var color: Color = CadenceStudioPalette.electricViolet
    var baseSize: CGFloat = 44

    @State private var expanding = false

    var body: some View {
        Circle()
            .strokeBorder(color.opacity(expanding ? 0 : 0.65), lineWidth: expanding ? 1 : 3.5)
            .frame(width: baseSize, height: baseSize)
            .scaleEffect(expanding ? 1.75 : 0.92)
            .opacity(expanding ? 0 : 1)
            .allowsHitTesting(false)
            .onChange(of: trigger) { _, _ in
                guard !reduceMotion else { return }
                expanding = false
                withAnimation(.easeOut(duration: 0.55)) {
                    expanding = true
                }
            }
            .onAppear { expanding = true }
    }
}
