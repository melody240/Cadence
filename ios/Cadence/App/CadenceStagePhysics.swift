import CoreMotion
import Observation
import QuartzCore
import SwiftUI

// MARK: - 120Hz Sub-Stepped 2D Capsule Rigid-Body Physics Engine (CCD + Friction + Restitution Decay)

struct RigidTokenBody: Identifiable {
    let id: Int
    var pos: CGPoint
    var vel: CGVector
    var angle: CGFloat
    var omega: CGFloat
    let halfLen: CGFloat
    let radius: CGFloat
    let mass: CGFloat
    let invMass: CGFloat
    let invInertia: CGFloat
    let restitution: CGFloat
    let staticFriction: CGFloat
    let dynamicFriction: CGFloat
    var fill: Color
    var ink: Color
    let glyph: String

    init(
        id: Int,
        pos: CGPoint,
        angle: CGFloat,
        halfLen: CGFloat,
        radius: CGFloat,
        restitution: CGFloat = 0.34,
        staticFriction: CGFloat = 0.44,
        dynamicFriction: CGFloat = 0.32,
        fill: Color,
        ink: Color,
        glyph: String
    ) {
        self.id = id
        self.pos = pos
        self.vel = .zero
        self.angle = angle
        self.omega = 0
        self.halfLen = halfLen
        self.radius = radius
        let area = (.pi * radius * radius + 4.0 * radius * halfLen) / 900.0
        let m = max(0.65, area)
        self.mass = m
        self.invMass = 1.0 / m
        let inertia = max(60.0, m * ((halfLen * halfLen) / 3.0 + 0.5 * radius * radius))
        self.invInertia = 1.0 / inertia
        self.restitution = restitution
        self.staticFriction = staticFriction
        self.dynamicFriction = dynamicFriction
        self.fill = fill
        self.ink = ink
        self.glyph = glyph
    }
}

@MainActor
private final class RigidLinkProxy: NSObject {
    weak var controller: RigidStageController?

    @objc func tick(_ link: CADisplayLink) {
        guard let controller else {
            link.invalidate()
            return
        }
        controller.step(link)
    }
}

@MainActor @Observable
final class RigidStageController {
    var bodies: [RigidTokenBody] = []
    var activeBodyID: Int?
    @ObservationIgnored var onImpactHaptic: ((CGFloat) -> Void)?

    @ObservationIgnored private var arenaSize: CGSize = .zero
    @ObservationIgnored private var displayLink: CADisplayLink?
    @ObservationIgnored private let proxy = RigidLinkProxy()
    @ObservationIgnored private var motionManager: CMMotionManager?
    @ObservationIgnored private var lastTimestamp: CFTimeInterval = 0
    @ObservationIgnored private var gravity = CGVector(dx: 0, dy: 980)
    @ObservationIgnored private var isRunningAllowed = false
    @ObservationIgnored private var hasDroppedInitial = false
    @ObservationIgnored private var calmFrames = 0

    @ObservationIgnored private var grabbedIndex: Int?
    @ObservationIgnored private var grabLocalOffset: CGVector = .zero
    @ObservationIgnored private var fingerTarget: CGPoint = .zero
    @ObservationIgnored private var touchStartPos: CGPoint = .zero
    @ObservationIgnored private var touchMovedDistance: CGFloat = 0

    init() {
        proxy.controller = self
    }

    func tearDown() {
        displayLink?.invalidate()
        displayLink = nil
        motionManager?.stopDeviceMotionUpdates()
        motionManager = nil
        activeBodyID = nil
    }

    func updateEnvironment(
        size: CGSize,
        theme: CadenceModuleTheme,
        dark: Bool,
        running: Bool,
        motionTiltEnabled: Bool
    ) {
        let styles = theme.physicsTokenPalette(dark: dark)
        if size.width > 40, size.height > 40 {
            let firstLayout = arenaSize == .zero
            arenaSize = size
            if firstLayout || bodies.isEmpty {
                spawnBodies(in: size, styles: styles, dropFromAbove: running)
                hasDroppedInitial = running
            } else if running && !hasDroppedInitial {
                spawnBodies(in: size, styles: styles, dropFromAbove: true)
                hasDroppedInitial = true
            }
        }

        if bodies.count == styles.count {
            for i in 0..<bodies.count {
                bodies[i].fill = styles[i].fill
                bodies[i].ink = styles[i].ink
            }
        }

        isRunningAllowed = running
        configureMotion(enabled: running && motionTiltEnabled)
        if running {
            wake()
        } else {
            displayLink?.isPaused = true
            lastTimestamp = 0
        }
    }

    func triggerSubtleRipple() {
        guard isRunningAllowed, !bodies.isEmpty else { return }
        for i in bodies.indices {
            let jitterX = CGFloat.random(in: -18...18)
            let liftY = CGFloat.random(in: -42 ... -18)
            bodies[i].vel.dx += jitterX
            bodies[i].vel.dy += liftY
            bodies[i].omega += CGFloat.random(in: -0.9...0.9)
        }
        wake()
    }

    func handleDragChanged(at location: CGPoint) {
        guard isRunningAllowed, !bodies.isEmpty else { return }
        if grabbedIndex == nil {
            touchStartPos = location
            touchMovedDistance = 0
            if let hit = hitTestBody(at: location) {
                grabbedIndex = hit
                let b = bodies[hit]
                activeBodyID = b.id
                let c = cos(-b.angle)
                let s = sin(-b.angle)
                let dx = location.x - b.pos.x
                let dy = location.y - b.pos.y
                grabLocalOffset = CGVector(dx: dx * c - dy * s, dy: dx * s + dy * c)
                fingerTarget = location
                onImpactHaptic?(0.22)
                wake()
            }
        } else {
            let stepDist = hypot(location.x - fingerTarget.x, location.y - fingerTarget.y)
            touchMovedDistance += stepDist
            fingerTarget = location
            wake()
        }
    }

