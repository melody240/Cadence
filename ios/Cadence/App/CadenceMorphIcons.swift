import SwiftUI

// MARK: - Morphicons-Inspired Native SwiftUI Vector Morphing Engine
//
// Faithful native Swift port of Morphicons' core pipeline:
// 1. Uniform arc-length polyline resampling on a 24x24 canonical stroke viewBox.
// 2. Closed-form 2D Procrustes similarity alignment per stroke (automatic emergent
//    rotations like chevron 180°, plus -> xmark 45°, wind -> xmark swirl) with
//    optimal stroke-to-stroke pairing & centroid bloom/collapse for unmatched strokes.
// 3. Damped harmonic oscillator spring (x'' = k(1 - x) - c*x') integrated at 240 Hz
//    semi-implicit Euler substeps, featuring exact Morphicons presets (.snappy,
//    .smooth, .bouncy) and seamless mid-flight interruption from live intermediate shapes.

struct MorphSpring: Equatable, Sendable {
    let stiffness: Double // k
    let damping: Double   // c

    /// Fast, responsive motion with subtle micro-overshoot (k = 420, c = 30, ζ ≈ 0.73).
    static let snappy = MorphSpring(stiffness: 420, damping: 30)
    /// Critically damped, serene zero-overshoot motion (k = 170, c = 26, ζ = 1.00).
    static let smooth = MorphSpring(stiffness: 170, damping: 26)
    /// Playful, lively spring bounce (k = 300, c = 14, ζ ≈ 0.40).
    static let bouncy = MorphSpring(stiffness: 300, damping: 14)
}

// MARK: - Canonical 24×24 Stroke Primitives

struct MorphStroke: Equatable, Sendable {
    let points: [CGPoint]
    let closed: Bool
    let isDot: Bool

    init(points: [CGPoint], closed: Bool = false, isDot: Bool = false) {
        self.points = points
        self.closed = closed
        self.isDot = isDot
    }

    static func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) -> MorphStroke {
        MorphStroke(points: [CGPoint(x: x1, y: y1), CGPoint(x: x2, y: y2)])
    }

    static func poly(_ coords: [(CGFloat, CGFloat)], closed: Bool = false) -> MorphStroke {
        MorphStroke(points: coords.map { CGPoint(x: $0.0, y: $0.1) }, closed: closed)
    }

    static func dot(_ x: CGFloat, _ y: CGFloat) -> MorphStroke {
        MorphStroke(points: [CGPoint(x: x, y: y), CGPoint(x: x + 0.01, y: y)], closed: false, isDot: true)
    }

    static func circle(cx: CGFloat, cy: CGFloat, r: CGFloat, steps: Int = 24) -> MorphStroke {
        var pts: [CGPoint] = []
        pts.reserveCapacity(steps + 1)
        for i in 0...steps {
            let a = (CGFloat(i) / CGFloat(steps)) * .pi * 2.0 - .pi * 0.5
            pts.append(CGPoint(x: cx + cos(a) * r, y: cy + sin(a) * r))
        }
        return MorphStroke(points: pts, closed: true)
    }

    static func arc(cx: CGFloat, cy: CGFloat, r: CGFloat, startDeg: CGFloat, endDeg: CGFloat, steps: Int = 18) -> MorphStroke {
        var pts: [CGPoint] = []
        pts.reserveCapacity(steps + 1)
        let s = startDeg * .pi / 180.0
        let e = endDeg * .pi / 180.0
        for i in 0...steps {
            let u = CGFloat(i) / CGFloat(steps)
            let a = s + (e - s) * u
            pts.append(CGPoint(x: cx + cos(a) * r, y: cy + sin(a) * r))
        }
        return MorphStroke(points: pts, closed: false)
    }

    static func quad(_ p0: (CGFloat, CGFloat), _ ctrl: (CGFloat, CGFloat), _ p1: (CGFloat, CGFloat), steps: Int = 16) -> MorphStroke {
        var pts: [CGPoint] = []
        pts.reserveCapacity(steps + 1)
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let mt = 1 - t
            let x = mt * mt * p0.0 + 2 * mt * t * ctrl.0 + t * t * p1.0
            let y = mt * mt * p0.1 + 2 * mt * t * ctrl.1 + t * t * p1.1
            pts.append(CGPoint(x: x, y: y))
        }
        return MorphStroke(points: pts, closed: false)
    }

    static func roundedRect(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, r: CGFloat) -> MorphStroke {
        let rr = min(r, min(w, h) * 0.5)
        var pts: [CGPoint] = []
        func appendArc(cx: CGFloat, cy: CGFloat, start: CGFloat, end: CGFloat) {
            let steps = 5
            for i in 0...steps {
                let a = start + (end - start) * (CGFloat(i) / CGFloat(steps))
                pts.append(CGPoint(x: cx + cos(a) * rr, y: cy + sin(a) * rr))
            }
        }
        appendArc(cx: x + w - rr, cy: y + rr, start: -.pi / 2, end: 0)
        appendArc(cx: x + w - rr, cy: y + h - rr, start: 0, end: .pi / 2)
        appendArc(cx: x + rr, cy: y + h - rr, start: .pi / 2, end: .pi)
        appendArc(cx: x + rr, cy: y + rr, start: .pi, end: .pi * 1.5)
        if let first = pts.first { pts.append(first) }
        return MorphStroke(points: pts, closed: true)
    }
}

