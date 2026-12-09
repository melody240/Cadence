import CoreText
import Metal
import MetalKit
import SwiftUI
import UIKit

// MARK: - Voice Stage Visual & Layout State

enum VoiceStageSizeMode: Equatable {
    /// No active reminders: generous ambient light field floating in lower-center stage.
    case expandedEmpty
    /// Active reminders in stacked 3D deck mode: balanced ambient orb below the deck.
    case balanced
    /// Active reminders in default expanded scrollable list mode: compact soft-edge orb.
    case compact

    var idleOrbSize: CGSize {
        switch self {
        case .expandedEmpty: CGSize(width: 144, height: 108)
        case .balanced: CGSize(width: 112, height: 84)
        case .compact: CGSize(width: 92, height: 68)
        }
    }

    var listeningOrbSize: CGSize {
        switch self {
        case .expandedEmpty: CGSize(width: 218, height: 126)
        case .balanced: CGSize(width: 202, height: 116)
        case .compact: CGSize(width: 190, height: 108)
        }
    }
}

enum VoiceDistillStage: Equatable {
    case idle
    case keyboardInput
    case listening
    case extracting
    case typing
    case dissolving
    case morphing
    case saved

    var isTextCard: Bool {
        switch self {
        case .keyboardInput, .extracting, .typing, .dissolving, .morphing, .saved: true
        case .idle, .listening: false
        }
    }
}

// MARK: - 1. 120Hz Continuous Spring & Phase-Integration Physics Engine

@MainActor
final class SiriOrbPhysicsEngine {
    struct SpringValue {
        var value: Double
        var velocity: Double = 0

        mutating func step(target: Double, omega: Double, zeta: Double, dt: Double) {
            let force = -omega * omega * (value - target) - 2.0 * zeta * omega * velocity
            velocity += force * dt
            value += velocity * dt
        }
    }

    var widthSpring = SpringValue(value: 92)
    var heightSpring = SpringValue(value: 68)
    var capsuleMixSpring = SpringValue(value: 0.0)
    var waveFloorMixSpring = SpringValue(value: 0.0)
    var amplitudeSpring = SpringValue(value: 0.16)
    var dispersionSpring = SpringValue(value: 0.052)
    var energySpring = SpringValue(value: 0.40)
    var waveVisSpring = SpringValue(value: 1.0)
    var auroraVisSpring = SpringValue(value: 0.0)
    var listenMixSpring = SpringValue(value: 0.0)
    var pressScaleSpring = SpringValue(value: 1.0)

    var phase: Double = 0.0

    private var smoothLow: Double = 0.0
    private var smoothMid: Double = 0.0
    private var smoothHigh: Double = 0.0
    private var smoothLevel: Double = 0.0
    private var smoothPulse: Double = 0.0
    private var lastTime: CFTimeInterval?
    private var initializedSize = false

    func impulseTap() {
        energySpring.velocity += 2.6
        dispersionSpring.velocity += 0.24
        amplitudeSpring.velocity += 1.4
    }

    func resetClockContinuity() {
        lastTime = nil
    }

    static func targetVesselSize(
        stage: VoiceDistillStage,
        hasLiveTranscript: Bool,
        sizeMode: VoiceStageSizeMode,
        availableWidth: CGFloat,
        textHeight: CGFloat
    ) -> CGSize {
        let maxCardW = min(356, max(256, availableWidth - 28))
        switch stage {
        case .idle:
            return sizeMode.idleOrbSize
        case .listening:
            if hasLiveTranscript {
                return CGSize(width: maxCardW, height: min(176, max(106, textHeight + 54)))
            }
            return sizeMode.listeningOrbSize
        case .keyboardInput:
            return CGSize(width: maxCardW, height: 68)
        case .extracting, .typing, .dissolving:
            return CGSize(width: maxCardW, height: min(172, max(102, textHeight + 48)))
        case .morphing, .saved:
            return CGSize(width: maxCardW, height: min(154, max(92, textHeight + 44)))
        }
    }

    func advance(
        to now: CFTimeInterval,
        sizeMode: VoiceStageSizeMode,
        stage: VoiceDistillStage,
        hasLiveTranscript: Bool,
        availableWidth: CGFloat,
        textHeight: CGFloat,
        acoustic: VoiceAcousticFrame,
        isPressed: Bool,
        reduced: Bool
    ) {
        let targetSize = Self.targetVesselSize(
            stage: stage,
            hasLiveTranscript: hasLiveTranscript,
            sizeMode: sizeMode,
            availableWidth: availableWidth,
            textHeight: textHeight
        )

        let isListening = stage == .listening
        let isStreamingSpeech = isListening && hasLiveTranscript
        let isCardShape = isStreamingSpeech || stage.isTextCard
        let targetCapsuleMix = isCardShape ? 1.0 : 0.0
        let targetWaveFloorMix = isStreamingSpeech ? 1.0 : (stage.isTextCard ? 1.0 : 0.0)
        let targetWaveVis = (stage == .idle || stage == .listening) ? 1.0 : 0.0
        let targetAuroraVis: Double = {
            if isStreamingSpeech { return 0.34 }
            if stage.isTextCard { return stage == .saved ? 1.0 : 0.88 }
            return 0.0
        }()

        if !initializedSize {
            widthSpring.value = Double(targetSize.width)
            heightSpring.value = Double(targetSize.height)
            initializedSize = true
        }

        let dt: Double = {
            guard let prev = lastTime else { return 1.0 / 120.0 }
            return min(1.0 / 30.0, max(1.0 / 240.0, now - prev))
        }()
        lastTime = now

        if reduced {
            widthSpring.value = Double(targetSize.width)
            heightSpring.value = Double(targetSize.height)
            capsuleMixSpring.value = targetCapsuleMix
            waveFloorMixSpring.value = targetWaveFloorMix
            amplitudeSpring.value = isListening ? 0.44 : 0.16
            dispersionSpring.value = isListening ? 0.078 : 0.052
            energySpring.value = isListening ? 0.78 : 0.40
            waveVisSpring.value = targetWaveVis
            auroraVisSpring.value = targetAuroraVis
            listenMixSpring.value = isListening ? 1.0 : 0.0
            pressScaleSpring.value = isPressed ? 0.94 : 1.0
            return
        }

        func follow(_ current: inout Double, target: Double, attackTau: Double, releaseTau: Double) {
            let tau = target > current ? attackTau : releaseTau
            let alpha = 1.0 - exp(-dt / max(0.005, tau))
            current += (target - current) * alpha
        }

        let rawLow = isListening ? Double(acoustic.low) : 0.0
        let rawMid = isListening ? Double(acoustic.mid) : 0.0
        let rawHigh = isListening ? Double(acoustic.high) : 0.0
        let rawLevel = isListening ? Double(acoustic.level) : 0.0
        let rawPulse = isListening ? Double(acoustic.syllablePulse) : 0.0

        follow(&smoothLow, target: rawLow, attackTau: 0.036, releaseTau: 0.17)
        follow(&smoothMid, target: rawMid, attackTau: 0.038, releaseTau: 0.16)
        follow(&smoothHigh, target: rawHigh, attackTau: 0.034, releaseTau: 0.14)
        follow(&smoothLevel, target: rawLevel, attackTau: 0.036, releaseTau: 0.18)
        follow(&smoothPulse, target: rawPulse, attackTau: 0.024, releaseTau: 0.14)

        let effectiveLow = isListening ? min(1.0, smoothLow * 0.85 + smoothLevel * 0.25) : 0.0
        let phaseVelocity = 2.5 + 15.0 * effectiveLow
        phase += phaseVelocity * dt
        if phase > 12_566.37 {
            phase.formTruncatingRemainder(dividingBy: 6283.1853)
        }

        let idleBreath = 0.5 + 0.5 * sin(now * 1.15)
        let targetAmp = isListening
            ? min(1.20, 0.26 + smoothLow * 0.70 + smoothLevel * 0.24 + smoothPulse * 0.28)
            : (0.15 + 0.05 * idleBreath)
        let targetDisp = isListening
            ? min(0.155, 0.060 + smoothLow * 0.052 + smoothHigh * 0.038 + smoothPulse * 0.026)
            : (0.050 + 0.008 * idleBreath)
        let targetEnergy = isListening
            ? min(1.15, 0.64 + smoothLevel * 0.50 + smoothMid * 0.16 + smoothPulse * 0.24)
            : (0.42 + 0.08 * idleBreath)

        widthSpring.step(target: Double(targetSize.width), omega: 14.0, zeta: 0.86, dt: dt)
        heightSpring.step(target: Double(targetSize.height), omega: 14.4, zeta: 0.86, dt: dt)
        capsuleMixSpring.step(target: targetCapsuleMix, omega: 13.8, zeta: 0.88, dt: dt)
        waveFloorMixSpring.step(target: targetWaveFloorMix, omega: 13.2, zeta: 0.88, dt: dt)
        amplitudeSpring.step(target: targetAmp, omega: 16.5, zeta: 0.78, dt: dt)
        dispersionSpring.step(target: targetDisp, omega: 15.0, zeta: 0.80, dt: dt)
        energySpring.step(target: targetEnergy, omega: 15.5, zeta: 0.82, dt: dt)
        waveVisSpring.step(target: targetWaveVis, omega: 14.2, zeta: 0.90, dt: dt)
        auroraVisSpring.step(target: targetAuroraVis, omega: 12.8, zeta: 0.88, dt: dt)
        listenMixSpring.step(target: isListening ? 1.0 : 0.0, omega: 12.5, zeta: 0.88, dt: dt)
        pressScaleSpring.step(target: isPressed ? 0.94 : 1.0, omega: 25.0, zeta: 0.78, dt: dt)
    }
}