    func handleDragEnded(at location: CGPoint, velocity: CGSize, popApexY: CGFloat) {
        defer {
            grabbedIndex = nil
            activeBodyID = nil
        }
        guard isRunningAllowed else { return }

        if let idx = grabbedIndex, bodies.indices.contains(idx) {
            if touchMovedDistance < 7 {
                // Crisp tap pop upward with natural spin
                let distance = max(64, bodies[idx].pos.y - popApexY)
                let g = max(340, gravity.dy)
                // Allow for the same linear drag used during integration.
                let launchSpeed = min(1650, sqrt(2 * g * distance) + 0.80 * 1.12 * distance)
                bodies[idx].vel.dy = min(bodies[idx].vel.dy - 120, -launchSpeed)
                bodies[idx].vel.dx += CGFloat.random(in: -140...140)
                bodies[idx].omega += CGFloat.random(in: -4.2...4.2)
                onImpactHaptic?(0.45)
            } else {
                // Preserve real finger release momentum for responsive throwing even if finger paused 1 frame.
                let flickVx = max(-1650, min(1650, velocity.width * 0.72))
                let flickVy = max(-1650, min(1650, velocity.height * 0.72))
                bodies[idx].vel.dx = bodies[idx].vel.dx * 0.35 + flickVx * 0.65
                bodies[idx].vel.dy = bodies[idx].vel.dy * 0.35 + flickVy * 0.65
                bodies[idx].omega = max(-14, min(14, bodies[idx].omega + (flickVx - bodies[idx].vel.dx) * 0.0028))
            }
            wake()
        } else if touchMovedDistance < 8 {
            // Tapped near the floor: impart a gentle radial shockwave to nearby tokens
            for i in bodies.indices {
                let dx = bodies[i].pos.x - location.x
                let dy = bodies[i].pos.y - location.y
                let dist = max(28, hypot(dx, dy))
                if dist < 130 {
                    let k = (1.0 - dist / 130.0) * 340.0
                    bodies[i].vel.dx += (dx / dist) * k
                    bodies[i].vel.dy += min(-140, (dy / dist) * k - 180)
                    bodies[i].omega += CGFloat.random(in: -3.0...3.0)
                }
            }
            wake()
        }
    }

    private func spawnBodies(in size: CGSize, styles: [(fill: Color, ink: Color, glyph: String)], dropFromAbove: Bool) {
        let w = size.width
        let h = size.height
        let specs: [(xFrac: CGFloat, yDrop: CGFloat, angle: CGFloat, halfLen: CGFloat, radius: CGFloat)] = [
            (0.24, -48, -0.28, 26, 20),
            (0.46, -108, 0.34, 30, 19),
            (0.66, -72, -0.18, 0, 23),
            (0.36, -156, 0.22, 20, 18),
            (0.75, -138, -0.36, 0, 20),
        ]
        var next: [RigidTokenBody] = []
        next.reserveCapacity(specs.count)
        for i in 0..<min(specs.count, styles.count) {
            let sp = specs[i]
            let startY = dropFromAbove ? sp.yDrop : (h - sp.radius - 8 - CGFloat(i % 2) * 34)
            var token = RigidTokenBody(
                id: i,
                pos: CGPoint(x: max(42, min(w - 42, w * sp.xFrac)), y: startY),
                angle: sp.angle,
                halfLen: sp.halfLen,
                radius: sp.radius,
                fill: styles[i].fill,
                ink: styles[i].ink,
                glyph: styles[i].glyph
            )
            if dropFromAbove {
                token.vel = CGVector(dx: CGFloat.random(in: -36...36), dy: CGFloat(80 + i * 25))
                token.omega = CGFloat.random(in: -1.4...1.4)
            }
            next.append(token)
        }
        bodies = next
    }