// MARK: - Curated Stroke Icon Vocabulary (24×24 ViewBox)

enum CadenceMorphGlyph: Hashable, Sendable {
    // Directional & Disclosure
    case chevronDown
    case chevronUp
    case chevronLeft
    case chevronLeftNudge
    case chevronRight
    case chevronRightNudge
    case chevronsUpDown
    case chevronsUpDownActive

    // Actions & State Morphs
    case empty
    case plus
    case plusRotated
    case xmark
    case xmarkCircle
    case check
    case circleEmpty
    case checkboxEmpty
    case checkboxChecked
    case wind
    case arrowBack
    case arrowBackNudge
    case sliders
    case slidersActive
    case filter
    case filterActive
    case search
    case searchActive
    case bookClosed
    case bookOpen
    case viewfinder
    case viewfinderFocus
    case filePlus
    case share
    case trash
    case shield

    // Module / Navigation Morphs (Rest & Active Kinetic States)
    case run
    case runActive
    case moon
    case moonActive
    case pulse
    case pulseActive
    case sparkle
    case sparkleActive
    case sentenceLines
    case sentenceLinesActive
    case examDoc
    case examDocActive
    case timelineClock
    case timelineClockActive
    case bell
    case bellRing
    case alarm
    case alarmRing
    case calendarGrid
    case calendarGridActive

