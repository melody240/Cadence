import Foundation

// MARK: - Input Models (Apple Health Aligned, Pure Foundation)

public enum StressHRVMetric: String, Hashable, Sendable, Codable {
    /// RMSSD computed from beat-to-beat NN intervals; preferred when sufficient valid pairs exist.
    case rmssd
    case recoveryRMSSD

    var label: String {
        switch self {
        case .rmssd: "逐搏 RMSSD"
        case .recoveryRMSSD: "恢复 HRV · RMSSD"
        case .sdnn: "SDNN"
        }
    }
    /// Apple Health SDNN (`HKQuantityTypeIdentifier.heartRateVariabilitySDNN`).
    case sdnn
}

public enum StressMeasurementMethod: Hashable, Sendable, Codable {
    case background
    case mindfulBreathe
    case ecg
    case manual
    case custom(String)
}

public enum StressHeartRateMotionContext: String, Hashable, Sendable, Codable {
    case sedentary
    case active
    case unknown
}

public enum StressSignalGrade: String, Hashable, Sendable, Codable {
    case high
    case limited
}

public struct StressSignalQuality: Equatable, Sendable, Codable {
    public let durationSeconds: Double
    public let coverage: Double
    public let artifactRatio: Double
    public let longestCleanSeconds: Double
    public let motionRatio: Double?

    public init(durationSeconds: Double, coverage: Double, artifactRatio: Double,
                longestCleanSeconds: Double, motionRatio: Double? = nil) {
        self.durationSeconds = durationSeconds
        self.coverage = coverage
        self.artifactRatio = artifactRatio
        self.longestCleanSeconds = longestCleanSeconds
        self.motionRatio = motionRatio
    }

    public var grade: StressSignalGrade {
        durationSeconds >= 60 && longestCleanSeconds >= min(60, durationSeconds * 0.90)
            && coverage >= 0.90 && artifactRatio <= 0.10 && (motionRatio ?? 0) <= 0.10 ? .high : .limited
    }

    public func replacingMotionRatio(_ value: Double?) -> StressSignalQuality {
        StressSignalQuality(durationSeconds: durationSeconds, coverage: coverage,
                            artifactRatio: artifactRatio, longestCleanSeconds: longestCleanSeconds,
                            motionRatio: value)
    }
}

public struct StressHeartRateSample: Identifiable, Equatable, Sendable, Codable {
    public let id: String
    public let startDate: Date
    public let endDate: Date
    /// Heart rate in beats per minute (bpm).
    public let bpm: Double
    /// Unique identifier for the originating hardware device / source.
    public let deviceSource: String
    public let motionContext: StressHeartRateMotionContext

    public init(
        id: String = UUID().uuidString,
        startDate: Date,
        endDate: Date? = nil,
        bpm: Double,
        deviceSource: String,
        motionContext: StressHeartRateMotionContext = .unknown
    ) {
        self.id = id
        self.startDate = startDate
        self.endDate = endDate ?? startDate
        self.bpm = bpm
        self.deviceSource = deviceSource
        self.motionContext = motionContext
    }

    var isValid: Bool {
        bpm.isFinite && bpm > 0 && endDate >= startDate && !deviceSource.isEmpty
    }
}

public struct StressHRVSample: Identifiable, Equatable, Sendable, Codable {
    public let id: String
    public let startDate: Date
    public let endDate: Date
    /// HRV value in milliseconds (ms).
    public let milliseconds: Double
    public let metric: StressHRVMetric
    /// Unique identifier for the originating hardware device / source.
    public let deviceSource: String
    public let measurementMethod: StressMeasurementMethod
    public let signalQuality: StressSignalQuality?

    public init(
        id: String = UUID().uuidString,
        startDate: Date,
        endDate: Date,
        milliseconds: Double,
        metric: StressHRVMetric,
        deviceSource: String,
        measurementMethod: StressMeasurementMethod = .background,
        signalQuality: StressSignalQuality? = nil
    ) {
        self.id = id
        self.startDate = startDate
        self.endDate = endDate
        self.milliseconds = milliseconds
        self.metric = metric
        self.deviceSource = deviceSource
        self.measurementMethod = measurementMethod
        self.signalQuality = signalQuality
    }

    /// Scoring timestamp `t` is defined as the HRV measurement end time.
    public var scoringTime: Date { endDate }

    var isValid: Bool {
        milliseconds.isFinite && milliseconds > 0 && endDate >= startDate && !deviceSource.isEmpty
    }
}

/// Daily `restingHeartRate` is strictly reserved for trend visualization and never used for instantaneous scoring.
public struct StressRestingHeartRateTrendSample: Equatable, Sendable {
    public let startDate: Date
    public let endDate: Date
    public let bpm: Double
    public let deviceSource: String

    public init(startDate: Date, endDate: Date, bpm: Double, deviceSource: String) {
        self.startDate = startDate
        self.endDate = endDate
        self.bpm = bpm
        self.deviceSource = deviceSource
    }
}

public struct StressSleepInterval: Equatable, Sendable, Codable {
    public let startDate: Date
    public let endDate: Date
    public let isAsleep: Bool

    public init(startDate: Date, endDate: Date, isAsleep: Bool = true) {
        self.startDate = startDate
        self.endDate = endDate
        self.isAsleep = isAsleep
    }
}

public struct StressWorkoutInterval: Equatable, Sendable, Codable {
    public let startDate: Date
    public let endDate: Date
    /// Default post-workout recovery is 30 min; reliable high-intensity workouts extend recovery to 60 min.
    public let hasReliableHighIntensityRecord: Bool

    public init(startDate: Date, endDate: Date, hasReliableHighIntensityRecord: Bool = false) {
        self.startDate = startDate
        self.endDate = endDate
        self.hasReliableHighIntensityRecord = hasReliableHighIntensityRecord
    }
}

public struct StressMindfulInterval: Equatable, Sendable, Codable {
    public let startDate: Date
    public let endDate: Date
    public let motionRatio: Double?

    public init(startDate: Date, endDate: Date, motionRatio: Double? = nil) {
        self.startDate = startDate
        self.endDate = endDate
        self.motionRatio = motionRatio
    }
}

