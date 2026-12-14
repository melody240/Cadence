import CoreText
import Metal
import MetalKit
import SwiftUI
import UIKit

enum VoiceStageSizeMode: Equatable {
    case expandedEmpty, balanced, compact

    var diameter: CGFloat {
        switch self {
        case .expandedEmpty: 136
        case .balanced: 94
        case .compact: 74
        }
    }
}

enum VoiceDistillStage: Equatable {
    case idle, keyboardInput, listening, extracting, dissolving, morphing, saved

    var displaysLight: Bool {
        self == .idle || self == .listening || self == .extracting
    }
}

private func unit(_ value: Double) -> Double {
    min(1, max(0, value))
}

private func ease(_ value: Double) -> Double {
    let t = unit(value)
    return t * t * (3 - 2 * t)
}

// MARK: - One time base for the ribbon, caret and glyphs

private struct VoicePhrase {
    private(set) var text = ""
    private(set) var starts: [TimeInterval] = []
    private(set) var foldStart: TimeInterval?
    static let foldDuration = 0.34
    static let letterDuration = 0.115

    mutating func update(_ value: String, fromSpeech: Bool, reduced: Bool, now: TimeInterval) {
        guard value != text else { return }
        if text.isEmpty && fromSpeech && !reduced { foldStart = now }

        // Recognition often rewrites the last word. Leave the settled prefix in place.
        let common = zip(text, value).prefix { $0 == $1 }.count
        starts.removeLast(starts.count - common)
        let start = max(now, (foldStart ?? -Self.foldDuration) + Self.foldDuration)
        let next = max(start, (starts.last ?? (start - 0.03)) + 0.03)
        let count = value.count - common
        let budget = fromSpeech ? 0.23 : 0.48
        let step = min(0.036, budget / Double(max(1, count)))
        for i in 0..<count {
            starts.append(reduced ? now : min(start + budget, next + Double(i) * step))
        }
        text = value
    }

    func fold(at time: TimeInterval) -> Double {
        guard !text.isEmpty else { return 0 }
        guard let foldStart else { return 1 }
        return unit((time - foldStart) / Self.foldDuration)
    }
}

private struct VoiceGlyph {
    let index: Int
    let char: Character
    let x: CGFloat
    let end: CGFloat
    let row: Int
    let start: TimeInterval
}

private struct VoiceTypesetting {
    let glyphs: [VoiceGlyph]
    let result: [VoiceGlyph]
    let matches: [Int: Int]
    let incoming: Set<Int>
    let size: CGFloat
    let left: CGFloat
    let rows: Int
    let rowStarts: [Int]
    var leading: CGFloat { ceil(size * 1.42) }
    var finalRow: Int { result.last?.row ?? 0 }

    init(phrase: VoicePhrase, summary: String, width: CGFloat, size: CGFloat) {
        self.size = size
        left = -width * 0.5
        rows = size > 28 ? 2 : 3
        let sourceGlyphs = Self.typeset(phrase.text, starts: phrase.starts, width: width - 9, size: size)
        glyphs = sourceGlyphs
        rowStarts = sourceGlyphs.indices.filter { $0 == 0 || sourceGlyphs[$0 - 1].row != sourceGlyphs[$0].row }
        result = Self.typeset(summary, starts: [], width: width, size: size, maxRows: rows)

        // Keep shared characters in reading order, including repeated words. Only diff
        // the visible rows so pasting a long transcript can't make this quadratic.
        let boundary = rowStarts.isEmpty ? 0 : rowStarts[max(0, rowStarts.count - rows)]
        let source = glyphs[boundary...]
        let delta = result.map(\.char).difference(from: source.map(\.char))
        var removed = Set<Int>()
        var inserted = Set<Int>()
        for change in delta {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }
        let old = source.enumerated().compactMap { removed.contains($0.offset) ? nil : $0.element.index }
        let new = result.indices.filter { !inserted.contains($0) }
        matches = Dictionary(uniqueKeysWithValues: zip(old, new))
        incoming = inserted
    }