    var strokes: [MorphStroke] {
        switch self {
        // MARK: Chevrons
        case .chevronDown:
            return [.poly([(6, 9), (12, 15), (18, 9)])]
        case .chevronUp:
            return [.poly([(6, 15), (12, 9), (18, 15)])]
        case .chevronLeft:
            return [.poly([(15, 6), (9, 12), (15, 18)])]
        case .chevronLeftNudge:
            return [.poly([(12.5, 6), (6.5, 12), (12.5, 18)])]
        case .chevronRight:
            return [.poly([(9, 6), (15, 12), (9, 18)])]
        case .chevronRightNudge:
            return [.poly([(11.5, 6), (17.5, 12), (11.5, 18)])]
        case .chevronsUpDown:
            return [
                .poly([(7.5, 9), (12, 4.5), (16.5, 9)]),
                .poly([(7.5, 15), (12, 19.5), (16.5, 15)]),
            ]
        case .chevronsUpDownActive:
            return [
                .poly([(7.5, 7.5), (12, 3), (16.5, 7.5)]),
                .poly([(7.5, 16.5), (12, 21), (16.5, 16.5)]),
            ]

        // MARK: Plus / Close / Check / Checkbox
        case .empty:
            return []
        case .plus:
            return [
                .line(12, 5, 12, 19),
                .line(5, 12, 19, 12),
            ]
        case .plusRotated:
            return [
                .line(15.5, 5.9, 8.5, 18.1),
                .line(5.9, 8.5, 18.1, 15.5),
            ]
        case .xmark:
            return [
                .line(6.5, 6.5, 17.5, 17.5),
                .line(17.5, 6.5, 6.5, 17.5),
            ]
        case .xmarkCircle:
            return [
                .circle(cx: 12, cy: 12, r: 9),
                .line(9, 9, 15, 15),
                .line(15, 9, 9, 15),
            ]
        case .check:
            return [.poly([(5, 12.8), (10, 17.5), (19, 7.5)])]
        case .circleEmpty:
            return [.circle(cx: 12, cy: 12, r: 8.5)]
        case .checkboxEmpty:
            return [.roundedRect(x: 4, y: 4, w: 16, h: 16, r: 4.5)]
        case .checkboxChecked:
            return [
                .roundedRect(x: 4, y: 4, w: 16, h: 16, r: 4.5),
                .poly([(8.2, 12.4), (11, 15.2), (16.2, 9.4)]),
            ]

        // MARK: Wind (Breathing) & Return Arrow
        case .wind:
            return [
                .poly([(3.5, 9), (14.5, 9), (16.8, 7.2), (16.5, 5.4), (14.6, 5.0)]),
                .poly([(3.5, 13), (18.5, 13), (20.4, 14.7), (20.0, 16.8), (18.0, 17.2)]),
                .poly([(3.5, 17), (11.5, 17), (13.3, 18.4), (12.8, 20.0)]),
            ]
        case .arrowBack:
            return [
                .poly([(9, 7), (4.5, 11.5), (9, 16)]),
                .poly([(5, 11.5), (15.5, 11.5), (18.8, 13.0), (19.5, 16.0), (17.8, 18.5), (14.5, 19)]),
            ]
        case .arrowBackNudge:
            return [
                .poly([(7.5, 7), (3.0, 11.5), (7.5, 16)]),
                .poly([(3.5, 11.5), (15.0, 11.5), (18.5, 13.0), (19.2, 16.0), (17.5, 18.5), (14.0, 19)]),
            ]

        // MARK: Sliders / Filter / Search
        case .sliders:
            return [
                .line(4, 7, 20, 7),
                .line(4, 12, 20, 12),
                .line(4, 17, 20, 17),
                .circle(cx: 9, cy: 7, r: 1.8, steps: 14),
                .circle(cx: 15, cy: 12, r: 1.8, steps: 14),
                .circle(cx: 10, cy: 17, r: 1.8, steps: 14),
            ]
        case .slidersActive:
            return [
                .line(4, 7, 20, 7),
                .line(4, 12, 20, 12),
                .line(4, 17, 20, 17),
                .circle(cx: 15, cy: 7, r: 1.8, steps: 14),
                .circle(cx: 9, cy: 12, r: 1.8, steps: 14),
                .circle(cx: 15, cy: 17, r: 1.8, steps: 14),
            ]
        case .filter:
            return [
                .line(4, 7, 20, 7),
                .line(7, 12, 17, 12),
                .line(10, 17, 14, 17),
            ]
        case .filterActive:
            return [
                .poly([(4, 6), (20, 6), (14, 13), (14, 18.5), (10, 16.8), (10, 13), (4, 6)], closed: true),
            ]
        case .search:
            return [
                .circle(cx: 11, cy: 11, r: 6.5),
                .line(15.8, 15.8, 20, 20),
            ]
        case .searchActive:
            return [
                .circle(cx: 10.5, cy: 10.5, r: 7.2),
                .line(15.8, 15.8, 20.5, 20.5),
            ]

        // MARK: Book / Viewfinder / File / Share / Trash / Shield
        case .bookClosed:
            return [
                .roundedRect(x: 5.5, y: 3.5, w: 13, h: 17, r: 2.2),
                .line(9, 3.8, 9, 20.2),
                .line(12.2, 8.5, 15.8, 8.5),
            ]
        case .bookOpen:
            return [
                .poly([(12, 6.5), (7.5, 4.5), (3.5, 5.2), (3.5, 18.5), (7.5, 17.8), (12, 19.5)]),
                .poly([(12, 6.5), (16.5, 4.5), (20.5, 5.2), (20.5, 18.5), (16.5, 17.8), (12, 19.5)]),
                .line(12, 6.5, 12, 19.5),
            ]
        case .viewfinder:
            return [
                .poly([(4, 8.5), (4, 5.2), (5.2, 4), (8.5, 4)]),
                .poly([(15.5, 4), (18.8, 4), (20, 5.2), (20, 8.5)]),
                .poly([(20, 15.5), (20, 18.8), (18.8, 20), (15.5, 20)]),
                .poly([(8.5, 20), (5.2, 20), (4, 18.8), (4, 15.5)]),
                .line(8.5, 10, 15.5, 10),
                .line(8.5, 14, 13.5, 14),
            ]
        case .viewfinderFocus:
            return [
                .poly([(5.5, 9), (5.5, 6.3), (6.3, 5.5), (9, 5.5)]),
                .poly([(15, 5.5), (17.7, 5.5), (18.5, 6.3), (18.5, 9)]),
                .poly([(18.5, 15), (18.5, 17.7), (17.7, 18.5), (15, 18.5)]),
                .poly([(9, 18.5), (6.3, 18.5), (5.5, 17.7), (5.5, 15)]),
                .line(8.5, 10.5, 15.5, 10.5),
                .line(8.5, 13.5, 15.5, 13.5),
            ]
        case .filePlus:
            return [
                .poly([(6, 3.5), (14, 3.5), (18.5, 8), (18.5, 20.5), (6, 20.5)], closed: true),
                .poly([(14, 3.5), (14, 8), (18.5, 8)]),
                .line(12.2, 11.5, 12.2, 16.5),
                .line(9.7, 14, 14.7, 14),
            ]
        case .share:
            return [
                .poly([(8.5, 8), (12, 4.5), (15.5, 8)]),
                .line(12, 4.5, 12, 15),
                .poly([(5, 13.5), (5, 18.8), (6.2, 20), (17.8, 20), (19, 18.8), (19, 13.5)]),
            ]
        case .trash:
            return [
                .line(4.5, 7, 19.5, 7),
                .poly([(9, 7), (9.6, 4.5), (14.4, 4.5), (15, 7)]),
                .poly([(6.5, 7), (7.5, 19.5), (16.5, 19.5), (17.5, 7)]),
                .line(10.2, 10.5, 10.2, 16),
                .line(13.8, 10.5, 13.8, 16),
            ]
        case .shield:
            return [
                .poly([(12, 3.5), (19, 6.2), (18.5, 13), (12, 20.5), (5.5, 13), (5, 6.2)], closed: true),
                .poly([(9.2, 12.2), (11.2, 14.2), (15.2, 10.0)]),
            ]

        // MARK: Module Switcher Kinetic Glyphs
        case .run:
            return [
                .circle(cx: 15.5, cy: 5.5, r: 2.0, steps: 14),
                .poly([(8, 10.5), (12, 9), (15.2, 11.8), (18.5, 10.5)]),
                .poly([(13, 10.2), (10.5, 14.5), (6.2, 16.8)]),
                .poly([(10.5, 14.5), (14.2, 15.8), (13.2, 20)]),
            ]
        case .runActive:
            return [
                .circle(cx: 16.8, cy: 5.0, r: 2.0, steps: 14),
                .poly([(9, 9.5), (13.2, 8.6), (16.2, 11.4), (19.8, 10.0)]),
                .poly([(13.8, 9.8), (11.2, 14.0), (5.2, 15.2)]),
                .poly([(11.2, 14.0), (15.4, 15.2), (16.0, 20.0)]),
            ]
        case .moon:
            return [
                .arc(cx: 12.5, cy: 12.2, r: 7.4, startDeg: 62, endDeg: 325, steps: 22),
                .arc(cx: 15.8, cy: 8.8, r: 5.6, startDeg: 100, endDeg: 215, steps: 14),
            ]
        case .moonActive:
            return [
                .arc(cx: 12.0, cy: 12.6, r: 7.4, startDeg: 48, endDeg: 312, steps: 22),
                .arc(cx: 15.2, cy: 9.0, r: 5.4, startDeg: 88, endDeg: 205, steps: 14),
                .line(18.5, 4.2, 18.5, 7.6),
                .line(16.8, 5.9, 20.2, 5.9),
            ]
        case .pulse:
            return [
                .poly([(3.5, 12.5), (7.5, 12.5), (9.8, 7.2), (12.8, 17.5), (15.5, 10.5), (17.2, 12.5), (20.5, 12.5)]),
            ]
        case .pulseActive:
            return [
                .poly([(3.0, 12.5), (7.0, 12.5), (9.6, 5.2), (12.8, 19.2), (15.8, 9.0), (17.6, 12.5), (21.0, 12.5)]),
            ]
        case .sparkle:
            return [
                .poly([(12, 4), (13.8, 10.2), (20, 12), (13.8, 13.8), (12, 20), (10.2, 13.8), (4, 12), (10.2, 10.2)], closed: true),
            ]
        case .sparkleActive:
            return [
                .poly([(12, 3.2), (14.4, 9.6), (20.8, 12), (14.4, 14.4), (12, 20.8), (9.6, 14.4), (3.2, 12), (9.6, 9.6)], closed: true),
            ]
        case .sentenceLines:
            return [
                .line(4.5, 7.5, 19.5, 7.5),
                .line(4.5, 12, 16.5, 12),
                .line(4.5, 16.5, 12.5, 16.5),
            ]
        case .sentenceLinesActive:
            return [
                .line(4.5, 7.5, 19.5, 7.5),
                .line(4.5, 12, 19.5, 12),
                .line(4.5, 16.5, 15.5, 16.5),
            ]
        case .examDoc:
            return [
                .roundedRect(x: 5.5, y: 3.5, w: 13, h: 17, r: 2.2),
                .line(9, 9, 15, 9),
                .line(9, 13, 15, 13),
                .line(9, 16.8, 12.5, 16.8),
            ]
        case .examDocActive:
            return [
                .roundedRect(x: 5.5, y: 3.5, w: 13, h: 17, r: 2.2),
                .line(9, 8.8, 15, 8.8),
                .poly([(9.2, 14.0), (11.2, 16.0), (15.2, 11.8)]),
            ]
        case .timelineClock:
            return [
                .circle(cx: 12, cy: 12, r: 8.2),
                .poly([(12, 7.5), (12, 12.2), (15.4, 14.2)]),
            ]
        case .timelineClockActive:
            return [
                .circle(cx: 12, cy: 12, r: 8.2),
                .poly([(12, 7.2), (12, 12.0), (16.4, 11.2)]),
            ]
        case .bell:
            return [
                .poly([(6.5, 15.5), (6.5, 10.5), (8.2, 6.6), (12, 5.2), (15.8, 6.6), (17.5, 10.5), (17.5, 15.5)]),
                .line(4.8, 15.8, 19.2, 15.8),
                .arc(cx: 12, cy: 16.4, r: 2.5, startDeg: 18, endDeg: 162, steps: 10),
            ]
        case .bellRing:
            return [
                .poly([(6.2, 15.0), (7.0, 10.2), (9.2, 6.6), (13.0, 5.6), (16.4, 7.6), (17.6, 11.6), (17.2, 16.2)]),
                .line(4.6, 15.0, 18.8, 16.8),
                .arc(cx: 11.6, cy: 16.6, r: 2.5, startDeg: 25, endDeg: 170, steps: 10),
                .arc(cx: 12, cy: 11.5, r: 9.2, startDeg: -42, endDeg: -8, steps: 8),
                .arc(cx: 12, cy: 11.5, r: 9.2, startDeg: 188, endDeg: 222, steps: 8),
            ]
        case .alarm:
            return [
                .circle(cx: 12, cy: 13, r: 7.2),
                .poly([(12, 9.2), (12, 13.2), (14.8, 14.8)]),
                .line(5.2, 5.6, 8.2, 4.0),
                .line(18.8, 5.6, 15.8, 4.0),
            ]
        case .alarmRing:
            return [
                .circle(cx: 12, cy: 13, r: 7.2),
                .poly([(12, 8.8), (12, 13.0), (15.6, 12.2)]),
                .line(4.2, 6.4, 7.6, 3.6),
                .line(19.8, 6.4, 16.4, 3.6),
                .line(6.5, 19.2, 5.0, 20.6),
                .line(17.5, 19.2, 19.0, 20.6),
            ]
        case .calendarGrid:
            return [
                .roundedRect(x: 4, y: 5.5, w: 16, h: 14.5, r: 3.2),
                .line(4.5, 10, 19.5, 10),
                .line(8.5, 3.5, 8.5, 7),
                .line(15.5, 3.5, 15.5, 7),
            ]
        case .calendarGridActive:
            return [
                .roundedRect(x: 4, y: 5.5, w: 16, h: 14.5, r: 3.2),
                .line(4.5, 10, 19.5, 10),
                .line(8.5, 3.2, 8.5, 7),
                .line(15.5, 3.2, 15.5, 7),
                .circle(cx: 12, cy: 14.8, r: 1.8, steps: 14),
            ]
        }
    }
}

