import Metal
import MetalKit
import SwiftUI
import UIKit

// MARK: - Voice Stage Visual & Layout State

enum VoiceStageSizeMode: Equatable {
    /// No active reminders: generous hero presence floating in lower-center stage.
    case expandedEmpty
    /// Active reminders in stacked 3D deck mode: balanced presence below the deck.
    case balanced
    /// Active reminders in default expanded scrollable list mode: sleek floating bottom pebble.
    case compact

    var idleOrbSize: CGSize {
        switch self {
        case .expandedEmpty: CGSize(width: 124, height: 92)
        case .balanced: CGSize(width: 96, height: 72)
        case .compact: CGSize(width: 78, height: 58)
        }
    }

    var listeningOrbSize: CGSize {
        switch self {
        case .expandedEmpty: CGSize(width: 206, height: 118)
        case .balanced: CGSize(width: 192, height: 108)
        case .compact: CGSize(width: 182, height: 102)
        }
    }
}

enum VoiceDistillStage: Equatable {
    case idle
    case keyboardInput
    case listening
    case collapsingToDot
    case typing
    case dissolving
    case morphing
    case saved

    var isThinkingPill: Bool {
        self == .collapsingToDot
    }

    var isTextCard: Bool {
        switch self {
        case .keyboardInput, .typing, .dissolving, .morphing, .saved: true
        case .idle, .listening, .collapsingToDot: false
        }
    }
}

// MARK: - 1. 120Hz Continuous Spring & Phase-Integration Physics Engine
//
// Drives ALL geometric and optical transitions of the single unified Liquid-Glass Siri Vessel
// inside the MTKView 120Hz render loop — zero SwiftUI tree diffing, zero discrete view-swap cuts.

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

    var widthSpring = SpringValue(value: 88)
    var heightSpring = SpringValue(value: 64)
    var capsuleMixSpring = SpringValue(value: 0.0) // 0 = Lamé superellipse pebble, 1 = stadium/rounded capsule
    var amplitudeSpring = SpringValue(value: 0.16)
    var dispersionSpring = SpringValue(value: 0.050)
    var energySpring = SpringValue(value: 0.38)
    var waveVisSpring = SpringValue(value: 1.0)
    var thinkVisSpring = SpringValue(value: 0.0)
    var auroraVisSpring = SpringValue(value: 0.0) // Bottom golden-lavender sunrise glow in text/reply card
    var listenMixSpring = SpringValue(value: 0.0)
    var pressScaleSpring = SpringValue(value: 1.0)

    /// Continuously integrated wave phase: phase += (2.5 + 15.0 * low) * dt.
    var phase: Double = 0.0
    var thinkingClock: Double = 0.0

    private var smoothLow: Double = 0.0
    private var smoothMid: Double = 0.0
    private var smoothHigh: Double = 0.0
    private var smoothLevel: Double = 0.0
    private var smoothPulse: Double = 0.0
    private var lastTime: CFTimeInterval?
    private var wasThinking = false
    private var initializedSize = false

    func impulseTap() {
        energySpring.velocity += 2.8
        dispersionSpring.velocity += 0.26
        amplitudeSpring.velocity += 1.5
    }

    func resetClockContinuity() {
        lastTime = nil
    }

    static func targetVesselSize(
        stage: VoiceDistillStage,
        sizeMode: VoiceStageSizeMode,
        availableWidth: CGFloat,
        textRowEstimate: Int
    ) -> CGSize {
        let maxCardW = min(352, max(250, availableWidth - 28))
        switch stage {
        case .idle:
            return sizeMode.idleOrbSize
        case .listening:
            return sizeMode.listeningOrbSize
        case .collapsingToDot:
            // Sleek horizontal thinking pill with left-anchored 6-dot spinner (matches siri_detail_6.jpg)
            return CGSize(width: min(304, maxCardW - 18), height: 56)
        case .keyboardInput:
            return CGSize(width: maxCardW, height: 64)
        case .typing, .dissolving:
            let extraH = CGFloat(max(0, textRowEstimate - 1)) * 24
            return CGSize(width: maxCardW, height: min(156, 98 + extraH))
        case .morphing, .saved:
            let extraH = CGFloat(max(0, textRowEstimate - 1)) * 24
            return CGSize(width: maxCardW, height: min(148, 92 + extraH))
        }
    }

    func advance(
        to now: CFTimeInterval,
        sizeMode: VoiceStageSizeMode,
        stage: VoiceDistillStage,
        availableWidth: CGFloat,
        textRowEstimate: Int,
        acoustic: VoiceAcousticFrame,
        isPressed: Bool,
        reduced: Bool
    ) {
        let targetSize = Self.targetVesselSize(
            stage: stage,
            sizeMode: sizeMode,
            availableWidth: availableWidth,
            textRowEstimate: textRowEstimate
        )

        let isListening = stage == .listening
        let isThinking = stage.isThinkingPill
        let isTextCard = stage.isTextCard
        let targetCapsuleMix = (isThinking || isTextCard) ? 1.0 : 0.0
        let targetWaveVis = (stage == .idle || stage == .listening) ? 1.0 : 0.0
        let targetThinkVis = isThinking ? 1.0 : 0.0
        let targetAuroraVis = isTextCard ? (stage == .saved ? 1.0 : 0.82) : 0.0

        if !initializedSize {
            widthSpring.value = Double(targetSize.width)
            heightSpring.value = Double(targetSize.height)
            initializedSize = true
        }

        if isThinking && !wasThinking {
            thinkingClock = 0.0
        }
        wasThinking = isThinking

        let dt: Double = {
            guard let prev = lastTime else { return 1.0 / 120.0 }
            return min(1.0 / 30.0, max(1.0 / 240.0, now - prev))
        }()
        lastTime = now

        if reduced {
            widthSpring.value = Double(targetSize.width)
            heightSpring.value = Double(targetSize.height)
            capsuleMixSpring.value = targetCapsuleMix
            amplitudeSpring.value = isListening ? 0.44 : 0.16
            dispersionSpring.value = isListening ? 0.078 : 0.050
            energySpring.value = isListening ? 0.78 : 0.38
            waveVisSpring.value = targetWaveVis
            thinkVisSpring.value = targetThinkVis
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

        // Exact reference phase-velocity integration: low 0.0 -> 2.5, low 0.5 -> 10.0, low 1.0 -> 17.5
        let effectiveLow = isListening ? min(1.0, smoothLow * 0.85 + smoothLevel * 0.25) : 0.0
        let phaseVelocity = 2.5 + 15.0 * effectiveLow
        phase += phaseVelocity * dt
        if phase > 12_566.37 {
            phase.formTruncatingRemainder(dividingBy: 6283.1853)
        }

        if isThinking || thinkVisSpring.value > 0.01 {
            thinkingClock += dt
        }

        let idleBreath = 0.5 + 0.5 * sin(now * 1.15)
        let targetAmp = isListening
            ? min(1.20, 0.26 + smoothLow * 0.70 + smoothLevel * 0.24 + smoothPulse * 0.28)
            : (0.14 + 0.05 * idleBreath)
        let targetDisp = isListening
            ? min(0.155, 0.058 + smoothLow * 0.052 + smoothHigh * 0.038 + smoothPulse * 0.026)
            : (0.048 + 0.008 * idleBreath)
        let targetEnergy = isListening
            ? min(1.15, 0.62 + smoothLevel * 0.52 + smoothMid * 0.16 + smoothPulse * 0.24)
            : (0.40 + 0.07 * idleBreath)

        // Silky critically-damped Apple system springs (zero harsh overshoot, effortless glide)
        widthSpring.step(target: Double(targetSize.width), omega: 14.2, zeta: 0.86, dt: dt)
        heightSpring.step(target: Double(targetSize.height), omega: 14.6, zeta: 0.86, dt: dt)
        capsuleMixSpring.step(target: targetCapsuleMix, omega: 14.0, zeta: 0.88, dt: dt)
        amplitudeSpring.step(target: targetAmp, omega: 16.5, zeta: 0.78, dt: dt)
        dispersionSpring.step(target: targetDisp, omega: 15.0, zeta: 0.80, dt: dt)
        energySpring.step(target: targetEnergy, omega: 15.5, zeta: 0.82, dt: dt)
        waveVisSpring.step(target: targetWaveVis, omega: 14.5, zeta: 0.90, dt: dt)
        thinkVisSpring.step(target: targetThinkVis, omega: 14.0, zeta: 0.88, dt: dt)
        auroraVisSpring.step(target: targetAuroraVis, omega: 13.0, zeta: 0.88, dt: dt)
        listenMixSpring.step(target: isListening ? 1.0 : 0.0, omega: 12.5, zeta: 0.88, dt: dt)
        pressScaleSpring.step(target: isPressed ? 0.94 : 1.0, omega: 25.0, zeta: 0.78, dt: dt)
    }
}