public struct StressStepSample: Equatable, Sendable, Codable {
    public let startDate: Date
    public let endDate: Date
    public let count: Double

    public init(startDate: Date, endDate: Date, count: Double) {
        self.startDate = startDate
        self.endDate = endDate
        self.count = count
    }
}

public struct StressExplicitActivityInterval: Equatable, Sendable {
    public let startDate: Date
    public let endDate: Date

    public init(startDate: Date, endDate: Date) {
        self.startDate = startDate
        self.endDate = endDate
    }
}

public enum StressStepData: Equatable, Sendable {
    /// Step records were successfully queried (an empty array means 0 recorded steps).
    case available([StressStepSample])
    /// Step records are unavailable, unauthorized, or missing; preserves unknown activity status.
    case missing
}

public struct StressActivityContext: Equatable, Sendable {
    public let activeBreathingSampleIDs: Set<String>
    public let isActivityStateConfirmed: Bool
    public let sleepIntervals: [StressSleepInterval]
    public let workouts: [StressWorkoutInterval]
    public let mindfulIntervals: [StressMindfulInterval]
    public let stepData: StressStepData
    public let explicitActivityIntervals: [StressExplicitActivityInterval]

    public init(
        activeBreathingSampleIDs: Set<String> = [],
        isActivityStateConfirmed: Bool = true,
        sleepIntervals: [StressSleepInterval] = [],
        workouts: [StressWorkoutInterval] = [],
        mindfulIntervals: [StressMindfulInterval] = [],
        stepData: StressStepData,
        explicitActivityIntervals: [StressExplicitActivityInterval] = []
    ) {
        self.activeBreathingSampleIDs = activeBreathingSampleIDs
        self.isActivityStateConfirmed = isActivityStateConfirmed
        self.sleepIntervals = sleepIntervals
        self.workouts = workouts
        self.mindfulIntervals = mindfulIntervals
        self.stepData = stepData
        self.explicitActivityIntervals = explicitActivityIntervals
    }
}

// MARK: - Baseline & Output Models

public enum StressCircadianBucket: String, CaseIterable, Hashable, Sendable, Codable {
    case overnight // 00:00..<06:00
    case morning   // 06:00..<11:00
    case daytime   // 11:00..<17:00
    case evening   // 17:00..<24:00

    public var label: String {
        switch self {
        case .overnight: "00–06"
        case .morning: "06–11"
        case .daytime: "11–17"
        case .evening: "17–24"
        }
    }

    public static func bucket(for date: Date, calendar: Calendar) -> StressCircadianBucket {
        let hour = calendar.component(.hour, from: date)
        switch hour {
        case 0..<6: return .overnight
        case 6..<11: return .morning
        case 11..<17: return .daytime
        default: return .evening
        }
    }
}

public enum StressBaselineScope: Equatable, Hashable, Sendable, Codable {
    case timeOfDayBucket(StressCircadianBucket)
    case allDayFallback
    case sleep
}

public struct StressBaseline: Equatable, Sendable, Codable {
    public let medianHR: Double
    public let medianLnHRV: Double
    public let madHR: Double
    public let madLnHRV: Double
    public let scaleHR: Double
    public let scaleHRV: Double
    public let pairCount: Int
    public let distinctDayCount: Int
    public let scope: StressBaselineScope
    public let metric: StressHRVMetric
    public let deviceSource: String
    public let measurementMethod: StressMeasurementMethod

    public var medianHRV: Double {
        exp(medianLnHRV)
    }

    public init(
        medianHR: Double,
        medianLnHRV: Double,
        madHR: Double,
        madLnHRV: Double,
        scaleHR: Double,
        scaleHRV: Double,
        pairCount: Int,
        distinctDayCount: Int,
        scope: StressBaselineScope,
        metric: StressHRVMetric,
        deviceSource: String,
        measurementMethod: StressMeasurementMethod
    ) {
        self.medianHR = medianHR
        self.medianLnHRV = medianLnHRV
        self.madHR = madHR
        self.madLnHRV = madLnHRV
        self.scaleHR = scaleHR
        self.scaleHRV = scaleHRV
        self.pairCount = pairCount
        self.distinctDayCount = distinctDayCount
        self.scope = scope
        self.metric = metric
        self.deviceSource = deviceSource
        self.measurementMethod = measurementMethod
    }

    /// Convenience initializer for direct formula evaluation with known baseline parameters.
    public init(
        medianHR: Double,
        medianHRV: Double,
        scaleHR: Double,
        scaleHRV: Double,
        pairCount: Int = 20,
        distinctDayCount: Int = 7,
        scope: StressBaselineScope = .allDayFallback,
        metric: StressHRVMetric = .sdnn,
        deviceSource: String = "manual",
        measurementMethod: StressMeasurementMethod = .background
    ) {
        let safeScaleHR = max(PhysiologicalStressScorer.Constants.minHRScale, scaleHR)
        let safeScaleHRV = max(PhysiologicalStressScorer.Constants.minLnHRVScale, scaleHRV)
        self.init(
            medianHR: medianHR,
            medianLnHRV: log(medianHRV),
            madHR: safeScaleHR / PhysiologicalStressScorer.Constants.madConsistencyFactor,
            madLnHRV: safeScaleHRV / PhysiologicalStressScorer.Constants.madConsistencyFactor,
            scaleHR: safeScaleHR,
            scaleHRV: safeScaleHRV,
            pairCount: pairCount,
            distinctDayCount: distinctDayCount,
            scope: scope,
            metric: metric,
            deviceSource: deviceSource,
            measurementMethod: measurementMethod
        )
    }
}

public enum StressPairingQuality: String, Equatable, Sendable, Codable {
    case inWindow
    case recentFallback
}

public enum StressGrade: String, Equatable, Hashable, Sendable, Codable {
    case low, daily, slightlyHigh, high, veryHigh

    public var label: String {
        switch self {
        case .low: "低"
        case .daily: "日常"
        case .slightlyHigh: "偏高"
        case .high: "高"
        case .veryHigh: "很高"
        }
    }

    public static func from(score: Int) -> StressGrade {
        switch score {
        case ..<25: .low
        case 25..<50: .daily
        case 50..<75: .slightlyHigh
        case 75..<90: .high
        default: .veryHigh
        }
    }
}