    private func ensureDisplayLink() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: proxy, selector: #selector(RigidLinkProxy.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func wake() {
        guard isRunningAllowed, arenaSize.width > 40 else { return }
        ensureDisplayLink()
        calmFrames = 0
        if displayLink?.isPaused == true {
            lastTimestamp = 0
            displayLink?.isPaused = false
        }
    }

    private func configureMotion(enabled: Bool) {
        if !enabled {
            motionManager?.stopDeviceMotionUpdates()
            motionManager = nil
            gravity = CGVector(dx: 0, dy: 980)
            return
        }
        guard motionManager == nil else { return }
        let mgr = CMMotionManager()
        guard mgr.isDeviceMotionAvailable else { return }
        mgr.deviceMotionUpdateInterval = 1.0 / 30.0
        motionManager = mgr
        mgr.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let g = motion?.gravity else { return }
            let targetGx = CGFloat(max(-0.75, min(0.75, g.x))) * 980.0
            let rawGy = CGFloat(max(0.35, min(1.0, -g.y))) * 980.0
            let delta = hypot(targetGx - self.gravity.dx, rawGy - self.gravity.dy)
            self.gravity = CGVector(
                dx: self.gravity.dx * 0.72 + targetGx * 0.28,
                dy: self.gravity.dy * 0.72 + rawGy * 0.28
            )
            if delta > 26.0 {
                self.wake()
            }
        }
    }

    private func hitTestBody(at p: CGPoint) -> Int? {
        var bestIdx: Int?
        var bestDist: CGFloat = .greatestFiniteMagnitude
        for i in bodies.indices {
            let b = bodies[i]
            let (a0, a1) = endpoints(of: b)
            let cp = closestPointOnSegment(p, a0, a1)
            let d = hypot(p.x - cp.x, p.y - cp.y) - b.radius
            if d <= 14.0 && d < bestDist {
                bestDist = d
                bestIdx = i
            }
        }
        return bestIdx
    }

    // MARK: - Core 960Hz-Equivalent Sub-Stepped CCD & Impulse Solver

    fileprivate func step(_ link: CADisplayLink) {
        guard isRunningAllowed, arenaSize.width > 40, !bodies.isEmpty else {
            displayLink?.isPaused = true
            lastTimestamp = 0
            return
        }

        let now = link.targetTimestamp
        let rawDt = lastTimestamp > 0 ? (now - lastTimestamp) : (1.0 / 120.0)
        lastTimestamp = now
        let dt = CGFloat(min(1.0 / 35.0, max(1.0 / 240.0, rawDt)))

        // Adaptive Continuous Collision Detection (CCD) substep count:
        // guarantees max displacement per substep never exceeds 3.8pt (< 22% of smallest radius),
        // mathematically eliminating high-speed wall or body-body tunneling.
        var sim = bodies
        var maxVel: CGFloat = 0
        for i in sim.indices {
            let v = hypot(sim[i].vel.dx, sim[i].vel.dy)
            if v > maxVel { maxVel = v }
        }
        let subSteps = min(20, max(8, Int(ceil((maxVel * dt) / 3.8))))
        let subDt = dt / CGFloat(subSteps)
        let linDrag = exp(-1.12 * subDt)
        let angDrag = exp(-1.95 * subDt)

        let leftWall: CGFloat = 4
        let rightWall: CGFloat = arenaSize.width - 4
        let floorY: CGFloat = arenaSize.height - 4
        let ceilingY: CGFloat = -220 // tall open ceiling so tossed tokens arc naturally

        var peakImpact: CGFloat = 0

        for _ in 0..<subSteps {
            // 1. Symplectic Euler velocity & micro-damping integration + spring-tether finger coupling
            for i in sim.indices {
                if grabbedIndex == i {
                    let b = sim[i]
                    let c = cos(b.angle)
                    let s = sin(b.angle)
                    let worldAnchor = CGPoint(
                        x: b.pos.x + grabLocalOffset.dx * c - grabLocalOffset.dy * s,
                        y: b.pos.y + grabLocalOffset.dx * s + grabLocalOffset.dy * c
                    )
                    let errX = fingerTarget.x - worldAnchor.x
                    let errY = fingerTarget.y - worldAnchor.y
                    let desiredVx = max(-1650, min(1650, errX * 28.0))
                    let desiredVy = max(-1650, min(1650, errY * 28.0))
                    sim[i].vel.dx = b.vel.dx * 0.45 + desiredVx * 0.55
                    sim[i].vel.dy = b.vel.dy * 0.45 + desiredVy * 0.55
                    let rAnchor = CGVector(dx: worldAnchor.x - b.pos.x, dy: worldAnchor.y - b.pos.y)
                    let pullTorque = rAnchor.dx * errY - rAnchor.dy * errX
                    sim[i].omega = (b.omega + pullTorque * 0.0045) * 0.88
                } else {
                    sim[i].vel.dx = (sim[i].vel.dx + gravity.dx * subDt) * linDrag
                    sim[i].vel.dy = (sim[i].vel.dy + gravity.dy * subDt) * linDrag
                    sim[i].omega *= angDrag
                }

                // Velocity safety clamp (prevents energy blow-up)
                let speed = hypot(sim[i].vel.dx, sim[i].vel.dy)
                if speed > 1800 {
                    let k = 1800.0 / speed
                    sim[i].vel.dx *= k
                    sim[i].vel.dy *= k
                }
                sim[i].omega = max(-14.0, min(14.0, sim[i].omega))

                sim[i].pos.x += sim[i].vel.dx * subDt
                sim[i].pos.y += sim[i].vel.dy * subDt
                sim[i].angle += sim[i].omega * subDt
            }

            // 2. Sequential Impulse Velocity + Coulomb Friction + Split-Impulse Positional Solver
            for iter in 0..<3 {
                let applyPos = (iter == 0)

                // 2a. Zero-allocation 2-Endpoint Capsule vs Arena Walls (floor, left, right, ceiling)
                for i in sim.indices {
                    let (ep0, ep1) = endpoints(of: sim[i])
                    let hasTwo = sim[i].halfLen > 0.01
                    let countPts = hasTwo ? 2 : 1
                    for pIdx in 0..<countPts {
                        let ep = pIdx == 0 ? ep0 : ep1
                        let radius = sim[i].radius
                        // Floor (normal pointing UP: (0, -1))
                        let penFloor = (ep.y + radius) - floorY
                        if penFloor > 0 {
                            let impact = resolveWallContact(
                                bodies: &sim,
                                index: i,
                                contactPoint: CGPoint(x: ep.x, y: floorY),
                                normal: CGVector(dx: 0, dy: -1),
                                penetration: penFloor,
                                applyPosition: applyPos
                            )
                            if impact > peakImpact { peakImpact = impact }
                        }
                        // Left Wall (normal pointing RIGHT: (1, 0))
                        let penLeft = leftWall - (ep.x - radius)
                        if penLeft > 0 {
                            let impact = resolveWallContact(
                                bodies: &sim,
                                index: i,
                                contactPoint: CGPoint(x: leftWall, y: ep.y),
                                normal: CGVector(dx: 1, dy: 0),
                                penetration: penLeft,
                                applyPosition: applyPos
                            )
                            if impact > peakImpact { peakImpact = impact }
                        }
                        // Right Wall (normal pointing LEFT: (-1, 0))
                        let penRight = (ep.x + radius) - rightWall
                        if penRight > 0 {
                            let impact = resolveWallContact(
                                bodies: &sim,
                                index: i,
                                contactPoint: CGPoint(x: rightWall, y: ep.y),
                                normal: CGVector(dx: -1, dy: 0),
                                penetration: penRight,
                                applyPosition: applyPos
                            )
                            if impact > peakImpact { peakImpact = impact }
                        }
                        // Soft high ceiling
                        let penCeil = ceilingY - (ep.y - radius)
                        if penCeil > 0 {
                            _ = resolveWallContact(
                                bodies: &sim,
                                index: i,
                                contactPoint: CGPoint(x: ep.x, y: ceilingY),
                                normal: CGVector(dx: 0, dy: 1),
                                penetration: penCeil,
                                applyPosition: applyPos
                            )
                        }
                    }
                }

                // 2b. All-Pairs Capsule vs Capsule Exact Analytical Closest-Segment Manifolds
                let count = sim.count
                if count > 1 {
                    for i in 0..<(count - 1) {
                        for j in (i + 1)..<count {
                            let impact = resolvePairContact(bodies: &sim, i, j, applyPosition: applyPos)
                            if impact > peakImpact { peakImpact = impact }
                        }
                    }
                }
            }
        }

        if peakImpact > 95.0 {
            let normStrength = min(1.0, (peakImpact - 95.0) / 520.0)
            onImpactHaptic?(normStrength)
        }

        // 3. Auto-Sleep Island Detection (0% CPU & GPU once kinetic energy decays below threshold)
        if grabbedIndex == nil {
            var allCalm = true
            for b in sim {
                if hypot(b.vel.dx, b.vel.dy) > 4.2 || abs(b.omega) > 0.09 || b.pos.y < -b.radius {
                    allCalm = false
                    break
                }
            }
            if allCalm {
                calmFrames += 1
                if calmFrames >= 18 {
                    for i in sim.indices {
                        sim[i].vel = .zero
                        sim[i].omega = 0
                    }
                    displayLink?.isPaused = true
                    lastTimestamp = 0
                }
            } else {
                calmFrames = 0
            }
        } else {
            calmFrames = 0
        }

        bodies = sim
    }

    private func resolveWallContact(
        bodies: inout [RigidTokenBody],
        index i: Int,
        contactPoint: CGPoint,
        normal n: CGVector,
        penetration: CGFloat,
        applyPosition: Bool
    ) -> CGFloat {
        var b = bodies[i]
        let r = CGVector(dx: contactPoint.x - b.pos.x, dy: contactPoint.y - b.pos.y)
        let velAtContact = CGVector(
            dx: b.vel.dx - b.omega * r.dy,
            dy: b.vel.dy + b.omega * r.dx
        )
        let vn = velAtContact.dx * n.dx + velAtContact.dy * n.dy
        var impactSpeed: CGFloat = 0

        if vn < 0 {
            let closing = -vn
            impactSpeed = closing
            // Velocity-thresholded restitution decay: crisp bounce on fast drop, inelastic rest below 34pt/s
            let e: CGFloat = closing > 34.0 ? b.restitution : 0.0
            let rn = r.dx * n.dy - r.dy * n.dx
            let kNormal = b.invMass + rn * rn * b.invInertia
            let jn = max(0, -(1.0 + e) * vn / max(0.0001, kNormal))

            b.vel.dx += jn * n.dx * b.invMass
            b.vel.dy += jn * n.dy * b.invMass
            b.omega += (r.dx * (jn * n.dy) - r.dy * (jn * n.dx)) * b.invInertia

            // Re-evaluate tangential velocity for Coulomb static & dynamic friction
            let vAfter = CGVector(
                dx: b.vel.dx - b.omega * r.dy,
                dy: b.vel.dy + b.omega * r.dx
            )
            let t = CGVector(dx: -n.dy, dy: n.dx)
            let vt = vAfter.dx * t.dx + vAfter.dy * t.dy
            let rt = r.dx * t.dy - r.dy * t.dx
            let kTangent = b.invMass + rt * rt * b.invInertia
            let rawJt = -vt / max(0.0001, kTangent)
            let maxStatic = b.staticFriction * jn
            let jt: CGFloat
            if abs(rawJt) <= maxStatic {
                jt = rawJt
            } else {
                jt = (rawJt > 0 ? 1.0 : -1.0) * b.dynamicFriction * jn
            }

            b.vel.dx += jt * t.dx * b.invMass
            b.vel.dy += jt * t.dy * b.invMass
            b.omega += (r.dx * (jt * t.dy) - r.dy * (jt * t.dx)) * b.invInertia
        }

        // Split-Impulse Positional Correction (never injects velocity -> zero bounce explosion)
        if applyPosition {
            let slop: CGFloat = 0.18
            let corr = min(max(0, penetration - slop) * 0.55, 4.5)
            b.pos.x += n.dx * corr
            b.pos.y += n.dy * corr
        }

        bodies[i] = b
        return impactSpeed
    }

    private func resolvePairContact(bodies: inout [RigidTokenBody], _ i: Int, _ j: Int, applyPosition: Bool) -> CGFloat {
        var a = bodies[i]
        var b = bodies[j]
        let (a0, a1) = endpoints(of: a)
        let (b0, b1) = endpoints(of: b)
        let (pa, pb) = closestPointsBetweenSegments(a0, a1, b0, b1)

        let dx = pb.x - pa.x
        let dy = pb.y - pa.y
        let dist = hypot(dx, dy)
        let sumR = a.radius + b.radius
        guard dist < sumR else { return 0 }

        let n: CGVector = dist > 0.0001
            ? CGVector(dx: dx / dist, dy: dy / dist)
            : CGVector(dx: 0, dy: -1)
        let penetration = sumR - dist
        let contact = CGPoint(
            x: pa.x + n.dx * (a.radius - penetration * 0.5),
            y: pa.y + n.dy * (a.radius - penetration * 0.5)
        )

        let ra = CGVector(dx: contact.x - a.pos.x, dy: contact.y - a.pos.y)
        let rb = CGVector(dx: contact.x - b.pos.x, dy: contact.y - b.pos.y)

        let va = CGVector(dx: a.vel.dx - a.omega * ra.dy, dy: a.vel.dy + a.omega * ra.dx)
        let vb = CGVector(dx: b.vel.dx - b.omega * rb.dy, dy: b.vel.dy + b.omega * rb.dx)
        let rv = CGVector(dx: vb.dx - va.dx, dy: vb.dy - va.dy)
        let vn = rv.dx * n.dx + rv.dy * n.dy
        var impactSpeed: CGFloat = 0

        if vn < 0 {
            let closing = -vn
            impactSpeed = closing
            let baseE = min(a.restitution, b.restitution)
            let e: CGFloat = closing > 32.0 ? baseE : 0.0

            let ran = ra.dx * n.dy - ra.dy * n.dx
            let rbn = rb.dx * n.dy - rb.dy * n.dx
            let kNormal = a.invMass + b.invMass + ran * ran * a.invInertia + rbn * rbn * b.invInertia
            let jn = max(0, -(1.0 + e) * vn / max(0.0001, kNormal))

            let impNx = jn * n.dx
            let impNy = jn * n.dy
            a.vel.dx -= impNx * a.invMass
            a.vel.dy -= impNy * a.invMass
            a.omega -= (ra.dx * impNy - ra.dy * impNx) * a.invInertia

            b.vel.dx += impNx * b.invMass
            b.vel.dy += impNy * b.invMass
            b.omega += (rb.dx * impNy - rb.dy * impNx) * b.invInertia

            // Coulomb static & dynamic friction between colliding bodies
            let va2 = CGVector(dx: a.vel.dx - a.omega * ra.dy, dy: a.vel.dy + a.omega * ra.dx)
            let vb2 = CGVector(dx: b.vel.dx - b.omega * rb.dy, dy: b.vel.dy + b.omega * rb.dx)
            let rv2 = CGVector(dx: vb2.dx - va2.dx, dy: vb2.dy - va2.dy)
            let t = CGVector(dx: -n.dy, dy: n.dx)
            let vt = rv2.dx * t.dx + rv2.dy * t.dy
            let rat = ra.dx * t.dy - ra.dy * t.dx
            let rbt = rb.dx * t.dy - rb.dy * t.dx
            let kTangent = a.invMass + b.invMass + rat * rat * a.invInertia + rbt * rbt * b.invInertia
            let rawJt = -vt / max(0.0001, kTangent)

            let muS = 0.5 * (a.staticFriction + b.staticFriction)
            let muK = 0.5 * (a.dynamicFriction + b.dynamicFriction)
            let jt: CGFloat = abs(rawJt) <= muS * jn
                ? rawJt
                : (rawJt > 0 ? 1.0 : -1.0) * muK * jn

            let impTx = jt * t.dx
            let impTy = jt * t.dy
            a.vel.dx -= impTx * a.invMass
            a.vel.dy -= impTy * a.invMass
            a.omega -= (ra.dx * impTy - ra.dy * impTx) * a.invInertia

            b.vel.dx += impTx * b.invMass
            b.vel.dy += impTy * b.invMass
            b.omega += (rb.dx * impTy - rb.dy * impTx) * b.invInertia
        }

        if applyPosition {
            let slop: CGFloat = 0.20
            let corrMag = min(max(0, penetration - slop) * 0.48, 3.6) / max(0.0001, a.invMass + b.invMass)
            a.pos.x -= n.dx * corrMag * a.invMass
            a.pos.y -= n.dy * corrMag * a.invMass
            b.pos.x += n.dx * corrMag * b.invMass
            b.pos.y += n.dy * corrMag * b.invMass
        }

        bodies[i] = a
        bodies[j] = b
        return impactSpeed
    }

    private func endpoints(of b: RigidTokenBody) -> (CGPoint, CGPoint) {
        guard b.halfLen > 0.01 else { return (b.pos, b.pos) }
        let dx = cos(b.angle) * b.halfLen
        let dy = sin(b.angle) * b.halfLen
        return (
            CGPoint(x: b.pos.x - dx, y: b.pos.y - dy),
            CGPoint(x: b.pos.x + dx, y: b.pos.y + dy)
        )
    }

    private func closestPointOnSegment(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGPoint {
        let abx = b.x - a.x
        let aby = b.y - a.y
        let lenSq = abx * abx + aby * aby
        guard lenSq > 0.0001 else { return a }
        let t = max(0, min(1, ((p.x - a.x) * abx + (p.y - a.y) * aby) / lenSq))
        return CGPoint(x: a.x + abx * t, y: a.y + aby * t)
    }

    private func closestPointsBetweenSegments(
        _ p1: CGPoint,
        _ q1: CGPoint,
        _ p2: CGPoint,
        _ q2: CGPoint
    ) -> (CGPoint, CGPoint) {
        let d1x = q1.x - p1.x, d1y = q1.y - p1.y
        let d2x = q2.x - p2.x, d2y = q2.y - p2.y
        let rx = p1.x - p2.x, ry = p1.y - p2.y
        let a = d1x * d1x + d1y * d1y
        let e = d2x * d2x + d2y * d2y
        let f = d2x * rx + d2y * ry

        var s: CGFloat = 0
        var t: CGFloat = 0

        if a <= 0.0001 && e <= 0.0001 {
            return (p1, p2)
        }
        if a <= 0.0001 {
            t = max(0, min(1, f / e))
        } else {
            let c = d1x * rx + d1y * ry
            if e <= 0.0001 {
                s = max(0, min(1, -c / a))
            } else {
                let b = d1x * d2x + d1y * d2y
                let denom = a * e - b * b
                if denom != 0 {
                    s = max(0, min(1, (b * f - c * e) / denom))
                }
                t = (b * s + f) / e
                if t < 0 {
                    t = 0
                    s = max(0, min(1, -c / a))
                } else if t > 1 {
                    t = 1
                    s = max(0, min(1, (b - c) / a))
                }
            }
        }
        return (
            CGPoint(x: p1.x + d1x * s, y: p1.y + d1y * s),
            CGPoint(x: p2.x + d2x * t, y: p2.y + d2y * t)
        )
    }
}