    // Core Text breaks lines in UTF-16, the speech parser indexes Swift Characters.
    private static func typeset(
        _ text: String, starts: [TimeInterval], width: CGFloat, size: CGFloat, maxRows: Int? = nil
    ) -> [VoiceGlyph] {
        guard !text.isEmpty, width > 1 else { return [] }
        let font = UIFont.systemFont(ofSize: size, weight: .semibold)
        let attr = NSAttributedString(string: text, attributes: [.font: font, .ligature: 0])
        let setter = CTTypesetterCreateWithAttributedString(attr)
        var slots: [VoiceGlyph] = []
        var cursor = text.startIndex
        var offset = 0
        var row = 0
        while offset < attr.length {
            var length = max(1, CTTypesetterSuggestLineBreak(setter, offset, Double(width)))
            // Avoid leaving one or two Chinese characters alone on the last line.
            // Only rebalance the last pair of rows, never a deliberate line break.
            if offset + length < attr.length, maxRows == nil || row + 1 < (maxRows ?? 0),
               CTTypesetterSuggestLineBreak(setter, offset, Double(width + 3 * size)) == attr.length - offset {
                length = max(1, CTTypesetterSuggestLineBreak(setter, offset, Double(width * 0.65)))
            }
            let line = CTTypesetterCreateLine(setter, CFRange(location: offset, length: length))
            let limit = offset + length
            let truncated = maxRows == row + 1 && limit < attr.length
            let lineWidth = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) - CGFloat(CTLineGetTrailingWhitespaceWidth(line))
            let origin = maxRows == nil ? -width * 0.5 - 4.5 : -min(width, truncated ? width : lineWidth) * 0.5
            while offset < limit, cursor < text.endIndex {
                let char = text[cursor]
                let i = slots.count
                let x0 = CTLineGetOffsetForStringIndex(line, offset, nil)
                offset += char.utf16.count
                let x1 = CTLineGetOffsetForStringIndex(line, offset, nil)
                let ellipsis = truncated && (x1 + size > width || offset >= limit)
                let end = ellipsis ? x0 + size : x1
                slots.append(VoiceGlyph(
                    index: i, char: ellipsis ? "…" : char, x: origin + (x0 + end) * 0.5,
                    end: origin + end, row: row, start: i < starts.count ? starts[i] : 0
                ))
                if ellipsis { return slots }
                cursor = text.index(after: cursor)
            }
            row += 1
            if row == maxRows { break }
        }
        return slots
    }

    func rowY(_ row: Int, through last: Int) -> CGFloat {
        let first = max(0, last - rows + 1)
        return (CGFloat(row) - CGFloat(first + last) * 0.5) * leading
    }

    func pen(at time: TimeInterval, reduced: Bool) -> (tip: CGPoint, last: Int, shift: CGFloat) {
        guard let slot = reduced ? glyphs.last : glyphs.last(where: { $0.start <= time }) else {
            return (CGPoint(x: left, y: 0), 0, 0)
        }
        let row = slot.row
        let prev = slot.index > 0 ? glyphs[slot.index - 1] : nil
        let x = prev?.row == row ? (prev?.end ?? left) + 4 : left
        let glide = reduced ? 1 : ease((time - slot.start) / 0.044)
        var shift: CGFloat = 0
        if !reduced && row > 0 {
            let first = glyphs[rowStarts[row]]
            let dy = rowY(row - 1, through: row - 1) - rowY(row - 1, through: row)
            shift = dy * (1 - ease((time - first.start) / 0.17))
        }
        return (CGPoint(x: x + (slot.end + 4 - x) * glide, y: rowY(row, through: row) + shift), row, shift)
    }
}

// MARK: - Procedural glass, four moving sheets of light and a spectral caret

private struct VoiceUniforms {
    var viewSize: SIMD4<Float>    // points, scale, dark appearance
    var shapeParams: SIMD4<Float> // lens diameter, ribbon width, opening, fold
    var waveParams: SIMD4<Float>  // phase, amplitude, treble, syllable onset
    var stateParams: SIMD4<Float> // caret x/y relative to center, height, press scale
}

final class VoiceMetalPipeline: @unchecked Sendable {
    static let shared = VoiceMetalPipeline()

    private let lock = NSLock()
    private var cachedDevice: MTLDevice?
    private var cachedQueue: MTLCommandQueue?
    private var cachedPipeline: MTLRenderPipelineState?
    private var didAttempt = false

    static func prewarm() {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = shared.acquire()
        }
    }

    func acquire() -> (MTLDevice, MTLCommandQueue, MTLRenderPipelineState)? {
        lock.lock()
        defer { lock.unlock() }
        if let d = cachedDevice, let q = cachedQueue, let p = cachedPipeline {
            return (d, q, p)
        }
        guard !didAttempt else { return nil }
        didAttempt = true
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            return nil
        }
        do {
            let library = try device.makeLibrary(source: VoiceMetalSource.source, options: nil)
            guard let vfn = library.makeFunction(name: "cadenceVoiceVertex"),
                  let ffn = library.makeFunction(name: "cadenceVoiceFragment") else {
                return nil
            }
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vfn
            desc.fragmentFunction = ffn
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm
            desc.colorAttachments[0].isBlendingEnabled = false
            let pipeline = try device.makeRenderPipelineState(descriptor: desc)
            cachedDevice = device
            cachedQueue = queue
            cachedPipeline = pipeline
            return (device, queue, pipeline)
        } catch {
            return nil
        }
    }
}

enum VoiceMetalSource {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct VoiceUniforms {
        float4 viewSize;
        float4 shapeParams;
        float4 waveParams;
        float4 stateParams;
    };

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    vertex VertexOut cadenceVoiceVertex(uint vid [[vertex_id]]) {
        const float2 ndc[3] = {
            float2(-1.0, -1.0),
            float2( 3.0, -1.0),
            float2(-1.0,  3.0)
        };
        float2 p = ndc[vid];
        VertexOut out;
        out.position = float4(p, 0.0, 1.0);
        out.uv = float2((p.x + 1.0) * 0.5, (1.0 - p.y) * 0.5);
        return out;
    }