// MARK: - Closed-Form 2D Procrustes Geometry & Stroke Alignment

private enum MorphMath {
    static let sampleCount = 26

    struct ResampledStroke: Sendable {
        let points: [CGPoint]
        let centroid: CGPoint
        let closed: Bool
        let alpha: Double
    }

    struct AlignedPair: Sendable {
        let srcCentroid: CGPoint
        let dstCentroid: CGPoint
        let srcLocal: [CGPoint]
        let dstLocalUnrotated: [CGPoint]
        let angle: CGFloat
        let closed: Bool
        let srcAlpha: Double
        let dstAlpha: Double

        func evaluate(at t: CGFloat) -> ResampledStroke {
            let cx = srcCentroid.x + (dstCentroid.x - srcCentroid.x) * t
            let cy = srcCentroid.y + (dstCentroid.y - srcCentroid.y) * t
            let theta = angle * t
            let cosT = cos(theta)
            let sinT = sin(theta)

            var out: [CGPoint] = []
            out.reserveCapacity(srcLocal.count)
            for i in 0..<srcLocal.count {
                let lx = srcLocal[i].x + (dstLocalUnrotated[i].x - srcLocal[i].x) * t
                let ly = srcLocal[i].y + (dstLocalUnrotated[i].y - srcLocal[i].y) * t
                let rx = lx * cosT - ly * sinT
                let ry = lx * sinT + ly * cosT
                out.append(CGPoint(x: cx + rx, y: cy + ry))
            }
            let clampedAlpha = max(0.0, min(1.0, srcAlpha + (dstAlpha - srcAlpha) * Double(t)))
            return ResampledStroke(points: out, centroid: CGPoint(x: cx, y: cy), closed: closed, alpha: clampedAlpha)
        }
    }