// MARK: - 2. Native Runtime-Compiled 120Hz Translucent Liquid-Glass Metal Renderer

private struct SiriOrbUniforms {
    var viewSize: SIMD4<Float>    // (widthPt, heightPt, scale, auroraVis)
    var shapeParams: SIMD4<Float> // (orbW, orbH, capsuleMix, isDark)
    var waveParams: SIMD4<Float>  // (phase, amplitude, dispersion, energy)
    var stateParams: SIMD4<Float> // (waveVis, thinkVis, thinkClock, listenMix)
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

    static inline float sdRoundedCapsuleCard(float2 p, float2 halfSize) {
        float r = min(min(halfSize.x, halfSize.y), 38.0);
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

    static inline float sdMorphGlass(float2 p, float2 halfSize, float capsuleMix) {
        float s1 = sdLameSuperellipse(p, halfSize, 2.24);
        float s2 = sdRoundedCapsuleCard(p, halfSize);
        return mix(s1, s2, smoothstep(0.0, 1.0, capsuleMix));
    }

    static inline float evaluateWaveCenterY(float u, float phase, float amplitude, float env) {
        float w1 = sin(u * 2.05 - phase * 0.52);
        float w2 = cos(u * 3.15 + phase * 0.30) * 0.36;
        float w3 = sin(u * 1.15 + phase * 0.22) * 0.30;
        float composite = (w1 + w2 + w3) / 1.66;
        float swell = 0.04 + amplitude * 0.25;
        return 0.02 - env * swell * composite;
    }

    static inline float3 evaluateChromaticRibbon(
        float u,
        float v,
        float yCenter,
        float dispersion,
        float env,
        float energy,
        float sharpnessMul,
        bool invertedPolarity
    ) {
        // Sampled reference colors: #FEAE6C golden edge & #6DBBFD blue halo
        const float3 goldColor = float3(0.996, 0.682, 0.424);
        const float3 amberWarm = float3(0.992, 0.545, 0.245);
        const float3 blueColor = float3(0.427, 0.733, 0.992);
        const float3 azureDeep = float3(0.200, 0.540, 0.992);

        float signDir = invertedPolarity ? -1.0 : 1.0;
        float localDisp = dispersion * (0.72 + 0.28 * env);

        float dCenter = v - yCenter;
        float dGold   = v - (yCenter - signDir * localDisp);
        float dBlue   = v - (yCenter + signDir * localDisp);

        float coreSigma   = (0.020 + 0.008 * energy) * sharpnessMul;
        float chromaSigma = (0.056 + 0.020 * energy) * sharpnessMul;
        float bloomSigma  = (0.165 + 0.048 * energy) * sharpnessMul;

        float coreRidge = exp(-(dCenter * dCenter) / (2.0 * coreSigma * coreSigma));
        float goldCore  = exp(-(dGold * dGold) / (2.0 * chromaSigma * chromaSigma));
        float blueCore  = exp(-(dBlue * dBlue) / (2.0 * chromaSigma * chromaSigma));

        float goldBloom = exp(-abs(dGold) / bloomSigma);
        float blueBloom = exp(-abs(dBlue) / bloomSigma);
        float whiteHalo = exp(-abs(dCenter) / (chromaSigma * 1.15));

        float edgeFade   = pow(env, 1.48);
        float chromaFade = pow(env, 1.20);

        float slopeBias = clamp(sin(u * 2.05 - 0.3), -1.0, 1.0);
        float goldWeight = 1.0 + 0.14 * slopeBias;
        float blueWeight = 1.0 - 0.14 * slopeBias;

        float3 col = float3(0.0);
        col += mix(amberWarm, goldColor, 0.80) * (goldCore * 1.06 + goldBloom * 0.29) * chromaFade * goldWeight;
        col += mix(azureDeep, blueColor, 0.82) * (blueCore * 1.10 + blueBloom * 0.35) * chromaFade * blueWeight;
        float whitePeak = (coreRidge * 1.20 + whiteHalo * 0.17) * edgeFade;
        col += float3(1.0, 0.994, 0.988) * whitePeak;

        return col * (0.78 + 0.40 * energy);
    }

    fragment float4 cadenceSiriOrbFragment(
        VertexOut in [[stage_in]],
        constant SiriOrbUniforms &uni [[buffer(0)]]
    ) {
        float2 size     = max(uni.viewSize.xy, float2(1.0));
        float auroraVis = clamp(uni.viewSize.w, 0.0, 1.0);
        float2 pos      = in.uv * size;

        float orbW       = max(16.0, uni.shapeParams.x);
        float orbH       = max(16.0, uni.shapeParams.y);
        float capsuleMix = clamp(uni.shapeParams.z, 0.0, 1.0);
        float isDark     = clamp(uni.shapeParams.w, 0.0, 1.0);

        float phase      = uni.waveParams.x;
        float amplitude  = clamp(uni.waveParams.y, 0.0, 1.4);
        float dispersion = clamp(uni.waveParams.z, 0.01, 0.24);
        float energy     = clamp(uni.waveParams.w, 0.0, 1.25);

        float waveVis    = clamp(uni.stateParams.x, 0.0, 1.0);
        float thinkVis   = clamp(uni.stateParams.y, 0.0, 1.0);
        float thinkClock = uni.stateParams.z;
        float listenMix  = clamp(uni.stateParams.w, 0.0, 1.0);

        float2 center   = size * 0.5;
        float2 p        = pos - center;
        float2 halfSize = float2(orbW * 0.5, orbH * 0.5);

        float sdf = sdMorphGlass(p, halfSize, capsuleMix);
        float insideMask = 1.0 - smoothstep(-0.65, 0.65, sdf);

        // 1. Exterior Contact Shadow (clean neutral shadow in Light Mode; soft optical breath in Dark Mode)
        float3 outRGB = float3(0.0);
        float outA = 0.0;

        if (sdf > -1.0) {
            float2 shadowOffset = float2(0.0, mix(6.0, 4.0, capsuleMix));
            float shadowSdf = sdMorphGlass(p - shadowOffset, halfSize * 0.95, capsuleMix);
            float shadowSpread = mix(15.0, 13.0, capsuleMix);
            float shadowAlpha = exp(-max(0.0, shadowSdf) / shadowSpread) * (isDark > 0.5 ? 0.48 : 0.17);

            if (isDark > 0.5) {
                float auraSpread = 17.0;
                float auraFalloff = exp(-max(0.0, sdf) / auraSpread);
                float lowerBias = smoothstep(-0.25, 0.95, p.y / max(halfSize.y, 1.0));
                float uOut = clamp(p.x / max(halfSize.x, 1.0), -1.2, 1.2);
                float3 auraTint = mix(
                    float3(0.427, 0.733, 0.992),
                    float3(0.996, 0.682, 0.424),
                    smoothstep(-0.5, 0.5, -uOut * 0.3 + sin(phase * 0.25) * 0.3)
                );
                float auraStrength = auraFalloff * lowerBias * (0.04 + 0.10 * energy + 0.05 * auroraVis) * max(waveVis, auroraVis * 0.6);
                outRGB = auraTint * auraStrength;
                float maxAura = max(outRGB.r, max(outRGB.g, outRGB.b));
                outA = clamp(max(shadowAlpha, maxAura), 0.0, 0.88);
            } else {
                // Cool subtle slate-tinted shadow on Light Porcelain
                float3 slateShadow = float3(0.06, 0.08, 0.14) * shadowAlpha;
                outRGB = slateShadow;
                outA = clamp(shadowAlpha, 0.0, 0.45);
            }
        }

        if (insideMask <= 0.001) {
            return float4(outRGB, outA);
        }

        // 2. Translucent Smoked-Quartz / Obsidian Liquid-Glass Interior (Semi-Transparent over Material!)
        // Notice: Genuine semi-transparency (alpha < 1.0) lets background softly transmit through the lower
        // curved glass bowl just like siri_detail_6.jpg — airy & jewel-like in Light Mode, deep in Dark Mode!
        float2 uv = p / max(halfSize, float2(1.0));
        float u = clamp(uv.x, -1.0, 1.0);
        float v = clamp(uv.y, -1.0, 1.0);

        float lowerGrad = smoothstep(-0.10, 0.98, v);

        // Unpremultiplied base glass tint & translucency alpha
        float3 glassTopColor = isDark > 0.5
            ? float3(0.032, 0.036, 0.050)
            : float3(0.095, 0.110, 0.148); // Smoky slate-quartz in Light Mode (never harsh pitch #000000!)
        float3 glassBottomColor = isDark > 0.5
            ? float3(0.095, 0.106, 0.136)
            : float3(0.220, 0.242, 0.300); // Airy translucent smoked pearl-slate bowl in Light Mode

        float topAlpha = isDark > 0.5 ? 0.86 : 0.78;
        float bottomAlpha = isDark > 0.5 ? 0.62 : 0.54;
        // Text capsule increases readability contrast slightly at top while keeping translucent aurora floor
        float glassAlpha = mix(topAlpha, bottomAlpha, lowerGrad) + auroraVis * 0.08;
        glassAlpha = clamp(glassAlpha, 0.45, 0.92);

        float3 baseTint = mix(glassTopColor, glassBottomColor, lowerGrad * (0.85 - 0.25 * capsuleMix));

        // Curved optical glass lens shelf ("壁纸的轮廓 经过玻璃就弯了")
        float shelfY = 0.54 + 0.22 * (u * u);
        float shelfLine = exp(-pow((v - shelfY) / 0.085, 2.0)) * pow(max(0.0, 1.0 - u * u * 0.78), 0.8);
        baseTint += float3(0.09, 0.10, 0.13) * shelfLine * (1.0 - 0.60 * capsuleMix);

        // Additive internal optical light emission (stays vivid regardless of glass translucency!)
        float3 additiveLight = float3(0.0);

        // Curved lower internal meniscus refraction crescent
        float innerWallDist = -sdf;
        float meniscusWidth = mix(2.2, 1.7, capsuleMix);
        float innerMeniscus = exp(-pow((innerWallDist - 1.9) / meniscusWidth, 2.0));
        float bottomArcMask = smoothstep(-0.04, 0.84, v) * (0.42 + 0.58 * pow(max(0.0, 1.0 - abs(u) * 0.55), 1.15));
        float meniscusStrength = (isDark > 0.5 ? 0.34 : 0.46) + 0.12 * listenMix;
        additiveLight += float3(0.88, 0.91, 0.97) * innerMeniscus * bottomArcMask * meniscusStrength * (1.0 - 0.32 * capsuleMix);

        // 3. Horizon Chromatic Dispersion Ribbon + Inverted 0.72x Lower Glass Reflection (Idle / Listening)
        if (waveVis > 0.001) {
            float env = pow(max(0.0, cos(u * 1.5707963)), 1.48);
            float yCenter = evaluateWaveCenterY(u, phase, amplitude, env);

            float3 primaryLight = evaluateChromaticRibbon(
                u, v, yCenter, dispersion, env, energy, 1.0, false
            );

            float reflectedBaseY = 0.71 + 0.13 * (u * u);
            float reflectedWaveY = reflectedBaseY + (0.02 - yCenter) * 0.72;
            float reflectMask = smoothstep(0.28, 0.58, v) * smoothstep(1.02, 0.86, v);
            float3 reflectedLight = evaluateChromaticRibbon(
                u, v, reflectedWaveY, dispersion * 0.92, env * 0.88, energy * 0.74, 1.75, true
            );

            float3 rimChromaBounce = mix(
                float3(0.427, 0.733, 0.992),
                float3(0.996, 0.682, 0.424),
                0.5 + 0.5 * sin(u * 2.1 - phase * 0.48)
            );
            float rimBounceStrength = innerMeniscus * bottomArcMask * env * (0.15 + 0.20 * energy);

            additiveLight += (primaryLight + reflectedLight * reflectMask * (0.18 + 0.06 * energy) + rimChromaBounce * rimBounceStrength) * waveVis;
        }

        // 4. Left-Anchored 6-Dot Sequential Thinking Spinner (Matches siri_detail_6.jpg Middle-Right!)
        if (thinkVis > 0.001) {
            float ringR = min(orbH * 0.25, 9.8);
            // Smoothly anchored inside the left rounded cap of the horizontal thinking pill
            float leftAnchorX = -halfSize.x + max(halfSize.y, 28.0);
            float2 orbitCenter = float2(mix(0.0, leftAnchorX, capsuleMix), 0.0);
            const float cyclePeriod = 1.2;
            float3 dotsLight = float3(0.0);

            for (int i = 0; i < 6; ++i) {
                float angle = -1.5707963 + float(i) * (6.2831853 / 6.0);
                float2 dotPos = orbitCenter + float2(cos(angle), sin(angle)) * ringR;

                float phaseSec = fmod(thinkClock - float(i) * 0.2 + cyclePeriod * 4.0, cyclePeriod);
                float distToPeak = min(phaseSec, cyclePeriod - phaseSec);
                float pulse = exp(-(distToPeak * distToPeak) / (2.0 * 0.16 * 0.16));

                float dotRadius = mix(1.85, 3.05, pulse);
                float d = length(p - dotPos);

                float dotCore = 1.0 - smoothstep(dotRadius - 0.72, dotRadius + 0.62, d);
                float dotGlow = exp(-(d * d) / (2.0 * (dotRadius * 2.25) * (dotRadius * 2.25)));
                float brightness = mix(0.24, 1.14, pulse);

                float3 dotTint = mix(float3(0.84, 0.91, 1.0), float3(1.0, 0.99, 0.98), pulse);
                dotsLight += dotTint * (dotCore * brightness + dotGlow * 0.46 * pulse);
            }

            additiveLight += dotsLight * thinkVis;
        }

        // 5. Expanded Reply / Distillation Glass Capsule: Bottom Curved Golden-Lavender Sunrise Aurora!
        //    (Exact match to siri_detail_6.jpg Bottom-Right & Middle-Left!)
        if (auroraVis > 0.001) {
            float archCurve = 0.78 + 0.28 * (u * u) - 0.04 * sin(u * 2.2 - phase * 0.22);
            float distFloor = max(0.0, archCurve - v);
            float auroraBand = exp(-(distFloor * distFloor) / (2.0 * 0.34 * 0.34)) * smoothstep(-0.22, 1.02, v);
            float horizEnv = pow(max(0.0, cos(u * 1.38)), 1.18);

            const float3 warmSunrise  = float3(0.996, 0.720, 0.420); // #FEB86B
            const float3 softLavender = float3(0.580, 0.650, 1.000); // #94A6FF
            const float3 skyAqua      = float3(0.427, 0.785, 0.995);

            float sweep = clamp(0.5 + 0.5 * sin(u * 1.8 - phase * 0.18 + 0.35), 0.0, 1.0);
            float3 auroraColor = mix(warmSunrise, mix(softLavender, skyAqua, 0.42), sweep);
            float goldenCrest = exp(-pow((v - (0.72 + 0.22 * u * u)) / 0.19, 2.0)) * pow(max(0.0, 1.0 - abs(u + 0.10)), 1.45);
            auroraColor += warmSunrise * goldenCrest * 0.55;

            additiveLight += auroraColor * auroraBand * horizEnv * 0.76 * auroraVis;
        }

        // 6. Crisp Fresnel Specular Glass Rim (extra pearlescent in Light Mode for tactile luxury)
        float rimLine = exp(-pow(abs(sdf) / 0.95, 2.0));
        float rimTopAlpha = isDark > 0.5 ? 0.10 : 0.24;
        float rimBottomAlpha = isDark > 0.5 ? 0.62 : 0.78;
        float rimVertical = mix(rimTopAlpha, rimBottomAlpha, smoothstep(-0.30, 0.92, v));
        float rimTopGlint = exp(-pow(u / 0.52, 2.0)) * smoothstep(-0.72, -1.0, v) * (isDark > 0.5 ? 0.12 : 0.22);
        additiveLight += float3(0.92, 0.95, 1.0) * (rimVertical + rimTopGlint) * rimLine;

        // Smooth highlight roll-off on additive optical emission
        additiveLight = (additiveLight * (1.0 + additiveLight * 0.12)) / (1.0 + additiveLight * 0.55);

        // Compose Premultiplied RGBA: semi-transparent tinted glass + pure luminous emission!
        // Where additive light is bright white/gold/blue, effective opacity rises naturally to 1.0 so
        // highlights never look washed-out over bright Light Mode backgrounds!
        float lightLum = clamp(max(additiveLight.r, max(additiveLight.g, additiveLight.b)), 0.0, 1.0);
        float interiorA = clamp(glassAlpha + (1.0 - glassAlpha) * lightLum * 0.85, 0.0, 1.0);
        float3 interiorPremul = clamp(baseTint * glassAlpha + additiveLight, float3(0.0), float3(interiorA));

        float3 finalRGB = mix(outRGB, interiorPremul, insideMask);
        float finalA = mix(outA, interiorA, insideMask);
        return float4(finalRGB, finalA);
    }
    """
}

private struct SiriMetalOrbRepresentable: UIViewRepresentable {
    let voice: ScheduleVoiceRecognizer
    let sizeMode: VoiceStageSizeMode
    let stage: VoiceDistillStage
    let availableWidth: CGFloat
    let textRowEstimate: Int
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
            availableWidth: availableWidth,
            textRowEstimate: textRowEstimate,
            isVisible: isVisible,
            isPressed: isPressed,
            dark: dark,
            reduced: reduced,
            engine: engine
        )
    }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        view.device = MTLCreateSystemDefaultDevice()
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
        context.coordinator.attach(to: view)
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        let c = context.coordinator
        let visibilityChanged = c.isVisible != isVisible
        let needsStaticRedraw = reduced && (
            c.sizeMode != sizeMode
                || c.stage != stage
                || c.isPressed != isPressed
                || c.dark != dark
                || abs(c.availableWidth - availableWidth) > 1
                || c.textRowEstimate != textRowEstimate
                || visibilityChanged
        )
        c.voice = voice
        c.sizeMode = sizeMode
        c.stage = stage
        c.availableWidth = availableWidth
        c.textRowEstimate = textRowEstimate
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
        var availableWidth: CGFloat
        var textRowEstimate: Int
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
            availableWidth: CGFloat,
            textRowEstimate: Int,
            isVisible: Bool,
            isPressed: Bool,
            dark: Bool,
            reduced: Bool,
            engine: SiriOrbPhysicsEngine
        ) {
            self.voice = voice
            self.sizeMode = sizeMode
            self.stage = stage
            self.availableWidth = availableWidth
            self.textRowEstimate = textRowEstimate
            self.isVisible = isVisible
            self.isPressed = isPressed
            self.dark = dark
            self.reduced = reduced
            self.engine = engine
        }

        func attach(to view: MTKView) {
            guard let device = view.device else { return }
            commandQueue = device.makeCommandQueue()
            do {
                let library = try device.makeLibrary(source: SiriOrbMetalSource.source, options: nil)
                guard let vfn = library.makeFunction(name: "cadenceSiriOrbVertex"),
                      let ffn = library.makeFunction(name: "cadenceSiriOrbFragment") else {
                    return
                }
                let desc = MTLRenderPipelineDescriptor()
                desc.vertexFunction = vfn
                desc.fragmentFunction = ffn
                desc.colorAttachments[0].pixelFormat = view.colorPixelFormat
                desc.colorAttachments[0].isBlendingEnabled = false
                pipelineState = try device.makeRenderPipelineState(descriptor: desc)
            } catch {
                pipelineState = nil
            }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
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
                availableWidth: availableWidth,
                textRowEstimate: textRowEstimate,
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
                    Float(max(0.0, min(1.0, engine.thinkVisSpring.value))),
                    Float(engine.thinkingClock),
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

// MARK: - 3. Luminous Chromatic Glowing Dot (Replaces Vertical Typewriter Caret)

struct SiriGlowingDot: View {
    let size: CGFloat
    let animated: Bool
    let reduced: Bool

    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: Color(red: 0.427, green: 0.733, blue: 0.992).opacity(0.72), location: 0.0),
                            .init(color: Color(red: 0.996, green: 0.682, blue: 0.424).opacity(0.42), location: 0.52),
                            .init(color: .clear, location: 1.0),
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: size * 1.55
                    )
                )
                .frame(width: size * 3.1, height: size * 3.1)
                .scaleEffect(animated && !reduced ? (pulse ? 1.24 : 0.88) : 1.0)

            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.white,
                            Color(red: 0.88, green: 0.95, blue: 1.0),
                            Color(red: 0.427, green: 0.733, blue: 0.992),
                        ],
                        center: UnitPoint(x: 0.36, y: 0.34),
                        startRadius: 0,
                        endRadius: size * 0.64
                    )
                )
                .frame(width: size, height: size)
                .overlay {
                    Circle()
                        .strokeBorder(Color.white.opacity(0.86), lineWidth: 0.6)
                }
        }
        .frame(width: size * 1.4, height: size * 1.4)
        .onAppear {
            guard animated && !reduced else { return }
            withAnimation(.easeInOut(duration: 0.72).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .onChange(of: animated) { _, active in
            if active && !reduced {
                withAnimation(.easeInOut(duration: 0.72).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            } else {
                pulse = false
            }
        }
    }
}

// MARK: - 4. Left-Aligned Per-Character Flow Layout Inside the Liquid-Glass Capsule

struct CharacterWrapFlowLayout: Layout {
    var lineSpacing: CGFloat = 5
    var centered: Bool = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 300
        let rows = computeRows(maxWidth: maxWidth, subviews: subviews)
        let totalHeight = rows.reduce(CGFloat(0)) { acc, row in
            acc + row.height
        } + CGFloat(max(0, rows.count - 1)) * lineSpacing
        let maxRowWidth = rows.map(\.width).max() ?? 0
        return CGSize(width: centered ? min(maxWidth, maxRowWidth) : maxWidth, height: max(26, totalHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = computeRows(maxWidth: bounds.width, subviews: subviews)
        var y = bounds.minY
        for row in rows {
            var x = centered
                ? bounds.minX + max(0, (bounds.width - row.width) * 0.5)
                : bounds.minX
            for item in row.items {
                let itemY = y + (row.height - item.size.height) * 0.5
                subviews[item.index].place(
                    at: CGPoint(x: x, y: itemY),
                    proposal: ProposedViewSize(item.size)
                )
                x += item.size.width
            }
            y += row.height + lineSpacing
        }
    }

    private struct RowItem {
        let index: Int
        let size: CGSize
    }

    private struct Row {
        var items: [RowItem] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()

        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if !current.items.isEmpty && current.width + size.width > maxWidth {
                rows.append(current)
                current = Row()
            }
            current.items.append(RowItem(index: index, size: size))
            current.width += size.width
            current.height = max(current.height, size.height)
        }
        if !current.items.isEmpty {
            rows.append(current)
        }
        return rows
    }
}

// MARK: - 5. In-Glass Typography Layer (Dot Typewriter -> Character Dissolve -> Distilled Morph)
//
// Rendered directly INSIDE the expanded Liquid-Glass Siri Capsule over the golden-lavender floor aurora,
// faithfully matching siri_detail_6.jpg!

private struct InGlassDistillationContentView: View {
    let rawText: String
    let visibleCharCount: Int
    let keepMask: [Bool]
    let distilledLines: [String]
    let stage: VoiceDistillStage
    let reduced: Bool

    var body: some View {
        let chars = Array(rawText)
        let shownCount = min(chars.count, max(0, visibleCharCount))

        ZStack(alignment: .leading) {
            if stage == .typing || stage == .dissolving {
                CharacterWrapFlowLayout(lineSpacing: 5, centered: false) {
                    ForEach(0..<shownCount, id: \.self) { idx in
                        let ch = String(chars[idx])
                        let isKey = idx < keepMask.count ? keepMask[idx] : true
                        let dissolvingOut = stage == .dissolving && !isKey
                        let keyHighlighted = stage == .dissolving && isKey
                        let driftSeed = Double((idx * 17 + 7) % 11) - 5.0
                        let driftY = -9.0 - Double((idx * 13) % 11)

                        Text(ch)
                            .font(.system(size: 18.5, weight: keyHighlighted ? .bold : .medium, design: .rounded))
                            .foregroundStyle(
                                keyHighlighted
                                    ? Color(red: 0.996, green: 0.840, blue: 0.620)
                                    : Color.white.opacity(0.95)
                            )
                            .opacity(dissolvingOut ? 0.0 : 1.0)
                            .scaleEffect(dissolvingOut ? 0.60 : (keyHighlighted ? 1.06 : 1.0))
                            .blur(radius: dissolvingOut && !reduced ? 6.0 : 0.0)
                            .offset(
                                x: dissolvingOut && !reduced ? CGFloat(driftSeed * 1.3) : 0,
                                y: dissolvingOut && !reduced ? CGFloat(driftY) : 0
                            )
                            .animation(
                                reduced
                                    ? .easeOut(duration: 0.16)
                                    : .easeOut(duration: 0.50).delay(dissolvingOut ? Double(idx % 9) * 0.022 : 0),
                                value: stage
                            )
                    }

                    // Glowing iridescent dot right at the typing tip (replacing vertical caret)
                    if stage == .typing {
                        SiriGlowingDot(size: 9, animated: true, reduced: reduced)
                            .padding(.leading, 3)
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                    }
                }
                .transition(.opacity)
            } else if stage == .morphing || stage == .saved {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(distilledLines.enumerated()), id: \.offset) { _, line in
                        HStack(spacing: 9) {
                            SiriGlowingDot(size: 8.5, animated: stage == .morphing, reduced: reduced)
                            Text(line)
                                .font(.system(size: 19, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.white.opacity(0.97))
                                .lineLimit(2)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(
                    reduced
                        ? .opacity
                        : .asymmetric(
                            insertion: .scale(scale: 0.94, anchor: .leading).combined(with: .opacity),
                            removal: .opacity
                        )
                )
            }
        }
        .animation(reduced ? nil : .spring(response: 0.42, dampingFraction: 0.84), value: stage)
    }
}

// MARK: - 6. Single Unified Floating Liquid-Glass Siri Vessel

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
    @State private var isOrbPressed = false
    @State private var rawSpokenText = ""
    @State private var visibleCharCount = 0
    @State private var keepMask: [Bool] = []
    @State private var distilledLines: [String] = []
    @State private var pipelineTask: Task<Void, Never>?
    @State private var typedText = ""
    @FocusState private var textFieldFocused: Bool

    private var dark: Bool { colorScheme == .dark }

    private var estimatedTextRows: Int {
        switch stage {
        case .typing, .dissolving:
            return max(1, (rawSpokenText.count + 14) / 15)
        case .morphing, .saved:
            return max(1, distilledLines.count)
        default:
            return 1
        }
    }

    var body: some View {
        GeometryReader { geo in
            let availW = max(280, geo.size.width)
            let vesselSize = SiriOrbPhysicsEngine.targetVesselSize(
                stage: stage,
                sizeMode: sizeMode,
                availableWidth: availW,
                textRowEstimate: estimatedTextRows
            )
            // Generous Metal canvas prevents any shadow or aura clipping during spring morphs
            let metalW = min(availW, 382)
            let metalH: CGFloat = 178

            VStack(spacing: 4) {
                Spacer(minLength: 0)

                ZStack {
                    // 1. Real iOS Translucent Backdrop Blur Layer tucked strictly inside the vessel contour
                    RoundedRectangle(
                        cornerRadius: (stage.isThinkingPill || stage.isTextCard) ? min(38, vesselSize.height * 0.5) : vesselSize.height * 0.46,
                        style: .continuous
                    )
                    .fill(.ultraThinMaterial)
                    .frame(
                        width: max(20, vesselSize.width - 4),
                        height: max(20, vesselSize.height - 4)
                    )
                    .scaleEffect(isOrbPressed ? 0.94 : 1.0)
                    .allowsHitTesting(false)

                    // 2. 120Hz Metal GPU Translucent Liquid-Glass, Wave, 0.72x Reflection, 6-Dot Spinner & Aurora
                    SiriMetalOrbRepresentable(
                        voice: voice,
                        sizeMode: sizeMode,
                        stage: stage,
                        availableWidth: availW,
                        textRowEstimate: estimatedTextRows,
                        isVisible: isVisible,
                        isPressed: isOrbPressed,
                        dark: dark,
                        reduced: reduceMotion,
                        engine: orbEngine
                    )
                    .frame(width: metalW, height: metalH)
                    .allowsHitTesting(false)

                    // 3. Interactive Hit Surface & In-Vessel Content (Lives INSIDE the exact same glass vessel!)
                    ZStack {
                        if stage == .idle || stage == .listening {
                            RoundedRectangle(cornerRadius: vesselSize.height * 0.5, style: .continuous)
                                .fill(Color.clear)
                                .frame(width: vesselSize.width + 20, height: vesselSize.height + 16)
                                .contentShape(RoundedRectangle(cornerRadius: vesselSize.height * 0.5, style: .continuous))
                                .gesture(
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
                                )
                                .accessibilityAddTraits(.isButton)
                                .accessibilityLabel(stage == .listening ? "轻点结束说话" : "语音记事")
                        } else if stage == .keyboardInput {
                            inGlassKeyboardField(vesselWidth: vesselSize.width)
                                .frame(width: vesselSize.width, height: vesselSize.height)
                                .transition(.opacity)
                        } else if stage == .typing || stage == .dissolving || stage == .morphing || stage == .saved {
                            InGlassDistillationContentView(
                                rawText: rawSpokenText,
                                visibleCharCount: visibleCharCount,
                                keepMask: keepMask,
                                distilledLines: distilledLines,
                                stage: stage,
                                reduced: reduceMotion
                            )
                            .padding(.horizontal, 24)
                            .padding(.vertical, 16)
                            .frame(width: vesselSize.width, height: vesselSize.height, alignment: .leading)
                            .transition(.opacity)
                        }
                    }

                    // 4. Discreet Peripheral Controls (Keyboard icon at rest; quiet Cancel X when listening)
                    if stage == .idle {
                        HStack {
                            Spacer()
                            Button {
                                openKeyboardCapsule()
                            } label: {
                                Image(systemName: "keyboard")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                    .frame(width: 36, height: 36)
                                    .background(
                                        Circle()
                                            .fill(CadenceStudioPalette.stageWell.opacity(dark ? 0.88 : 0.94))
                                    )
                                    .overlay {
                                        Circle().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                                    }
                                    .shadow(color: Color.black.opacity(dark ? 0.25 : 0.06), radius: 8, x: 0, y: 3)
                            }
                            .buttonStyle(CadencePressStyle(scale: 0.92))
                            .padding(.trailing, 20)
                            .accessibilityLabel("键盘输入")
                        }
                        .transition(.opacity)
                    } else if stage == .listening {
                        HStack {
                            Spacer()
                            Button {
                                cancelListening()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                    .frame(width: 32, height: 32)
                                    .background(
                                        Circle()
                                            .fill(CadenceStudioPalette.stageWell.opacity(dark ? 0.85 : 0.92))
                                    )
                                    .overlay {
                                        Circle().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                                    }
                            }
                            .buttonStyle(CadencePressStyle(scale: 0.90))
                            .padding(.trailing, 18)
                            .accessibilityLabel("取消语音")
                        }
                        .transition(.opacity)
                    }
                }
                .frame(width: availW, height: metalH)

                if stage == .idle && sizeMode == .expandedEmpty {
                    Text("轻点说话")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.78))
                        .padding(.bottom, 4)
                        .transition(.opacity)
                }
            }
            .frame(width: availW, height: geo.size.height, alignment: .bottom)
        }
        .frame(height: sizeMode == .expandedEmpty ? 214 : 182)
        .animation(reduceMotion ? nil : .spring(response: 0.44, dampingFraction: 0.86), value: stage)
        .animation(reduceMotion ? nil : .spring(response: 0.44, dampingFraction: 0.86), value: sizeMode)
        .animation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.82), value: isOrbPressed)
        .onAppear {
            voice.onAutoSilenceFinish = { captured in
                handleCapturedSpeech(captured)
            }
        }
        .onDisappear {
            pipelineTask?.cancel()
            voice.onAutoSilenceFinish = nil
            if voice.isListening {
                voice.cancel()
            }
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
                    stage = .idle
                }
                scheduleStore.showReceipt(msg, tone: .warning)
            } else if case let .permissionDenied(msg) = next {
                if stage == .listening {
                    stage = .idle
                }
                scheduleStore.showReceipt(msg, tone: .warning)
            }
        }
    }

    private func inGlassKeyboardField(vesselWidth: CGFloat) -> some View {
        let trimmed = typedText.trimmingCharacters(in: .whitespacesAndNewlines)

        return HStack(spacing: 10) {
            Button {
                closeKeyboardCapsule()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.72))
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(CadencePressStyle(scale: 0.90))
            .accessibilityLabel("关闭输入")

            TextField(
                "",
                text: $typedText,
                prompt: Text("写下要记住的事").foregroundStyle(Color.white.opacity(0.52))
            )
            .font(.system(size: 16.5, weight: .medium, design: .rounded))
            .foregroundStyle(Color.white.opacity(0.96))
            .tint(Color(red: 0.427, green: 0.733, blue: 0.992))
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
                    .foregroundStyle(trimmed.isEmpty ? Color.white.opacity(0.38) : Color(red: 0.08, green: 0.10, blue: 0.15))
                    .frame(width: 32, height: 32)
                    .background(
                        trimmed.isEmpty
                            ? Color.white.opacity(0.12)
                            : Color.white.opacity(0.95),
                        in: Circle()
                    )
            }
            .buttonStyle(CadencePressStyle(scale: 0.90))
            .disabled(trimmed.isEmpty)
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Actions & Continuous Vessel Choreography

    private func openKeyboardCapsule() {
        pipelineTask?.cancel()
        store.playHaptic(.selection)
        stage = .keyboardInput
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            textFieldFocused = true
        }
    }

    private func closeKeyboardCapsule() {
        store.playHaptic(.soft)
        textFieldFocused = false
        typedText = ""
        stage = .idle
    }

    private func startListening() {
        pipelineTask?.cancel()
        textFieldFocused = false
        store.playHaptic(.press)

        Task {
            let started = await voice.startListening()
            if started {
                stage = .listening
            }
        }
    }

    private func cancelListening() {
        pipelineTask?.cancel()
        store.playHaptic(.soft)
        voice.cancel()
        stage = .idle
    }

    func interruptListeningAndProcess() {
        guard stage == .listening else { return }
        let captured = voice.finishAndCaptureTranscript()
        if captured.isEmpty {
            store.playHaptic(.soft)
            voice.resetToIdle()
            stage = .idle
            return
        }
        handleCapturedSpeech(captured)
    }

    private func submitTypedSentence() {
        let trimmed = typedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        typedText = ""
        textFieldFocused = false
        handleCapturedSpeech(trimmed, skipThinkingPill: true)
    }

    private func handleCapturedSpeech(_ rawText: String, skipThinkingPill: Bool = false) {
        let cleaned = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            stage = .idle
            return
        }

        pipelineTask?.cancel()
        store.playHaptic(.selection)

        let activeModel = try? store.aiSettings()
        let chars = Array(cleaned)

        pipelineTask = Task { @MainActor in
            async let parsedDraftsTask = scheduleStore.parseVoiceReminder(cleaned, model: activeModel)

            // Phase 1: Smoothly morph into the horizontal thinking pill with left-anchored 6-dot spinner
            if !skipThinkingPill {
                stage = .collapsingToDot
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 80 : 420))
                guard !Task.isCancelled else { return }
            }

            // Phase 2: Vessel smoothly opens into the aurora glass capsule; glowing dot types the transcript inside
            rawSpokenText = cleaned
            keepMask = Array(repeating: true, count: chars.count)
            distilledLines = []
            visibleCharCount = 0
            stage = .typing

            if reduceMotion {
                visibleCharCount = chars.count
                try? await Task.sleep(for: .milliseconds(220))
            } else {
                let stepMs = max(14, min(28, 680 / max(1, chars.count)))
                for count in 1...chars.count {
                    guard !Task.isCancelled else { return }
                    visibleCharCount = count
                    try? await Task.sleep(for: .milliseconds(stepMs))
                }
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

            // Phase 3: Redundant words dissolve inside the glass while key info glows warm gold
            store.playHaptic(.soft)
            stage = .dissolving
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 260 : 650))
            guard !Task.isCancelled else { return }

            // Phase 4: Surviving key info morphs smoothly into final natural phrase inside the aurora glass
            store.playHaptic(.submit)
            stage = .morphing
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 360 : 660))
            guard !Task.isCancelled else { return }

            // Phase 5: Commit reminder & glide glass capsule cleanly back into the resting pebble
            let count = await scheduleStore.commitDistilledReminders(effectiveDrafts)
            guard !Task.isCancelled else { return }

            if count > 0 {
                store.playHaptic(.success)
                onCommitted(effectiveDrafts)
                stage = .saved
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 380 : 640))
            }
            guard !Task.isCancelled else { return }

            voice.resetToIdle()
            stage = .idle
            rawSpokenText = ""
            visibleCharCount = 0
            keepMask = []
            distilledLines = []
        }
    }
}