    inline float sq(float v) { return v * v; }
    inline float bell(float v) { return exp2(-1.44 * v * v); }

    // A folded sheet: the first edge is lit, the far edge transmits the layer behind it.
    inline float3 silk(float y, float a, float b, float3 hue, float edge) {
        float dist = abs(y - a);
        float span = max(abs(b - a), edge);
        float fill = 1.0 - smoothstep(0.0, 1.0, dist / span);
        fill *= smoothstep(-edge, edge, (y - a) * sign(b - a));
        float seam = bell(dist / edge);
        float haze = bell(dist / (edge * 5.0 + 0.13 * span));
        return hue * (0.78 * fill + 0.48 * seam + 0.22 * haze);
    }

    inline float3 ribbons(float2 p, float width, float height, float t, float treble) {
        float x = p.x / width;
        float env = sq(max(0.0, 1.0 - x*x));
        env *= env;
        float y = p.y / height;
        float s = t + 2.1 * x;
        float sway = 0.22 * sin(3.4*x - 1.3*t) + 0.09 * sin(5.5*x + t);
        float a = env * (0.91 * sin(s) + sway);
        float b = env * (0.96 * sin(s + 2.24) + sway);
        float c = env * (0.86 * sin(s + 4.33) + sway);
        float d = env * (0.55 * sin(3.6*x - 1.26*t + 1.8) + sway);
        float edge = max(0.034, 0.63 / height) + 0.022 * treble;
        float drift = 0.5 + 0.5 * sin(0.87*t + 4.2*x);
        float3 fire = mix(float3(1.28,0.035,0.055), float3(1.36,0.72,0.035), drift);
        float3 sea = mix(float3(0.01,0.20,1.55), float3(0.01,1.05,1.12), 1.0-drift);
        float3 iris = mix(float3(0.18,0.09,1.33), float3(1.0,0.06,0.58), 0.5+0.5*cos(3.5*x-t));
        float3 sun = mix(float3(0.08,1.18,0.82), float3(1.3,0.96,0.33), drift);
        float3 light = silk(y,a,b,fire,edge) + silk(y,b,c,sea,edge)
                     + silk(y,c,a,iris,edge)*0.88 + silk(y,d,b,sun,edge)*0.77;
        light += float3(1.0,0.98,0.97) * (0.31 * bell((y-d)/(edge*1.5)) + 0.34 * bell((y-d)/0.23)) * env;
        light += mix(sea, fire, 0.5 + 0.5*sin(t-3.0*x)) * bell(y*1.12) * (0.12 * env);
        return light * smoothstep(0.0,0.52,env);
    }