public enum StressReadingStatus: Equatable, Hashable, Sendable, Codable {
    case valid
    case limitedPairingQuality
    case historical
    case missingHRVSample
    case waitingForInWindowHeartRate
    case pausedSleeping
    case pausedWorkout
    case pausedMindfulSession
    case pausedHighActivity
    case pausedPostWorkoutRecovery
    case activityStateUnknown
    case buildingBaseline
    case insufficientSignalQuality

    public var label: String {
        switch self {
        case .valid: "近期实测"
        case .limitedPairingQuality: "参考精度有限"
        case .historical: "历史读数"
        case .missingHRVSample: "暂无 HRV 数据"
        case .waitingForInWindowHeartRate: "等待心率配对"
        case .pausedSleeping: "睡眠中"
        case .pausedWorkout: "运动中"
        case .pausedMindfulSession: "呼吸练习中"
        case .pausedHighActivity: "近期活动较多"
        case .pausedPostWorkoutRecovery: "运动恢复中"
        case .activityStateUnknown: "等待静止状态"
        case .buildingBaseline: "正在建立基准"
        case .insufficientSignalQuality: "信号不稳定"
        }
    }
}

public struct StressScoreDiagnostics: Equatable, Sendable, Codable {
    public let a: Double
    public let b: Double
    public let raw: Double
    public let lower: Double
    public let upper: Double
    public let u: Double
    public let unroundedScore: Double
}

public struct StressScoreResult: Equatable, Sendable, Codable {
    public let hrvSampleID: String?
    /// Integer stress score in 1...100, or `nil` when unscorable.
    public let score: Int?
    /// Five-tier stress grade derived from the rounded integer score, or `nil` when unscorable.
    public let grade: StressGrade?
    /// Original HRV measurement end time `t` (preserved even when marked `.historical`).
    public let measuredAt: Date?
    public let status: StressReadingStatus
    public let pairingQuality: StressPairingQuality?
    public let isStale: Bool
    public let pairedHeartRateBPM: Double?
    public let hrvMilliseconds: Double?
    public let hrvMetric: StressHRVMetric?
    public let baseline: StressBaseline?
    public let diagnostics: StressScoreDiagnostics?
    public internal(set) var measurementStart: Date? = nil
    public internal(set) var signalQuality: StressSignalQuality? = nil
    public internal(set) var motionVerifiedStill = false
    public internal(set) var isSleeping = false
}

// MARK: - Standalone Physiological Stress Scorer

public struct PhysiologicalStressScorer: Sendable {
    public enum Constants {
        public static let fallbackHeartRateWindowSeconds: TimeInterval = 2 * 60
        public static let preMeasurementStepWindowSeconds: TimeInterval = 5 * 60
        public static let preMeasurementStepThreshold: Double = 25.0
        public static let defaultPostWorkoutRecoverySeconds: TimeInterval = 30 * 60
        public static let highIntensityPostWorkoutRecoverySeconds: TimeInterval = 60 * 60
        public static let baselineLookbackCompleteDays: Int = 28
        public static let minimumBaselinePairs: Int = 20
        public static let minimumBucketBaselinePairs: Int = 10
        public static let minimumBucketDistinctDays: Int = 5
        public static let minimumSleepBaselinePairs: Int = 8
        public static let minimumSleepDistinctDays: Int = 3
        public static let minimumAwakeFallbackPairs: Int = 14
        public static let minimumBaselineDistinctDays: Int = 7
        public static let staleReadingThresholdSeconds: TimeInterval = 15 * 60
        public static let madConsistencyFactor: Double = 1.4826
        public static let minHRScale: Double = 6.0
        public static let minLnHRVScale: Double = 0.25
        public static let hrWeight: Double = 0.35
        public static let hrvWeight: Double = 0.65
        public static let singleFactorCapOffset: Double = 0.65
        public static let singleFactorFloorOffset: Double = 0.85
        /// StressWatch PRO / Garmin aligned mapping (25 / 50 / 75 tiers):
        /// - Deep sleep (`u ≈ -2.0..-1.2` below awake resting baseline) maps naturally to `6%–14%` (relaxed green).
        /// - Personal awake resting median (`u = 0`) anchors cleanly at `26%` (calm daily boundary).
        /// - Mild daytime engagement (`u = +0.6`) stays calm-daily at `37%`.
        /// - Elevated (`>= 50%`) requires sustained `+1.15 SD`, High (`>= 75%`) requires `+1.85 SD`, Overload (`>= 90%`) requires `+2.55 SD`.
        public static let scoreAnchors: [(u: Double, score: Double)] = [
            (-3.0, 1.0),
            (-2.0, 6.0),
            (-1.2, 12.0),
            (-0.5, 20.0),
            (0.0, 26.0),
            (0.6, 37.0),
            (1.15, 50.0),
            (1.85, 75.0),
            (2.55, 90.0),
            (3.0, 100.0),
        ]
    }

    public let calendar: Calendar

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    // MARK: Public API

    /// Pure mathematical scoring formula against a resolved personal baseline.
    public static func computeScore(
        currentHR: Double,
        currentHRV: Double,
        baseline: StressBaseline
    ) -> (score: Int, grade: StressGrade, diagnostics: StressScoreDiagnostics)? {
        guard currentHR.isFinite, currentHR > 0,
              currentHRV.isFinite, currentHRV > 0,
              baseline.scaleHR.isFinite, baseline.scaleHR > 0,
              baseline.scaleHRV.isFinite, baseline.scaleHRV > 0,
              baseline.medianHR.isFinite, baseline.medianLnHRV.isFinite else {
            return nil
        }

        let a = clamp((currentHR - baseline.medianHR) / baseline.scaleHR, min: -3.0, max: 3.0)
        let b = clamp((baseline.medianLnHRV - log(currentHRV)) / baseline.scaleHRV, min: -3.0, max: 3.0)

        let raw = Constants.hrWeight * a + Constants.hrvWeight * b
        // Symmetric single-factor bounds:
        // - `lower` allows strong parasympathetic HRV recovery to lower the score even if HR is mildly above median.
        // - `upper` prevents isolated post-meal / postural HR elevation from faking high stress when HRV is healthy.
        let lower = -Constants.singleFactorFloorOffset + min(0.0, max(a, b))
        let upper = Constants.singleFactorCapOffset + max(0.0, min(a, b))
        let u = clamp(raw, min: lower, max: upper)

        let unrounded = interpolateScore(u: u)
        let rounded = Int(unrounded.rounded())
        let clampedScore = min(100, max(1, rounded))
        let grade = StressGrade.from(score: clampedScore)

        let diagnostics = StressScoreDiagnostics(
            a: a,
            b: b,
            raw: raw,
            lower: lower,
            upper: upper,
            u: u,
            unroundedScore: unrounded
        )
        return (clampedScore, grade, diagnostics)
    }

