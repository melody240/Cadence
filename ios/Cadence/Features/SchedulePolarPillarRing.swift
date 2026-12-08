import SwiftUI
import UIKit

// MARK: - Adaptive Calendar Hex Color Utility

enum ScheduleHexColor {
    static func color(hex: String?, fallbackIndex: Int = 0, dark: Bool) -> Color {
        guard let hex, let rgb = parse(hex) else {
            return CadenceStudioPalette.accentCycle(at: fallbackIndex)
        }
        if dark {
            return Color(
                red: min(1.0, rgb.r * 0.84 + 0.18),
                green: min(1.0, rgb.g * 0.84 + 0.18),
                blue: min(1.0, rgb.b * 0.84 + 0.18)
            )
        }
        return Color(red: rgb.r * 0.88, green: rgb.g * 0.88, blue: rgb.b * 0.88)
    }

    static func rgb(hex: String?, fallbackIndex: Int = 0, dark: Bool) -> (Double, Double, Double) {
        if let hex, let parsed = parse(hex) {
            if dark {
                return (min(1.0, parsed.r * 0.84 + 0.18), min(1.0, parsed.g * 0.84 + 0.18), min(1.0, parsed.b * 0.84 + 0.18))
            }
            return (parsed.r * 0.88, parsed.g * 0.88, parsed.b * 0.88)
        }
        let palette: [(Double, Double, Double)] = dark
            ? [
                (129.0 / 255.0, 140.0 / 255.0, 248.0 / 255.0),
                (92.0 / 255.0, 164.0 / 255.0, 255.0 / 255.0),
                (45.0 / 255.0, 212.0 / 255.0, 154.0 / 255.0),
                (251.0 / 255.0, 191.0 / 255.0, 36.0 / 255.0),
            ]
            : [
                (79.0 / 255.0, 70.0 / 255.0, 229.0 / 255.0),
                (47.0 / 255.0, 134.0 / 255.0, 246.0 / 255.0),
                (24.0 / 255.0, 184.0 / 255.0, 126.0 / 255.0),
                (245.0 / 255.0, 158.0 / 255.0, 11.0 / 255.0),
            ]
        return palette[((fallbackIndex % palette.count) + palette.count) % palette.count]
    }

    private static func parse(_ raw: String) -> (r: Double, g: Double, b: Double)? {
        let cleaned = raw.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return nil }
        return (
            Double((value >> 16) & 0xFF) / 255.0,
            Double((value >> 8) & 0xFF) / 255.0,
            Double(value & 0xFF) / 255.0
        )
    }
}

// MARK: - 120Hz Living Polar Pillar Ring Simulation (24 Hourly Radial Pillars)

@MainActor
private final class SchedulePolarPillarSim {
    struct PillarState {
        var heightNorm: Double = 0
        var vHeight: Double = 0
        var focusMix: Double = 0
        var vFocus: Double = 0
        var scale: Double = 1.0
        var vScale: Double = 0
    }

    static let count = 24
    var pillars: [PillarState] = Array(repeating: PillarState(), count: count)
    private var lastTime: TimeInterval?
    private var waveStart: TimeInterval = 0
    private let waveSpan: TimeInterval = 0.56

    func triggerEntranceWave(at now: TimeInterval, reduced: Bool) {
        waveStart = now
        if reduced { return }
        for i in 0..<Self.count {
            pillars[i].heightNorm = 0
            pillars[i].vHeight = 0
            pillars[i].scale = 0.84
            pillars[i].vScale = 0
        }
    }

    func pulseFocus(hour: Int) {
        guard hour >= 0 && hour < Self.count else { return }
        pillars[hour].vScale += 2.8
    }

    private static func springStep(
        value: inout Double,
        velocity: inout Double,
        target: Double,
        omega: Double,
        zeta: Double,
        dt: Double
    ) {
        let force = -omega * omega * (value - target) - 2.0 * zeta * omega * velocity
        velocity += force * dt
        value += velocity * dt
    }