    struct Plan: Sendable {
        let pairs: [AlignedPair]

        func evaluate(at progress: Double) -> [ResampledStroke] {
            let t = CGFloat(progress)
            return pairs.map { $0.evaluate(at: t) }
        }
    }

    static func resample(_ strokes: [MorphStroke]) -> [ResampledStroke] {
        strokes.map { stroke in
            let pts = resamplePolyline(stroke.points, count: sampleCount)
            return ResampledStroke(points: pts, centroid: centroid(of: pts), closed: stroke.closed, alpha: 1.0)
        }
    }

    static func resamplePolyline(_ input: [CGPoint], count: Int) -> [CGPoint] {
        guard !input.isEmpty else {
            return Array(repeating: CGPoint(x: 12, y: 12), count: count)
        }
        guard input.count >= 2 else {
            return Array(repeating: input[0], count: count)
        }

        var lengths: [CGFloat] = [0]
        lengths.reserveCapacity(input.count)
        var total: CGFloat = 0
        for i in 1..<input.count {
            total += hypot(input[i].x - input[i - 1].x, input[i].y - input[i - 1].y)
            lengths.append(total)
        }

        guard total > 0.0001 else {
            return Array(repeating: input[0], count: count)
        }

        var out: [CGPoint] = []
        out.reserveCapacity(count)
        var seg = 0
        for i in 0..<count {
            let targetDist = (CGFloat(i) / CGFloat(max(1, count - 1))) * total
            while seg < input.count - 2 && lengths[seg + 1] < targetDist {
                seg += 1
            }
            let segLen = max(0.0001, lengths[seg + 1] - lengths[seg])
            let frac = min(1, max(0, (targetDist - lengths[seg]) / segLen))
            let a = input[seg]
            let b = input[seg + 1]
            out.append(CGPoint(x: a.x + (b.x - a.x) * frac, y: a.y + (b.y - a.y) * frac))
        }
        return out
    }