    /// Piecewise linear interpolation over the specified `(u -> score)` anchor table.
    public static func interpolateScore(u: Double) -> Double {
        let anchors = Constants.scoreAnchors
        guard let first = anchors.first, let last = anchors.last else { return 50.0 }
        if u <= first.u { return first.score }
        if u >= last.u { return last.score }

        for idx in 0..<(anchors.count - 1) {
            let p0 = anchors[idx]
            let p1 = anchors[idx + 1]
            if u >= p0.u && u <= p1.u {
                let t = (u - p0.u) / (p1.u - p0.u)
                return p0.score + t * (p1.score - p0.score)
            }
        }
        return last.score
    }

    /// Evaluates every deduplicated valid HRV sample chronologically at its own measurement date `t`.
    /// Late-arriving samples are automatically backfilled at their measurement timestamp, keeping one result per `hrvSample.id`.
    public func evaluateAll(
        resultsSince: Date = .distantPast,
        hrvSamples: [StressHRVSample],
        heartRates: [StressHeartRateSample],
        activityContext: StressActivityContext,
        evaluatedAt: Date = Date()
    ) -> [StressScoreResult] {
        let validHR = heartRates.filter(\.isValid)
        let dedupedHRV = deduplicateAndSort(hrvSamples).filter { $0.endDate <= evaluatedAt }
        guard !dedupedHRV.isEmpty else { return [] }

        let hrIndex = Dictionary(grouping: validHR, by: \.deviceSource).mapValues {
            StressWindowIndex($0, start: \.startDate, end: \.endDate)
        }
        let stepIndex: StressWindowIndex<StressStepSample>?
        switch activityContext.stepData {
        case .available(let steps): stepIndex = StressWindowIndex(steps, start: \.startDate, end: \.endDate)
        case .missing: stepIndex = nil
        }
        let prepared = dedupedHRV.map { sample in
            let cutoff = sample.endDate.addingTimeInterval(-Constants.fallbackHeartRateWindowSeconds)
            let hr = hrIndex[sample.deviceSource]?.overlapping(min(sample.startDate, cutoff), sample.endDate) ?? []
            let steps = stepIndex?.overlapping(sample.endDate.addingTimeInterval(-Constants.preMeasurementStepWindowSeconds), sample.endDate)
            return prepareSample(sample, heartRates: hr, activityContext: activityContext, localSteps: steps)
        }
        let eligiblePairsBySeries = buildEligiblePairIndex(from: prepared)

        struct BaselineKey: Hashable {
            let series: SeriesKey
            let day: Date
            let bucket: StressCircadianBucket
            let isSleeping: Bool
        }
        var baselines: [BaselineKey: StressBaseline] = [:]
        var insufficient = Set<BaselineKey>()
        return prepared.filter { $0.sample.endDate >= resultsSince }.map { item in
            var baseline: StressBaseline?
            if item.isEligibleForBaseline {
                let t = item.sample.endDate
                let key = BaselineKey(series: item.seriesKey, day: calendar.startOfDay(for: t),
                                      bucket: .bucket(for: t, calendar: calendar),
                                      isSleeping: item.isSleeping)
                baseline = baselines[key]
                if baseline == nil && !insufficient.contains(key) {
                    baseline = resolveBaseline(for: item.sample, isSleeping: item.isSleeping,
                                               eligiblePairsBySeries: eligiblePairsBySeries)
                    if let baseline { baselines[key] = baseline } else { insufficient.insert(key) }
                }
            }
            var result = scorePreparedSample(item, baseline: baseline, evaluatedAt: evaluatedAt)
            result.measurementStart = item.sample.startDate
            result.signalQuality = item.sample.signalQuality
            result.motionVerifiedStill = item.motionVerifiedStill
            result.isSleeping = item.isSleeping
            return result
        }
    }

    /// Evaluates a single target HRV sample against all provided historical HRV/HR/activity samples.
    public func evaluate(
        sample: StressHRVSample,
        allHRVSamples: [StressHRVSample],
        heartRates: [StressHeartRateSample],
        activityContext: StressActivityContext,
        evaluatedAt: Date = Date()
    ) -> StressScoreResult {
        guard sample.isValid else {
            return unscoredResult(hrv: nil, status: .missingHRVSample, evaluatedAt: evaluatedAt)
        }
        var combined = allHRVSamples.filter { $0.id != sample.id }
        combined.append(sample)
        let results = evaluateAll(
            hrvSamples: combined,
            heartRates: heartRates,
            activityContext: activityContext,
            evaluatedAt: evaluatedAt
        )
        return results.first(where: { $0.hrvSampleID == sample.id })
            ?? unscoredResult(hrv: sample, status: .missingHRVSample, evaluatedAt: evaluatedAt)
    }

    /// Evaluates the latest physiological stress reading:
    /// returns the most recent sample and resolves simultaneous metric alternatives.
    public func evaluateLatest(
        hrvSamples: [StressHRVSample],
        heartRates: [StressHeartRateSample],
        activityContext: StressActivityContext,
        evaluatedAt: Date = Date()
    ) -> StressScoreResult {
        let results = evaluateAll(hrvSamples: hrvSamples, heartRates: heartRates,
                                  activityContext: activityContext, evaluatedAt: evaluatedAt)
        return latestResult(in: results, evaluatedAt: evaluatedAt)
    }