    func advance(
        to now: TimeInterval,
        loads: [ScheduleHourPillarLoad],
        selectedHour: Int?,
        currentHour: Int?,
        reduced: Bool
    ) {
        if reduced {
            for i in 0..<Self.count {
                let load = i < loads.count ? loads[i].loadRatio : 0
                pillars[i].heightNorm = load
                pillars[i].vHeight = 0
                pillars[i].focusMix = (selectedHour == i || (selectedHour == nil && currentHour == i)) ? 1.0 : 0.0
                pillars[i].vFocus = 0
                pillars[i].scale = selectedHour == i ? 1.12 : 1.0
                pillars[i].vScale = 0
            }
            lastTime = now
            return
        }

        let dt: Double = {
            guard let prev = lastTime else { return 1.0 / 120.0 }
            return min(1.0 / 30.0, max(1.0 / 240.0, now - prev))
        }()
        lastTime = now
        let elapsed = max(0.0, now - waveStart)

        for i in 0..<Self.count {
            let delay = (Double(i) / Double(Self.count)) * 0.28
            let released = elapsed >= delay
            let rawLoad = i < loads.count ? loads[i].loadRatio : 0
            let targetHeight = released ? rawLoad : 0.0
            let isSelected = selectedHour == i
            let isCurrent = currentHour == i
            let targetFocus = isSelected ? 1.0 : (isCurrent ? 0.65 : 0.0)
            let targetScale = released ? (isSelected ? 1.16 : (isCurrent ? 1.06 : 1.0)) : 0.86

            var p = pillars[i]
            Self.springStep(value: &p.heightNorm, velocity: &p.vHeight, target: targetHeight, omega: 16.5, zeta: 0.72, dt: dt)
            Self.springStep(value: &p.focusMix, velocity: &p.vFocus, target: targetFocus, omega: 18.0, zeta: 0.78, dt: dt)
            Self.springStep(value: &p.scale, velocity: &p.vScale, target: targetScale, omega: 17.5, zeta: 0.70, dt: dt)
            pillars[i] = p
        }
    }

    func isSettled(at now: TimeInterval, loads: [ScheduleHourPillarLoad], selectedHour: Int?, currentHour: Int?) -> Bool {
        if (now - waveStart) < waveSpan + 0.08 { return false }
        for i in 0..<Self.count {
            let p = pillars[i]
            let targetH = i < loads.count ? loads[i].loadRatio : 0
            let targetF = selectedHour == i ? 1.0 : (currentHour == i ? 0.65 : 0.0)
            if abs(p.heightNorm - targetH) > 0.004 || abs(p.vHeight) > 0.015 { return false }
            if abs(p.focusMix - targetF) > 0.004 || abs(p.vFocus) > 0.015 { return false }
            if abs(p.vScale) > 0.015 { return false }
        }
        return true
    }

    static func angleRadians(for hour: Int) -> Double {
        let step = (Double.pi * 2.0) / Double(count)
        return -Double.pi / 2.0 + Double(hour) * step
    }

    static func hitTestHour(at pt: CGPoint, center: CGPoint, maxR: CGFloat) -> Int? {
        let dx = pt.x - center.x
        let dy = pt.y - center.y
        let dist = hypot(dx, dy)
        guard dist >= maxR * 0.42 && dist <= maxR * 1.12 else { return nil }
        var angle = Double(atan2(dy, dx)) + Double.pi / 2.0
        if angle < 0 { angle += Double.pi * 2.0 }
        let step = (Double.pi * 2.0) / Double(count)
        let idx = Int((angle / step).rounded()) % count
        return max(0, min(count - 1, idx))
    }
}

// MARK: - Open-Stage Floating Polar Pillar Ring Hero (Inspired by RunningDotMatrixRing)

struct SchedulePolarPillarRing: View {
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    let selectedDate: Date
    let now: Date
    let events: [TimelineEvent]
    let loads: [ScheduleHourPillarLoad]
    let selectedHour: Int?
    let isActive: Bool
    let entranceToken: Int
    let onSelectHour: (Int?) -> Void
    let onShiftDay: (Int) -> Void
    let onTapToday: () -> Void

    @State private var sim = SchedulePolarPillarSim()
    @State private var isSimulating = false
    @State private var wakeToken = 0
    @State private var lastScrubHour: Int?