    static func centroid(of pts: [CGPoint]) -> CGPoint {
        guard !pts.isEmpty else { return CGPoint(x: 12, y: 12) }
        var sx: CGFloat = 0
        var sy: CGFloat = 0
        for p in pts {
            sx += p.x
            sy += p.y
        }
        let inv = 1.0 / CGFloat(pts.count)
        return CGPoint(x: sx * inv, y: sy * inv)
    }

    /// Closed-form 2D Procrustes alignment between two resampled strokes (automatically extracts rotation & orientation).
    private static func alignPair(_ src: ResampledStroke, _ dst: ResampledStroke) -> (pair: AlignedPair, cost: CGFloat) {
        let sc = src.centroid
        let dc = dst.centroid
        let pLocal = src.points.map { CGPoint(x: $0.x - sc.x, y: $0.y - sc.y) }
        let qForward = dst.points.map { CGPoint(x: $0.x - dc.x, y: $0.y - dc.y) }
        let qReversed = Array(qForward.reversed())

        func solve(_ qLocal: [CGPoint]) -> (angle: CGFloat, unrotated: [CGPoint], residual: CGFloat) {
            var a: CGFloat = 0
            var b: CGFloat = 0
            for i in 0..<pLocal.count {
                a += pLocal[i].x * qLocal[i].x + pLocal[i].y * qLocal[i].y
                b += pLocal[i].x * qLocal[i].y - pLocal[i].y * qLocal[i].x
            }
            let theta = (abs(a) < 0.0001 && abs(b) < 0.0001) ? 0 : atan2(b, a)
            let cosM = cos(-theta)
            let sinM = sin(-theta)
            var unrotated: [CGPoint] = []
            unrotated.reserveCapacity(qLocal.count)
            var residual: CGFloat = 0
            for i in 0..<qLocal.count {
                let ux = qLocal[i].x * cosM - qLocal[i].y * sinM
                let uy = qLocal[i].x * sinM + qLocal[i].y * cosM
                unrotated.append(CGPoint(x: ux, y: uy))
                let dx = pLocal[i].x - ux
                let dy = pLocal[i].y - uy
                residual += dx * dx + dy * dy
            }
            return (theta, unrotated, residual)
        }

        let fwd = solve(qForward)
        let rev = solve(qReversed)
        let best = rev.residual < fwd.residual ? rev : fwd
        let centroidDist = hypot(dc.x - sc.x, dc.y - sc.y)
        let cost = centroidDist * centroidDist * 3.0 + best.residual / CGFloat(max(1, pLocal.count))

        let pair = AlignedPair(
            srcCentroid: sc,
            dstCentroid: dc,
            srcLocal: pLocal,
            dstLocalUnrotated: best.unrotated,
            angle: best.angle,
            closed: dst.closed,
            srcAlpha: src.alpha,
            dstAlpha: dst.alpha
        )
        return (pair, cost)
    }