    fragment float4 cadenceVoiceFragment(VertexOut in [[stage_in]], constant VoiceUniforms &u [[buffer(0)]]) {
        float2 size = u.viewSize.xy;
        float2 p = (in.uv - 0.5) * size;
        float pixel = 1.0/u.viewSize.z;
        float dark = u.viewSize.w;
        float open = u.shapeParams.z;
        float fold = u.shapeParams.w;
        float t = u.waveParams.x;
        float level = u.waveParams.y;
        float treble = u.waveParams.z;
        float pulse = u.waveParams.w;
        float r = 0.5 * u.shapeParams.x * u.stateParams.w;
        float2 q = p / r;
        float radius = length(q);
        float rad = (radius - 1.0) * r;
        float inside = 1.0 - smoothstep(-pixel,pixel,rad);
        float shell = (1.0 - smoothstep(0.02,0.78,open)) * (1.0 - fold);
        float glass = inside * shell;
        float3 color = float3(0.0);
        float alpha = 0.0;

        if (shell > 0.0) {
            float shadow = bell((q.y-1.06)/0.115) * bell(q.x/0.63) * shell;
            alpha = shadow * mix(0.21,0.42,dark);
            color = float3(0.11,0.14,0.29) * alpha;
            if (inside > 0.0) {
                float z = sqrt(max(0.0,1.0-dot(q,q)));
                float3 normal = float3(q,z);
                float fresnel = powr(max(0.0,1.0-z), 2.4);
                float3 sky = float3(0.12,0.13,0.19) * smoothstep(0.0,1.0,-q.y);
                float3 body = float3(0.027,0.030,0.063) + sky + float3(0.023,0.049,0.107)*sq(q.y);
                float3 rim = mix(float3(0.34,0.47,0.95),float3(0.96,0.52,0.33),0.5-0.5*q.y);
                float arc = powr(saturate(dot(normal, float3(-0.57,-0.80,0.18))), 19.0);
                float lower = powr(saturate(dot(normal, float3(0.77,0.58,0.26))), 24.0);
                body += (0.16 + 0.24*(1.0-dark)) * fresnel * rim;
                body += float3(0.93,0.98,1.0)*(0.38*arc + 0.22*lower)*bell((z-0.22)/0.17);
                body += (rim + arc + lower) * (0.28+0.30*(1.0-dark)) * bell((rad+0.48)/0.63);
                float3 glint = mix(float3(0.10,0.52,1.0),float3(1.0,0.43,0.12),0.5+0.5*sin(t+q.x*2.1));
                body += glint * (fresnel + 0.1) * bell((q.y-0.06*sin(t+q.x*2.5))/0.18);
                float reflection = 0.62+0.17*sq(q.x)+0.055*sin(q.x*4.5+t);
                body += mix(float3(0.28,0.09,0.75),float3(0.03,0.56,1.0),0.5+0.5*q.x)
                      * bell((q.y-reflection)/0.10) * bell(q.x/0.53) * 0.15;
                color = mix(color,body,glass);
                alpha = mix(alpha,1.0,glass);
            }
        }

        // Shrink the same moving bands towards the first character, then turn the tip upright.
        float slide = smoothstep(0.04,0.97,fold);
        float2 loc = p - u.stateParams.xy * slide;
        float width = mix(r*1.08, u.shapeParams.y * 0.5,open);
        float height = mix(r*(0.278+0.034*sin(1.55*t)),width*(0.165+0.16*level+0.047*pulse),open);
        width = mix(width,2.0,smoothstep(0.0,0.82,fold));
        height = mix(height,4.0,smoothstep(0.02,0.71,fold));
        float caret = smoothstep(0.48,0.92,fold);
        if (abs(loc.x) < width && abs(loc.y) < height*3.8 && caret < 1.0) {
            float3 rgb = ribbons(loc,width,height,t,treble);
            float power = max(rgb.r,max(rgb.g,rgb.b));
            float opacity = saturate(power * mix(0.94,1.7,dark));
            float3 shine = saturate(rgb);
            float3 pigment = saturate(rgb/(0.008+1.04*power));
            float blend = (1.0-dark)*(1.0-glass);
            float3 ink = mix(shine,pigment*opacity,blend);
            color = color * (1.0-opacity * blend) + ink * (1.0-caret);
            alpha = max(alpha,opacity*(1.0-caret));
        }

        if (caret > 0.0) {
            float h = mix(2.0,u.stateParams.z*0.5,caret);
            float d = length(float2(loc.x,max(0.0,abs(loc.y)-h+1.6)));
            float3 hue = mix(float3(1.0,0.49,0.10),float3(0.13,0.53,1.0),smoothstep(-h,h,loc.y));
            float core = 1.0-smoothstep(1.1,1.8,d);
            float a = (core + (1.0-core) * 0.48*bell(d/5.0)) * caret;
            float3 tip = mix(hue,mix(hue*0.83,float3(1.0),dark),core);
            color = mix(color,tip,a);
            alpha = mix(alpha,1.0,a);
        }
        return float4(min(color,float3(alpha)),alpha);
    }
    """
}

private struct VoiceLight: UIViewRepresentable {
    let voice: ScheduleVoiceRecognizer
    let stage: VoiceDistillStage
    let diameter: CGFloat
    let phrase: VoicePhrase
    let layout: VoiceTypesetting
    let visible: Bool
    let pressed: Bool
    let dark: Bool
    let reduced: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> MTKView {
        let cache = context.coordinator.cache
        let view = MTKView(frame: .zero, device: cache?.0)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.layer.isOpaque = false
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.isUserInteractionEnabled = false
        view.isPaused = true
        view.delegate = context.coordinator
        if cache == nil {
            let fallback = UIImageView(image: UIImage(systemName: "waveform.circle.fill"))
            fallback.contentMode = .scaleAspectFit
            fallback.tintColor = .systemIndigo
            fallback.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(fallback)
            NSLayoutConstraint.activate([
                fallback.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                fallback.centerYAnchor.constraint(equalTo: view.centerYAnchor),
                fallback.heightAnchor.constraint(equalToConstant: 64),
                fallback.widthAnchor.constraint(equalToConstant: 64)
            ])
        }
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        let renderer = context.coordinator
        renderer.input = self
        guard renderer.cache != nil else {
            view.subviews.first?.isHidden = !phrase.text.isEmpty
            return
        }
        let fps = stage == .idle || ProcessInfo.processInfo.isLowPowerModeEnabled ? 30 : 120
        if view.preferredFramesPerSecond != fps { view.preferredFramesPerSecond = fps }
        let paused = !visible || reduced || !stage.displaysLight
        if view.isPaused != paused {
            renderer.previous = nil
            view.isPaused = paused
        }
        if view.enableSetNeedsDisplay != reduced { view.enableSetNeedsDisplay = reduced }
        if visible && reduced && stage.displaysLight { view.setNeedsDisplay() }
    }

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate {
        let cache = VoiceMetalPipeline.shared.acquire()
        var input: VoiceLight
        var previous: CFTimeInterval?
        private var phase = 3.65
        private var diameter: CGFloat
        private var opening: CGFloat = 0
        private var scale: CGFloat = 1
        private var amplitude: CGFloat = 0

        init(_ input: VoiceLight) {
            self.input = input
            diameter = input.diameter
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            if input.reduced { view.setNeedsDisplay() }
        }

        func draw(in view: MTKView) {
            guard input.visible, input.stage.displaysLight,
                  let (_, queue, pipeline) = cache,
                  let pass = view.currentRenderPassDescriptor,
                  let drawable = view.currentDrawable,
                  let buffer = queue.makeCommandBuffer(),
                  let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }

            let now = CACurrentMediaTime()
            let dt = min(0.05, now - (previous ?? now))
            previous = now
            let reduced = input.reduced
            let listening = input.stage == .listening
            let acoustic = listening && !reduced ? input.voice.acoustic : .zero
            let level = min(1, 0.54 * acoustic.level + 0.46 * acoustic.low + 0.22 * acoustic.syllablePulse)
            let folded = !input.phrase.text.isEmpty && input.stage != .idle
            let fold = folded ? (reduced ? 1 : input.phrase.fold(at: now)) : 0
            let target: CGFloat = listening || folded ? 1 : 0

            func approach(_ current: CGFloat, _ value: CGFloat, _ tau: Double) -> CGFloat {
                if reduced { return value }
                return current + (value - current) * (1 - exp(-dt / tau))
            }
            opening = approach(opening, target, 0.095)
            diameter = approach(diameter, input.diameter, 0.09)
            scale = approach(scale, input.pressed ? 0.91 : 1, 0.045)
            amplitude = approach(amplitude, level, level > amplitude ? 0.032 : 0.14)
            if !reduced { phase += dt * (0.95 + opening * 2.9 + 4.2 * acoustic.mid + 1.8 * amplitude) }

            let tip = input.layout.pen(at: now, reduced: reduced).tip
            let caretHeight = input.layout.size * (1.08 + 0.32 * amplitude + 0.09 * acoustic.syllablePulse)
            let size = view.bounds.size
            let width = min(294, size.width * 0.84)
            var uniforms = VoiceUniforms(
                viewSize: .init(Float(size.width), Float(size.height), Float(view.contentScaleFactor), input.dark ? 1 : 0),
                shapeParams: .init(Float(diameter), Float(width), Float(opening), Float(fold)),
                waveParams: .init(Float(phase), Float(amplitude), Float(acoustic.high), Float(acoustic.syllablePulse)),
                stateParams: .init(Float(tip.x), Float(tip.y), Float(caretHeight), Float(scale))
            )
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<VoiceUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            buffer.present(drawable)
            buffer.commit()
        }
    }
}

// MARK: - Live transcription and in-place editing

private struct VoiceText: View {
    let layout: VoiceTypesetting
    let keep: [Bool]
    let condenseStart: TimeInterval?
    let stage: VoiceDistillStage
    let dark: Bool
    let reduced: Bool
    let visible: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduced || !visible || stage == .saved)) { _ in
            let time = CACurrentMediaTime()
            Canvas { context, bounds in
                context.translateBy(x: bounds.width / 2, y: bounds.height / 2)
                draw(in: context, at: time)
            }
        }
        .allowsHitTesting(false)
    }

    private func draw(in context: GraphicsContext, at time: CFTimeInterval) {
        let pen = layout.pen(at: time, reduced: reduced)
        let elapsed = condenseStart.map { reduced || stage == .saved ? 1 : max(0, time - $0) } ?? 0
        let ink = CadenceStudioPalette.ink
        let accent = dark ? Color(red: 0.61, green: 0.83, blue: 1) : CadenceStudioPalette.violetAdaptive
        let font = Font.system(size: layout.size, weight: .semibold)

        func glyph(_ slot: VoiceGlyph, x: CGFloat, y: CGFloat, alpha: Double = 1, tint: Double = 0, stretch: Double = 1) {
            guard alpha > 0.001, !slot.char.isWhitespace else { return }
            var c = context
            c.translateBy(x: x, y: y)
            c.scaleBy(x: stretch, y: 1)
            c.opacity = alpha
            let letter = Text(String(slot.char)).font(font)
            c.draw(letter.foregroundStyle(ink), at: .zero)
            if tint > 0.01 {
                c.opacity = alpha * tint
                c.draw(letter.foregroundStyle(accent), at: .zero)
            }
        }

        if elapsed >= 0.73 {
            for slot in layout.result {
                glyph(slot, x: slot.x, y: layout.rowY(slot.row, through: layout.finalRow))
            }
            return
        }

        let first = max(0, pen.last - layout.rows + 1)
        let sweep = (time.truncatingRemainder(dividingBy: 1.5) / 1.5) * 1.6 - 0.3
        guard !layout.rowStarts.isEmpty else { return }
        for slot in layout.glyphs[layout.rowStarts[first]...] {
            if slot.row > pen.last { break }
            let y = layout.rowY(slot.row, through: pen.last) + pen.shift
            let u = (slot.x - layout.left) / max(1, -2 * layout.left)
            if condenseStart == nil {
                let show = reduced ? 1 : ease((time - slot.start) / VoicePhrase.letterDuration)
                let shimmer = stage == .extracting && !reduced ? max(0, 1 - abs(sweep - u) * 5) * 0.87 : 0
                glyph(slot, x: slot.x, y: y + 4 * (1 - show), alpha: show, tint: shimmer)
            } else if let index = layout.matches[slot.index] {
                let target = layout.result[index]
                let targetY = layout.rowY(target.row, through: layout.finalRow)
                // When two lines become one, close the horizontal gap before merging baselines.
                let merging = layout.finalRow < pen.last
                let p = merging ? ease((elapsed - 0.17) / 0.34) : ease((elapsed - 0.19 - 0.055 * u) / 0.43)
                let dx = target.x - slot.x
                let rise = merging ? ease((elapsed - 0.43) / 0.27) : p
                let streak = sin(p * .pi) * min(0.18, abs(dx) / 440)
                glyph(slot, x: slot.x + dx * p, y: y + (targetY - y) * rise,
                      tint: ease(elapsed / 0.18) * (1 - p) * 0.64, stretch: 1 + streak)
            } else {
                let key = slot.index < keep.count && keep[slot.index]
                let fade = ease((elapsed - (key ? 0.15 : 0.02) - 0.06 * u) / 0.22)
                glyph(slot, x: slot.x, y: y - fade * 4, alpha: 1 - fade, tint: key ? 0.52 : 0)
            }
        }

        for i in layout.incoming {
            let slot = layout.result[i]
            let u = Double(i) / Double(max(1, layout.result.count))
            let show = ease((elapsed - 0.39 - u * 0.10) / 0.22)
            let y = layout.rowY(slot.row, through: layout.finalRow)
            glyph(slot, x: slot.x, y: y + 7 * (1 - show), alpha: show, tint: 1 - show)
        }
    }
}

// MARK: - Reminder input

struct ReminderVoiceStageView: View {
    @Environment(Store.self) private var store
    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let voice: ScheduleVoiceRecognizer
    let sizeMode: VoiceStageSizeMode
    let isVisible: Bool
    @Binding var stage: VoiceDistillStage
    let interruptToken: Int
    let onCommitted: ([ScheduleAIItemDraft]) -> Void

    @ScaledMetric(relativeTo: .title3) private var fontSize: CGFloat = 23
    @GestureState private var pressed = false
    @State private var hasPresentedLight = false
    @State private var phrase = VoicePhrase()
    @State private var keepMask: [Bool] = []
    @State private var distilledLines: [String] = []
    @State private var condenseStart: TimeInterval?
    @State private var pipelineTask: Task<Void, Never>?
    @State private var typedText = ""
    @FocusState private var textFieldFocused: Bool

    private var dark: Bool { colorScheme == .dark }
    private var hasTranscript: Bool { !phrase.text.isEmpty }
    private var idle: Bool { stage == .idle }
    private var empty: Bool { sizeMode == .expandedEmpty }
    private var motion: Animation? { reduceMotion ? nil : .spring(response: 0.41, dampingFraction: 0.87) }

    private func centerY(_ height: CGFloat) -> CGFloat {
        if stage == .keyboardInput { return max(34, height - 52) }
        if idle && !empty {
            return max(height * 0.5, height - (sizeMode == .balanced ? 91 : 69))
        }
        let target = height * (idle ? 0.48 : 0.54)
        return max(0, min(target, max(height * 0.39, height - 126)))
    }

    var body: some View {
        GeometryReader { geo in
            let width = min(472, geo.size.width)
            let textWidth = max(100, width - (width < 350 ? 44 : 64))
            let summary = distilledLines.joined(separator: "\n")
            let layout = VoiceTypesetting(phrase: phrase, summary: summary, width: textWidth, size: min(32, max(20, fontSize)))
            let diameter = sizeMode.diameter

            ZStack {
                // The schedule tab prewarms Metal while its agenda is visible.
                if isVisible || hasPresentedLight {
                    VoiceLight(
                        voice: voice, stage: stage, diameter: diameter, phrase: phrase, layout: layout,
                        visible: isVisible, pressed: pressed, dark: dark, reduced: reduceMotion
                    )
                    .frame(width: width, height: 212)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .opacity(stage.displaysLight ? 1 : 0)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.14).delay(idle ? 0.14 : 0), value: stage.displaysLight)
                    .onAppear { hasPresentedLight = true }
                }

                if idle || (stage == .listening && !hasTranscript) {
                    Button {
                        if idle { startListening() } else { interruptListeningAndProcess() }
                    } label: {
                        Color.clear
                            .frame(width: idle ? diameter + 12 : min(width, 294), height: idle ? diameter + 12 : 120)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .simultaneousGesture(DragGesture(minimumDistance: 0).updating($pressed) { _, state, _ in state = true })
                    .accessibilityLabel(idle ? "语音记事" : "轻点结束说话")
                    .accessibilityIdentifier("schedule.voice.orb")
                }

                if idle {
                    idleControls
                        .offset(x: empty ? 0 : diameter * 0.5 + 38,
                                y: empty ? diameter * 0.5 + 43 : 0)
                        .transition(.opacity)
                } else if stage == .keyboardInput {
                    inCloudKeyboardField()
                        .frame(width: max(160, width - 32), height: 62)
                        .background(CadenceStudioPalette.stageWell, in: Capsule())
                        .overlay { Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.7) }
                        .shadow(color: .black.opacity(dark ? 0.2 : 0.06), radius: 12, y: 5)
                        .transition(.opacity)
                } else if hasTranscript {
                    VoiceText(layout: layout, keep: keepMask, condenseStart: condenseStart,
                              stage: stage, dark: dark, reduced: reduceMotion, visible: isVisible)
                        .frame(width: width, height: 176)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(stage == .saved || stage == .morphing ? summary : phrase.text)
                        .transition(.opacity)
                }

                if stage == .listening {
                    HStack(spacing: 28) {
                        toolButton("xmark", label: "取消语音", action: cancelListening)
                        if hasTranscript {
                            toolButton("checkmark", label: "结束说话并添加提醒", primary: true, action: interruptListeningAndProcess)
                                .transition(.opacity)
                        }
                    }
                    .offset(y: min(102, geo.size.height * 0.37))
                    .animation(motion, value: hasTranscript)
                    .transition(.opacity)
                } else if stage == .saved {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(CadenceStudioPalette.mintCalm)
                        .offset(y: min(83, geo.size.height * 0.37))
                        .accessibilityLabel("已记下")
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.7).combined(with: .opacity))
                }
            }
            .frame(width: width, height: 212)
            .position(x: geo.size.width / 2, y: centerY(geo.size.height))
            .animation(motion, value: stage)
            .animation(motion, value: sizeMode)
        }
        .onAppear {
            voice.onAutoSilenceFinish = { captured in
                guard stage == .listening else { return }
                handleCapturedSpeech(captured, wasAlreadyStreamedLive: true)
            }
        }
        .onDisappear {
            pipelineTask?.cancel()
            voice.onAutoSilenceFinish = nil
            if voice.isListening { voice.cancel() }
            resetVesselToIdle()
        }
        .onChange(of: stage) { previous, next in
            if next == .idle && (previous == .listening || previous == .keyboardInput) {
                pipelineTask?.cancel()
                resetVesselToIdle()
            }
        }
        .onChange(of: voice.transcript) { _, updated in
            guard stage == .listening else { return }
            syncLiveStreamingTranscript(updated)
        }
        .onChange(of: interruptToken) { _, _ in
            if stage == .listening {
                interruptListeningAndProcess()
            } else if stage == .keyboardInput {
                closeKeyboardCapsule()
            }
        }
        .onChange(of: voice.phase) { _, next in
            switch next {
            case .error(let message), .permissionDenied(let message):
                if stage == .listening { resetVesselToIdle() }
                scheduleStore.showReceipt(message, tone: .warning)
            default: break
            }
        }
    }

    private var idleControls: some View {
        HStack(spacing: 10) {
            if empty {
                Button("轻点说话", action: startListening)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    .frame(minHeight: 44)
                    .buttonStyle(.plain)
            }
            toolButton("keyboard", label: "键盘输入", action: openKeyboardCapsule)
        }
    }

    private func toolButton(_ icon: String, label: String, primary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: primary ? .bold : .semibold))
                .foregroundStyle(primary ? CadenceStudioPalette.ctaInk : CadenceStudioPalette.secondaryInk)
                .frame(width: idle ? 36 : 46, height: idle ? 36 : 46)
                .background(primary ? CadenceStudioPalette.ctaFill : CadenceStudioPalette.stageWell, in: Circle())
                .overlay { Circle().strokeBorder(CadenceStudioPalette.hairline, lineWidth: primary ? 0 : 0.7) }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Circle())
        }
        .buttonStyle(CadencePressStyle(scale: 0.92))
        .accessibilityLabel(label)
    }

    private func inCloudKeyboardField() -> some View {
        let trimmed = typedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let fieldInk = dark ? Color.white.opacity(0.96) : CadenceStudioPalette.ink
        let promptInk = dark ? Color.white.opacity(0.46) : CadenceStudioPalette.secondaryInk.opacity(0.75)
        let chipBg = dark ? Color.white.opacity(0.12) : Color.black.opacity(0.055)

        return HStack(spacing: 10) {
            Button {
                closeKeyboardCapsule()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(dark ? Color.white.opacity(0.74) : CadenceStudioPalette.secondaryInk)
                    .frame(width: 28, height: 28)
                    .background(chipBg, in: Circle())
            }
            .buttonStyle(CadencePressStyle(scale: 0.90))
            .accessibilityLabel("关闭输入")

            TextField(
                "",
                text: $typedText,
                prompt: Text("写下要记住的事").foregroundStyle(promptInk)
            )
            .font(.system(size: 16.5, weight: .medium, design: .rounded))
            .foregroundStyle(fieldInk)
            .tint(CadenceStudioPalette.violetAdaptive)
            .focused($textFieldFocused)
            .onAppear { textFieldFocused = true }
            .submitLabel(.done)
            .onSubmit {
                submitTypedSentence()
            }

            Button {
                submitTypedSentence()
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(
                        trimmed.isEmpty
                            ? (dark ? Color.white.opacity(0.35) : CadenceStudioPalette.secondaryInk.opacity(0.5))
                            : CadenceStudioPalette.ctaInk
                    )
                    .frame(width: 32, height: 32)
                    .background(
                        trimmed.isEmpty ? chipBg : CadenceStudioPalette.ctaFill,
                        in: Circle()
                    )
            }
            .buttonStyle(CadencePressStyle(scale: 0.90))
            .accessibilityLabel("添加提醒")
            .disabled(trimmed.isEmpty)
        }
        .padding(.horizontal, 18)
    }

    private func syncLiveStreamingTranscript(_ raw: String) {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        phrase.update(cleaned, fromSpeech: true, reduced: reduceMotion, now: CACurrentMediaTime())
    }

    private func openKeyboardCapsule() {
        guard idle else { return }
        store.playHaptic(.selection)
        stage = .keyboardInput
    }

    private func closeKeyboardCapsule() {
        store.playHaptic(.soft)
        resetVesselToIdle()
    }

    private func startListening() {
        guard idle else { return }
        store.playHaptic(.press)
        stage = .listening
        pipelineTask = Task { @MainActor in
            guard !Task.isCancelled else { return }
            let started = await voice.startListening()
            guard !Task.isCancelled, stage == .listening else { return }
            if !started {
                resetVesselToIdle()
            } else if !voice.transcript.isEmpty {
                syncLiveStreamingTranscript(voice.transcript)
            }
        }
    }

    private func cancelListening() {
        guard stage == .listening else { return }
        store.playHaptic(.soft)
        pipelineTask?.cancel()
        voice.cancel()
        resetVesselToIdle()
    }

    private func interruptListeningAndProcess() {
        guard stage == .listening else { return }
        let captured = voice.finishAndCaptureTranscript()
        let finalSpeech = captured.isEmpty ? phrase.text : captured
        if finalSpeech.isEmpty {
            cancelListening()
        } else {
            handleCapturedSpeech(finalSpeech, wasAlreadyStreamedLive: true)
        }
    }

    private func submitTypedSentence() {
        let trimmed = typedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard stage == .keyboardInput, !trimmed.isEmpty else { return }
        typedText = ""
        textFieldFocused = false
        handleCapturedSpeech(trimmed, wasAlreadyStreamedLive: false)
    }

    private func resetVesselToIdle() {
        stage = .idle
        textFieldFocused = false
        typedText = ""
        phrase = VoicePhrase()
        keepMask = []
        distilledLines = []
        condenseStart = nil
    }

    private func handleCapturedSpeech(_ rawText: String, wasAlreadyStreamedLive: Bool) {
        let cleaned = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            cancelListening()
            return
        }

        pipelineTask?.cancel()
        store.playHaptic(.selection)
        let now = CACurrentMediaTime()
        phrase.update(cleaned, fromSpeech: wasAlreadyStreamedLive, reduced: reduceMotion, now: now)
        stage = .extracting
        let activeModel = try? store.aiSettings()
        pipelineTask = Task { @MainActor in
            async let parsedDraftsTask = scheduleStore.parseVoiceReminder(cleaned, model: activeModel)
            // Parse concurrently. Even an immediate offline result should let the last word settle.
            let duration = max(0.19, (phrase.starts.last ?? now) - now + VoicePhrase.letterDuration + 0.14)
            if !reduceMotion { try? await Task.sleep(for: .seconds(duration)) }
            guard !Task.isCancelled else { return }

            let drafts = await parsedDraftsTask
            guard !Task.isCancelled else { return }

            let effectiveDrafts: [ScheduleAIItemDraft] = drafts.isEmpty
                ? [ScheduleAIItemDraft(
                    kind: .reminder,
                    isSelected: true,
                    title: cleaned,
                    dueDate: nil,
                    hasSpecificTime: false,
                    keyFragments: [cleaned],
                    distilledDisplayText: cleaned
                )]
                : drafts

            let allFragments = effectiveDrafts.flatMap(\.keyFragments)
            let leadTitle = effectiveDrafts.first?.title ?? cleaned
            keepMask = SchedulePlannerEngine.computeKeepMask(
                rawText: cleaned,
                keyFragments: allFragments,
                title: leadTitle
            )
            distilledLines = effectiveDrafts.map { item in
                if !item.distilledDisplayText.isEmpty {
                    return item.distilledDisplayText
                }
                return SchedulePlannerEngine.formatDistilledSummary(
                    title: item.title,
                    dueDate: item.dueDate,
                    hasSpecificTime: item.hasSpecificTime
                )
            }

            condenseStart = CACurrentMediaTime()
            stage = .dissolving
            if !reduceMotion { try? await Task.sleep(for: .milliseconds(230)) }
            guard !Task.isCancelled else { return }
            stage = .morphing
            if !reduceMotion { try? await Task.sleep(for: .milliseconds(510)) }
            guard !Task.isCancelled else { return }

            let count = await scheduleStore.commitDistilledReminders(effectiveDrafts)
            guard !Task.isCancelled else { return }

            if count > 0 {
                store.playHaptic(.success)
                onCommitted(effectiveDrafts)
                if count == effectiveDrafts.filter(\.isSelected).count {
                    stage = .saved
                    try? await Task.sleep(for: .milliseconds(880))
                }
            }
            guard !Task.isCancelled else { return }
            voice.resetToIdle()
            resetVesselToIdle()
        }
    }
}