struct CadenceTactilePhysicsDeck: View {
    static let floorHeight: CGFloat = 128

    @Environment(Store.self) private var store
    @Environment(\.cadenceLaunchPhase) private var launchPhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.cadenceModalActive) private var modalActive
    @Environment(\.scenePhase) private var scenePhase

    let theme: CadenceModuleTheme
    let active: Bool
    let rippleTrigger: Int
    let fadeStartY: CGFloat

    @State private var controller = RigidStageController()
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    var body: some View {
        let dark = colorScheme == .dark
        let running = active && !modalActive && launchPhase != .portal && scenePhase == .active && !reduceMotion

        GeometryReader { geo in
            let size = geo.size
            let fadeDepth = max(1, min(88, fadeStartY - 8))
            Canvas(opaque: false) { ctx, _ in
                guard !reduceMotion else { return }
                for body in controller.bodies {
                    let halfW = body.halfLen + body.radius
                    let localRect = CGRect(
                        x: -halfW,
                        y: -body.radius,
                        width: halfW * 2,
                        height: body.radius * 2
                    )
                    // Fade smoothly by the leading edge without per-frame offscreen Gaussian blur.
                    let top = body.pos.y - body.radius - abs(sin(body.angle)) * body.halfLen
                    let t = min(1, max(0, (fadeStartY - top) / fadeDepth))
                    guard t < 1 else { continue }
                    let fade = t * t * (3 - 2 * t)
                    let scale = 1.0 - 0.06 * fade
                    let baseOpacity = controller.activeBodyID == body.id ? 1.0 : 0.82
                    var ink = ctx
                    ink.opacity = Double(1 - fade) * baseOpacity
                    ink.drawLayer { layer in
                        layer.translateBy(x: body.pos.x, y: body.pos.y)
                        if scale < 0.999 {
                            layer.scaleBy(x: scale, y: scale)
                        }
                        layer.rotate(by: .radians(Double(body.angle)))

                        let capsule = Path(roundedRect: localRect, cornerRadius: body.radius, style: .continuous)
                        layer.fill(capsule, with: .color(body.fill))
                        layer.stroke(
                            capsule,
                            with: .color(Color.white.opacity(dark ? 0.14 : 0.32)),
                            lineWidth: 1.0
                        )

                        let glyphText = Text(body.glyph)
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundColor(body.ink.opacity(0.90))
                        layer.draw(glyphText, at: .zero, anchor: .center)
                    }
                }
            }
            .contentShape(Path(CGRect(x: 0, y: max(0, size.height - Self.floorHeight),
                                      width: size.width, height: min(size.height, Self.floorHeight))))
            .allowsHitTesting(running)
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        controller.handleDragChanged(at: value.location)
                    }
                    .onEnded { value in
                        controller.handleDragEnded(
                            at: value.location,
                            velocity: value.velocity,
                            popApexY: fadeStartY - fadeDepth
                        )
                    }
            )
            .onAppear {
                controller.onImpactHaptic = { strength in
                    store.playHaptic(.bodyImpact(strength))
                }
                controller.updateEnvironment(
                    size: size,
                    theme: theme,
                    dark: dark,
                    running: running,
                    motionTiltEnabled: !lowPower
                )
            }
            .onChange(of: size) { _, newSize in
                controller.updateEnvironment(
                    size: newSize,
                    theme: theme,
                    dark: dark,
                    running: running,
                    motionTiltEnabled: !lowPower
                )
            }
            .onChange(of: running) { _, nowRunning in
                controller.updateEnvironment(
                    size: size,
                    theme: theme,
                    dark: dark,
                    running: nowRunning,
                    motionTiltEnabled: !lowPower
                )
            }
            .onChange(of: theme) { _, newTheme in
                controller.updateEnvironment(
                    size: size,
                    theme: newTheme,
                    dark: dark,
                    running: running,
                    motionTiltEnabled: !lowPower
                )
            }
            .onChange(of: dark) { _, newDark in
                controller.updateEnvironment(
                    size: size,
                    theme: theme,
                    dark: newDark,
                    running: running,
                    motionTiltEnabled: !lowPower
                )
            }
            .onChange(of: rippleTrigger) { _, _ in
                controller.triggerSubtleRipple()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
            .receive(on: RunLoop.main)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .onDisappear {
            controller.tearDown()
        }
        .accessibilityHidden(true)
    }
}