    private static func collapsedStroke(at point: CGPoint, closed: Bool, alpha: Double) -> ResampledStroke {
        ResampledStroke(
            points: Array(repeating: point, count: sampleCount),
            centroid: point,
            closed: closed,
            alpha: alpha
        )
    }

    static func makePlan(from rawSource: [ResampledStroke], to rawTarget: [ResampledStroke]) -> Plan {
        let src = rawSource.filter { $0.alpha > 0.02 }
        let dst = rawTarget

        guard !src.isEmpty || !dst.isEmpty else { return Plan(pairs: []) }
        if src.isEmpty {
            let pairs = dst.map { target in
                alignPair(collapsedStroke(at: target.centroid, closed: target.closed, alpha: 0), target).pair
            }
            return Plan(pairs: pairs)
        }
        if dst.isEmpty {
            let pairs = src.map { source in
                alignPair(source, collapsedStroke(at: source.centroid, closed: source.closed, alpha: 0)).pair
            }
            return Plan(pairs: pairs)
        }

        var usedSrc = Set<Int>()
        var usedDst = Set<Int>()
        var candidates: [(si: Int, di: Int, pair: AlignedPair, cost: CGFloat)] = []
        candidates.reserveCapacity(src.count * dst.count)

        for si in 0..<src.count {
            for di in 0..<dst.count {
                let res = alignPair(src[si], dst[di])
                candidates.append((si, di, res.pair, res.cost))
            }
        }
        candidates.sort { $0.cost < $1.cost }

        var pairs: [AlignedPair] = []
        for item in candidates {
            if !usedSrc.contains(item.si) && !usedDst.contains(item.di) {
                usedSrc.insert(item.si)
                usedDst.insert(item.di)
                pairs.append(item.pair)
            }
        }

        // Collapse unmatched source strokes into nearest destination centroid
        for si in 0..<src.count where !usedSrc.contains(si) {
            let nearest = dst.min {
                hypot($0.centroid.x - src[si].centroid.x, $0.centroid.y - src[si].centroid.y)
                    < hypot($1.centroid.x - src[si].centroid.x, $1.centroid.y - src[si].centroid.y)
            }
            let anchor = nearest?.centroid ?? src[si].centroid
            pairs.append(alignPair(src[si], collapsedStroke(at: anchor, closed: src[si].closed, alpha: 0)).pair)
        }

        // Bloom unmatched destination strokes out from nearest source centroid
        for di in 0..<dst.count where !usedDst.contains(di) {
            let nearest = src.min {
                hypot($0.centroid.x - dst[di].centroid.x, $0.centroid.y - dst[di].centroid.y)
                    < hypot($1.centroid.x - dst[di].centroid.x, $1.centroid.y - dst[di].centroid.y)
            }
            let anchor = nearest?.centroid ?? dst[di].centroid
            pairs.append(alignPair(collapsedStroke(at: anchor, closed: dst[di].closed, alpha: 0), dst[di]).pair)
        }

        return Plan(pairs: pairs)
    }
}

// MARK: - Interruptible 240Hz Spring Morph Controller

@MainActor
private final class MorphIconController {
    private(set) var targetGlyph: CadenceMorphGlyph
    private(set) var plan: MorphMath.Plan
    private(set) var x: Double = 1.0
    private(set) var velocity: Double = 0.0
    private(set) var lastTime: TimeInterval?
    private(set) var isAnimating: Bool = false

    init(initial: CadenceMorphGlyph) {
        self.targetGlyph = initial
        let strokes = MorphMath.resample(initial.strokes)
        self.plan = MorphMath.makePlan(from: strokes, to: strokes)
    }

    func morph(to next: CadenceMorphGlyph, reduced: Bool) {
        guard next != targetGlyph else { return }
        targetGlyph = next
        let dst = MorphMath.resample(next.strokes)

        if reduced {
            plan = MorphMath.makePlan(from: dst, to: dst)
            x = 1.0
            velocity = 0.0
            lastTime = nil
            isAnimating = false
            return
        }

        // Seamless mid-flight interruption: capture exact intermediate polylines!
        let liveSnapshot = plan.evaluate(at: x)
        plan = MorphMath.makePlan(from: liveSnapshot, to: dst)
        x = 0.0
        velocity = min(4.0, max(-2.0, velocity * 0.25))
        lastTime = nil
        isAnimating = true
    }