// MARK: - 2. Pre-Warmed Soft-Boundary Atmospheric Metal Renderer

private struct SiriOrbUniforms {
    var viewSize: SIMD4<Float>    // (widthPt, heightPt, scale, auroraVis)
    var shapeParams: SIMD4<Float> // (orbW, orbH, capsuleMix, isDark)
    var waveParams: SIMD4<Float>  // (phase, amplitude, dispersion, energy)
    var stateParams: SIMD4<Float> // (waveVis, waveFloorMix, 0, listenMix)
}

final class SiriMetalPipelineCache: @unchecked Sendable {
    static let shared = SiriMetalPipelineCache()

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
            let library = try device.makeLibrary(source: SiriOrbMetalSource.source, options: nil)
            guard let vfn = library.makeFunction(name: "cadenceSiriOrbVertex"),
                  let ffn = library.makeFunction(name: "cadenceSiriOrbFragment") else {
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

enum SiriOrbMetalSource {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct SiriOrbUniforms {
        float4 viewSize;
        float4 shapeParams;
        float4 waveParams;
        float4 stateParams;
    };

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    vertex VertexOut cadenceSiriOrbVertex(uint vid [[vertex_id]]) {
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

    static inline float sdRoundedCloud(float2 p, float2 halfSize) {
        float r = min(min(halfSize.x, halfSize.y), 42.0);
        float2 q = abs(p) - (halfSize - float2(r));
        return length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - r;
    }

    static inline float sdLameSuperellipse(float2 p, float2 halfSize, float n) {
        float2 b = max(halfSize, float2(1.0));
        float2 q = abs(p) / b;
        float qx = max(q.x, 1e-4);
        float qy = max(q.y, 1e-4);
        float sumN = pow(qx, n) + pow(qy, n);
        float f = pow(sumN, 1.0 / n) - 1.0;
        float scale = pow(sumN, (1.0 / n) - 1.0);
        float2 grad = float2(pow(qx, n - 1.0) / b.x, pow(qy, n - 1.0) / b.y) * scale;
        return f / max(length(grad), 1e-4);
    }

    static inline float sdMorphCloud(float2 p, float2 halfSize, float capsuleMix) {
        float s1 = sdLameSuperellipse(p, halfSize, 2.15);
        float s2 = sdRoundedCloud(p, halfSize);
        return mix(s1, s2, smoothstep(0.0, 1.0, capsuleMix));
    }

    static inline float evaluateWaveCenterY(float u, float phase, float amplitude, float env, float floorMix) {
        float w1 = sin(u * 2.05 - phase * 0.52);
        float w2 = cos(u * 3.15 + phase * 0.30) * 0.36;
        float w3 = sin(u * 1.15 + phase * 0.22) * 0.30;
        float composite = (w1 + w2 + w3) / 1.66;
        float swell = (0.045 + amplitude * 0.26) * mix(1.0, 0.56, floorMix);
        float baseLine = mix(0.02, 0.58, floorMix);
        return baseLine - env * swell * composite;
    }

    fragment float4 cadenceSiriOrbFragment(
        VertexOut in [[stage_in]],
        constant SiriOrbUniforms &uni [[buffer(0)]]
    ) {
        float2 size     = max(uni.viewSize.xy, float2(1.0));
        float auroraVis = clamp(uni.viewSize.w, 0.0, 1.0);
        float2 pos      = in.uv * size;

        float orbW       = max(24.0, uni.shapeParams.x);
        float orbH       = max(24.0, uni.shapeParams.y);
        float capsuleMix = clamp(uni.shapeParams.z, 0.0, 1.0);
        float isDark     = clamp(uni.shapeParams.w, 0.0, 1.0);

        float phase      = uni.waveParams.x;
        float amplitude  = clamp(uni.waveParams.y, 0.0, 1.4);
        float dispersion = clamp(uni.waveParams.z, 0.01, 0.24);
        float energy     = clamp(uni.waveParams.w, 0.0, 1.25);

        float waveVis      = clamp(uni.stateParams.x, 0.0, 1.0);
        float waveFloorMix = clamp(uni.stateParams.y, 0.0, 1.0);
        float listenMix    = clamp(uni.stateParams.w, 0.0, 1.0);

        float2 center   = size * 0.5;
        float2 p        = pos - center;
        float2 halfSize = float2(orbW * 0.5, orbH * 0.5);

        float sdf = sdMorphCloud(p, halfSize, capsuleMix);

        // Quad-edge safety vignette: guarantees strictly 0.000 alpha before MTKView bounds under any expansion!
        float2 edgeDist = min(pos, size - pos);
        float quadFade = smoothstep(0.0, 26.0, min(edgeDist.x, edgeDist.y));

        // Broad C2-continuous cosine-bell feathering: zero hard border, zero boxiness!
        float featherW = mix(26.0, 34.0, capsuleMix);
        float edgeT = clamp((sdf + featherW * 0.50) / (featherW * 1.72), 0.0, 1.0);
        float softEnv = pow(0.5 + 0.5 * cos(edgeT * 3.14159265), 1.92) * quadFade;

        // Wide outer atmospheric halo breathing seamlessly into the page canvas
        float outerHalo = exp(-max(0.0, sdf + 6.0) / mix(24.0, 30.0, capsuleMix)) * quadFade;
        if (softEnv <= 0.001 && outerHalo <= 0.002) {
            return float4(0.0);
        }

        float2 uv = p / max(halfSize, float2(1.0));
        float u = clamp(uv.x, -1.25, 1.25);
        float v = clamp(uv.y, -1.25, 1.25);
        float horizEnv = pow(max(0.0, cos(clamp(u, -1.0, 1.0) * 1.5707963)), mix(1.40, 1.16, waveFloorMix));

        // 3D volumetric orbiting subsurface color lobes (gives idle & listening orb living spherical volume)
        float2 pA = float2(-0.34 * cos(phase * 0.22), -0.20 * sin(phase * 0.18));
        float2 pB = float2( 0.36 * cos(phase * 0.20 + 1.1), 0.18 * sin(phase * 0.24 + 0.7));
        float2 pC = float2( 0.06 * sin(phase * 0.16), -0.26 * cos(phase * 0.19 + 2.1));
        float lobeScale = mix(1.0, 0.30, capsuleMix);
        float lobeA = exp(-dot(uv - pA, uv - pA) * 2.05) * lobeScale;
        float lobeB = exp(-dot(uv - pB, uv - pB) * 2.05) * lobeScale;
        float lobeC = exp(-dot(uv - pC, uv - pC) * 2.35) * lobeScale;

        // Chromatic wave profiles (shared organic geometry for Light & Dark modes)
        float yCenter = evaluateWaveCenterY(clamp(u, -1.0, 1.0), phase, amplitude, horizEnv, waveFloorMix);
        float localDisp = dispersion * (0.70 + 0.30 * horizEnv) * mix(1.0, 0.88, waveFloorMix);
        float sharpness = mix(1.0, 0.86, waveFloorMix);

        float dCenter = v - yCenter;
        float dGold   = v - (yCenter - localDisp);
        float dBlue   = v - (yCenter + localDisp);

        float coreSig   = (0.024 + 0.009 * energy) * sharpness;
        float chromaSig = (0.072 + 0.026 * energy) * sharpness;
        float bloomSig  = (0.210 + 0.060 * energy) * sharpness;

        float coreRidge = exp(-(dCenter * dCenter) / (2.0 * coreSig * coreSig)) * pow(horizEnv, 1.45);
        float goldCore  = exp(-(dGold * dGold) / (2.0 * chromaSig * chromaSig)) * pow(horizEnv, 1.15);
        float blueCore  = exp(-(dBlue * dBlue) / (2.0 * chromaSig * chromaSig)) * pow(horizEnv, 1.15);
        float goldBloom = exp(-abs(dGold) / bloomSig) * horizEnv;
        float blueBloom = exp(-abs(dBlue) / bloomSig) * horizEnv;

        // Inverted 0.72x lower reflection
        float refBaseY = 0.68 + 0.13 * (u * u);
        float refWaveY = refBaseY + (0.02 - yCenter) * 0.72;
        float dRefGold = v - (refWaveY + localDisp * 0.85);
        float dRefBlue = v - (refWaveY - localDisp * 0.85);
        float refSig   = chromaSig * 1.85;
        float refMask  = smoothstep(0.24, 0.56, v) * (1.0 - waveFloorMix * 0.80) * horizEnv;
        float refGold  = exp(-(dRefGold * dRefGold) / (2.0 * refSig * refSig)) * refMask;
        float refBlue  = exp(-(dRefBlue * dRefBlue) / (2.0 * refSig * refSig)) * refMask;

        // Bottom sunrise aurora wash when streaming text / dissolving / morphing
        float archCurve = 0.76 + 0.26 * (u * u) - 0.04 * sin(u * 2.1 - phase * 0.22);
        float distFloor = max(0.0, archCurve - v);
        float auroraBand = exp(-(distFloor * distFloor) / (2.0 * 0.36 * 0.36)) * smoothstep(-0.25, 1.05, v) * pow(max(0.0, cos(clamp(u, -1.0, 1.0) * 1.35)), 1.15) * auroraVis;
        float auroraSweep = clamp(0.5 + 0.5 * sin(u * 1.8 - phase * 0.20 + 0.35), 0.0, 1.0);

        if (isDark > 0.5) {
            // DARK MODE: Borderless nocturnal indigo mist + 3D subsurface aurora melting invisibly into #0A0B0F
            float3 coreBase = mix(float3(0.048, 0.054, 0.082), float3(0.078, 0.088, 0.128), smoothstep(-0.25, 0.90, v));
            float baseAlpha = softEnv * (0.76 + 0.10 * capsuleMix);

            const float3 goldCol = float3(0.996, 0.682, 0.424);
            const float3 blueCol = float3(0.427, 0.733, 0.992);
            const float3 irisCol = float3(0.595, 0.545, 0.995);

            float3 light = (goldCol * lobeA * 0.16 + blueCol * lobeB * 0.19 + irisCol * lobeC * 0.16)
                         * (0.72 + 0.45 * energy) * softEnv;
            if (waveVis > 0.001) {
                float3 wCol = goldCol * (goldCore * 1.05 + goldBloom * 0.34 + refGold * 0.25)
                            + blueCol * (blueCore * 1.10 + blueBloom * 0.40 + refBlue * 0.27)
                            + float3(1.0, 0.992, 0.985) * (coreRidge * 1.24);
                light += wCol * (0.78 + 0.40 * energy) * waveVis * softEnv;
            }
            if (auroraVis > 0.001) {
                float3 aCol = mix(goldCol, mix(irisCol, blueCol, 0.5), auroraSweep);
                light += aCol * auroraBand * 0.72 * softEnv;
            }

            // Soft outer atmospheric breath
            float3 ambient = mix(blueCol, goldCol, 0.5 + 0.5 * sin(u * 1.4 - phase * 0.25))
                           * outerHalo * (0.05 + 0.11 * energy + 0.05 * listenMix);

            light = (light * (1.0 + light * 0.12)) / (1.0 + light * 0.52);
            float3 premulRGB = coreBase * baseAlpha + light + ambient;
            float lum = clamp(max(premulRGB.r, max(premulRGB.g, premulRGB.b)), 0.0, 1.0);
            float finalA = clamp(max(baseAlpha, lum), 0.0, 0.95);
            return float4(min(premulRGB, float3(finalA)), finalA);
        } else {
            // LIGHT MODE: Pure luminous pearl-white core + airy pastel 3D lobes (zero muddy grey ring on #F3F5F8!)
            float3 pearlBase = float3(0.996, 0.998, 1.000);

            const float3 warmApricot = float3(0.995, 0.565, 0.265);
            const float3 skyCerulean = float3(0.255, 0.575, 0.995);
            const float3 softIris    = float3(0.515, 0.445, 0.985);

            // Airy pastel 3D lobes give the orb organic volume without darkening the outer rim
            float3 pastelWash = mix(pearlBase, float3(1.0, 0.85, 0.75), lobeA * 0.44);
            pastelWash = mix(pastelWash, float3(0.76, 0.89, 1.0), lobeB * 0.48);
            pastelWash = mix(pastelWash, float3(0.84, 0.80, 1.0), lobeC * 0.42);

            float3 cloudColor = mix(pastelWash, float3(0.995, 0.997, 1.000), capsuleMix * 0.68);
            float chromaPresence = clamp((lobeA + lobeB + lobeC) * 0.28, 0.0, 0.55);

            if (waveVis > 0.001) {
                float gStrength = clamp((goldCore * 0.94 + goldBloom * 0.42 + refGold * 0.26) * (0.80 + 0.34 * energy) * waveVis, 0.0, 0.95);
                float bStrength = clamp((blueCore * 0.98 + blueBloom * 0.46 + refBlue * 0.28) * (0.80 + 0.34 * energy) * waveVis, 0.0, 0.95);
                float3 blueIris = mix(skyCerulean, softIris, clamp(0.35 + 0.35 * sin(u * 2.0 + phase * 0.3), 0.0, 1.0));
                float softRidge = exp(-(dCenter * dCenter) / (2.0 * (coreSig * 1.65) * (coreSig * 1.65))) * pow(horizEnv, 1.40);

                cloudColor = mix(cloudColor, warmApricot, gStrength * 0.86);
                cloudColor = mix(cloudColor, blueIris, bStrength * 0.86);
                cloudColor = mix(cloudColor, float3(1.0, 1.0, 1.0), clamp(softRidge * 0.96 * waveVis, 0.0, 0.96));
                chromaPresence = max(chromaPresence, max(gStrength, bStrength));
            }

            if (auroraVis > 0.001) {
                float3 aTint = mix(warmApricot, mix(softIris, skyCerulean, 0.52), auroraSweep);
                float aMix = clamp(auroraBand * 0.54, 0.0, 0.64);
                cloudColor = mix(cloudColor, aTint, aMix);
                chromaPresence = max(chromaPresence, aMix);
            }

            // Whisper-soft pastel outer atmospheric breath melting seamlessly into #F3F5F8 porcelain
            float3 haloTint = mix(float3(0.55, 0.78, 1.0), float3(1.0, 0.76, 0.58), 0.5 + 0.5 * sin(u * 1.5 - phase * 0.25));
            float haloA = outerHalo * (0.10 + 0.13 * energy + 0.06 * listenMix) * (1.0 - softEnv * 0.65);

            float cloudAlpha = clamp(softEnv * (0.88 + 0.10 * chromaPresence), 0.0, 0.97);
            float totalA = clamp(cloudAlpha + haloA, 0.0, 0.98);
            float3 premulRGB = cloudColor * cloudAlpha + haloTint * haloA;
            return float4(min(premulRGB, float3(totalA)), totalA);
        }
    }
    """
}

private struct SiriMetalOrbRepresentable: UIViewRepresentable {
    let voice: ScheduleVoiceRecognizer
    let sizeMode: VoiceStageSizeMode
    let stage: VoiceDistillStage
    let hasLiveTranscript: Bool
    let availableWidth: CGFloat
    let textHeight: CGFloat
    let isVisible: Bool
    let isPressed: Bool
    let dark: Bool
    let reduced: Bool
    let engine: SiriOrbPhysicsEngine

    func makeCoordinator() -> Coordinator {
        Coordinator(
            voice: voice,
            sizeMode: sizeMode,
            stage: stage,
            hasLiveTranscript: hasLiveTranscript,
            availableWidth: availableWidth,
            textHeight: textHeight,
            isVisible: isVisible,
            isPressed: isPressed,
            dark: dark,
            reduced: reduced,
            engine: engine
        )
    }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        let cached = SiriMetalPipelineCache.shared.acquire()
        view.device = cached?.0 ?? MTLCreateSystemDefaultDevice()
        view.isOpaque = false
        view.backgroundColor = .clear
        view.layer.isOpaque = false
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = true
        view.preferredFramesPerSecond = 120
        view.enableSetNeedsDisplay = false
        view.isPaused = !isVisible || reduced
        view.isUserInteractionEnabled = false
        context.coordinator.attach(cached: cached)
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        let c = context.coordinator
        let visibilityChanged = c.isVisible != isVisible
        let needsStaticRedraw = reduced && (
            c.sizeMode != sizeMode
                || c.stage != stage
                || c.hasLiveTranscript != hasLiveTranscript
                || c.isPressed != isPressed
                || c.dark != dark
                || abs(c.availableWidth - availableWidth) > 1
                || abs(c.textHeight - textHeight) > 1
                || visibilityChanged
        )
        c.voice = voice
        c.sizeMode = sizeMode
        c.stage = stage
        c.hasLiveTranscript = hasLiveTranscript
        c.availableWidth = availableWidth
        c.textHeight = textHeight
        c.isVisible = isVisible
        c.isPressed = isPressed
        c.dark = dark
        c.reduced = reduced
        c.engine = engine

        if visibilityChanged && isVisible {
            engine.resetClockContinuity()
        }

        let shouldPause = !isVisible || reduced
        if uiView.isPaused != shouldPause {
            uiView.isPaused = shouldPause
        }
        if needsStaticRedraw || (isVisible && reduced) {
            uiView.draw()
        }
    }

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate {
        var voice: ScheduleVoiceRecognizer
        var sizeMode: VoiceStageSizeMode
        var stage: VoiceDistillStage
        var hasLiveTranscript: Bool
        var availableWidth: CGFloat
        var textHeight: CGFloat
        var isVisible: Bool
        var isPressed: Bool
        var dark: Bool
        var reduced: Bool
        var engine: SiriOrbPhysicsEngine

        private var commandQueue: MTLCommandQueue?
        private var pipelineState: MTLRenderPipelineState?

        init(
            voice: ScheduleVoiceRecognizer,
            sizeMode: VoiceStageSizeMode,
            stage: VoiceDistillStage,
            hasLiveTranscript: Bool,
            availableWidth: CGFloat,
            textHeight: CGFloat,
            isVisible: Bool,
            isPressed: Bool,
            dark: Bool,
            reduced: Bool,
            engine: SiriOrbPhysicsEngine
        ) {
            self.voice = voice
            self.sizeMode = sizeMode
            self.stage = stage
            self.hasLiveTranscript = hasLiveTranscript
            self.availableWidth = availableWidth
            self.textHeight = textHeight
            self.isVisible = isVisible
            self.isPressed = isPressed
            self.dark = dark
            self.reduced = reduced
            self.engine = engine
        }

        func attach(cached: (MTLDevice, MTLCommandQueue, MTLRenderPipelineState)?) {
            let resolved = cached ?? SiriMetalPipelineCache.shared.acquire()
            commandQueue = resolved?.1
            pipelineState = resolved?.2
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            if pipelineState == nil {
                attach(cached: nil)
            }
            guard let pipelineState,
                  let commandQueue,
                  let renderPassDescriptor = view.currentRenderPassDescriptor,
                  let drawable = view.currentDrawable else {
                return
            }

            let now = CACurrentMediaTime()
            engine.advance(
                to: now,
                sizeMode: sizeMode,
                stage: stage,
                hasLiveTranscript: hasLiveTranscript,
                availableWidth: availableWidth,
                textHeight: textHeight,
                acoustic: voice.acoustic,
                isPressed: isPressed,
                reduced: reduced
            )

            let scale = Float(max(0.85, min(1.08, engine.pressScaleSpring.value)))
            let boundsSize = view.bounds.size
            let widthPt = max(1.0, Float(boundsSize.width))
            let heightPt = max(1.0, Float(boundsSize.height))

            var uniforms = SiriOrbUniforms(
                viewSize: SIMD4<Float>(
                    widthPt,
                    heightPt,
                    Float(view.contentScaleFactor),
                    Float(max(0.0, min(1.0, engine.auroraVisSpring.value)))
                ),
                shapeParams: SIMD4<Float>(
                    Float(engine.widthSpring.value) * scale,
                    Float(engine.heightSpring.value) * scale,
                    Float(max(0.0, min(1.0, engine.capsuleMixSpring.value))),
                    dark ? 1.0 : 0.0
                ),
                waveParams: SIMD4<Float>(
                    Float(engine.phase),
                    Float(max(0.0, engine.amplitudeSpring.value)),
                    Float(max(0.015, engine.dispersionSpring.value)),
                    Float(max(0.0, engine.energySpring.value))
                ),
                stateParams: SIMD4<Float>(
                    Float(max(0.0, min(1.0, engine.waveVisSpring.value))),
                    Float(max(0.0, min(1.0, engine.waveFloorMixSpring.value))),
                    0,
                    Float(max(0.0, min(1.0, engine.listenMixSpring.value)))
                )
            )

            guard let commandBuffer = commandQueue.makeCommandBuffer(),
                  let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor) else {
                return
            }

            encoder.setRenderPipelineState(pipelineState)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<SiriOrbUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()

            commandBuffer.present(drawable)
            commandBuffer.commit()
        }
    }
}

// MARK: - 3. Luminous Chromatic Glowing Dot & CoreText 120Hz Particle-Mist Dissolve Canvas

struct SiriGlowingDot: View {
    let size: CGFloat
    let animated: Bool
    let dark: Bool
    let reduced: Bool

    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: Color(red: 0.34, green: 0.64, blue: 0.99).opacity(dark ? 0.72 : 0.56), location: 0.0),
                            .init(color: Color(red: 0.99, green: 0.60, blue: 0.34).opacity(dark ? 0.42 : 0.34), location: 0.54),
                            .init(color: .clear, location: 1.0),
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: size * 1.55
                    )
                )
                .frame(width: size * 3.0, height: size * 3.0)
                .scaleEffect(animated && !reduced ? (pulse ? 1.24 : 0.86) : 1.0)

            Circle()
                .fill(
                    RadialGradient(
                        colors: dark
                            ? [Color.white, Color(red: 0.86, green: 0.94, blue: 1.0), Color(red: 0.42, green: 0.73, blue: 0.99)]
                            : [Color.white, Color(red: 0.38, green: 0.66, blue: 0.99), Color(red: 0.31, green: 0.28, blue: 0.92)],
                        center: UnitPoint(x: 0.36, y: 0.34),
                        startRadius: 0,
                        endRadius: size * 0.66
                    )
                )
                .frame(width: size, height: size)
        }
        .frame(width: size * 1.4, height: size * 1.4)
        .onAppear {
            guard animated && !reduced else { return }
            withAnimation(.easeInOut(duration: 0.68).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .onChange(of: animated) { _, active in
            if active && !reduced {
                withAnimation(.easeInOut(duration: 0.68).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            } else {
                pulse = false
            }
        }
    }
}

struct VoiceGlyphSlot: Equatable {
    let index: Int
    let text: String
    let centerX: CGFloat
    let centerY: CGFloat
    let rightX: CGFloat
}

enum VoiceGlyphMeasurer {
    private static let roundedFont: UIFont = {
        let base = UIFont.systemFont(ofSize: 18.5, weight: .semibold)
        if let desc = base.fontDescriptor.withDesign(.rounded) {
            return UIFont(descriptor: desc, size: 18.5)
        }
        return base
    }()

    static func measure(text: String, maxWidth: CGFloat) -> (slots: [VoiceGlyphSlot], height: CGFloat) {
        guard !text.isEmpty, maxWidth > 32 else { return ([], 26) }

        let style = NSMutableParagraphStyle()
        style.lineSpacing = 5
        style.lineBreakMode = .byWordWrapping
        style.lineBreakStrategy = .standard

        let attr = NSAttributedString(
            string: text,
            attributes: [
                .font: roundedFont,
                .paragraphStyle: style,
            ]
        )

        let framesetter = CTFramesetterCreateWithAttributedString(attr as CFAttributedString)
        let boxHeight: CGFloat = 600
        let path = CGPath(rect: CGRect(x: 0, y: 0, width: maxWidth, height: boxHeight), transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: attr.length), path, nil)

        guard let lines = CTFrameGetLines(frame) as? [CTLine], !lines.isEmpty else {
            return ([], 26)
        }

        var origins = Array(repeating: CGPoint.zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)

        // Build exact UTF-16 offset table for Swift Character indices
        var charInfos: [(char: String, utf16Start: Int, utf16End: Int)] = []
        charInfos.reserveCapacity(text.count)
        var idx = text.startIndex
        while idx < text.endIndex {
            let next = text.index(after: idx)
            let s16 = idx.utf16Offset(in: text)
            let e16 = next.utf16Offset(in: text)
            charInfos.append((String(text[idx..<next]), s16, e16))
            idx = next
        }

        var slots: [VoiceGlyphSlot] = []
        slots.reserveCapacity(charInfos.count)
        var maxBottomY: CGFloat = 26

        var charCursor = 0
        for (lineIdx, line) in lines.enumerated() {
            let range = CTLineGetStringRange(line)
            let lineEnd16 = range.location + range.length
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            var leading: CGFloat = 0
            let lineWidth = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
            let baselineY = boxHeight - origins[lineIdx].y
            let midY = baselineY - (ascent - descent) * 0.42
            maxBottomY = max(maxBottomY, baselineY + descent + 2)

            while charCursor < charInfos.count && charInfos[charCursor].utf16Start < lineEnd16 {
                let info = charInfos[charCursor]
                let x0 = CTLineGetOffsetForStringIndex(line, info.utf16Start, nil)
                let x1: CGFloat = info.utf16End < lineEnd16
                    ? CTLineGetOffsetForStringIndex(line, info.utf16End, nil)
                    : max(x0 + 8, lineWidth)
                let cx = (x0 + x1) * 0.5
                slots.append(VoiceGlyphSlot(
                    index: charCursor,
                    text: info.char,
                    centerX: origins[lineIdx].x + cx,
                    centerY: midY,
                    rightX: origins[lineIdx].x + x1
                ))
                charCursor += 1
            }
        }

        return (slots, max(26, ceil(maxBottomY)))
    }
}

@MainActor
private final class VoiceTextMotionState {
    var revealCursor: Double = 0
    var dotX: CGFloat = 6
    var dotY: CGFloat = 13
    var dotInitialized = false
    var dissolveStartTime: TimeInterval? = nil
    var lastTick: TimeInterval? = nil

    func reset() {
        revealCursor = 0
        dotInitialized = false
        dissolveStartTime = nil
        lastTick = nil
    }
}

private struct FluidVoiceTextCanvas: View {
    let glyphs: [VoiceGlyphSlot]
    let textHeight: CGFloat
    let keepMask: [Bool]
    let distilledLines: [String]
    let stage: VoiceDistillStage
    let dark: Bool
    let reduced: Bool
    let motion: VoiceTextMotionState

    private var showsStreamCanvas: Bool {
        switch stage {
        case .listening, .extracting, .typing, .dissolving: true
        case .idle, .keyboardInput, .morphing, .saved: false
        }
    }

    var body: some View {
        ZStack(alignment: .leading) {
            if showsStreamCanvas {
                TimelineView(.animation(minimumInterval: 1.0 / 120.0, paused: reduced)) { context in
                    let now = context.date.timeIntervalSinceReferenceDate

                    Canvas { ctx, size in
                        drawStreamFrame(ctx: ctx, size: size, now: now)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: max(28, textHeight + 8))
                .transition(.opacity)
            } else if stage == .morphing || stage == .saved {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(distilledLines.enumerated()), id: \.offset) { _, line in
                        HStack(spacing: 9) {
                            SiriGlowingDot(size: 8.5, animated: stage == .morphing, dark: dark, reduced: reduced)
                            Text(line)
                                .font(.system(size: 19, weight: .bold, design: .rounded))
                                .foregroundStyle(dark ? Color.white.opacity(0.98) : CadenceStudioPalette.ink)
                                .lineLimit(2)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(
                    reduced
                        ? .opacity
                        : .asymmetric(
                            insertion: .scale(scale: 0.93, anchor: .leading).combined(with: .opacity),
                            removal: .opacity
                        )
                )
            }
        }
        .animation(reduced ? nil : .spring(response: 0.42, dampingFraction: 0.85), value: stage)
    }

    private func drawStreamFrame(ctx: GraphicsContext, size: CGSize, now: TimeInterval) {
        let dt: Double = {
            guard let prev = motion.lastTick else { return 1.0 / 120.0 }
            return min(1.0 / 24.0, max(1.0 / 240.0, now - prev))
        }()
        motion.lastTick = now

        let totalCount = Double(glyphs.count)
        if reduced || stage == .extracting || stage == .dissolving {
            motion.revealCursor = totalCount
        } else if motion.revealCursor > totalCount {
            motion.revealCursor = totalCount
        } else if motion.revealCursor < totalCount {
            let backlog = totalCount - motion.revealCursor
            let speed = min(92.0, 34.0 + backlog * 7.5)
            motion.revealCursor = min(totalCount, motion.revealCursor + speed * dt)
        }

        if stage == .dissolving {
            if motion.dissolveStartTime == nil {
                motion.dissolveStartTime = now
            }
        } else {
            motion.dissolveStartTime = nil
        }

        let dissolveElapsed: Double = motion.dissolveStartTime.map { max(0.0, now - $0) } ?? 0.0
        let maxIdx = min(glyphs.count, Int(ceil(motion.revealCursor)))

        for i in 0..<maxIdx {
            let slot = glyphs[i]
            let appearP = reduced ? 1.0 : min(1.0, max(0.0, motion.revealCursor - Double(i)))
            guard appearP > 0.01 else { continue }
            let isKey = i < keepMask.count ? keepMask[i] : true

            if stage == .dissolving && !isKey {
                drawDissolvingGlyph(ctx: ctx, slot: slot, index: i, canvasWidth: size.width, elapsed: dissolveElapsed)
            } else {
                drawActiveGlyph(ctx: ctx, slot: slot, appearP: appearP, isKeyGlow: stage == .dissolving && isKey, elapsed: dissolveElapsed)
            }
        }

        if (stage == .listening || stage == .extracting || stage == .typing), !glyphs.isEmpty {
            drawGlidingCursorDot(ctx: ctx, canvasWidth: size.width, now: now, dt: dt)
        }
    }

    private func drawDissolvingGlyph(ctx: GraphicsContext, slot: VoiceGlyphSlot, index: Int, canvasWidth: CGFloat, elapsed: Double) {
        let xNorm = Double(slot.centerX / max(1.0, canvasWidth))
        let waveDelay = min(0.28, xNorm * 0.24 + Double(index % 5) * 0.015)
        let p: Double = reduced
            ? min(1.0, elapsed / 0.20)
            : min(1.0, max(0.0, (elapsed - waveDelay) / 0.54))

        let charAlpha = pow(max(0.0, 1.0 - p), 1.85)
        let seedA = Double((index * 19 + 7) % 13) - 6.0
        let seedB = Double((index * 11 + 3) % 9)
        let driftX = CGFloat(seedA * 1.6 * p)
        let driftY = CGFloat(-(12.0 + seedB * 1.8) * pow(p, 1.15))

        if charAlpha > 0.02 {
            var charCtx = ctx
            charCtx.opacity = charAlpha
            let scale = CGFloat(1.0 - 0.36 * p)
            charCtx.translateBy(x: slot.centerX + driftX, y: slot.centerY + driftY)
            charCtx.scaleBy(x: scale, y: scale)
            let baseInk: Color = dark ? Color.white.opacity(0.95) : Color(red: 0.08, green: 0.10, blue: 0.16)
            let fadeTint: Color = p > 0.25
                ? (dark ? Color(red: 0.65, green: 0.84, blue: 1.0) : Color(red: 0.34, green: 0.58, blue: 0.96))
                : baseInk
            charCtx.draw(
                Text(slot.text).font(.system(size: 18.5, weight: .semibold, design: .rounded)).foregroundStyle(fadeTint),
                at: .zero,
                anchor: .center
            )
        }

        guard !reduced, p > 0.04, p < 0.98 else { return }
        let moteAlpha = sin(p * .pi) * (dark ? 0.78 : 0.62)
        for m in 0..<3 {
            let angle = Double((index * 7 + m * 5) % 12) * (.pi / 6.0)
            let spread = (6.0 + Double(m) * 5.5) * p
            let mx: CGFloat = slot.centerX + driftX * 0.8 + CGFloat(cos(angle) * spread)
            let my: CGFloat = slot.centerY + driftY * 1.15 - CGFloat(Double(m) * 4.5 * p)
            let mr: CGFloat = CGFloat((3.4 - Double(m) * 0.7) * (1.0 - p * 0.45))
            let mColor: Color = (m % 2 == 0)
                ? Color(red: 0.427, green: 0.733, blue: 0.992)
                : Color(red: 0.996, green: 0.640, blue: 0.380)
            let d = mr * 3.6
            let mRect = CGRect(x: mx - mr * 1.8, y: my - mr * 1.8, width: d, height: d)
            ctx.fill(
                Path(ellipseIn: mRect),
                with: .radialGradient(
                    Gradient(colors: [mColor.opacity(moteAlpha), mColor.opacity(0)]),
                    center: CGPoint(x: mx, y: my),
                    startRadius: 0,
                    endRadius: mr * 1.8
                )
            )
        }
    }

    private func drawActiveGlyph(ctx: GraphicsContext, slot: VoiceGlyphSlot, appearP: Double, isKeyGlow: Bool, elapsed: Double) {
        let keyP: Double = isKeyGlow ? min(1.0, elapsed / 0.30) : 0.0
        if isKeyGlow && keyP > 0.02 {
            let haloR: CGFloat = 17.0
            let keyHaloColor: Color = dark
                ? Color(red: 0.996, green: 0.682, blue: 0.424)
                : Color(red: 0.38, green: 0.44, blue: 0.98)
            let hRect = CGRect(x: slot.centerX - haloR, y: slot.centerY - haloR, width: haloR * 2, height: haloR * 2)
            ctx.fill(
                Path(ellipseIn: hRect),
                with: .radialGradient(
                    Gradient(colors: [keyHaloColor.opacity((dark ? 0.34 : 0.20) * keyP), keyHaloColor.opacity(0)]),
                    center: CGPoint(x: slot.centerX, y: slot.centerY),
                    startRadius: 0,
                    endRadius: haloR
                )
            )
        }

        let baseInk: Color = dark ? Color.white.opacity(0.95) : Color(red: 0.08, green: 0.10, blue: 0.16)
        let keyInk: Color = dark ? Color(red: 1.0, green: 0.85, blue: 0.56) : Color(red: 0.30, green: 0.26, blue: 0.90)
        let liftY = CGFloat((1.0 - appearP) * 4.0) - CGFloat(keyP * 1.5)
        let scale = CGFloat(0.88 + 0.12 * appearP + 0.07 * sin(keyP * .pi * 0.5))
        var charCtx = ctx
        charCtx.opacity = appearP
        charCtx.translateBy(x: slot.centerX, y: slot.centerY + liftY)
        charCtx.scaleBy(x: scale, y: scale)
        charCtx.draw(
            Text(slot.text)
                .font(.system(size: 18.5, weight: isKeyGlow ? .bold : .semibold, design: .rounded))
                .foregroundStyle(isKeyGlow ? keyInk : baseInk),
            at: .zero,
            anchor: .center
        )
    }

    private func drawGlidingCursorDot(ctx: GraphicsContext, canvasWidth: CGFloat, now: TimeInterval, dt: Double) {
        let tipIdx = min(glyphs.count - 1, max(0, Int(floor(max(0, motion.revealCursor - 0.01)))))
        let tip = glyphs[tipIdx]
        let targetX = min(canvasWidth - 8, tip.rightX + 8)
        let targetY = tip.centerY

        if !motion.dotInitialized || reduced {
            motion.dotX = targetX
            motion.dotY = targetY
            motion.dotInitialized = true
        } else {
            let followAlpha = CGFloat(1.0 - exp(-dt / 0.032))
            motion.dotX += (targetX - motion.dotX) * followAlpha
            motion.dotY += (targetY - motion.dotY) * followAlpha
        }

        let breath: Double = reduced ? 1.0 : (0.90 + 0.16 * (0.5 + 0.5 * sin(now * 6.2)))
        let haloR = CGFloat(12.5 * breath)
        let coreR: CGFloat = 4.4
        let dotPt = CGPoint(x: motion.dotX, y: motion.dotY)

        ctx.fill(
            Path(ellipseIn: CGRect(x: dotPt.x - haloR, y: dotPt.y - haloR, width: haloR * 2, height: haloR * 2)),
            with: .radialGradient(
                Gradient(colors: [
                    Color(red: 0.38, green: 0.68, blue: 0.99).opacity(dark ? 0.65 : 0.48),
                    Color(red: 0.99, green: 0.62, blue: 0.36).opacity(dark ? 0.32 : 0.24),
                    .clear,
                ]),
                center: dotPt,
                startRadius: 0,
                endRadius: haloR
            )
        )
        let coreColors: [Color] = dark
            ? [Color.white, Color(red: 0.45, green: 0.76, blue: 1.0)]
            : [Color.white, Color(red: 0.34, green: 0.42, blue: 0.96)]
        ctx.fill(
            Path(ellipseIn: CGRect(x: dotPt.x - coreR, y: dotPt.y - coreR, width: coreR * 2, height: coreR * 2)),
            with: .radialGradient(
                Gradient(colors: coreColors),
                center: CGPoint(x: dotPt.x - 1.0, y: dotPt.y - 1.0),
                startRadius: 0,
                endRadius: coreR * 1.2
            )
        )
    }
}

// MARK: - 4. Borderless Soft-Boundary Voice Stage View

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

    @State private var orbEngine = SiriOrbPhysicsEngine()
    @State private var textMotion = VoiceTextMotionState()
    @State private var isOrbPressed = false
    @State private var rawSpokenText = ""
    @State private var cachedGlyphs: [VoiceGlyphSlot] = []
    @State private var cachedTextHeight: CGFloat = 26
    @State private var lastMeasuredWidth: CGFloat = 0
    @State private var keepMask: [Bool] = []
    @State private var distilledLines: [String] = []
    @State private var pipelineTask: Task<Void, Never>?
    @State private var typedText = ""
    @FocusState private var textFieldFocused: Bool

    private var dark: Bool { colorScheme == .dark }
    private var hasLiveTranscript: Bool { !rawSpokenText.isEmpty }

    var body: some View {
        let liveSpeechText = voice.transcript

        GeometryReader { geo in
            let availW = max(280, geo.size.width)
            let vesselSize = SiriOrbPhysicsEngine.targetVesselSize(
                stage: stage,
                hasLiveTranscript: hasLiveTranscript,
                sizeMode: sizeMode,
                availableWidth: availW,
                textHeight: cachedTextHeight
            )
            // Extra generous Metal canvas margin so feathered boundary dissolves to 0.0 alpha with zero rectangular clip!
            let metalW = availW
            let metalH: CGFloat = 300
            let textMaxWidth = max(180, vesselSize.width - (stage == .listening ? 72 : 48))

            VStack(spacing: 0) {
                Spacer(minLength: 0)

                ZStack {
                    // 1. Borderless 120Hz Soft-Feathered Metal Light Cloud (Zero hard border, zero box clip!)
                    SiriMetalOrbRepresentable(
                        voice: voice,
                        sizeMode: sizeMode,
                        stage: stage,
                        hasLiveTranscript: hasLiveTranscript,
                        availableWidth: availW,
                        textHeight: cachedTextHeight,
                        isVisible: isVisible,
                        isPressed: isOrbPressed,
                        dark: dark,
                        reduced: reduceMotion,
                        engine: orbEngine
                    )
                    .frame(width: metalW, height: metalH)
                    .allowsHitTesting(false)

                    // 2. Interactive Core & In-Cloud 120Hz Typography
                    ZStack {
                        if stage == .idle || (stage == .listening && !hasLiveTranscript) {
                            RoundedRectangle(cornerRadius: vesselSize.height * 0.5, style: .continuous)
                                .fill(Color.clear)
                                .frame(width: vesselSize.width + 24, height: vesselSize.height + 20)
                                .contentShape(RoundedRectangle(cornerRadius: vesselSize.height * 0.5, style: .continuous))
                                .gesture(orbTapPressGesture)
                                .accessibilityAddTraits(.isButton)
                                .accessibilityLabel(stage == .listening ? "轻点结束说话" : "语音记事")
                        } else if stage == .keyboardInput {
                            inCloudKeyboardField()
                                .frame(width: vesselSize.width, height: vesselSize.height)
                                .transition(.opacity)
                        } else {
                            ZStack(alignment: .topTrailing) {
                                FluidVoiceTextCanvas(
                                    glyphs: cachedGlyphs,
                                    textHeight: cachedTextHeight,
                                    keepMask: keepMask,
                                    distilledLines: distilledLines,
                                    stage: stage,
                                    dark: dark,
                                    reduced: reduceMotion,
                                    motion: textMotion
                                )
                                .padding(.leading, 24)
                                .padding(.trailing, stage == .listening ? 48 : 24)
                                .padding(.top, 16)
                                .padding(.bottom, stage == .listening ? 28 : 16)
                                .frame(
                                    width: vesselSize.width,
                                    height: vesselSize.height,
                                    alignment: (stage == .morphing || stage == .saved) ? .leading : .topLeading
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
                                .onTapGesture {
                                    if stage == .listening {
                                        interruptListeningAndProcess()
                                    }
                                }

                                if stage == .listening {
                                    Button {
                                        cancelListening()
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(dark ? Color.white.opacity(0.76) : CadenceStudioPalette.secondaryInk)
                                            .frame(width: 26, height: 26)
                                            .background(
                                                (dark ? Color.white.opacity(0.14) : Color.black.opacity(0.06)),
                                                in: Circle()
                                            )
                                    }
                                    .buttonStyle(CadencePressStyle(scale: 0.90))
                                    .padding(.top, 14)
                                    .padding(.trailing, 14)
                                    .accessibilityLabel("取消语音")
                                }
                            }
                            .frame(width: vesselSize.width, height: vesselSize.height)
                            .transition(.opacity)
                        }
                    }

                    // 3. Orbital Discreet Controls (Coupled smoothly beside the orb instead of stuck to screen wall)
                    if stage == .idle && sizeMode != .expandedEmpty {
                        Button {
                            openKeyboardCapsule()
                        } label: {
                            Image(systemName: "keyboard")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.82))
                                .frame(width: 32, height: 32)
                                .background(
                                    Circle()
                                        .fill(CadenceStudioPalette.stageWell.opacity(dark ? 0.68 : 0.80))
                                )
                                .overlay {
                                    Circle().strokeBorder(CadenceStudioPalette.hairline.opacity(0.68), lineWidth: 0.6)
                                }
                        }
                        .buttonStyle(CadencePressStyle(scale: 0.92))
                        .offset(x: min(availW * 0.5 - 30, vesselSize.width * 0.5 + 34))
                        .accessibilityLabel("键盘输入")
                        .transition(.opacity)
                    } else if stage == .listening && !hasLiveTranscript {
                        Button {
                            cancelListening()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                .frame(width: 30, height: 30)
                                .background(
                                    Circle()
                                        .fill(CadenceStudioPalette.stageWell.opacity(dark ? 0.68 : 0.80))
                                )
                                .overlay {
                                    Circle().strokeBorder(CadenceStudioPalette.hairline.opacity(0.68), lineWidth: 0.6)
                                }
                        }
                        .buttonStyle(CadencePressStyle(scale: 0.90))
                        .offset(x: min(availW * 0.5 - 28, vesselSize.width * 0.5 + 30))
                        .accessibilityLabel("取消语音")
                        .transition(.opacity)
                    }
                }
                .frame(width: availW, height: metalH)
                .onChange(of: textMaxWidth) { _, newW in
                    if !rawSpokenText.isEmpty && abs(newW - lastMeasuredWidth) > 2 {
                        remeasureGlyphs(for: rawSpokenText, maxWidth: newW)
                    }
                }

                if stage == .idle && sizeMode == .expandedEmpty {
                    HStack(spacing: 10) {
                        Text("轻点说话")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.76))
                            .onTapGesture {
                                orbEngine.impulseTap()
                                startListening()
                            }

                        Button {
                            openKeyboardCapsule()
                        } label: {
                            Image(systemName: "keyboard")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.78))
                                .frame(width: 28, height: 28)
                                .background(
                                    Circle()
                                        .fill(CadenceStudioPalette.stageWell.opacity(dark ? 0.65 : 0.78))
                                )
                                .overlay {
                                    Circle().strokeBorder(CadenceStudioPalette.hairline.opacity(0.65), lineWidth: 0.6)
                                }
                        }
                        .buttonStyle(CadencePressStyle(scale: 0.92))
                        .accessibilityLabel("键盘输入")
                    }
                    .offset(y: -48)
                    .transition(.opacity)
                }
            }
            .frame(width: availW, height: geo.size.height, alignment: .bottom)
        }
        .frame(height: 300)
        .animation(reduceMotion ? nil : .spring(response: 0.44, dampingFraction: 0.86), value: stage)
        .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.86), value: hasLiveTranscript)
        .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.86), value: cachedTextHeight)
        .animation(reduceMotion ? nil : .spring(response: 0.44, dampingFraction: 0.86), value: sizeMode)
        .onAppear {
            SiriMetalPipelineCache.prewarm()
            voice.onAutoSilenceFinish = { captured in
                handleCapturedSpeech(captured, wasAlreadyStreamedLive: true)
            }
        }
        .onDisappear {
            pipelineTask?.cancel()
            voice.onAutoSilenceFinish = nil
            if voice.isListening {
                voice.cancel()
            }
        }
        .onChange(of: liveSpeechText) { _, updated in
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
            if case let .error(msg) = next {
                if stage == .listening {
                    resetVesselToIdle()
                }
                scheduleStore.showReceipt(msg, tone: .warning)
            } else if case let .permissionDenied(msg) = next {
                if stage == .listening {
                    resetVesselToIdle()
                }
                scheduleStore.showReceipt(msg, tone: .warning)
            }
        }
    }

    private var orbTapPressGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in
                isOrbPressed = true
            }
            .onEnded { _ in
                let wasPressed = isOrbPressed
                isOrbPressed = false
                guard wasPressed else { return }
                if stage == .idle {
                    orbEngine.impulseTap()
                    startListening()
                } else if stage == .listening {
                    interruptListeningAndProcess()
                }
            }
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
            .disabled(trimmed.isEmpty)
        }
        .padding(.horizontal, 18)
    }

    // MARK: - Live Real-Time Speech Streaming & Dissolve Choreography

    private func remeasureGlyphs(for text: String, maxWidth: CGFloat? = nil) {
        let effectiveWidth: CGFloat = {
            if let maxWidth, maxWidth > 40 { return maxWidth }
            if lastMeasuredWidth > 40 { return lastMeasuredWidth }
            return 276
        }()
        lastMeasuredWidth = effectiveWidth
        let result = VoiceGlyphMeasurer.measure(text: text, maxWidth: effectiveWidth)
        cachedGlyphs = result.slots
        cachedTextHeight = result.height
    }

    private func syncLiveStreamingTranscript(_ raw: String) {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }

        rawSpokenText = cleaned
        let widthHint = lastMeasuredWidth > 40 ? lastMeasuredWidth : 262
        remeasureGlyphs(for: cleaned, maxWidth: widthHint)
        keepMask = Array(repeating: true, count: cachedGlyphs.count)
    }

    private func openKeyboardCapsule() {
        pipelineTask?.cancel()
        store.playHaptic(.selection)
        textMotion.reset()
        stage = .keyboardInput
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            textFieldFocused = true
        }
    }

    private func closeKeyboardCapsule() {
        store.playHaptic(.soft)
        textFieldFocused = false
        typedText = ""
        resetVesselToIdle()
    }

    private func startListening() {
        pipelineTask?.cancel()
        textFieldFocused = false
        rawSpokenText = ""
        cachedGlyphs = []
        cachedTextHeight = 26
        keepMask = []
        distilledLines = []
        textMotion.reset()
        store.playHaptic(.press)

        // Optimistic frame-0 opening bloom so there is zero tap latency while audio hardware spins up in background!
        stage = .listening

        Task {
            let started = await voice.startListening()
            if !started {
                if stage == .listening {
                    resetVesselToIdle()
                }
            } else if !voice.transcript.isEmpty {
                syncLiveStreamingTranscript(voice.transcript)
            }
        }
    }

    private func cancelListening() {
        pipelineTask?.cancel()
        store.playHaptic(.soft)
        voice.cancel()
        resetVesselToIdle()
    }

    func interruptListeningAndProcess() {
        guard stage == .listening else { return }
        let captured = voice.finishAndCaptureTranscript()
        let finalSpeech = captured.isEmpty ? rawSpokenText.trimmingCharacters(in: .whitespacesAndNewlines) : captured
        if finalSpeech.isEmpty {
            store.playHaptic(.soft)
            voice.resetToIdle()
            resetVesselToIdle()
            return
        }
        handleCapturedSpeech(finalSpeech, wasAlreadyStreamedLive: true)
    }

    private func submitTypedSentence() {
        let trimmed = typedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        typedText = ""
        textFieldFocused = false
        handleCapturedSpeech(trimmed, wasAlreadyStreamedLive: false)
    }

    private func resetVesselToIdle() {
        stage = .idle
        rawSpokenText = ""
        cachedGlyphs = []
        cachedTextHeight = 26
        keepMask = []
        distilledLines = []
        textMotion.reset()
    }

    private func handleCapturedSpeech(_ rawText: String, wasAlreadyStreamedLive: Bool) {
        let cleaned = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            resetVesselToIdle()
            return
        }

        pipelineTask?.cancel()
        store.playHaptic(.selection)

        let activeModel = try? store.aiSettings()

        pipelineTask = Task { @MainActor in
            async let parsedDraftsTask = scheduleStore.parseVoiceReminder(cleaned, model: activeModel)

            rawSpokenText = cleaned
            remeasureGlyphs(for: cleaned, maxWidth: lastMeasuredWidth > 40 ? lastMeasuredWidth : 284)
            keepMask = Array(repeating: true, count: cachedGlyphs.count)
            distilledLines = []

            if wasAlreadyStreamedLive {
                stage = .extracting
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 100 : 200))
            } else {
                textMotion.reset()
                stage = .typing
                let charCount = max(1, cachedGlyphs.count)
                let streamDurationMs = reduceMotion ? 180 : min(720, max(240, charCount * 22))
                try? await Task.sleep(for: .milliseconds(streamDurationMs))
            }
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

            // Particle-mist character dissolve: excess words evaporate into floating motes while key words glow
            store.playHaptic(.soft)
            stage = .dissolving
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 260 : 840))
            guard !Task.isCancelled else { return }

            // Surviving key info condenses into final natural reminder
            store.playHaptic(.submit)
            stage = .morphing
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 340 : 660))
            guard !Task.isCancelled else { return }

            let count = await scheduleStore.commitDistilledReminders(effectiveDrafts)
            guard !Task.isCancelled else { return }

            if count > 0 {
                store.playHaptic(.success)
                onCommitted(effectiveDrafts)
                stage = .saved
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 360 : 620))
            }
            guard !Task.isCancelled else { return }

            voice.resetToIdle()
            resetVesselToIdle()
        }
    }
}