    /// Keep the newest observation visible, including a pause. Resolve alternate metrics
    /// for the same measurement end time by eligibility, then by metric preference.
    func latestResult(in results: [StressScoreResult], evaluatedAt: Date) -> StressScoreResult {
        let newest = results.compactMap(\.measuredAt).filter { $0 <= evaluatedAt }.max()
        let candidates = results.filter { $0.measuredAt == newest && newest != nil }
        func rank(_ result: StressScoreResult) -> Int {
            let metric = result.hrvMetric == .recoveryRMSSD ? 2 : result.hrvMetric == .rmssd ? 1 : 0
            return (result.score == nil ? 0 : 3) + metric
        }
        return candidates.max { rank($0) < rank($1) }
            ?? unscoredResult(hrv: nil, status: .missingHRVSample, evaluatedAt: evaluatedAt)
    }

    // MARK: Internal Pipeline

    private struct SeriesKey: Hashable {
        let deviceSource: String
        let metric: StressHRVMetric
        let measurementMethod: StressMeasurementMethod
    }

    private struct PairedRecord {
        let hrvSampleID: String
        let measuredAt: Date
        let hrBPM: Double
        let hrvMs: Double
        let quality: StressPairingQuality
        let isSleeping: Bool
    }

    private struct PreparedSample {
        let sample: StressHRVSample
        let seriesKey: SeriesKey
        let activityPauseStatus: StressReadingStatus?
        let pairedHR: (bpm: Double, quality: StressPairingQuality)?
        let motionVerifiedStill: Bool
        let isSleeping: Bool
        let isEligibleForBaseline: Bool
    }

    private func deduplicateAndSort(_ samples: [StressHRVSample]) -> [StressHRVSample] {
        var byID: [String: StressHRVSample] = [:]
        for sample in samples where sample.isValid {
            // Keep one record per HRV sample ID (latest entry wins on identical ID re-delivery).
            byID[sample.id] = sample
        }
        return byID.values.sorted { lhs, rhs in
            if lhs.endDate != rhs.endDate { return lhs.endDate < rhs.endDate }
            if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
            return lhs.id < rhs.id
        }
    }

    private func prepareSample(
        _ hrv: StressHRVSample,
        heartRates: [StressHeartRateSample],
        activityContext: StressActivityContext,
        localSteps: [StressStepSample]?
    ) -> PreparedSample {
        let key = SeriesKey(
            deviceSource: hrv.deviceSource,
            metric: hrv.metric,
            measurementMethod: hrv.measurementMethod
        )
        let sameDeviceHR = heartRates
        let inWindowHR = sameDeviceHR.filter {
            $0.endDate <= hrv.endDate && intervalsOverlap($0.startDate, $0.endDate, hrv.startDate, hrv.endDate)
        }
        let hasActiveInWindowHR = inWindowHR.contains { $0.motionContext == .active }

        let isSleeping = activityContext.sleepIntervals.contains(where: {
            $0.isAsleep && $0.endDate >= $0.startDate && intervalsOverlap($0.startDate, $0.endDate, hrv.startDate, hrv.endDate)
        })

        let pairedHR = pairHeartRate(for: hrv, sameDeviceHR: sameDeviceHR, inWindowHR: inWindowHR, isSleeping: isSleeping)
        let pauseStatus = evaluateActivityFilter(
            hrv: hrv,
            hasActiveInWindowHR: hasActiveInWindowHR,
            hasSedentaryHR: inWindowHR.contains { $0.motionContext == .sedentary } || pairedHR?.quality == .recentFallback,
            isSleeping: isSleeping,
            context: activityContext,
            localSteps: localSteps
        )

        let eligible = (pauseStatus == nil && pairedHR != nil)
        let motionVerifiedStill = (!inWindowHR.isEmpty && inWindowHR.allSatisfy { $0.motionContext == .sedentary })
            && (hrv.signalQuality?.motionRatio.map({ $0 <= 0.10 }) ?? true)

        return PreparedSample(
            sample: hrv,
            seriesKey: key,
            activityPauseStatus: pauseStatus,
            pairedHR: pairedHR,
            motionVerifiedStill: motionVerifiedStill,
            isSleeping: isSleeping,
            isEligibleForBaseline: eligible
        )
    }

    private func pairHeartRate(
        for hrv: StressHRVSample,
        sameDeviceHR: [StressHeartRateSample],
        inWindowHR: [StressHeartRateSample],
        isSleeping: Bool
    ) -> (bpm: Double, quality: StressPairingQuality)? {
        if !inWindowHR.isEmpty {
            let sedentaryOnly = inWindowHR.filter { $0.motionContext == .sedentary }
            let preferredPool = sedentaryOnly.isEmpty ? inWindowHR : sedentaryOnly
            let medianBPM = Self.median(preferredPool.map(\.bpm))
            if medianBPM.isFinite && medianBPM > 0 {
                return (medianBPM, .inWindow)
            }
        }

        // Fallback: nearest sedentary/resting (or non-active sleeping) same-device heartRate within 2 minutes prior to t.
        let t = hrv.endDate
        let fallbackCutoff = t.addingTimeInterval(-Constants.fallbackHeartRateWindowSeconds)
        let candidates = sameDeviceHR.filter { hr in
            (hr.motionContext == .sedentary || (isSleeping && hr.motionContext != .active))
                && hr.endDate >= fallbackCutoff
                && hr.endDate <= t
        }
        guard let nearest = candidates.max(by: { lhs, rhs in
            if lhs.endDate != rhs.endDate { return lhs.endDate < rhs.endDate }
            if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
            return lhs.id < rhs.id
        }) else {
            return nil
        }
        return (nearest.bpm, .recentFallback)
    }