    private var dark: Bool { colorScheme == .dark }
    private var isToday: Bool { Calendar.current.isDate(selectedDate, inSameDayAs: now) }
    private var currentHour: Int? { isToday ? Calendar.current.component(.hour, from: now) : nil }

    private var totalHours: Double {
        loads.reduce(0.0) { $0 + $1.occupiedMinutes } / 60.0
    }

    private var focusedLoad: ScheduleHourPillarLoad? {
        guard let h = selectedHour, h >= 0, h < loads.count else { return nil }
        return loads[h]
    }

    private var auraOffsetUnit: CGSize {
        if let h = selectedHour ?? currentHour {
            let a = SchedulePolarPillarSim.angleRadians(for: h)
            return CGSize(width: cos(a) * 0.22, height: sin(a) * 0.22)
        }
        return .zero
    }

    var body: some View {
        let auraShift = auraOffsetUnit
        let auraKey = "\(SchedulePlannerEngine.dayKey(for: selectedDate))-\(selectedHour ?? -1)"

        TimelineView(.animation(minimumInterval: 1.0 / 120.0, paused: !isSimulating || !isActive || reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate

            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                let center = CGPoint(x: geo.size.width * 0.5, y: geo.size.height * 0.5)
                let maxR = side * 0.49
                let innerR = maxR * 0.50

                ZStack {
                    // 1. Open-stage diffused ambient halo (Zero box, zero offscreen blur)
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    stops: [
                                        .init(color: CadenceStudioPalette.violetAdaptive.opacity(dark ? 0.24 : 0.14), location: 0.0),
                                        .init(color: CadenceStudioPalette.violetAdaptive.opacity(dark ? 0.11 : 0.065), location: 0.48),
                                        .init(color: .clear, location: 1.0),
                                    ],
                                    center: .center,
                                    startRadius: 0,
                                    endRadius: side * 0.48
                                )
                            )
                            .frame(width: side * 0.94, height: side * 0.94)
                            .offset(x: auraShift.width * side, y: auraShift.height * side)

                        Circle()
                            .fill(
                                RadialGradient(
                                    stops: [
                                        .init(color: CadenceStudioPalette.skyBalance.opacity(dark ? 0.16 : 0.09), location: 0.0),
                                        .init(color: .clear, location: 1.0),
                                    ],
                                    center: .center,
                                    startRadius: 0,
                                    endRadius: side * 0.34
                                )
                            )
                            .frame(width: side * 0.68, height: side * 0.68)
                            .offset(x: -auraShift.width * side * 0.45, y: -auraShift.height * side * 0.45 + 10)
                    }
                    .animation(reduceMotion ? nil : .spring(response: 0.58, dampingFraction: 0.80), value: auraKey)
                    .allowsHitTesting(false)

                    // 2. 24 Sculpted Floating Radial Pillars + Cardinal Clock Markers
                    Canvas { ctx, size in
                        sim.advance(
                            to: t,
                            loads: loads,
                            selectedHour: selectedHour,
                            currentHour: currentHour,
                            reduced: reduceMotion
                        )

                        let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                        let baseR = innerR
                        let maxPillarSpan = maxR * 0.38
                        let restingStub = maxR * 0.072
                        let pillarWidth = max(4.2, side * 0.0235)
                        let labelR = maxR * 0.98

                        // Subtle concentric baseline halo ring
                        let guideRect = CGRect(x: c.x - baseR, y: c.y - baseR, width: baseR * 2, height: baseR * 2)
                        ctx.stroke(
                            Path(ellipseIn: guideRect),
                            with: .color(dark ? CadenceStudioPalette.hairline.opacity(0.58) : Color(red: 0.12, green: 0.16, blue: 0.26).opacity(0.11)),
                            lineWidth: 0.85
                        )

                        for hour in 0..<SchedulePolarPillarSim.count {
                            let angle = SchedulePolarPillarSim.angleRadians(for: hour)
                            let p = sim.pillars[hour]
                            let load = hour < loads.count ? loads[hour] : nil
                            let hasEvents = (load?.occupiedMinutes ?? 0) > 1
                            let focus = min(1.0, max(0.0, p.focusMix))

                            // Cardinal clock markers (00, 06, 12, 18)
                            if hour % 6 == 0 {
                                let lx = c.x + CGFloat(cos(angle)) * labelR
                                let ly = c.y + CGFloat(sin(angle)) * labelR
                                ctx.draw(
                                    Text(String(format: "%02d", hour))
                                        .font(.system(size: 9.5, weight: .semibold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.75)),
                                    at: CGPoint(x: lx, y: ly)
                                )
                            }

                            let clampedH = min(1.15, max(0.0, p.heightNorm))
                            let activeLength = restingStub + CGFloat(clampedH) * maxPillarSpan * CGFloat(p.scale)
                            let drawWidth = pillarWidth * CGFloat(0.92 + 0.22 * focus)

                            // Compute adaptive pillar color
                            let pillarColor: Color = {
                                if !hasEvents {
                                    if focus > 0.2 {
                                        return CadenceStudioPalette.violetAdaptive.opacity(0.32 + 0.45 * focus)
                                    }
                                    return dark
                                        ? Color.white.opacity(0.14)
                                        : Color(red: 0.12, green: 0.16, blue: 0.26).opacity(0.155)
                                }
                                let baseRGB = ScheduleHexColor.rgb(hex: load?.accentHex, fallbackIndex: hour / 3, dark: dark)
                                let focusRGB: (Double, Double, Double) = dark
                                    ? (148.0 / 255.0, 158.0 / 255.0, 255.0 / 255.0)
                                    : (79.0 / 255.0, 70.0 / 255.0, 229.0 / 255.0)
                                let r = baseRGB.0 + (focusRGB.0 - baseRGB.0) * focus * 0.55
                                let g = baseRGB.1 + (focusRGB.1 - baseRGB.1) * focus * 0.55
                                let b = baseRGB.2 + (focusRGB.2 - baseRGB.2) * focus * 0.55
                                return Color(red: r, green: g, blue: b, opacity: 0.78 + 0.22 * focus)
                            }()

                            // Draw sculpted rounded pillar rotated radially around ring center
                            var pillarCtx = ctx
                            pillarCtx.translateBy(x: c.x, y: c.y)
                            pillarCtx.rotate(by: .radians(angle))

                            let pillarRect = CGRect(
                                x: baseR + 2.5,
                                y: -drawWidth * 0.5,
                                width: activeLength,
                                height: drawWidth
                            )
                            let pillarPath = Path(roundedRect: pillarRect, cornerRadius: drawWidth * 0.5)
                            pillarCtx.fill(pillarPath, with: .color(pillarColor))

                            // Luminous crest dot at pillar tip for scheduled or focused hours
                            if hasEvents || focus > 0.5 {
                                let tipX = baseR + 2.5 + activeLength - drawWidth * 0.5
                                let crestR = drawWidth * (focus > 0.5 ? 0.62 : 0.44)
                                let crestRect = CGRect(x: tipX - crestR, y: -crestR, width: crestR * 2, height: crestR * 2)
                                pillarCtx.fill(
                                    Path(ellipseIn: crestRect),
                                    with: .color(Color.white.opacity(dark ? 0.45 : 0.55))
                                )
                            }

                            // Inner current-hour indicator dot
                            if currentHour == hour {
                                let dotR: CGFloat = 3.0
                                let dotX = baseR - 7.5
                                let dotRect = CGRect(x: dotX - dotR, y: -dotR, width: dotR * 2, height: dotR * 2)
                                pillarCtx.fill(Path(ellipseIn: dotRect), with: .color(CadenceStudioPalette.electricViolet))
                            }
                        }
                    }
                    .contentShape(Circle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if let hour = SchedulePolarPillarSim.hitTestHour(at: value.location, center: center, maxR: maxR) {
                                    if lastScrubHour != hour {
                                        lastScrubHour = hour
                                        sim.pulseFocus(hour: hour)
                                        onSelectHour(hour)
                                        wakeSimulation()
                                    }
                                }
                            }
                            .onEnded { value in
                                let dist = hypot(value.location.x - center.x, value.location.y - center.y)
                                if dist < innerR * 0.88 && abs(value.translation.width) < 8 && abs(value.translation.height) < 8 {
                                    onSelectHour(nil)
                                    wakeSimulation()
                                }
                                lastScrubHour = nil
                            }
                    )