    func step(at now: TimeInterval, spring: MorphSpring) -> [MorphMath.ResampledStroke] {
        guard isAnimating else {
            return plan.evaluate(at: 1.0)
        }

        if let prev = lastTime {
            let rawDt = min(0.05, max(0.0, now - prev))
            let subStep: Double = 1.0 / 240.0
            var remaining = rawDt
            let k = spring.stiffness
            let c = spring.damping

            while remaining > 0.00001 {
                let h = min(subStep, remaining)
                let acc = k * (1.0 - x) - c * velocity
                velocity += acc * h
                x += velocity * h
                remaining -= h
            }

            if abs(1.0 - x) < 0.0008 && abs(velocity) < 0.002 {
                x = 1.0
                velocity = 0.0
                isAnimating = false
            }
        }
        lastTime = now
        return plan.evaluate(at: x)
    }
}

// MARK: - Public SwiftUI View: CadenceMorphIcon

/// Morphicons-grade vector morphing icon powered by 2D Procrustes alignment & 240Hz spring physics.
/// Pass a changing `glyph` (uncontrolled mode) — it automatically aligns, rotates, and springs
/// with seamless mid-flight interruption and 0% idle GPU/CPU cost when settled.
struct CadenceMorphIcon: View {
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let glyph: CadenceMorphGlyph
    var size: CGFloat = 16
    var strokeWidth: CGFloat? = nil
    var spring: MorphSpring = .snappy

    @State private var controller: MorphIconController
    @State private var isTicking: Bool = false

    init(
        _ glyph: CadenceMorphGlyph,
        size: CGFloat = 16,
        strokeWidth: CGFloat? = nil,
        spring: MorphSpring = .snappy
    ) {
        self.glyph = glyph
        self.size = size
        self.strokeWidth = strokeWidth
        self.spring = spring
        _controller = State(initialValue: MorphIconController(initial: glyph))
    }

    private var resolvedLineWidth: CGFloat {
        strokeWidth ?? max(1.45, size * 0.115)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 120.0, paused: !isTicking || reduceMotion)) { context in
            let strokes = controller.step(at: context.date.timeIntervalSinceReferenceDate, spring: spring)
            Canvas { ctx, canvasSize in
                let scale = min(canvasSize.width, canvasSize.height) / 24.0
                let offsetX = (canvasSize.width - 24.0 * scale) * 0.5
                let offsetY = (canvasSize.height - 24.0 * scale) * 0.5
                let style = StrokeStyle(lineWidth: resolvedLineWidth, lineCap: .round, lineJoin: .round)

                for stroke in strokes where stroke.alpha > 0.01 && !stroke.points.isEmpty {
                    var path = Path()
                    let first = stroke.points[0]
                    path.move(to: CGPoint(x: offsetX + first.x * scale, y: offsetY + first.y * scale))
                    for pt in stroke.points.dropFirst() {
                        path.addLine(to: CGPoint(x: offsetX + pt.x * scale, y: offsetY + pt.y * scale))
                    }
                    if stroke.closed {
                        path.closeSubpath()
                    }
                    var strokeCtx = ctx
                    strokeCtx.opacity = stroke.alpha
                    strokeCtx.stroke(path, with: .foreground, style: style)
                }

                if isTicking && !controller.isAnimating {
                    Task { @MainActor in
                        if !controller.isAnimating {
                            isTicking = false
                        }
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .onChange(of: glyph) { _, next in
            controller.morph(to: next, reduced: reduceMotion)
            isTicking = controller.isAnimating
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Tactile Impulse Morph Helper (For Single-Action Buttons)

/// Morphs briefly from `rest` -> `active` -> `rest` whenever `trigger` increments,
/// giving single-state action buttons (chevrons, plus, refresh, sliders) real Morphicons spring feel.
struct CadenceImpulseMorphIcon: View {
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let rest: CadenceMorphGlyph
    let active: CadenceMorphGlyph
    let trigger: Int
    var size: CGFloat = 16
    var strokeWidth: CGFloat? = nil
    var spring: MorphSpring = .snappy
    var holdMs: Int = 115

    @State private var engaged = false
    @State private var revertTask: Task<Void, Never>?

    var body: some View {
        CadenceMorphIcon(engaged ? active : rest, size: size, strokeWidth: strokeWidth, spring: spring)
            .onChange(of: trigger) { _, _ in
                guard !reduceMotion else { return }
                revertTask?.cancel()
                engaged = true
                revertTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(holdMs))
                    guard !Task.isCancelled else { return }
                    engaged = false
                }
            }
            .onDisappear {
                revertTask?.cancel()
            }
    }
}