    private func evaluateActivityFilter(
        hrv: StressHRVSample,
        hasActiveInWindowHR: Bool,
        hasSedentaryHR: Bool,
        isSleeping: Bool,
        context: StressActivityContext,
        localSteps: [StressStepSample]?
    ) -> StressReadingStatus? {
        let wStart = hrv.startDate
        let wEnd = hrv.endDate
        let t = hrv.endDate

        if context.workouts.contains(where: {
            $0.endDate >= $0.startDate && intervalsOverlap($0.startDate, $0.endDate, wStart, wEnd)
        }) {
            return .pausedWorkout
        }

        if let motionRatio = hrv.signalQuality?.motionRatio, motionRatio > 0.10 {
            return .pausedHighActivity
        }

        if !context.activeBreathingSampleIDs.contains(hrv.id), context.mindfulIntervals.contains(where: {
            $0.endDate >= $0.startDate && intervalsOverlap($0.startDate, $0.endDate, wStart, wEnd)
        }) {
            return .pausedMindfulSession
        }

        // Post-workout recovery period (30 min default; 60 min with reliable high-intensity record).
        for workout in context.workouts where workout.endDate >= workout.startDate && workout.endDate <= t {
            let recovery = workout.hasReliableHighIntensityRecord
                ? Constants.highIntensityPostWorkoutRecoverySeconds
                : Constants.defaultPostWorkoutRecoverySeconds
            let elapsed = t.timeIntervalSince(workout.endDate)
            if elapsed >= 0 && elapsed < recovery {
                return .pausedPostWorkoutRecovery
            }
        }

        // Explicit in-window activity marker (context interval or active HR motion context).
        if hasActiveInWindowHR || context.explicitActivityIntervals.contains(where: {
            $0.endDate >= $0.startDate && intervalsOverlap($0.startDate, $0.endDate, wStart, wEnd)
        }) {
            return .pausedHighActivity
        }

        // Unknown activity context or missing step records cannot be assumed sedentary.
        guard context.isActivityStateConfirmed else {
            return .activityStateUnknown
        }

        guard let localSteps else { return .activityStateUnknown }
        guard !localSteps.isEmpty || hasSedentaryHR || isSleeping else { return .activityStateUnknown }
        let steps = sumSteps(inWindowStart: t.addingTimeInterval(-Constants.preMeasurementStepWindowSeconds),
                             windowEnd: t, samples: localSteps)
        if steps >= Constants.preMeasurementStepThreshold { return .pausedHighActivity }

        return nil
    }

    func sumSteps(inWindowStart: Date, windowEnd: Date, samples: [StressStepSample]) -> Double {
        var total = 0.0
        for sample in samples {
            guard sample.count.isFinite, sample.count > 0, sample.endDate >= sample.startDate else {
                continue
            }
            let duration = sample.endDate.timeIntervalSince(sample.startDate)
            if duration == 0 {
                if sample.startDate >= inWindowStart && sample.startDate <= windowEnd {
                    total += sample.count
                }
            } else {
                let overlapStart = max(sample.startDate, inWindowStart)
                let overlapEnd = min(sample.endDate, windowEnd)
                let overlap = overlapEnd.timeIntervalSince(overlapStart)
                if overlap > 0 {
                    total += sample.count * (overlap / duration)
                }
            }
        }
        return total
    }

    private func buildEligiblePairIndex(from prepared: [PreparedSample]) -> [SeriesKey: [PairedRecord]] {
        var index: [SeriesKey: [PairedRecord]] = [:]
        for item in prepared where item.isEligibleForBaseline {
            guard let paired = item.pairedHR else { continue }
            let record = PairedRecord(
                hrvSampleID: item.sample.id,
                measuredAt: item.sample.endDate,
                hrBPM: paired.bpm,
                hrvMs: item.sample.milliseconds,
                quality: paired.quality,
                isSleeping: item.isSleeping
            )
            index[item.seriesKey, default: []].append(record)
        }
        return index
    }