                    // 3. Hollow Center Minimalist Readout (Zero AI Filler)
                    VStack(spacing: 4) {
                        if let h = selectedHour, let load = focusedLoad {
                            Text(String(format: "%02d:00", h))
                                .font(.caption.monospacedDigit().weight(.bold))
                                .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                                .contentTransition(.numericText())
                            Text(load.leadEventTitle ?? "空闲")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(CadenceStudioPalette.ink)
                                .lineLimit(1)
                                .frame(maxWidth: innerR * 1.55)
                            if load.eventCount > 0 {
                                Text("\(Int(load.occupiedMinutes.rounded())) 分钟")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                            }
                        } else {
                            HStack(spacing: 6) {
                                Button {
                                    onShiftDay(-1)
                                } label: {
                                    CadenceMorphIcon(.chevronLeft, size: 10, strokeWidth: 2.2, spring: .snappy)
                                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                        .frame(width: 22, height: 22)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    onTapToday()
                                } label: {
                                    Text(shortDateTitle)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(isToday ? CadenceStudioPalette.violetAdaptive : CadenceStudioPalette.secondaryInk)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    onShiftDay(1)
                                } label: {
                                    CadenceMorphIcon(.chevronRight, size: 10, strokeWidth: 2.2, spring: .snappy)
                                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                        .frame(width: 22, height: 22)
                                }
                                .buttonStyle(.plain)
                            }

                            if events.isEmpty {
                                Text("空闲")
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(CadenceStudioPalette.ink)
                            } else {
                                Text("\(events.count) 项")
                                    .font(.title2.monospacedDigit().weight(.bold))
                                    .foregroundStyle(CadenceStudioPalette.ink)
                                    .contentTransition(.numericText())
                                if totalHours > 0.05 {
                                    Text(formattedTotalHours)
                                        .font(.caption2.monospacedDigit().weight(.medium))
                                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                        .contentTransition(.numericText())
                                }
                            }
                        }
                    }
                    .frame(width: innerR * 1.72)
                }
            }
        }
        .frame(height: 244)
        .onAppear {
            sim.triggerEntranceWave(at: Date().timeIntervalSinceReferenceDate, reduced: reduceMotion)
            wakeSimulation()
        }
        .onChange(of: entranceToken) { _, _ in
            sim.triggerEntranceWave(at: Date().timeIntervalSinceReferenceDate, reduced: reduceMotion)
            wakeSimulation()
        }
        .onChange(of: selectedDate) { _, _ in
            sim.triggerEntranceWave(at: Date().timeIntervalSinceReferenceDate, reduced: reduceMotion)
            wakeSimulation()
        }
        .onChange(of: events.count) { _, _ in
            wakeSimulation()
        }
        .onChange(of: selectedHour) { _, _ in
            wakeSimulation()
        }
        .task(id: wakeToken) {
            guard isSimulating, !reduceMotion else { return }
            while !Task.isCancelled && isSimulating {
                try? await Task.sleep(for: .milliseconds(160))
                guard !Task.isCancelled else { break }
                if sim.isSettled(
                    at: Date().timeIntervalSinceReferenceDate,
                    loads: loads,
                    selectedHour: selectedHour,
                    currentHour: currentHour
                ) {
                    isSimulating = false
                    break
                }
            }
        }
    }

    private func wakeSimulation() {
        guard !reduceMotion else { return }
        isSimulating = true
        wakeToken &+= 1
    }

    private var shortDateTitle: String {
        let cal = Calendar.current
        if cal.isDateInToday(selectedDate) { return "今天" }
        if cal.isDateInTomorrow(selectedDate) { return "明天" }
        if cal.isDateInYesterday(selectedDate) { return "昨天" }
        return StudioDateFormatters.monthDayCN.string(from: selectedDate)
    }

    private var formattedTotalHours: String {
        if totalHours < 1.0 {
            return "\(Int((totalHours * 60).rounded())) 分钟"
        }
        return String(format: "%.1f 小时", totalHours)
    }
}