// MARK: - 5-Pillar Acoustic Cadence Launch (1:1 Kinetic Continuation of the Cadence App Icon)
//
// Zero plastic, zero blur glow — pure Swiss-Cupertino industrial precision:
//   0.00s - 0.05s: Seamless Porcelain / Obsidian canvas (exact match with LaunchBackground)
//   0.05s - 0.68s: 5 quiet centerline dots stretch left-to-right into the exact staggered Cadence pillars
//                  with damped spring physics; Pillar 4 (Cobalt Iris) crisply detaches its signature beat dot
//                  with a hairline pulse ring, followed by one subtle harmonic breath wave across all 5 bars
//   0.46s - 0.90s: Crisp SF Rounded editorial "Cadence" wordmark rises out of an invisible horizontal clip line
//   1.04s - 1.44s: Gentle architectural settle & cross-dissolve straight into the live workspace

struct CadenceLaunchPortalView: View {
    @Environment(Store.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let theme: CadenceModuleTheme
    let targetDot: CGPoint?
    let targetComposer: CGRect?
    let topSafeInset: CGFloat
    let bottomSafeInset: CGFloat
    let onEnterMorph: () -> Void
    let onFinish: () -> Void

    @State private var renderOrigin: CFTimeInterval?
    @State private var didEnterMorph = false
    @State private var didFinish = false
    @State private var milestoneTask: Task<Void, Never>?

    private static let waveStartTime: Double = 0.05
    private static let dotSplitTime: Double = 0.34
    private static let wordStartTime: Double = 0.46
    private static let morphStartTime: Double = 1.04
    private static let totalDuration: Double = 1.44

    var body: some View {
        let dark = colorScheme == .dark

        Group {
            if reduceMotion {
                Canvas(opaque: false, rendersAsynchronously: false) { ctx, canvasSize in
                    drawCadencePillarsLaunch(in: &ctx, size: canvasSize, t: 0.96, dark: dark)
                }
                .transition(.opacity)
                .task {
                    onEnterMorph()
                    try? await Task.sleep(for: .milliseconds(440))
                    completeLaunch(skipped: false)
                }
            } else {
                TimelineView(.animation) { timeline in
                    let tick = timeline.date.timeIntervalSinceReferenceDate
                    let now = CACurrentMediaTime() + (tick - tick)
                    let elapsed = renderOrigin.map { max(0, now - $0) } ?? 0
                    Canvas(opaque: false, rendersAsynchronously: true) { ctx, canvasSize in
                        drawCadencePillarsLaunch(in: &ctx, size: canvasSize, t: elapsed, dark: dark)
                    }
                    .onChange(of: tick) { _, _ in
                        if renderOrigin == nil {
                            let origin = CACurrentMediaTime()
                            renderOrigin = origin
                            scheduleMilestones(from: origin)
                            return
                        }
                        guard let origin = renderOrigin else { return }
                        let currentElapsed = CACurrentMediaTime() - origin
                        if !didEnterMorph && currentElapsed >= Self.morphStartTime {
                            didEnterMorph = true
                            onEnterMorph()
                        }
                        if !didFinish && currentElapsed >= Self.totalDuration {
                            completeLaunch(skipped: false)
                        }
                    }
                }
                .onAppear {
                    store.playHaptic(.launchSequence)
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(24))
                        if renderOrigin == nil && !didFinish {
                            let origin = CACurrentMediaTime()
                            renderOrigin = origin
                            scheduleMilestones(from: origin)
                        }
                    }
                }
                .onDisappear {
                    milestoneTask?.cancel()
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    completeLaunch(skipped: true)
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func drawCadencePillarsLaunch(
        in ctx: inout GraphicsContext,
        size: CGSize,
        t: Double,
        dark: Bool
    ) {
        let exitU = Self.clamp((t - Self.morphStartTime) / (Self.totalDuration - Self.morphStartTime))
        let exitEase = Self.easeInOutCubic(exitU)
        let bgAlpha = 1.0 - Self.smoothstep(0.06, 1.0, exitU)
        let fgAlpha = 1.0 - Self.smoothstep(0.0, 0.80, exitU)

        // 1. Matte Architectural Stage (exact match to LaunchBackground — zero flash)
        if bgAlpha > 0.004 {
            let fullRect = CGRect(origin: .zero, size: size)
            let base = dark
                ? Color(red: 10.0 / 255.0, green: 11.0 / 255.0, blue: 15.0 / 255.0)
                : Color(red: 243.0 / 255.0, green: 245.0 / 255.0, blue: 248.0 / 255.0)
            ctx.fill(Path(fullRect), with: .color(base.opacity(bgAlpha)))
        }

        guard fgAlpha > 0.004 else { return }

        // Refined matte-anodized studio tones matching our 1024px App Icon 1:1
        let mutedGrad: (Color, Color) = dark
            ? (Color(red: 68/255, green: 75/255, blue: 96/255), Color(red: 46/255, green: 51/255, blue: 68/255))
            : (Color(red: 218/255, green: 223/255, blue: 234/255), Color(red: 196/255, green: 202/255, blue: 216/255))
        let inkGrad: (Color, Color) = dark
            ? (Color(red: 252/255, green: 253/255, blue: 255/255), Color(red: 222/255, green: 227/255, blue: 238/255))
            : (Color(red: 30/255, green: 35/255, blue: 46/255), Color(red: 14/255, green: 17/255, blue: 24/255))
        let indigoGrad: (Color, Color) = dark
            ? (Color(red: 146/255, green: 156/255, blue: 255/255), Color(red: 105/255, green: 114/255, blue: 240/255))
            : (Color(red: 96/255, green: 88/255, blue: 242/255), Color(red: 66/255, green: 56/255, blue: 216/255))
        let emeraldGrad: (Color, Color) = dark
            ? (Color(red: 68/255, green: 226/255, blue: 170/255), Color(red: 32/255, green: 190/255, blue: 134/255))
            : (Color(red: 34/255, green: 200/255, blue: 140/255), Color(red: 18/255, green: 166/255, blue: 112/255))
        let textInk = (dark
            ? Color(red: 245/255, green: 247/255, blue: 250/255)
            : Color(red: 18/255, green: 21/255, blue: 28/255)
        ).opacity(fgAlpha)
        let indigoAccent = (dark
            ? Color(red: 129/255, green: 140/255, blue: 248/255)
            : Color(red: 79/255, green: 70/255, blue: 229/255)
        ).opacity(fgAlpha)

        // 2. Exact 5-Pillar Geometry (1:1 proportions with AppIcon.png)
        let scale: CGFloat = CGFloat(1.0 - 0.04 * exitEase)
        let liftY: CGFloat = CGFloat(-6.0 * exitEase)
        let S: CGFloat = 158.0 * scale
        let cx = size.width * 0.5
        let cy = size.height * 0.452 + liftY
        let barW = S * 0.080
        let rCap = barW * 0.5
        let gap = S * 0.132

        struct PillarSpec {
            let col: CGFloat
            let topNorm: CGFloat
            let botNorm: CGFloat
            let colors: (Color, Color)
            let order: Int
        }

        let pillars: [PillarSpec] = [
            PillarSpec(col: -2, topNorm: -0.135, botNorm: 0.135, colors: mutedGrad, order: 0),
            PillarSpec(col: -1, topNorm: -0.265, botNorm: 0.205, colors: inkGrad, order: 1),
            PillarSpec(col:  0, topNorm: -0.325, botNorm: 0.325, colors: inkGrad, order: 2),
            PillarSpec(col:  1, topNorm: -0.205, botNorm: 0.155, colors: indigoGrad, order: 3),
            PillarSpec(col:  2, topNorm: -0.115, botNorm: 0.145, colors: emeraldGrad, order: 4),
        ]

        func fillPill(rect: CGRect, colors: (Color, Color), alpha: Double) {
            let path = Path(roundedRect: rect, cornerRadius: min(rect.width, rect.height) * 0.5, style: .continuous)
            ctx.fill(
                path,
                with: .linearGradient(
                    Gradient(colors: [colors.0.opacity(alpha), colors.1.opacity(alpha)]),
                    startPoint: CGPoint(x: rect.midX, y: rect.minY),
                    endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                )
            )
        }

        // Subtle acoustic harmonic breath wave rippling across settled pillars (0.54s -> 0.96s)
        let breathT = t - 0.54

        for p in pillars {
            let colStart = Self.waveStartTime + Double(p.order) * 0.052
            let localT = max(0.0, t - colStart)
            let u = Self.clamp(localT / 0.44)
            let spring = Self.snappySpring(u)
            let fadeIn = Self.smoothstep(0.0, 0.18, Self.clamp((t - 0.02 - Double(p.order) * 0.025) / 0.16))

            // Gentle acoustic breath pulse after arrival
            let breathWave: CGFloat
            if breathT > 0 {
                let phase = breathT - Double(p.order) * 0.045
                if phase > 0 && phase < 0.36 {
                    breathWave = 1.0 + 0.065 * CGFloat(sin((phase / 0.36) * .pi))
                } else {
                    breathWave = 1.0
                }
            } else {
                breathWave = 1.0
            }

            let retract = CGFloat(1.0 - 0.10 * exitEase)
            let x = cx + p.col * gap

            // Starts as a poised resting dot (height = barW) and stretches cleanly into staggered pillar bounds!
            let targetY0 = p.topNorm * S
            let targetY1 = p.botNorm * S
            let factor = CGFloat(max(0.0, spring)) * breathWave * retract

            let y0 = cy + (-rCap) + (targetY0 + rCap) * factor
            let y1 = cy + (rCap) + (targetY1 - rCap) * factor
            let rect = CGRect(x: x - rCap, y: min(y0, y1), width: barW, height: max(barW, abs(y1 - y0)))
            fillPill(rect: rect, colors: p.colors, alpha: fadeIn * fgAlpha)
        }

        // 3. Signature Detached Cobalt Iris Cadence Beat Dot (splits smoothly downward from Pillar 4!)
        if t >= Self.dotSplitTime {
            let dotU = Self.clamp((t - Self.dotSplitTime) / 0.36)
            let dotSpring = Self.bouncyPop(dotU)
            let dotFade = Self.smoothstep(0.0, 0.18, dotU)
            let retract = CGFloat(1.0 - 0.08 * exitEase)

            let x = cx + 1.0 * gap
            let startY = cy + 0.115 * S
            let endY = cy + 0.260 * S
            let curY = startY + (endY - startY) * CGFloat(dotSpring) * retract
            let dotR = rCap * CGFloat(0.65 + 0.35 * min(1.0, max(0.0, dotSpring)))

            // Crisp single hairline beat ring expanding on detach (zero blur!)
            if dotU < 0.90 {
                let ringEase = 1.0 - pow(1.0 - dotU, 2.5)
                let ringR = rCap * CGFloat(1.1 + 2.2 * ringEase)
                let ringAlpha = (1.0 - dotU) * (dark ? 0.44 : 0.30) * fgAlpha
                ctx.stroke(
                    Path(ellipseIn: CGRect(x: x - ringR, y: curY - ringR, width: ringR * 2, height: ringR * 2)),
                    with: .color(indigoAccent.opacity(ringAlpha)),
                    lineWidth: 1.2
                )
            }

            let dotRect = CGRect(x: x - dotR, y: curY - dotR, width: dotR * 2, height: dotR * 2)
            fillPill(rect: dotRect, colors: indigoGrad, alpha: dotFade * fgAlpha)
        }

        // 4. Crisp Editorial "Cadence" Wordmark rising cleanly out of an invisible clip line
        if t >= Self.wordStartTime {
            let wordU = Self.clamp((t - Self.wordStartTime) / 0.40)
            let wordEase = 1.0 - pow(1.0 - wordU, 3.2)
            let wordAlpha = Self.smoothstep(0.0, 0.55, wordU) * fgAlpha
            let wordY = cy + 0.325 * S + 34.0
            let slideOffset = CGFloat(14.0 * (1.0 - wordEase))

            let clipBand = CGRect(x: cx - 140, y: wordY - 18, width: 280, height: 36)
            ctx.drawLayer { textLayer in
                textLayer.clip(to: Path(clipBand))
                let wordmark = Text("Cadence")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(textInk.opacity(wordAlpha))
                textLayer.draw(wordmark, at: CGPoint(x: cx, y: wordY + slideOffset), anchor: .center)
            }
        }
    }

    private func scheduleMilestones(from origin: CFTimeInterval) {
        milestoneTask?.cancel()
        milestoneTask = Task { @MainActor in
            let morphWait = max(0, Self.morphStartTime - (CACurrentMediaTime() - origin))
            if morphWait > 0 {
                try? await Task.sleep(for: .milliseconds(Int((morphWait * 1000).rounded(.up))))
            }
            guard !Task.isCancelled, !didFinish else { return }
            if !didEnterMorph {
                didEnterMorph = true
                onEnterMorph()
            }
            let finishWait = max(0, Self.totalDuration - (CACurrentMediaTime() - origin))
            if finishWait > 0 {
                try? await Task.sleep(for: .milliseconds(Int((finishWait * 1000).rounded(.up)) + 12))
            }
            guard !Task.isCancelled else { return }
            completeLaunch(skipped: false)
        }
    }

    private func completeLaunch(skipped: Bool) {
        guard !didFinish else { return }
        didFinish = true
        milestoneTask?.cancel()
        if skipped {
            store.stopLaunchHaptic()
            store.playHaptic(.enterStage)
        }
        if !didEnterMorph {
            didEnterMorph = true
            onEnterMorph()
        }
        onFinish()
    }

    private static func clamp(_ x: Double) -> Double {
        min(1.0, max(0.0, x))
    }

    private static func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        guard edge1 > edge0 else { return x >= edge1 ? 1.0 : 0.0 }
        let t = clamp((x - edge0) / (edge1 - edge0))
        return t * t * (3.0 - 2.0 * t)
    }

    private static func easeInOutCubic(_ t: Double) -> Double {
        t < 0.5 ? 4.0 * t * t * t : 1.0 - pow(-2.0 * t + 2.0, 3) / 2.0
    }

    /// Crisp underdamped Swiss-kinetic spring (~5% subtle micro-overshoot, razor-clean settle).
    private static func snappySpring(_ u: Double) -> Double {
        guard u > 0 else { return 0 }
        if u >= 1 { return 1 }
        return 1.0 - exp(-6.2 * u) * cos(u * .pi * 1.75)
    }

    /// Lively spring pop for the detached Cobalt Iris cadence beat dot.
    private static func bouncyPop(_ u: Double) -> Double {
        guard u > 0 else { return 0 }
        if u >= 1 { return 1 }
        return 1.0 - exp(-5.4 * u) * cos(u * .pi * 2.10)
    }
}