    private func resolveBaseline(
        for hrv: StressHRVSample,
        isSleeping: Bool,
        eligiblePairsBySeries: [SeriesKey: [PairedRecord]]
    ) -> StressBaseline? {
        let key = SeriesKey(
            deviceSource: hrv.deviceSource,
            metric: hrv.metric,
            measurementMethod: hrv.measurementMethod
        )
        guard let allSeriesPairs = eligiblePairsBySeries[key], !allSeriesPairs.isEmpty else {
            return nil
        }

        let targetDayStart = calendar.startOfDay(for: hrv.endDate)
        guard let windowStart = calendar.date(
            byAdding: .day,
            value: -Constants.baselineLookbackCompleteDays,
            to: targetDayStart
        ) else {
            return nil
        }

        // Prior 28 complete local calendar days: [targetDayStart - 28d, targetDayStart).
        let rawWindowPairs = allSeriesPairs.filter {
            $0.measuredAt >= windowStart && $0.measuredAt < targetDayStart
        }
        guard !rawWindowPairs.isEmpty else { return nil }

        // Unified awake resting baseline (StressWatch PRO alignment):
        // Exclude sleeping samples when building the daytime resting anchor so nocturnal parasympathetic HRV never
        // inflates daytime stress; score BOTH awake and sleeping readings against this unified resting scale so deep
        // sleep naturally lands in 5%–18% low-load recovery without artificial sleep-onset / wake-up baseline jumps.
        let windowPairs = rawWindowPairs.filter { !$0.isSleeping }
        let hourlyAwake = deduplicatePerLocalHour(windowPairs)
        let hourlyAll = deduplicatePerLocalHour(rawWindowPairs)

        if isSleeping {
            let daytimeAwakePairs = hourlyAwake.filter {
                StressCircadianBucket.bucket(for: $0.measuredAt, calendar: calendar) != .overnight
            }
            if let unifiedAwake = makeBaselineIfQualified(
                pairs: daytimeAwakePairs,
                minPairs: Constants.minimumAwakeFallbackPairs,
                minDays: Constants.minimumBaselineDistinctDays,
                scope: .allDayFallback,
                seriesKey: key
            ) ?? makeBaselineIfQualified(
                pairs: hourlyAwake,
                minPairs: Constants.minimumSleepBaselinePairs,
                minDays: Constants.minimumSleepDistinctDays,
                scope: .allDayFallback,
                seriesKey: key
            ) {
                return unifiedAwake
            }
            // Cold-start fallback when a new user only has overnight/sleeping HRV records so far.
            return makeBaselineIfQualified(
                pairs: hourlyAll,
                minPairs: Constants.minimumSleepBaselinePairs,
                minDays: Constants.minimumSleepDistinctDays,
                scope: .sleep,
                seriesKey: key
            )
        }

        guard !windowPairs.isEmpty else { return nil }

        // Keep at most 1 pair per local hour: the one closest to that local hour's midpoint.
        let hourlyDeduplicated = hourlyAwake

        // 1. Prefer same circadian time bucket (00-06, 06-11, 11-17, 17-24).
        let targetBucket = StressCircadianBucket.bucket(for: hrv.endDate, calendar: calendar)
        let bucketPairs = hourlyDeduplicated.filter {
            StressCircadianBucket.bucket(for: $0.measuredAt, calendar: calendar) == targetBucket
        }
        if let baseline = makeBaselineIfQualified(
            pairs: bucketPairs,
            scope: .timeOfDayBucket(targetBucket),
            seriesKey: key
        ) {
            return baseline
        }

        // 2. Awake-only reference pool (`06:00..<24:00`) for daytime/morning/evening readings so unlogged
        //    overnight supine/sleep HRV spikes (`00:00..<06:00`) never inflate awake daytime stress scores.
        let awakePairs: [PairedRecord] = targetBucket == .overnight
            ? hourlyDeduplicated
            : hourlyDeduplicated.filter { StressCircadianBucket.bucket(for: $0.measuredAt, calendar: calendar) != .overnight }

        let awakeFallback = makeBaselineIfQualified(
            pairs: awakePairs,
            minPairs: Constants.minimumAwakeFallbackPairs,
            minDays: Constants.minimumBaselineDistinctDays,
            scope: .allDayFallback,
            seriesKey: key
        ) ?? makeBaselineIfQualified(
            pairs: hourlyDeduplicated,
            scope: .allDayFallback,
            seriesKey: key
        )

        // 3. Empirical-Bayes circadian blend when same-bucket has 10..<20 hourly pairs across >= 5 days:
        //    shrinks bucket center smoothly toward the awake reference so afternoon/evening circadian shifts are respected.
        if let reference = awakeFallback,
           let partialBucket = makeBaselineIfQualified(
               pairs: bucketPairs,
               minPairs: Constants.minimumBucketBaselinePairs,
               minDays: Constants.minimumBucketDistinctDays,
               scope: .timeOfDayBucket(targetBucket),
               seriesKey: key
           ) {
            let w = min(1.0, max(0.0, Double(bucketPairs.count) / Double(Constants.minimumBaselinePairs)))
            let blendedHR = reference.medianHR + (partialBucket.medianHR - reference.medianHR) * w
            let blendedLnHRV = reference.medianLnHRV + (partialBucket.medianLnHRV - reference.medianLnHRV) * w
            let blendedScaleHR = max(Constants.minHRScale, reference.scaleHR + (partialBucket.scaleHR - reference.scaleHR) * w)
            let blendedScaleHRV = max(Constants.minLnHRVScale, reference.scaleHRV + (partialBucket.scaleHRV - reference.scaleHRV) * w)
            return StressBaseline(
                medianHR: blendedHR,
                medianLnHRV: blendedLnHRV,
                madHR: blendedScaleHR / Constants.madConsistencyFactor,
                madLnHRV: blendedScaleHRV / Constants.madConsistencyFactor,
                scaleHR: blendedScaleHR,
                scaleHRV: blendedScaleHRV,
                pairCount: partialBucket.pairCount,
                distinctDayCount: partialBucket.distinctDayCount,
                scope: .timeOfDayBucket(targetBucket),
                metric: key.metric,
                deviceSource: key.deviceSource,
                measurementMethod: key.measurementMethod
            )
        }

        return awakeFallback
    }

    private func deduplicatePerLocalHour(_ pairs: [PairedRecord]) -> [PairedRecord] {
        var bestByHourStart: [Date: (record: PairedRecord, distanceToMidpoint: TimeInterval)] = [:]
        for pair in pairs {
            guard let hourInterval = calendar.dateInterval(of: .hour, for: pair.measuredAt) else {
                continue
            }
            let midpoint = hourInterval.start.addingTimeInterval(hourInterval.duration * 0.5)
            let distance = abs(pair.measuredAt.timeIntervalSince(midpoint))

            if let existing = bestByHourStart[hourInterval.start] {
                let shouldReplace: Bool
                if distance != existing.distanceToMidpoint {
                    shouldReplace = distance < existing.distanceToMidpoint
                } else if pair.measuredAt != existing.record.measuredAt {
                    shouldReplace = pair.measuredAt < existing.record.measuredAt
                } else {
                    shouldReplace = pair.hrvSampleID < existing.record.hrvSampleID
                }
                if shouldReplace {
                    bestByHourStart[hourInterval.start] = (pair, distance)
                }
            } else {
                bestByHourStart[hourInterval.start] = (pair, distance)
            }
        }
        return bestByHourStart.values.map(\.record)
    }

    private func makeBaselineIfQualified(
        pairs: [PairedRecord],
        minPairs: Int = Constants.minimumBaselinePairs,
        minDays: Int = Constants.minimumBaselineDistinctDays,
        scope: StressBaselineScope,
        seriesKey: SeriesKey
    ) -> StressBaseline? {
        guard pairs.count >= minPairs else { return nil }

        let distinctDays = Set(pairs.map { pair -> String in
            let comps = calendar.dateComponents([.year, .month, .day], from: pair.measuredAt)
            return "\(comps.year ?? 0)-\(comps.month ?? 0)-\(comps.day ?? 0)"
        }).count

        guard distinctDays >= minDays else { return nil }

        let hrs = pairs.map(\.hrBPM)
        let lnHRVs = pairs.map { log($0.hrvMs) }

        let medianHR = Self.median(hrs)
        let madHR = Self.mad(hrs, median: medianHR)
        let medianLnHRV = Self.median(lnHRVs)
        let madLnHRV = Self.mad(lnHRVs, median: medianLnHRV)

        let scaleHR = max(Constants.minHRScale, Constants.madConsistencyFactor * madHR)
        let scaleHRV = max(Constants.minLnHRVScale, Constants.madConsistencyFactor * madLnHRV)

        return StressBaseline(
            medianHR: medianHR,
            medianLnHRV: medianLnHRV,
            madHR: madHR,
            madLnHRV: madLnHRV,
            scaleHR: scaleHR,
            scaleHRV: scaleHRV,
            pairCount: pairs.count,
            distinctDayCount: distinctDays,
            scope: scope,
            metric: seriesKey.metric,
            deviceSource: seriesKey.deviceSource,
            measurementMethod: seriesKey.measurementMethod
        )
    }

    private func scorePreparedSample(
        _ prepared: PreparedSample,
        baseline: StressBaseline?,
        evaluatedAt: Date
    ) -> StressScoreResult {
        let hrv = prepared.sample
        let isStale = evaluatedAt.timeIntervalSince(hrv.endDate) > Constants.staleReadingThresholdSeconds

        if let pauseStatus = prepared.activityPauseStatus {
            return StressScoreResult(
                hrvSampleID: hrv.id,
                score: nil,
                grade: nil,
                measuredAt: hrv.endDate,
                status: pauseStatus,
                pairingQuality: prepared.pairedHR?.quality,
                isStale: isStale,
                pairedHeartRateBPM: prepared.pairedHR?.bpm,
                hrvMilliseconds: hrv.milliseconds,
                hrvMetric: hrv.metric,
                baseline: nil,
                diagnostics: nil
            )
        }

        guard let pairedHR = prepared.pairedHR else {
            return StressScoreResult(
                hrvSampleID: hrv.id,
                score: nil,
                grade: nil,
                measuredAt: hrv.endDate,
                status: .waitingForInWindowHeartRate,
                pairingQuality: nil,
                isStale: isStale,
                pairedHeartRateBPM: nil,
                hrvMilliseconds: hrv.milliseconds,
                hrvMetric: hrv.metric,
                baseline: nil,
                diagnostics: nil
            )
        }

        guard let baseline else {
            return StressScoreResult(
                hrvSampleID: hrv.id,
                score: nil,
                grade: nil,
                measuredAt: hrv.endDate,
                status: .buildingBaseline,
                pairingQuality: pairedHR.quality,
                isStale: isStale,
                pairedHeartRateBPM: pairedHR.bpm,
                hrvMilliseconds: hrv.milliseconds,
                hrvMetric: hrv.metric,
                baseline: nil,
                diagnostics: nil
            )
        }

        guard let computed = Self.computeScore(
            currentHR: pairedHR.bpm,
            currentHRV: hrv.milliseconds,
            baseline: baseline
        ) else {
            return unscoredResult(hrv: hrv, status: .missingHRVSample, evaluatedAt: evaluatedAt)
        }

        let finalStatus: StressReadingStatus
        if isStale {
            finalStatus = .historical
        } else if pairedHR.quality == .recentFallback {
            finalStatus = .limitedPairingQuality
        } else {
            finalStatus = .valid
        }

        return StressScoreResult(
            hrvSampleID: hrv.id,
            score: computed.score,
            grade: computed.grade,
            measuredAt: hrv.endDate,
            status: finalStatus,
            pairingQuality: pairedHR.quality,
            isStale: isStale,
            pairedHeartRateBPM: pairedHR.bpm,
            hrvMilliseconds: hrv.milliseconds,
            hrvMetric: hrv.metric,
            baseline: baseline,
            diagnostics: computed.diagnostics
        )
    }

    private func unscoredResult(
        hrv: StressHRVSample?,
        status: StressReadingStatus,
        evaluatedAt: Date
    ) -> StressScoreResult {
        let isStale = hrv.map { evaluatedAt.timeIntervalSince($0.endDate) > Constants.staleReadingThresholdSeconds } ?? false
        return StressScoreResult(
            hrvSampleID: hrv?.id,
            score: nil,
            grade: nil,
            measuredAt: hrv?.endDate,
            status: status,
            pairingQuality: nil,
            isStale: isStale,
            pairedHeartRateBPM: nil,
            hrvMilliseconds: hrv?.milliseconds,
            hrvMetric: hrv?.metric,
            baseline: nil,
            diagnostics: nil
        )
    }

    // MARK: Math & Interval Utilities

    private func intervalsOverlap(_ aStart: Date, _ aEnd: Date, _ bStart: Date, _ bEnd: Date) -> Bool {
        // Point intervals overlap inclusively; positive-length intervals overlap when they share interior or boundary
        // for HR-in-window matching, while non-degenerate adjacent activity intervals [10:00, 10:30] and [10:30, 10:31]
        // do not overlap in active phase (post-workout recovery handles exact endDate <= t separately).
        if aStart == aEnd || bStart == bEnd {
            return aStart <= bEnd && bStart <= aEnd
        }
        return aStart < bEnd && bStart < aEnd
    }

    private static func clamp(_ value: Double, min lower: Double, max upper: Double) -> Double {
        Swift.min(upper, Swift.max(lower, value))
    }

    public static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return .nan }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count % 2 == 1 {
            return sorted[mid]
        }
        return (sorted[mid - 1] + sorted[mid]) * 0.5
    }

    public static func mad(_ values: [Double], median med: Double? = nil) -> Double {
        guard !values.isEmpty else { return .nan }
        let m = med ?? median(values)
        let absDeviations = values.map { abs($0 - m) }
        return median(absDeviations)
    }
}

// The prefix maximum keeps long intervals that started before the search window.
struct StressWindowIndex<Element> {
    private let rows: [Element]
    private let starts: [Date]
    private let maxEnds: [Date]
    private let end: KeyPath<Element, Date>

    init(_ items: [Element], start: KeyPath<Element, Date>, end: KeyPath<Element, Date>) {
        rows = items.sorted { $0[keyPath: start] < $1[keyPath: start] }
        starts = rows.map { $0[keyPath: start] }
        var maxEnd = Date.distantPast
        maxEnds = rows.map { maxEnd = max(maxEnd, $0[keyPath: end]); return maxEnd }
        self.end = end
    }

    func overlapping(_ from: Date, _ through: Date) -> [Element] {
        var lo = 0, hi = rows.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if maxEnds[mid] < from { lo = mid + 1 } else { hi = mid }
        }
        var matches: [Element] = []
        while lo < rows.count && starts[lo] <= through {
            if rows[lo][keyPath: end] >= from { matches.append(rows[lo]) }
            lo += 1
        }
        return matches
    }
}
