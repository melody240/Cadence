import Foundation

// MARK: - Sleep & Morning Readiness Domain Models (Pure Foundation, iOS + watchOS)

enum SleepSourceTier: Int, Comparable, Codable, Sendable {
    case manualOrInBedOnly = 1
    case automaticUnspecified = 2
    case wearableStaged = 3
    case appleWatchNative = 4

    static func < (lhs: SleepSourceTier, rhs: SleepSourceTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

enum SleepQualityGrade: String, Codable, Equatable, Sendable {
    case restorative
    case good
    case fair
    case poor

    var label: String {
        switch self {
        case .restorative: "很好"
        case .good: "不错"
        case .fair: "一般"
        case .poor: "偏弱"
        }
    }

    static func from(score: Int) -> SleepQualityGrade {
        switch score {
        case 85...: .restorative
        case 72..<85: .good
        case 58..<72: .fair
        default: .poor
        }
    }
}

enum SleepReadinessGrade: String, Codable, Equatable, Sendable {
    case prime
    case ready
    case steady
    case strained

    var label: String {
        switch self {
        case .prime: "精力充沛"
        case .ready: "状态不错"
        case .steady: "略显疲惫"
        case .strained: "需要休息"
        }
    }

    static func from(score: Int) -> SleepReadinessGrade {
        switch score {
        case 85...: .prime
        case 72..<85: .ready
        case 58..<72: .steady
        default: .strained
        }
    }
}

enum SleepCalibrationPhase: String, Codable, Equatable, Sendable {
    case calibrating
    case converging
    case personalized

    var label: String {
        switch self {
        case .calibrating: "正在了解习惯"
        case .converging: "习惯建立中"
        case .personalized: "个人标准"
        }
    }
}

enum SleepConfidenceLevel: String, Codable, Equatable, Sendable {
    case high
    case moderate
    case basic

    var label: String {
        switch self {
        case .high: "完整"
        case .moderate: "标准"
        case .basic: "基础"
        }
    }
}

enum SleepConfounderFlag: String, Codable, Equatable, Sendable {
    case immuneStress
    case lateMetabolicLoad
    case lutealAdjusted

    var label: String {
        switch self {
        case .immuneStress: "体征偏离 · 注意休息"
        case .lateMetabolicLoad: "心率降得偏晚"
        case .lutealAdjusted: "已考量周期波动"
        }
    }
}

struct SleepNightHRPoint: Codable, Equatable, Sendable {
    let timestamp: Date
    let bpm: Double
}

struct SleepStepInterval: Codable, Equatable, Sendable {
    let startDate: Date
    let endDate: Date
    let steps: Double
}

struct SleepNightCalibration: Codable, Equatable, Sendable {
    let nightKey: String
    var trimmedStart: Date?
    var trimmedEnd: Date?
    var excludedFromBaseline: Bool
    var ignoredNapIDs: [String]

    init(
        nightKey: String,
        trimmedStart: Date? = nil,
        trimmedEnd: Date? = nil,
        excludedFromBaseline: Bool = false,
        ignoredNapIDs: [String] = []
    ) {
        self.nightKey = nightKey
        self.trimmedStart = trimmedStart
        self.trimmedEnd = trimmedEnd
        self.excludedFromBaseline = excludedFromBaseline
        self.ignoredNapIDs = ignoredNapIDs
    }

    var isEmpty: Bool {
        trimmedStart == nil && trimmedEnd == nil && !excludedFromBaseline && ignoredNapIDs.isEmpty
    }
}

struct SleepBedtimeRecommendation: Codable, Equatable, Sendable {
    let windowStart: Date
    let windowEnd: Date
    let idealBedtime: Date
    let expectedWakeTime: Date
    let baseGoalHours: Double
    let athleticExtraHours: Double
    let debtRepaymentMinutes: Int
    let recommendedSleepHours: Double
}

struct SleepScoreBreakdown: Codable, Equatable, Sendable {
    let totalScore: Int
    let grade: SleepQualityGrade
    let confidence: SleepConfidenceLevel
    let durationScore: Double
    let efficiencyScore: Double
    let architectureScore: Double?
    let heartRateDipScore: Double?
    let regularityScore: Double?
    let nadirScore: Double?
    let baseSleepGoalHours: Double
    let athleticExtraHours: Double
    let sleepNeedHours: Double
    let sleepEfficiency: Double
    let usesInBedEfficiency: Bool
    let sleepOnsetLatencyMinutes: Double?
    let wasoMinutes: Double
    let significantAwakenings: Int
    let deepRatio: Double?
    let remRatio: Double?
    let daytimeHeartRateBPM: Double?
    let sleepingHeartRateBPM: Double?
    let lowestHeartRateBPM: Double?
    let heartRateDipRatio: Double?
    let hrNadirRatio: Double?
}

struct SleepNapSummary: Identifiable, Codable, Equatable, Sendable {
    var id: String { "\(Int(startDate.timeIntervalSince1970))-\(Int(endDate.timeIntervalSince1970))" }
    let startDate: Date
    let endDate: Date
    let asleepSeconds: TimeInterval
    var isInferred: Bool

    init(startDate: Date, endDate: Date, asleepSeconds: TimeInterval, isInferred: Bool = false) {
        self.startDate = startDate
        self.endDate = endDate
        self.asleepSeconds = asleepSeconds
        self.isInferred = isInferred
    }

    var asleepMinutes: Int {
        max(1, Int((asleepSeconds / 60.0).rounded()))
    }
}

struct SleepReadinessResult: Codable, Equatable, Sendable {
    let score: Int
    let grade: SleepReadinessGrade
    let calibrationPhase: SleepCalibrationPhase
    let baselineNights: Int
    let confidence: SleepConfidenceLevel
    let hrvSubscore: Double?
    let rhrSubscore: Double?
    let sleepDebtSubscore: Double
    let loadSubscore: Double?
    let vitalsSubscore: Double?
    let nocturnalHRVMilliseconds: Double?
    let nocturnalHRVMetricLabel: String?
    let restingOrSleepingBPM: Double?
    let wristTempDeltaCelsius: Double?
    let respiratoryRateBrpm: Double?
    let spo2MedianPercent: Double?
    let spo2MinPercent: Double?
    let spo2LowCount: Int
    let abnormalVitalsCount: Int
    let acwr: Double?
    let confounders: [SleepConfounderFlag]
}

struct SleepRecoverySnapshot: Codable, Equatable, Sendable {
    let nights: [SleepNightSummary]
    let latestSleepBankHours: Double
    let regularityMinutesSD: Double?
    let latestReadiness: SleepReadinessResult?
    let bedtimeRecommendation: SleepBedtimeRecommendation?
    let typicalWakeMinutesFromMidnight: Double?
    let evaluatedAt: Date

    init(
        nights: [SleepNightSummary],
        latestSleepBankHours: Double,
        regularityMinutesSD: Double?,
        latestReadiness: SleepReadinessResult?,
        bedtimeRecommendation: SleepBedtimeRecommendation? = nil,
        typicalWakeMinutesFromMidnight: Double? = nil,
        evaluatedAt: Date
    ) {
        self.nights = nights
        self.latestSleepBankHours = latestSleepBankHours
        self.regularityMinutesSD = regularityMinutesSD
        self.latestReadiness = latestReadiness
        self.bedtimeRecommendation = bedtimeRecommendation
        self.typicalWakeMinutesFromMidnight = typicalWakeMinutesFromMidnight
        self.evaluatedAt = evaluatedAt
    }

    static let empty = SleepRecoverySnapshot(
        nights: [],
        latestSleepBankHours: 0,
        regularityMinutesSD: nil,
        latestReadiness: nil,
        bedtimeRecommendation: nil,
        typicalWakeMinutesFromMidnight: nil,
        evaluatedAt: .distantPast
    )
}

// MARK: - Auxiliary Physiological Inputs for Sleep & Readiness

struct SleepHeartRatePoint: Codable, Equatable, Sendable {
    let timestamp: Date
    let bpm: Double
    let isSedentary: Bool
    let isActive: Bool
}

struct SleepHRVPoint: Codable, Equatable, Sendable {
    let startDate: Date
    let endDate: Date
    let milliseconds: Double
    let isRMSSD: Bool
}

struct SleepScalarPoint: Codable, Equatable, Sendable {
    let date: Date
    let value: Double
}

struct SleepWorkoutLoadInput: Codable, Equatable, Sendable {
    let startDate: Date
    let endDate: Date
    let activeKilocalories: Double
}

struct SleepPhysiologyContext: Codable, Equatable, Sendable {
    var heartRates: [SleepHeartRatePoint] = []
    var hrvSamples: [SleepHRVPoint] = []
    var respiratoryRates: [SleepScalarPoint] = []
    var wristTemperatures: [SleepScalarPoint] = []
    var oxygenSaturations: [SleepScalarPoint] = []
    var stepIntervals: [SleepStepInterval] = []
    var dailyActiveKilocalories: [SleepScalarPoint] = []
    var workouts: [SleepWorkoutLoadInput] = []
    var menstrualFlowDates: [Date] = []
    var baseSleepNeedHours: Double = 7.5
    var nightCutoffHour: Int = 18
    var calibrations: [String: SleepNightCalibration] = [:]

    static let empty = SleepPhysiologyContext()
}

// MARK: - Core Pure-Foundation Sleep & Recovery Engine

enum SleepRecoveryScorer {
    private struct NightBioRecord {
        let nightDate: Date
        let lnRMSSD: Double?
        let lnSDNN: Double?
        let sleepBPM: Double?
        let dipRatio: Double?
        let wristTempC: Double?
        let respRate: Double?
        let isIllness: Bool
    }

    enum Constants {
        static let episodeMergeGapSeconds: TimeInterval = 90 * 60
        static let mainSleepMinimumSeconds: TimeInterval = 3.0 * 3600
        static let fallbackNightMinimumSeconds: TimeInterval = 45 * 60
        static let napMinimumSeconds: TimeInterval = 20 * 60
        static let napMaximumSeconds: TimeInterval = 3.0 * 3600
        static let microAwakeBridgeSeconds: TimeInterval = 60
        static let significantAwakeSeconds: TimeInterval = 5 * 60
        static let sleepBankWindowDays: Int = 7
        static let sleepBankMin: Double = -10.0
        static let sleepBankMax: Double = 4.0
        static let napDebtCreditFactor: Double = 0.80
        static let napDailyMaxCreditHours: Double = 1.5
    }

    /// AutoSleep-style rolling 7-day weighted window recency weight:
    /// day 0 = 1.0, day 1 = 0.9, ..., day 6 = 0.4; day >= 7 slides out (0.0).
    static func rolling7DayWeight(daysAgo: Int) -> Double {
        guard daysAgo >= 0 && daysAgo < Constants.sleepBankWindowDays else { return 0.0 }
        return max(0.0, 1.0 - 0.10 * Double(daysAgo))
    }

    /// Computes rolling 7-day weighted Sleep Bank at `anchorDate`.
    /// Surplus on later nights enters the 7-day pool directly to offset debt,
    /// while nights older than 7 calendar days automatically slide out of the window.
    static func rolling7DaySleepBank(
        entries: [(nightDate: Date, deltaHours: Double)],
        asOf anchorDate: Date,
        calendar: Calendar
    ) -> Double {
        let anchorDay = calendar.startOfDay(for: anchorDate)
        var weightedSum = 0.0
        for entry in entries {
            let entryDay = calendar.startOfDay(for: entry.nightDate)
            let age = calendar.dateComponents([.day], from: entryDay, to: anchorDay).day ?? -1
            guard age >= 0 && age < Constants.sleepBankWindowDays else { continue }
            weightedSum += rolling7DayWeight(daysAgo: age) * entry.deltaHours
        }
        return min(Constants.sleepBankMax, max(Constants.sleepBankMin, weightedSum))
    }

    // MARK: Public Entry Point

    static func evaluate(
        sleepSamples: [SleepSampleInput],
        physiology: SleepPhysiologyContext = .empty,
        maxNights: Int = 14,
        evaluatedAt: Date = Date(),
        calendar: Calendar = .current
    ) -> SleepRecoverySnapshot {
        let nativeNights = buildNightTimeline(
            samples: sleepSamples,
            physiology: physiology,
            calendar: calendar
        )
        let augmentedNights = augmentWithInferredSleep(
            nativeNights: nativeNights,
            physiology: physiology,
            calendar: calendar
        )
        let historyNights = applyCalibrations(
            to: augmentedNights,
            calibrations: physiology.calibrations
        )
        guard !historyNights.isEmpty else {
            return SleepRecoverySnapshot(
                nights: [],
                latestSleepBankHours: 0,
                regularityMinutesSD: nil,
                latestReadiness: nil,
                bedtimeRecommendation: nil,
                typicalWakeMinutesFromMidnight: nil,
                evaluatedAt: evaluatedAt
            )
        }

        // Compute dynamic daily sleep need, rolling 7-day weighted Sleep Bank, Regularity, Sleep Score, Vitals, and Readiness chronologically
        let dailyBurnMedian = robustMedian(physiology.dailyActiveKilocalories.map(\.value))
        var dailyDeltaHistory: [(nightDate: Date, deltaHours: Double)] = []
        dailyDeltaHistory.reserveCapacity(historyNights.count)
        var bank: Double = 0.0
        var lastDate: Date? = nil

        var scoredChronological: [SleepNightSummary] = []
        scoredChronological.reserveCapacity(historyNights.count)

        var bioHistory: [NightBioRecord] = []
        var latestReadiness: SleepReadinessResult? = nil

        for idx in historyNights.indices {
            var night = historyNights[idx]
            lastDate = night.nightDate

            // 1. Dynamic Sleep Need (user base goal + transparent athletic load bonus)
            let baseGoal = min(10.0, max(6.0, physiology.baseSleepNeedHours))
            let dayBurn = dailyBurn(on: night.nightDate, physiology: physiology, calendar: calendar)
            let extraBurn = max(0.0, (dayBurn ?? 0.0) - (dailyBurnMedian ?? 350.0))
            let rawExtraHours = min(0.75, (extraBurn / 300.0) * 0.15)
            let athleticExtra = (rawExtraHours * 20.0).rounded() / 20.0
            let tNeed = min(10.5, max(6.0, baseGoal + athleticExtra))

            // 2. Extract nocturnal physiology & smooth HR timeline for Hypnogram HR Overlay
            let hrSummary = analyzeNocturnalHeartRate(
                for: night,
                allHeartRates: physiology.heartRates,
                workouts: physiology.workouts,
                calendar: calendar
            )
            night.heartRateTimeline = hrSummary.timelinePoints

            // Personal HR Dip shrinkage for athletic low-RHR sleepers
            let priorDips = bioHistory.suffix(28).compactMap(\.dipRatio)
            let effectiveDip: Double? = {
                guard let rawDip = hrSummary.dipRatio else { return nil }
                guard priorDips.count >= 5, let medDip = robustMedian(priorDips), medDip > 0.04 else {
                    return rawDip
                }
                let personalAdjusted = rawDip * (0.12 / min(0.16, max(0.07, medDip)))
                let weight = Double(min(14, priorDips.count)) / 21.0
                return (1.0 - weight * 0.5) * rawDip + (weight * 0.5) * personalAdjusted
            }()

            // 3. Circular regularity over trailing up to 14 non-excluded nights
            let windowStart = max(0, idx - 13)
            let recentWindow = historyNights[windowStart...idx].filter { !$0.excludedFromBaseline || $0.nightKey == night.nightKey }
            let regMinutesSD = circularRegularityMinutesSD(for: Array(recentWindow), calendar: calendar)

            // 4. Compute High-Discrimination Sleep Quality Score (0–100)
            let scoreBreakdown = computeSleepScore(
                night: night,
                baseGoalHours: baseGoal,
                athleticExtraHours: athleticExtra,
                tNeedHours: tNeed,
                daytimeHR: hrSummary.daytimeSedentaryBPM,
                sleepingHR: hrSummary.sleepingMedianBPM,
                lowestHR: hrSummary.lowestSmoothedBPM,
                rawDipRatio: hrSummary.dipRatio,
                effectiveDipRatio: effectiveDip,
                hrNadirRatio: hrSummary.nadirRatio,
                regularityMinutesSD: regMinutesSD
            )

            // 5. AutoSleep-style Rolling 7-Day Weighted Sleep Bank
            let napHours = night.naps.reduce(0.0) { $0 + $1.asleepSeconds / 3600.0 }
            let napCredit = min(Constants.napDailyMaxCreditHours, napHours * Constants.napDebtCreditFactor)
            let dailyDelta = (night.totalAsleepHours + napCredit) - tNeed
            dailyDeltaHistory.append((nightDate: night.nightDate, deltaHours: dailyDelta))
            bank = rolling7DaySleepBank(entries: dailyDeltaHistory, asOf: night.nightDate, calendar: calendar)

            // 6. Extract nocturnal HRV, Resp, Wrist Temp, Blood Oxygen SpO2 & Readiness
            let hrvExtract = extractNocturnalHRV(for: night, samples: physiology.hrvSamples)
            let respMedian = extractNightScalarMedian(for: night, points: physiology.respiratoryRates)
            let wristTempC = extractNightScalarMedian(for: night, points: physiology.wristTemperatures)
            let spo2Stats = extractNocturnalSpO2(for: night, points: physiology.oxygenSaturations)
            night.spo2MedianPercent = spo2Stats.median
            night.spo2MinPercent = spo2Stats.min
            night.spo2LowCount = spo2Stats.lowCount

            let acwr = computeEWMAACWR(
                upTo: night.nightDate,
                physiology: physiology,
                calendar: calendar
            )
            let luteal = isApproxLutealPhase(on: night.nightDate, flowDates: physiology.menstrualFlowDates, calendar: calendar)

            let readiness = computeReadiness(
                sleepScore: scoreBreakdown.totalScore,
                sleepBankHours: bank,
                hrNadirRatio: hrSummary.nadirRatio,
                lnRMSSD: hrvExtract.lnRMSSD,
                rawRMSSD: hrvExtract.rawRMSSD,
                lnSDNN: hrvExtract.lnSDNN,
                rawSDNN: hrvExtract.rawSDNN,
                sleepingBPM: hrSummary.lowestSmoothedBPM ?? hrSummary.sleepingMedianBPM,
                wristTempC: wristTempC,
                respRate: respMedian,
                spo2Median: spo2Stats.median,
                spo2Min: spo2Stats.min,
                spo2LowCount: spo2Stats.lowCount,
                acwr: acwr,
                isLutealPhase: luteal,
                history: bioHistory
            )

            let isIllnessNight = readiness.confounders.contains(.immuneStress)
            let skipBaseline = isIllnessNight || night.excludedFromBaseline
            bioHistory.append(NightBioRecord(
                nightDate: night.nightDate,
                lnRMSSD: skipBaseline ? nil : hrvExtract.lnRMSSD,
                lnSDNN: skipBaseline ? nil : hrvExtract.lnSDNN,
                sleepBPM: skipBaseline ? nil : (hrSummary.lowestSmoothedBPM ?? hrSummary.sleepingMedianBPM),
                dipRatio: skipBaseline ? nil : hrSummary.dipRatio,
                wristTempC: skipBaseline ? nil : wristTempC,
                respRate: skipBaseline ? nil : respMedian,
                isIllness: skipBaseline
            ))

            night.scoreBreakdown = scoreBreakdown
            night.sleepBankHours = (bank * 10.0).rounded() / 10.0
            night.readiness = readiness
            scoredChronological.append(night)
            latestReadiness = readiness
        }

        // Evaluate latest rolling 7-day bank as of evaluatedAt so nights older than 7 days slide out automatically
        if let last = lastDate {
            let todayAnchor = calendar.startOfDay(for: evaluatedAt)
            let anchor = todayAnchor > last ? todayAnchor : last
            bank = rolling7DaySleepBank(entries: dailyDeltaHistory, asOf: anchor, calendar: calendar)
        }

        let cleanRecent = scoredChronological.filter { !$0.excludedFromBaseline }
        let regSource = cleanRecent.count >= 3 ? Array(cleanRecent.suffix(14)) : Array(scoredChronological.suffix(14))
        let finalReg = circularRegularityMinutesSD(for: regSource, calendar: calendar)
        let typicalWakeMin = circularMedianMinutesFromMidnight(for: regSource.map(\.sleepEnd), calendar: calendar)
        let bedtimeRec = computeBedtimeRecommendation(
            typicalWakeMinutes: typicalWakeMin,
            latestBankHours: bank,
            baseGoalHours: min(10.0, max(6.0, physiology.baseSleepNeedHours)),
            dailyBurnMedian: dailyBurnMedian,
            physiology: physiology,
            evaluatedAt: evaluatedAt,
            calendar: calendar
        )
        let newestFirst = Array(scoredChronological.reversed().prefix(max(1, maxNights)))

        return SleepRecoverySnapshot(
            nights: newestFirst,
            latestSleepBankHours: (bank * 10.0).rounded() / 10.0,
            regularityMinutesSD: finalReg,
            latestReadiness: latestReadiness,
            bedtimeRecommendation: bedtimeRec,
            typicalWakeMinutesFromMidnight: typicalWakeMin,
            evaluatedAt: evaluatedAt
        )
    }

    // MARK: - Layer 2B: Conservative High-Confidence Inference & Single-Night Calibration

    /// Conservative HR-drop (>= 8% below daytime sedentary median, stable variance) + zero-step (>= 25m) inference
    /// strictly inside windows where native Apple Watch Sleep has no record. Never overwrites native staged sleep.
    static func augmentWithInferredSleep(
        nativeNights: [SleepNightSummary],
        physiology: SleepPhysiologyContext,
        calendar: Calendar
    ) -> [SleepNightSummary] {
        guard !physiology.heartRates.isEmpty, !physiology.stepIntervals.isEmpty else {
            return nativeNights
        }

        // Build covered native windows (+/- 20m buffer) & workout windows (-10m..+30m)
        var blockedWindows: [(Date, Date)] = []
        for n in nativeNights {
            blockedWindows.append((n.sleepStart.addingTimeInterval(-20 * 60), n.sleepEnd.addingTimeInterval(20 * 60)))
            for nap in n.naps {
                blockedWindows.append((nap.startDate.addingTimeInterval(-20 * 60), nap.endDate.addingTimeInterval(20 * 60)))
            }
        }
        for w in physiology.workouts {
            blockedWindows.append((w.startDate.addingTimeInterval(-10 * 60), w.endDate.addingTimeInterval(30 * 60)))
        }
        let mergedBlocked = SleepAggregator.mergeIntervals(blockedWindows)

        func isBlocked(_ d: Date) -> Bool {
            mergedBlocked.contains { d >= $0.0 && d <= $0.1 }
        }

        // Estimate personal daytime waking sedentary median HR (08:00–22:00, time-weighted in 30-min buckets)
        // so unlogged overnight sleep or dense nap sampling cannot drag down the waking reference baseline.
        let unblockedSedentary = physiology.heartRates.filter {
            !$0.isActive && $0.bpm >= 42 && $0.bpm <= 125 && !isBlocked($0.timestamp)
        }
        let daytimeOnly = unblockedSedentary.filter {
            let h = calendar.component(.hour, from: $0.timestamp)
            return h >= 8 && h < 22
        }
        let referencePool = daytimeOnly.count >= 6 ? daytimeOnly : unblockedSedentary
        let preferredPool = referencePool.filter(\.isSedentary)
        let activePool = preferredPool.count >= 6 ? preferredPool : referencePool
        let bucketedDaytime = Dictionary(grouping: activePool) { pt in
            Int(floor(pt.timestamp.timeIntervalSince1970 / 1800.0))
        }.compactMap { robustMedian($0.value.map(\.bpm)) }
        let daytimeMedian = robustMedian(bucketedDaytime.count >= 4 ? bucketedDaytime : activePool.map(\.bpm))
        guard let dayMed = daytimeMedian, dayMed >= 48.0 else {
            return nativeNights
        }

        // Conservative threshold: HR <= 92% of daytime sedentary median (>= 8% sustained drop)
        let hrThreshold = dayMed * 0.92
        let candidates = physiology.heartRates
            .filter { !$0.isActive && $0.bpm >= 32 && $0.bpm <= hrThreshold && !isBlocked($0.timestamp) }
            .sorted { $0.timestamp < $1.timestamp }
        guard candidates.count >= 3 else { return nativeNights }

        // Group contiguous low-HR runs (max 18m gap between consecutive Watch background HR samples)
        var runs: [[SleepHeartRatePoint]] = []
        var current: [SleepHeartRatePoint] = [candidates[0]]
        for pt in candidates.dropFirst() {
            let gap = pt.timestamp.timeIntervalSince(current[current.count - 1].timestamp)
            if gap <= 18 * 60 && gap >= 0 {
                current.append(pt)
            } else {
                runs.append(current)
                current = [pt]
            }
        }
        runs.append(current)

        // Verify zero-step stillness + low HR spread (<= 7 bpm robust SD) + duration >= 25m
        var byKey: [String: SleepNightSummary] = Dictionary(uniqueKeysWithValues: nativeNights.map { ($0.nightKey, $0) })

        for run in runs {
            guard run.count >= 3, let first = run.first, let last = run.last else { continue }
            let dur = last.timestamp.timeIntervalSince(first.timestamp)
            guard dur >= 25 * 60 && dur <= 11 * 3600 else { continue }

            let bpms = run.map(\.bpm)
            if let spread = robustSD(bpms), spread > 7.0 {
                continue
            }

            // Confirm zero steps inside [first.timestamp, last.timestamp] (<= 2 micro-noise steps)
            let stepsInRun = physiology.stepIntervals
                .filter { $0.endDate > first.timestamp && $0.startDate < last.timestamp }
                .reduce(0.0) { $0 + $1.steps }
            guard stepsInRun <= 2.0 else { continue }

            let dayAnchor = calendar.startOfDay(for: resolveWakeDayAnchor(
                wakeDate: last.timestamp,
                asleepSeconds: dur,
                episodeCalendar: calendar,
                outputCalendar: calendar,
                cutoffHour: physiology.nightCutoffHour
            ))
            let dayKey = RunningCheckInRepository.localDayKey(for: dayAnchor, calendar: calendar)

            if dur <= Constants.napMaximumSeconds {
                // Attach as conservative inferred nap if that day already has a main sleep
                if var existing = byKey[dayKey] {
                    let overlapsMain = last.timestamp > existing.sleepStart.addingTimeInterval(-20 * 60)
                        && first.timestamp < existing.sleepEnd.addingTimeInterval(20 * 60)
                    let overlapsNap = existing.naps.contains {
                        last.timestamp > $0.startDate.addingTimeInterval(-15 * 60)
                            && first.timestamp < $0.endDate.addingTimeInterval(15 * 60)
                    }
                    if !overlapsMain && !overlapsNap {
                        existing.naps.append(SleepNapSummary(
                            startDate: first.timestamp,
                            endDate: last.timestamp,
                            asleepSeconds: dur,
                            isInferred: true
                        ))
                        existing.naps.sort { $0.startDate < $1.startDate }
                        byKey[dayKey] = existing
                    }
                }
            } else if byKey[dayKey] == nil {
                // Full overnight unrecorded sleep fallback (e.g. user forgot to enable Sleep Focus)
                let seg = SleepStageSegment(startDate: first.timestamp, endDate: last.timestamp, stage: .unspecified)
                byKey[dayKey] = SleepNightSummary(
                    nightKey: dayKey,
                    nightDate: dayAnchor,
                    sleepStart: first.timestamp,
                    sleepEnd: last.timestamp,
                    totalAsleepSeconds: dur,
                    coreSeconds: 0,
                    deepSeconds: 0,
                    remSeconds: 0,
                    unspecifiedSeconds: dur,
                    awakeSeconds: 0,
                    segments: [seg],
                    isInferred: true
                )
            }
        }

        return byKey.values.sorted { $0.nightKey < $1.nightKey }
    }

    /// Applies user single-night trims, deleted/ignored naps, and baseline-exclusion flags cleanly before scoring.
    static func applyCalibrations(
        to nights: [SleepNightSummary],
        calibrations: [String: SleepNightCalibration]
    ) -> [SleepNightSummary] {
        guard !calibrations.isEmpty else { return nights }
        return nights.map { night in
            guard let cal = calibrations[night.nightKey], !cal.isEmpty else { return night }
            let origStart = night.originalSleepStart ?? night.sleepStart
            let origEnd = night.originalSleepEnd ?? night.sleepEnd
            let filteredNaps = cal.ignoredNapIDs.isEmpty
                ? night.naps
                : night.naps.filter { !cal.ignoredNapIDs.contains($0.id) }

            let newStart = cal.trimmedStart ?? night.sleepStart
            let newEnd = cal.trimmedEnd ?? night.sleepEnd
            let didTrim = (cal.trimmedStart != nil || cal.trimmedEnd != nil) && newEnd.timeIntervalSince(newStart) >= 20 * 60

            guard didTrim else {
                var copy = night
                copy.naps = filteredNaps
                copy.excludedFromBaseline = cal.excludedFromBaseline
                copy.originalSleepStart = origStart
                copy.originalSleepEnd = origEnd
                return copy
            }

            // Clip segments to [newStart, newEnd] and extend outer boundaries cleanly if user expanded range
            var clipped: [SleepStageSegment] = []
            for seg in night.segments {
                let s = max(newStart, seg.startDate)
                let e = min(newEnd, seg.endDate)
                if e > s {
                    clipped.append(SleepStageSegment(startDate: s, endDate: e, stage: seg.stage))
                }
            }
            if let first = clipped.first, first.startDate.timeIntervalSince(newStart) > 60 {
                clipped.insert(SleepStageSegment(startDate: newStart, endDate: first.startDate, stage: night.hasStageBreakdown ? .core : .unspecified), at: 0)
            }
            if let last = clipped.last, newEnd.timeIntervalSince(last.endDate) > 60 {
                clipped.append(SleepStageSegment(startDate: last.endDate, endDate: newEnd, stage: night.hasStageBreakdown ? .core : .unspecified))
            }
            if clipped.isEmpty {
                clipped = [SleepStageSegment(startDate: newStart, endDate: newEnd, stage: .unspecified)]
            }

            var core: TimeInterval = 0, deep: TimeInterval = 0, rem: TimeInterval = 0, unspec: TimeInterval = 0, awake: TimeInterval = 0
            for seg in clipped {
                let d = seg.durationSeconds
                switch seg.stage {
                case .deep: deep += d
                case .rem: rem += d
                case .core: core += d
                case .unspecified: unspec += d
                case .awake: awake += d
                case .inBed: break
                }
            }
            let totalAsleep = max(60, deep + rem + core + unspec)
            let sigAwake = countSignificantAwakenings(in: clipped)

            return SleepNightSummary(
                nightKey: night.nightKey,
                nightDate: night.nightDate,
                sleepStart: newStart,
                sleepEnd: newEnd,
                totalAsleepSeconds: totalAsleep,
                coreSeconds: core,
                deepSeconds: deep,
                remSeconds: rem,
                unspecifiedSeconds: unspec,
                awakeSeconds: awake,
                segments: clipped,
                inBedSeconds: nil,
                sleepOnsetLatencyMinutes: nil,
                significantAwakenings: sigAwake,
                naps: filteredNaps,
                isInferred: night.isInferred,
                excludedFromBaseline: cal.excludedFromBaseline,
                hasManualTrim: true,
                originalSleepStart: origStart,
                originalSleepEnd: origEnd
            )
        }
    }

    private static func extractNocturnalSpO2(
        for night: SleepNightSummary,
        points: [SleepScalarPoint]
    ) -> (median: Double?, min: Double?, lowCount: Int) {
        let vals = points
            .filter { $0.date >= night.sleepStart.addingTimeInterval(-1800) && $0.date <= night.sleepEnd.addingTimeInterval(1800) && $0.value >= 70 && $0.value <= 100 }
            .map(\.value)
        guard !vals.isEmpty else { return (nil, nil, 0) }
        return (robustMedian(vals), vals.min(), vals.filter { $0 < 95.0 }.count)
    }

    private static func circularMedianMinutesFromMidnight(for dates: [Date], calendar: Calendar) -> Double? {
        guard !dates.isEmpty else { return nil }
        var sumSin = 0.0
        var sumCos = 0.0
        for d in dates {
            let c = calendar.dateComponents([.hour, .minute], from: d)
            let mins = Double((c.hour ?? 7) * 60 + (c.minute ?? 0))
            let angle = (mins / 1440.0) * 2.0 * .pi
            sumSin += sin(angle)
            sumCos += cos(angle)
        }
        var meanAngle = atan2(sumSin, sumCos)
        if meanAngle < 0 { meanAngle += 2.0 * .pi }
        return (meanAngle / (2.0 * .pi)) * 1440.0
    }

    private static func computeBedtimeRecommendation(
        typicalWakeMinutes: Double?,
        latestBankHours: Double,
        baseGoalHours: Double,
        dailyBurnMedian: Double?,
        physiology: SleepPhysiologyContext,
        evaluatedAt: Date,
        calendar: Calendar
    ) -> SleepBedtimeRecommendation? {
        let wakeMin = typicalWakeMinutes ?? (7.5 * 60.0)
        // Determine next morning wake date relative to evaluatedAt
        let todayStart = calendar.startOfDay(for: evaluatedAt)
        let nowMin = Double(calendar.component(.hour, from: evaluatedAt) * 60 + calendar.component(.minute, from: evaluatedAt))
        let targetWakeDay = (nowMin < wakeMin - 180)
            ? todayStart
            : (calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart)
        let expectedWake = targetWakeDay.addingTimeInterval(wakeMin * 60.0)

        // Check today's active energy burn for transparent athletic extra credit
        let todayBurn = physiology.dailyActiveKilocalories
            .first(where: { calendar.isDate($0.date, inSameDayAs: evaluatedAt) })?.value
            ?? physiology.workouts
                .filter { calendar.isDate($0.startDate, inSameDayAs: evaluatedAt) }
                .reduce(0.0) { $0 + max(0, $1.activeKilocalories) }
        let extraBurn = max(0.0, todayBurn - (dailyBurnMedian ?? 350.0))
        let athleticExtra = (min(0.75, (extraBurn / 300.0) * 0.15) * 20.0).rounded() / 20.0

        // Gentle debt repayment: spread debt across ~3 nights, capped at +45 min tonight so bedtime stays realistic
        let repayMin: Int = {
            guard latestBankHours < -0.25 else { return 0 }
            let raw = (abs(latestBankHours) / 3.0) * 60.0
            let snapped = Int((raw / 5.0).rounded()) * 5
            return min(45, max(10, snapped))
        }()

        let recHours = min(10.0, baseGoalHours + athleticExtra + Double(repayMin) / 60.0)
        // Add ~15m typical wind-down / sleep onset buffer to recommended sleep hours
        let idealBedtime = expectedWake.addingTimeInterval(-(recHours * 3600.0 + 15.0 * 60.0))
        let windowStart = idealBedtime.addingTimeInterval(-15.0 * 60.0)
        let windowEnd = idealBedtime.addingTimeInterval(15.0 * 60.0)

        return SleepBedtimeRecommendation(
            windowStart: windowStart,
            windowEnd: windowEnd,
            idealBedtime: idealBedtime,
            expectedWakeTime: expectedWake,
            baseGoalHours: baseGoalHours,
            athleticExtraHours: athleticExtra,
            debtRepaymentMinutes: repayMin,
            recommendedSleepHours: recHours
        )
    }

    // MARK: - Layer 1 & 2: Source Arbitration, Episode Clustering & Main/Nap Separation

    private struct ArbitratedSlice {
        let start: Date
        let end: Date
        let stage: SleepStageKind
        let tier: SleepSourceTier
        let timeZoneID: String?
    }

    private struct ClusteredEpisode {
        let start: Date
        let end: Date
        let wakeDayKey: String
        let wakeDayDate: Date
        let slices: [ArbitratedSlice]
        let inBedStart: Date?
        let inBedEnd: Date?
        let asleepSeconds: TimeInterval
        let hasStages: Bool
    }

    static func buildNightTimeline(
        samples: [SleepSampleInput],
        physiology: SleepPhysiologyContext = .empty,
        calendar: Calendar = .current
    ) -> [SleepNightSummary] {
        let valid = samples.filter { $0.endDate > $0.startDate }
        guard !valid.isEmpty else { return [] }

        // Determine source tier per source key so staged Watch sources always outrank third-party/unspecified sources
        var sourceHasStages: [String: Bool] = [:]
        for s in valid where s.stage == .deep || s.stage == .rem || s.stage == .core {
            sourceHasStages[s.arbitrationSourceKey] = true
        }

        func tier(for s: SleepSampleInput) -> SleepSourceTier {
            if s.isUserEntered || s.stage == .inBed {
                return .manualOrInBedOnly
            }
            let staged = sourceHasStages[s.arbitrationSourceKey] == true
            if s.isAppleWatch && staged {
                return .appleWatchNative
            }
            if staged {
                return .wearableStaged
            }
            if s.isAppleWatch {
                return .wearableStaged
            }
            return .automaticUnspecified
        }

        // Separate inBed intervals for TIB / SOL calculation
        let inBedRaw = valid.filter { $0.stage == .inBed }.map { ($0.startDate, $0.endDate) }
        let mergedInBed = SleepAggregator.mergeIntervals(inBedRaw)

        // Session-level source dominance: suppress lower-tier samples that overlap (+/- 45m) a higher-tier source's asleep session
        // so third-party apps (e.g. AutoSleep / Pillow) never leak overhanging tails onto an Apple Watch sleep episode.
        let rawStageSamples = valid.filter { $0.stage != .inBed }
        guard !rawStageSamples.isEmpty else { return [] }
        let rawTiers = rawStageSamples.map(tier)

        var higherTierEnvelopes: [SleepSourceTier: [(Date, Date)]] = [:]
        for candidateTier in [SleepSourceTier.appleWatchNative, .wearableStaged, .automaticUnspecified] {
            let expanded = rawStageSamples.enumerated().compactMap { idx, s -> (Date, Date)? in
                guard rawTiers[idx] == candidateTier && s.stage.isAsleep else { return nil }
                return (s.startDate.addingTimeInterval(-45 * 60), s.endDate.addingTimeInterval(45 * 60))
            }
            if !expanded.isEmpty {
                higherTierEnvelopes[candidateTier] = SleepAggregator.mergeIntervals(expanded)
            }
        }

        let stageSamples: [SleepSampleInput] = rawStageSamples.enumerated().compactMap { idx, s in
            let myTier = rawTiers[idx]
            for (otherTier, windows) in higherTierEnvelopes where otherTier > myTier {
                if windows.contains(where: { s.endDate > $0.0 && s.startDate < $0.1 }) {
                    return nil
                }
            }
            return s
        }
        guard !stageSamples.isEmpty else { return [] }

        let allBounds = Array(Set(stageSamples.flatMap { [$0.startDate, $0.endDate] })).sorted()
        guard allBounds.count >= 2 else { return [] }

        // Sort active intervals via event sweep for O(N log N) performance over 45-day windows
        struct SweepEvent {
            let time: Date
            let isStart: Bool
            let index: Int
        }
        var events: [SweepEvent] = []
        events.reserveCapacity(stageSamples.count * 2)
        for (idx, s) in stageSamples.enumerated() {
            events.append(SweepEvent(time: s.startDate, isStart: true, index: idx))
            events.append(SweepEvent(time: s.endDate, isStart: false, index: idx))
        }
        events.sort {
            if $0.time != $1.time { return $0.time < $1.time }
            return !$0.isStart && $1.isStart
        }

        let sampleTiers = stageSamples.map(tier)
        var activeIndices = Set<Int>()
        var eventCursor = 0
        var slices: [ArbitratedSlice] = []

        for i in 0..<(allBounds.count - 1) {
            let t0 = allBounds[i]
            let t1 = allBounds[i + 1]
            while eventCursor < events.count && events[eventCursor].time <= t0 {
                let ev = events[eventCursor]
                if ev.isStart {
                    if stageSamples[ev.index].endDate > t0 {
                        activeIndices.insert(ev.index)
                    }
                } else {
                    activeIndices.remove(ev.index)
                }
                eventCursor += 1
            }
            guard t1 > t0, !activeIndices.isEmpty else { continue }

            // Source Tier wins FIRST; within the highest active tier, stage priority resolves intra-source overlap.
            var winnerIdx: Int?
            var winnerTier: SleepSourceTier = .manualOrInBedOnly
            var winnerStagePriority: Int = Int.min

            for idx in activeIndices {
                let s = stageSamples[idx]
                guard s.startDate <= t0 && s.endDate >= t1 else { continue }
                let st = sampleTiers[idx]
                let sp = s.stage.priority
                if winnerIdx == nil || st > winnerTier || (st == winnerTier && sp > winnerStagePriority) {
                    winnerIdx = idx
                    winnerTier = st
                    winnerStagePriority = sp
                }
            }

            guard let chosenIdx = winnerIdx else { continue }
            let chosen = stageSamples[chosenIdx]
            if let last = slices.last,
               last.stage == chosen.stage,
               last.tier == winnerTier,
               abs(t0.timeIntervalSince(last.end)) < 1.0 {
                slices[slices.count - 1] = ArbitratedSlice(
                    start: last.start,
                    end: t1,
                    stage: last.stage,
                    tier: last.tier,
                    timeZoneID: last.timeZoneID ?? chosen.timeZoneIdentifier
                )
            } else {
                slices.append(ArbitratedSlice(
                    start: t0,
                    end: t1,
                    stage: chosen.stage,
                    tier: winnerTier,
                    timeZoneID: chosen.timeZoneIdentifier
                ))
            }
        }

        // Cluster slices into continuous Sleep Episodes BEFORE assigning wake-up calendar day
        let asleepIndices = slices.indices.filter { slices[$0].stage.isAsleep }
        guard !asleepIndices.isEmpty else { return [] }

        var groups: [(firstAsleepIdx: Int, lastAsleepIdx: Int)] = []
        var curFirst = asleepIndices[0]
        var curLast = asleepIndices[0]

        for idx in asleepIndices.dropFirst() {
            let prevEnd = slices[curLast].end
            let nextStart = slices[idx].start
            if nextStart.timeIntervalSince(prevEnd) <= Constants.episodeMergeGapSeconds {
                curLast = idx
            } else {
                groups.append((curFirst, curLast))
                curFirst = idx
                curLast = idx
            }
        }
        groups.append((curFirst, curLast))

        var episodesByDay: [String: (dayDate: Date, episodes: [ClusteredEpisode])] = [:]

        for group in groups {
            let sleepStart = slices[group.firstAsleepIdx].start
            let sleepEnd = slices[group.lastAsleepIdx].end
            guard sleepEnd > sleepStart else { continue }

            // Collect slices strictly clamped to [sleepStart, sleepEnd]
            var epSlices: [ArbitratedSlice] = []
            for idx in group.firstAsleepIdx...group.lastAsleepIdx {
                let raw = slices[idx]
                let cs = max(sleepStart, raw.start)
                let ce = min(sleepEnd, raw.end)
                guard ce > cs else { continue }
                epSlices.append(ArbitratedSlice(
                    start: cs,
                    end: ce,
                    stage: raw.stage,
                    tier: raw.tier,
                    timeZoneID: raw.timeZoneID
                ))
            }

            let asleepSec = epSlices.filter { $0.stage.isAsleep }.reduce(0.0) { $0 + $1.end.timeIntervalSince($1.start) }
            guard asleepSec >= Constants.napMinimumSeconds else { continue }

            let hasStages = epSlices.contains { $0.stage == .deep || $0.stage == .rem || $0.stage == .core }

            // Match overlapping trustworthy inBed bracket (if available)
            let overlappingBeds = mergedInBed.filter { $0.1 > sleepStart.addingTimeInterval(-1800) && $0.0 < sleepEnd.addingTimeInterval(1800) }
            let bedStart = overlappingBeds.map(\.0).min()
            let bedEnd = overlappingBeds.map(\.1).max()

            // Assign episode to its Wake-Up Local Calendar Day (using sample's local timezone if recorded)
            var epCal = calendar
            if let tzID = epSlices.last?.timeZoneID, let tz = TimeZone(identifier: tzID) {
                epCal.timeZone = tz
            }
            // If wake-up is in late evening (>= cutoffHour, e.g. >= 21:00 evening nap before midnight), keep on wake-up natural day;
            // only if an overnight-style sleep ends right after cutoffHour? Wake-up timestamp's natural day handles both standard
            // morning wake-ups (07:30 on Day D -> Day D) and shift-worker afternoon wake-ups (15:00 on Day D -> Day D)!
            let wakeDayDate = calendar.startOfDay(for: resolveWakeDayAnchor(wakeDate: sleepEnd, asleepSeconds: asleepSec, episodeCalendar: epCal, outputCalendar: calendar, cutoffHour: physiology.nightCutoffHour))
            let wakeKey = RunningCheckInRepository.localDayKey(for: wakeDayDate, calendar: calendar)

            let ep = ClusteredEpisode(
                start: sleepStart,
                end: sleepEnd,
                wakeDayKey: wakeKey,
                wakeDayDate: wakeDayDate,
                slices: epSlices,
                inBedStart: bedStart,
                inBedEnd: bedEnd,
                asleepSeconds: asleepSec,
                hasStages: hasStages
            )
            if episodesByDay[wakeKey] == nil {
                episodesByDay[wakeKey] = (wakeDayDate, [])
            }
            episodesByDay[wakeKey]?.episodes.append(ep)
        }

        // Select Main Sleep vs Naps per day (first merge split overnight halves, e.g. Watch fell off mid-night or back-to-sleep)
        var summaries: [SleepNightSummary] = []
        summaries.reserveCapacity(episodesByDay.count)

        for (key, bucket) in episodesByDay {
            let consolidated = mergeSplitOvernightEpisodes(bucket.episodes, calendar: calendar)
            let candidates = consolidated.sorted { $0.asleepSeconds > $1.asleepSeconds }
            guard let longest = candidates.first else { continue }

            // Prefer longest episode >= 3h; if none >= 3h, accept longest >= 45m if it's nocturnal/morning
            guard longest.asleepSeconds >= Constants.fallbackNightMinimumSeconds else { continue }
            let main = longest

            let naps: [SleepNapSummary] = consolidated
                .filter { $0.start != main.start || $0.end != main.end }
                .filter { $0.asleepSeconds >= Constants.napMinimumSeconds && $0.asleepSeconds <= Constants.napMaximumSeconds }
                .sorted { $0.start < $1.start }
                .map { SleepNapSummary(startDate: $0.start, endDate: $0.end, asleepSeconds: $0.asleepSeconds) }

            var core: TimeInterval = 0
            var deep: TimeInterval = 0
            var rem: TimeInterval = 0
            var unspecified: TimeInterval = 0
            var awake: TimeInterval = 0
            var segments: [SleepStageSegment] = []

            for slice in main.slices {
                let dur = slice.end.timeIntervalSince(slice.start)
                guard dur > 0 else { continue }
                switch slice.stage {
                case .deep: deep += dur
                case .rem: rem += dur
                case .core: core += dur
                case .unspecified: unspecified += dur
                case .awake: awake += dur
                case .inBed: break
                }

                if let last = segments.last,
                   last.stage == slice.stage,
                   abs(slice.start.timeIntervalSince(last.endDate)) < 1.0 {
                    segments[segments.count - 1] = SleepStageSegment(
                        startDate: last.startDate,
                        endDate: slice.end,
                        stage: slice.stage
                    )
                } else {
                    segments.append(SleepStageSegment(
                        startDate: slice.start,
                        endDate: slice.end,
                        stage: slice.stage
                    ))
                }
            }

            let totalAsleep = deep + rem + core + unspecified
            guard totalAsleep > 0 else { continue }

            // Validate trustworthy inBed (guard against runaway iPhone Bedtime timers > 3h before sleep)
            var validInBedSeconds: TimeInterval? = nil
            var validSOLMinutes: Double? = nil
            if let b0 = main.inBedStart, let b1 = main.inBedEnd {
                let clampedB0 = min(main.start, b0)
                let clampedB1 = max(main.end, b1)
                let solSec = main.start.timeIntervalSince(clampedB0)
                let tibSec = clampedB1.timeIntervalSince(clampedB0)
                if solSec >= 0 && solSec <= 3.0 * 3600 && tibSec >= totalAsleep && tibSec <= totalAsleep + 4.5 * 3600 {
                    validInBedSeconds = tibSec
                    validSOLMinutes = solSec / 60.0
                }
            }

            let sigAwakenings = countSignificantAwakenings(in: segments)

            summaries.append(SleepNightSummary(
                nightKey: key,
                nightDate: bucket.dayDate,
                sleepStart: main.start,
                sleepEnd: main.end,
                totalAsleepSeconds: totalAsleep,
                coreSeconds: core,
                deepSeconds: deep,
                remSeconds: rem,
                unspecifiedSeconds: unspecified,
                awakeSeconds: awake,
                segments: segments,
                inBedSeconds: validInBedSeconds,
                sleepOnsetLatencyMinutes: validSOLMinutes,
                significantAwakenings: sigAwakenings,
                naps: naps
            ))
        }

        return summaries.sorted { $0.nightKey < $1.nightKey }
    }

    /// Rejoins split overnight sleep halves on the same wake-up day (e.g. Watch fell off mid-night
    /// and was put back on >90m later, or morning back-to-sleep), while keeping genuine afternoon naps separate.
    private static func mergeSplitOvernightEpisodes(
        _ episodes: [ClusteredEpisode],
        calendar: Calendar
    ) -> [ClusteredEpisode] {
        let sorted = episodes.sorted { $0.start < $1.start }
        guard sorted.count >= 2 else { return sorted }

        func localHour(of date: Date, tzID: String?) -> Int {
            var cal = calendar
            if let tzID, let tz = TimeZone(identifier: tzID) {
                cal.timeZone = tz
            }
            return cal.component(.hour, from: date)
        }

        var merged: [ClusteredEpisode] = [sorted[0]]
        for next in sorted.dropFirst() {
            let cur = merged[merged.count - 1]
            let gap = next.start.timeIntervalSince(cur.end)
            let curStartHour = localHour(of: cur.start, tzID: cur.slices.first?.timeZoneID)
            let nextStartHour = localHour(of: next.start, tzID: next.slices.first?.timeZoneID)

            let isNocturnalResume = gap <= 3.5 * 3600 && (
                nextStartHour < 11
                || ((curStartHour >= 20 || curStartHour < 6) && nextStartHour < 12)
            )
            let isMajorSplitNight = gap <= 5.0 * 3600
                && cur.asleepSeconds >= 2.0 * 3600
                && next.asleepSeconds >= 2.0 * 3600

            if isNocturnalResume || isMajorSplitNight {
                let bedStart: Date? = [cur.inBedStart, next.inBedStart].compactMap { $0 }.min()
                let bedEnd: Date? = [cur.inBedEnd, next.inBedEnd].compactMap { $0 }.max()
                merged[merged.count - 1] = ClusteredEpisode(
                    start: min(cur.start, next.start),
                    end: max(cur.end, next.end),
                    wakeDayKey: next.wakeDayKey,
                    wakeDayDate: next.wakeDayDate,
                    slices: (cur.slices + next.slices).sorted { $0.start < $1.start },
                    inBedStart: bedStart,
                    inBedEnd: bedEnd,
                    asleepSeconds: cur.asleepSeconds + next.asleepSeconds,
                    hasStages: cur.hasStages || next.hasStages
                )
            } else {
                merged.append(next)
            }
        }
        return merged
    }

    private static func resolveWakeDayAnchor(
        wakeDate: Date,
        asleepSeconds: TimeInterval,
        episodeCalendar: Calendar,
        outputCalendar: Calendar,
        cutoffHour: Int
    ) -> Date {
        let comps = episodeCalendar.dateComponents([.year, .month, .day, .hour], from: wakeDate)
        var targetComps = DateComponents()
        targetComps.year = comps.year
        targetComps.month = comps.month
        targetComps.day = comps.day
        let localAnchor = outputCalendar.date(from: targetComps) ?? outputCalendar.startOfDay(for: wakeDate)
        // If a long main sleep (>= 3h) somehow woke up after 20:00 (night-shift evening wake), keep its natural wake day.
        // If a short pre-midnight sleep fragment (< 3h) ended after cutoffHour (e.g. 22:30-23:30), map to next morning's day.
        if asleepSeconds < Constants.mainSleepMinimumSeconds, let h = comps.hour, h >= max(18, cutoffHour) {
            return outputCalendar.date(byAdding: .day, value: 1, to: localAnchor) ?? localAnchor
        }
        return localAnchor
    }

    /// Merges awake segments separated by micro-sleep (< 60s) before counting bouts >= 5 minutes.
    private static func countSignificantAwakenings(in segments: [SleepStageSegment]) -> Int {
        var awakeRuns: [(start: Date, end: Date)] = []
        for seg in segments where seg.stage == .awake {
            if let last = awakeRuns.last, seg.startDate.timeIntervalSince(last.end) <= Constants.microAwakeBridgeSeconds {
                awakeRuns[awakeRuns.count - 1] = (last.start, seg.endDate)
            } else {
                awakeRuns.append((seg.startDate, seg.endDate))
            }
        }
        return awakeRuns.filter { $0.end.timeIntervalSince($0.start) >= Constants.significantAwakeSeconds }.count
    }

    // MARK: - Layer 3: Nocturnal Heart Rate, Hampel Filter, Dip & Smoothed Nadir

    private struct NocturnalHRSummary {
        let daytimeSedentaryBPM: Double?
        let sleepingMedianBPM: Double?
        let lowestSmoothedBPM: Double?
        let dipRatio: Double?
        let nadirRatio: Double?
        let timelinePoints: [SleepNightHRPoint]
    }

    private static func analyzeNocturnalHeartRate(
        for night: SleepNightSummary,
        allHeartRates: [SleepHeartRatePoint],
        workouts: [SleepWorkoutLoadInput],
        calendar: Calendar
    ) -> NocturnalHRSummary {
        guard !allHeartRates.isEmpty else {
            return NocturnalHRSummary(daytimeSedentaryBPM: nil, sleepingMedianBPM: nil, lowestSmoothedBPM: nil, dipRatio: nil, nadirRatio: nil, timelinePoints: [])
        }

        // 1. Sleep HR points strictly inside asleep stages
        let sleepWindowPoints = allHeartRates
            .filter { $0.timestamp >= night.sleepStart && $0.timestamp <= night.sleepEnd && $0.bpm >= 30 && $0.bpm <= 180 }
            .sorted { $0.timestamp < $1.timestamp }

        let asleepOnlyPoints = sleepWindowPoints.filter { pt in
            night.segments.contains { seg in
                seg.stage.isAsleep && pt.timestamp >= seg.startDate && pt.timestamp <= seg.endDate
            }
        }

        let cleanedSleep = hampelFilter(points: asleepOnlyPoints)
        let sleepingMedian = robustMedian(cleanedSleep.map(\.bpm))

        // 2. Smoothed HR Nadir (30-min rolling median across sleep span)
        var lowestSmoothed: Double? = nil
        var nadirRatio: Double? = nil
        let totalSpan = night.sleepEnd.timeIntervalSince(night.sleepStart)

        if cleanedSleep.count >= 8 && totalSpan >= 2.5 * 3600 {
            let coverageSpan = (cleanedSleep.last?.timestamp.timeIntervalSince(cleanedSleep.first?.timestamp ?? night.sleepStart) ?? 0) / totalSpan
            if coverageSpan >= 0.45 {
                var bestVal = Double.greatestFiniteMagnitude
                var bestTime = cleanedSleep[0].timestamp

                for pt in cleanedSleep {
                    let wStart = pt.timestamp.addingTimeInterval(-15 * 60)
                    let wEnd = pt.timestamp.addingTimeInterval(15 * 60)
                    let windowVals = cleanedSleep.filter { $0.timestamp >= wStart && $0.timestamp <= wEnd }.map(\.bpm)
                    guard let med = robustMedian(windowVals) else { continue }
                    if med < bestVal {
                        bestVal = med
                        bestTime = pt.timestamp
                    }
                }

                if bestVal.isFinite {
                    lowestSmoothed = bestVal
                    let ratio = bestTime.timeIntervalSince(night.sleepStart) / totalSpan
                    nadirRatio = min(1.0, max(0.0, ratio))
                }
            }
        } else if let minRaw = cleanedSleep.map(\.bpm).min() {
            lowestSmoothed = minRaw
        }

        // 3. Daytime Sedentary HR (prior 24h outside sleep & workouts + 30m recovery, fallback 14d sedentary median)
        let dayWindowStart = night.sleepStart.addingTimeInterval(-18 * 3600)
        let dayWindowEnd = night.sleepStart.addingTimeInterval(-30 * 60)

        func isOutsideWorkouts(_ date: Date) -> Bool {
            !workouts.contains { date >= $0.startDate.addingTimeInterval(-300) && date <= $0.endDate.addingTimeInterval(1800) }
        }

        let sameDaySedentary = allHeartRates.filter {
            $0.timestamp >= dayWindowStart && $0.timestamp <= dayWindowEnd
                && !$0.isActive && $0.bpm >= 38 && $0.bpm <= 130
                && isOutsideWorkouts($0.timestamp)
        }
        let preferredSameDay = sameDaySedentary.filter(\.isSedentary)
        var daytimeBPM = robustMedian((preferredSameDay.count >= 5 ? preferredSameDay : sameDaySedentary).map(\.bpm))

        if daytimeBPM == nil {
            let fallbackStart = night.sleepStart.addingTimeInterval(-14 * 86_400)
            let fallbackPool = allHeartRates.filter {
                $0.timestamp >= fallbackStart && $0.timestamp <= dayWindowEnd
                    && $0.isSedentary && !$0.isActive && $0.bpm >= 38 && $0.bpm <= 125
                    && isOutsideWorkouts($0.timestamp)
            }
            daytimeBPM = robustMedian(fallbackPool.map(\.bpm))
        }

        let dip: Double? = {
            guard let dayHR = daytimeBPM, let sleepHR = sleepingMedian, dayHR > 0 else { return nil }
            return (dayHR - sleepHR) / dayHR
        }()

        // 4. Downsample cleaned nocturnal HR (~6m bucketed median, max ~48 points) for Hypnogram HR Overlay
        let fullWindowCleaned = hampelFilter(points: sleepWindowPoints)
        let timelinePoints = downsampleHeartRateTimeline(
            points: fullWindowCleaned.isEmpty ? cleanedSleep : fullWindowCleaned,
            bucketSeconds: 360
        )

        return NocturnalHRSummary(
            daytimeSedentaryBPM: daytimeBPM,
            sleepingMedianBPM: sleepingMedian,
            lowestSmoothedBPM: lowestSmoothed,
            dipRatio: dip,
            nadirRatio: nadirRatio,
            timelinePoints: timelinePoints
        )
    }

    private static func downsampleHeartRateTimeline(
        points: [SleepHeartRatePoint],
        bucketSeconds: TimeInterval
    ) -> [SleepNightHRPoint] {
        guard !points.isEmpty else { return [] }
        let sorted = points.sorted { $0.timestamp < $1.timestamp }
        var buckets: [[SleepHeartRatePoint]] = []
        var cur: [SleepHeartRatePoint] = [sorted[0]]
        for pt in sorted.dropFirst() {
            if pt.timestamp.timeIntervalSince(cur[0].timestamp) <= bucketSeconds {
                cur.append(pt)
            } else {
                buckets.append(cur)
                cur = [pt]
            }
        }
        buckets.append(cur)

        return buckets.compactMap { group -> SleepNightHRPoint? in
            guard let med = robustMedian(group.map(\.bpm)),
                  let first = group.first, let last = group.last else { return nil }
            let mid = first.timestamp.addingTimeInterval(last.timestamp.timeIntervalSince(first.timestamp) * 0.5)
            return SleepNightHRPoint(timestamp: mid, bpm: (med * 10.0).rounded() / 10.0)
        }
    }

    /// 3-point Hampel filter removing isolated PPG loosening spikes (> 25 bpm jump & > 3 MAD).
    static func hampelFilter(points: [SleepHeartRatePoint]) -> [SleepHeartRatePoint] {
        guard points.count >= 3 else { return points }
        var kept: [SleepHeartRatePoint] = []
        kept.reserveCapacity(points.count)

        for i in points.indices {
            let lo = max(0, i - 1)
            let hi = min(points.count - 1, i + 1)
            let neighbors = points[lo...hi].map(\.bpm)
            guard let med = robustMedian(neighbors) else {
                kept.append(points[i])
                continue
            }
            let diff = abs(points[i].bpm - med)
            if diff > 25.0 {
                continue
            }
            kept.append(points[i])
        }
        return kept
    }

    // MARK: - Layer 4A: Module 1 — Sleep Quality Score (0–100)

    private static func computeSleepScore(
        night: SleepNightSummary,
        baseGoalHours: Double,
        athleticExtraHours: Double,
        tNeedHours: Double,
        daytimeHR: Double?,
        sleepingHR: Double?,
        lowestHR: Double?,
        rawDipRatio: Double?,
        effectiveDipRatio: Double?,
        hrNadirRatio: Double?,
        regularityMinutesSD: Double?
    ) -> SleepScoreBreakdown {
        let tstH = night.totalAsleepHours

        // 1. High-Discrimination Asymmetric Duration Score (S_dur, 38% weight)
        // Steeper decay (/1.45) ensures 6h21m vs 7.5h scores ~54–62 instead of an inflated ~91.
        let sDur: Double
        if tstH <= tNeedHours {
            let diff = (tNeedHours - tstH) / 1.45
            sDur = 100.0 * exp(-(diff * diff))
        } else if tstH <= tNeedHours + 1.15 {
            sDur = 100.0
        } else {
            sDur = max(62.0, 100.0 - 16.0 * (tstH - tNeedHours - 1.15))
        }

        // 2. Dual-Mode Efficiency & Fragmentation Score (S_eff, 18% weight)
        let sptSeconds = max(1.0, night.sleepEnd.timeIntervalSince(night.sleepStart))
        let trackedSpanSeconds = max(1.0, night.totalAsleepSeconds + night.awakeSeconds)
        let unrecordedSensorGap = max(0.0, sptSeconds - trackedSpanSeconds)
        let usesInBed = night.inBedSeconds != nil && unrecordedSensorGap <= 15 * 60
        let seDenominator: TimeInterval = usesInBed
            ? (night.inBedSeconds ?? sptSeconds)
            : (unrecordedSensorGap > 15 * 60 ? trackedSpanSeconds : sptSeconds)
        let se = min(1.0, max(0.0, night.totalAsleepSeconds / max(1.0, seDenominator)))
        let targetSE = usesInBed ? 0.90 : 0.96

        var sEff = min(100.0, max(0.0, 100.0 * (se / targetSE)))
        sEff -= 3.2 * Double(max(0, night.significantAwakenings - 1))
        if let sol = night.sleepOnsetLatencyMinutes, usesInBed {
            sEff -= 0.6 * max(0.0, sol - 20.0)
        } else {
            let wasoMin = night.awakeSeconds / 60.0
            sEff -= 0.45 * max(0.0, wasoMin - 20.0)
        }
        sEff = min(100.0, max(0.0, sEff))

        // 3. Apple-Watch-Calibrated Sleep Architecture Score (S_arch, 18% weight)
        var sArch: Double? = nil
        var deepRatio: Double? = nil
        var remRatio: Double? = nil
        if night.hasStageBreakdown && night.totalAsleepSeconds > 0 {
            let pD = night.deepSeconds / night.totalAsleepSeconds
            let pR = night.remSeconds / night.totalAsleepSeconds
            deepRatio = pD
            remRatio = pR

            let deepPart = 50.0 * min(1.0, pD / 0.15)
            var remPart = 50.0 * min(1.0, pR / 0.21)
            if pR > 0.36 {
                remPart -= min(15.0, (pR - 0.36) * 120.0)
            }
            // Scale architecture down on meaningfully short nights so a 5h night cannot claim 100/100 restoration
            let shortScale = min(1.0, max(0.55, tstH / max(5.2, tNeedHours * 0.85)))
            sArch = min(100.0, max(0.0, (deepPart + remPart) * shortScale))
        }

        // 4. Nocturnal HR Dip Score (S_dip, 12% weight)
        let sDip: Double? = effectiveDipRatio.map { dip in
            min(100.0, max(0.0, 100.0 * (dip / 0.13)))
        }

        // 5. Rhythm & HR Nadir Timing (9% Circular Regularity + 5% Smoothed Nadir)
        let sReg: Double? = regularityMinutesSD.map { sdMin in
            if sdMin <= 20.0 { return 100.0 }
            return max(30.0, 100.0 - 0.82 * (sdMin - 20.0))
        }

        let sNadir: Double? = hrNadirRatio.map { r in
            if r >= 0.35 && r <= 0.65 {
                return 100.0
            }
            let dist = min(abs(r - 0.35), abs(r - 0.65))
            return max(40.0, 100.0 - 150.0 * dist)
        }

        // Proportional Weight Redistribution when modalities are absent
        var weightedSum = 0.0
        var activeWeight = 0.0

        weightedSum += 0.38 * sDur
        activeWeight += 0.38

        weightedSum += 0.18 * sEff
        activeWeight += 0.18

        if let sArch {
            weightedSum += 0.18 * sArch
            activeWeight += 0.18
        }
        if let sDip {
            weightedSum += 0.12 * sDip
            activeWeight += 0.12
        }
        if let sReg {
            weightedSum += 0.09 * sReg
            activeWeight += 0.09
        }
        if let sNadir {
            weightedSum += 0.05 * sNadir
            activeWeight += 0.05
        }

        var normalized = activeWeight > 0 ? (weightedSum / activeWeight) : 0.0

        // Short-sleep ceiling gate: meaningfully missing personal sleep need caps the overall score realistically
        let deficitH = max(0.0, tNeedHours - tstH)
        if deficitH > 0.35 {
            let durationCeiling = max(46.0, 91.0 - 14.5 * (deficitH - 0.35))
            normalized = min(normalized, durationCeiling)
        }

        let roundedScore = min(100, max(0, Int(normalized.rounded())))

        let confidence: SleepConfidenceLevel
        if sArch != nil && sDip != nil {
            confidence = .high
        } else if sArch != nil || sDip != nil {
            confidence = .moderate
        } else {
            confidence = .basic
        }

        return SleepScoreBreakdown(
            totalScore: roundedScore,
            grade: SleepQualityGrade.from(score: roundedScore),
            confidence: confidence,
            durationScore: sDur,
            efficiencyScore: sEff,
            architectureScore: sArch,
            heartRateDipScore: sDip,
            regularityScore: sReg,
            nadirScore: sNadir,
            baseSleepGoalHours: baseGoalHours,
            athleticExtraHours: athleticExtraHours,
            sleepNeedHours: tNeedHours,
            sleepEfficiency: se,
            usesInBedEfficiency: usesInBed,
            sleepOnsetLatencyMinutes: night.sleepOnsetLatencyMinutes,
            wasoMinutes: night.awakeSeconds / 60.0,
            significantAwakenings: night.significantAwakenings,
            deepRatio: deepRatio,
            remRatio: remRatio,
            daytimeHeartRateBPM: daytimeHR,
            sleepingHeartRateBPM: sleepingHR,
            lowestHeartRateBPM: lowestHR,
            heartRateDipRatio: rawDipRatio,
            hrNadirRatio: hrNadirRatio
        )
    }

    // MARK: - Layer 4B: Circular Statistics Regularity (Cross-Midnight Safe)

    /// Computes circular standard deviation (in minutes) of sleep midpoints across recent nights.
    static func circularRegularityMinutesSD(for nights: [SleepNightSummary], calendar: Calendar) -> Double? {
        guard nights.count >= 3 else { return nil }
        var sumSin = 0.0
        var sumCos = 0.0

        for night in nights {
            let mid = night.sleepStart.addingTimeInterval(night.sleepEnd.timeIntervalSince(night.sleepStart) * 0.5)
            let comps = calendar.dateComponents([.hour, .minute, .second], from: mid)
            let secs = Double((comps.hour ?? 0) * 3600 + (comps.minute ?? 0) * 60 + (comps.second ?? 0))
            let angle = (secs / 86_400.0) * 2.0 * .pi
            sumSin += sin(angle)
            sumCos += cos(angle)
        }

        let n = Double(nights.count)
        let rBar = min(0.999999, max(0.0001, hypot(sumSin / n, sumCos / n)))
        let circularSD = sqrt(-2.0 * log(rBar))
        return (circularSD / (2.0 * .pi)) * 1440.0
    }

    // MARK: - Layer 4C: Module 2 — Nocturnal HRV, Empirical Bayes Shrinkage & Daily Readiness

    private static func extractNocturnalHRV(
        for night: SleepNightSummary,
        samples: [SleepHRVPoint]
    ) -> (lnRMSSD: Double?, rawRMSSD: Double?, lnSDNN: Double?, rawSDNN: Double?) {
        let carCutoff = night.sleepEnd.addingTimeInterval(-15 * 60)
        let inSleep = samples.filter {
            $0.endDate >= night.sleepStart && $0.endDate <= max(night.sleepStart.addingTimeInterval(600), carCutoff)
                && $0.milliseconds.isFinite && $0.milliseconds > 4.0 && $0.milliseconds < 300.0
        }
        guard !inSleep.isEmpty else { return (nil, nil, nil, nil) }

        func stageAt(_ date: Date) -> SleepStageKind? {
            night.segments.first { date >= $0.startDate && date <= $0.endDate }?.stage
        }

        func representativeValue(from pool: [SleepHRVPoint]) -> Double? {
            guard !pool.isEmpty else { return nil }
            let nonAwake = pool.filter { stageAt($0.endDate) != .awake }
            let coreOrDeep = nonAwake.filter {
                let st = stageAt($0.endDate)
                return st == .core || st == .deep
            }
            // Tier 1: Core/Deep preferred; fallback to non-awake if < 2 Core/Deep samples exist
            let chosen = coreOrDeep.count >= 2 ? coreOrDeep : (nonAwake.isEmpty ? pool : nonAwake)
            return robustMedian(chosen.map(\.milliseconds))
        }

        let rmssdVal = representativeValue(from: inSleep.filter(\.isRMSSD))
        let sdnnVal = representativeValue(from: inSleep.filter { !$0.isRMSSD })

        return (
            rmssdVal.map { log($0) },
            rmssdVal,
            sdnnVal.map { log($0) },
            sdnnVal
        )
    }

    private static func extractNightScalarMedian(
        for night: SleepNightSummary,
        points: [SleepScalarPoint]
    ) -> Double? {
        let vals = points
            .filter { $0.date >= night.sleepStart.addingTimeInterval(-1800) && $0.date <= night.sleepEnd.addingTimeInterval(1800) && $0.value.isFinite }
            .map(\.value)
        return robustMedian(vals)
    }

    private static func dailyBurn(
        on dayDate: Date,
        physiology: SleepPhysiologyContext,
        calendar: Calendar
    ) -> Double? {
        let prevDay = calendar.date(byAdding: .day, value: -1, to: dayDate) ?? dayDate
        if let match = physiology.dailyActiveKilocalories.first(where: { calendar.isDate($0.date, inSameDayAs: prevDay) }) {
            return match.value
        }
        let wSum = physiology.workouts
            .filter { calendar.isDate($0.startDate, inSameDayAs: prevDay) }
            .reduce(0.0) { $0 + max(0, $1.activeKilocalories) }
        return wSum > 0 ? wSum : nil
    }

    /// EWMA-based Acute:Chronic Workload Ratio with chronic floor to avoid cold-start division spikes.
    private static func computeEWMAACWR(
        upTo nightDate: Date,
        physiology: SleepPhysiologyContext,
        calendar: Calendar
    ) -> Double? {
        guard !physiology.dailyActiveKilocalories.isEmpty || !physiology.workouts.isEmpty else { return nil }
        var loads: [Double] = []
        loads.reserveCapacity(28)
        var nonZeroDays = 0

        for offset in stride(from: 28, through: 1, by: -1) {
            guard let d = calendar.date(byAdding: .day, value: -offset, to: nightDate) else { continue }
            let calMatch = physiology.dailyActiveKilocalories.first { calendar.isDate($0.date, inSameDayAs: d) }?.value
            let wMatch = physiology.workouts
                .filter { calendar.isDate($0.startDate, inSameDayAs: d) }
                .reduce(0.0) { $0 + max(0, $1.activeKilocalories) }
            let v = calMatch ?? wMatch
            if v > 10 { nonZeroDays += 1 }
            loads.append(v)
        }

        guard nonZeroDays >= 4 else { return nil }
        let alpha7 = 2.0 / 8.0
        let alpha28 = 2.0 / 29.0
        var acute = loads[0]
        var chronic = max(150.0, loads[0])

        for load in loads.dropFirst() {
            acute = alpha7 * load + (1.0 - alpha7) * acute
            chronic = alpha28 * load + (1.0 - alpha28) * chronic
        }
        let flooredChronic = max(120.0, chronic)
        return acute / flooredChronic
    }

    private static func isApproxLutealPhase(
        on date: Date,
        flowDates: [Date],
        calendar: Calendar
    ) -> Bool {
        guard !flowDates.isEmpty else { return false }
        let priorStarts = flowDates.filter { $0 <= date }.sorted()
        guard let lastFlow = priorStarts.last else { return false }
        let cycleDay = (calendar.dateComponents([.day], from: calendar.startOfDay(for: lastFlow), to: calendar.startOfDay(for: date)).day ?? 0) + 1
        return cycleDay >= 16 && cycleDay <= 29
    }

    /// Continuous Empirical Bayes Shrinkage (Day 1 -> Day 28 smooth taper, zero jump at Day 15) + Robust Median/MAD.
    private static func empiricalBayesBaseline(
        samples: [Double],
        popMean: Double,
        popSD: Double,
        minSDFloor: Double
    ) -> (mean: Double, sd: Double) {
        let recent = Array(samples.suffix(60))
        let n = Double(recent.count)
        guard n > 0, let userMed = robustMedian(recent) else {
            return (popMean, max(minSDFloor, popSD))
        }

        // Smooth prior strength k: k = 7 through Day 14, then tapers linearly 7 -> 0 from Day 14 to Day 28
        let k: Double
        if n <= 14 {
            k = 7.0
        } else if n < 28 {
            k = 7.0 * (1.0 - (n - 14.0) / 14.0)
        } else {
            k = 0.0
        }

        let priorWeight = k / max(1.0, n + k)
        let userWeight = n / max(1.0, n + k)
        let effMean = priorWeight * popMean + userWeight * userMed

        let userSD = robustSD(recent, center: userMed) ?? popSD
        let effVar = priorWeight * (popSD * popSD) + userWeight * (userSD * userSD)
        let effSD = max(minSDFloor, sqrt(max(0.0001, effVar)))
        return (effMean, effSD)
    }

    /// Continuous Soft-Threshold SWC Dead-Zone (eliminates the 7.65-point cliff jump at |z| = 0.5).
    static func softDeadZoneZ(_ z: Double, deadZone: Double = 0.25) -> Double {
        let mag = abs(z)
        guard mag > deadZone else { return 0.0 }
        return z >= 0 ? (mag - deadZone) : -(mag - deadZone)
    }

    private static func computeReadiness(
        sleepScore: Int,
        sleepBankHours: Double,
        hrNadirRatio: Double?,
        lnRMSSD: Double?,
        rawRMSSD: Double?,
        lnSDNN: Double?,
        rawSDNN: Double?,
        sleepingBPM: Double?,
        wristTempC: Double?,
        respRate: Double?,
        spo2Median: Double?,
        spo2Min: Double?,
        spo2LowCount: Int,
        acwr: Double?,
        isLutealPhase: Bool,
        history: [NightBioRecord]
    ) -> SleepReadinessResult {
        _computeReadinessTyped(
            sleepScore: sleepScore,
            sleepBankHours: sleepBankHours,
            hrNadirRatio: hrNadirRatio,
            lnRMSSD: lnRMSSD,
            rawRMSSD: rawRMSSD,
            lnSDNN: lnSDNN,
            rawSDNN: rawSDNN,
            sleepingBPM: sleepingBPM,
            wristTempC: wristTempC,
            respRate: respRate,
            spo2Median: spo2Median,
            spo2Min: spo2Min,
            spo2LowCount: spo2LowCount,
            acwr: acwr,
            isLutealPhase: isLutealPhase,
            rmssdHistory: history.compactMap(\.lnRMSSD),
            sdnnHistory: history.compactMap(\.lnSDNN),
            rhrHistory: history.compactMap(\.sleepBPM),
            tempHistory: history.compactMap(\.wristTempC),
            respHistory: history.compactMap(\.respRate),
            validNightCount: history.count
        )
    }

    private static func _computeReadinessTyped(
        sleepScore: Int,
        sleepBankHours: Double,
        hrNadirRatio: Double?,
        lnRMSSD: Double?,
        rawRMSSD: Double?,
        lnSDNN: Double?,
        rawSDNN: Double?,
        sleepingBPM: Double?,
        wristTempC: Double?,
        respRate: Double?,
        spo2Median: Double?,
        spo2Min: Double?,
        spo2LowCount: Int,
        acwr: Double?,
        isLutealPhase: Bool,
        rmssdHistory: [Double],
        sdnnHistory: [Double],
        rhrHistory: [Double],
        tempHistory: [Double],
        respHistory: [Double],
        validNightCount: Int
    ) -> SleepReadinessResult {
        let totalNights = validNightCount + 1
        let phase: SleepCalibrationPhase = totalNights <= 3 ? .calibrating : (totalNights <= 14 ? .converging : .personalized)

        // 1. Metric-Isolated HRV Subscore (28%) — neutral baseline anchored at 75 with tighter 0.25 SD dead-zone
        var zHRV: Double? = nil
        var sHRV: Double? = nil
        var displayedHRVMs: Double? = nil
        var displayedHRVLabel: String? = nil

        if let curLnRMSSD = lnRMSSD, (rmssdHistory.count >= 2 || lnSDNN == nil) {
            let base = empiricalBayesBaseline(samples: rmssdHistory, popMean: log(42.0), popSD: 0.32, minSDFloor: 0.08)
            let ewma7 = computeEWMA(values: Array((rmssdHistory + [curLnRMSSD]).suffix(7)), span: 7)
            let blended = 0.65 * curLnRMSSD + 0.35 * ewma7
            let z = (blended - base.mean) / base.sd
            zHRV = z
            sHRV = min(100.0, max(15.0, 75.0 + 16.0 * softDeadZoneZ(z, deadZone: 0.25)))
            displayedHRVMs = rawRMSSD
            displayedHRVLabel = "RMSSD"
        } else if let curLnSDNN = lnSDNN {
            let base = empiricalBayesBaseline(samples: sdnnHistory, popMean: log(48.0), popSD: 0.30, minSDFloor: 0.08)
            let ewma7 = computeEWMA(values: Array((sdnnHistory + [curLnSDNN]).suffix(7)), span: 7)
            let blended = 0.65 * curLnSDNN + 0.35 * ewma7
            let z = (blended - base.mean) / base.sd
            zHRV = z
            sHRV = min(100.0, max(15.0, 75.0 + 16.0 * softDeadZoneZ(z, deadZone: 0.25)))
            displayedHRVMs = rawSDNN
            displayedHRVLabel = "SDNN"
        }

        // 2. Sleeping / Resting HR Subscore (20%) — anchored at 75 with tighter 0.25 SD dead-zone
        var zRHR: Double? = nil
        var sRHR: Double? = nil
        if let bpm = sleepingBPM {
            let base = empiricalBayesBaseline(samples: rhrHistory, popMean: 58.0, popSD: 5.0, minSDFloor: 1.5)
            let z = (bpm - base.mean) / base.sd
            zRHR = z
            sRHR = min(100.0, max(15.0, 75.0 - 16.0 * softDeadZoneZ(z, deadZone: 0.25)))
        }

        // 3. Sleep & Sleep Bank Debt Subscore (27% — realistic fatigue impact when carrying deep debt)
        let debtPenalty = sleepBankHours < -0.8 ? min(32.0, abs(sleepBankHours + 0.8) * 5.0) : 0.0
        let surplusBonus = sleepBankHours > 0.5 ? min(5.0, (sleepBankHours - 0.5) * 2.0) : 0.0
        let sSleepDebt = min(100.0, max(12.0, Double(sleepScore) - debtPenalty + surplusBonus))

        // 4. Training Load Subscore (13% — optimal zone anchored at 84 instead of inflated 95)
        let sLoad: Double? = acwr.map { ratio in
            if ratio >= 0.8 && ratio <= 1.3 {
                return 84.0
            } else if ratio > 1.3 {
                return max(25.0, 84.0 - 75.0 * (ratio - 1.3))
            } else {
                return max(60.0, 84.0 - 26.0 * (0.8 - ratio))
            }
        }

        // 5. Overnight Vitals Stability Subscore (12%: Wrist Temp + Respiratory Rate + Blood Oxygen SpO2)
        var tempDeltaC: Double? = nil
        var adjTempDeltaC: Double? = nil
        var zTemp: Double? = nil
        var confounders: [SleepConfounderFlag] = []
        var abnormalCount = 0

        if let tempC = wristTempC, tempHistory.count >= 5, let medTemp = robustMedian(Array(tempHistory.suffix(60))) {
            let rawDelta = tempC - medTemp
            tempDeltaC = rawDelta
            if isLutealPhase && rawDelta > 0 {
                adjTempDeltaC = max(0.0, rawDelta - 0.35)
                confounders.append(.lutealAdjusted)
            } else {
                adjTempDeltaC = rawDelta
            }
            let sdTemp = max(0.15, robustSD(Array(tempHistory.suffix(60)), center: medTemp) ?? 0.20)
            zTemp = (adjTempDeltaC ?? rawDelta) / sdTemp
            if abs(adjTempDeltaC ?? rawDelta) > 0.45 || abs(zTemp ?? 0) > 1.8 {
                abnormalCount += 1
            }
        }

        var zResp: Double? = nil
        if let rr = respRate {
            let base = empiricalBayesBaseline(samples: respHistory, popMean: 14.5, popSD: 1.2, minSDFloor: 0.5)
            zResp = (rr - base.mean) / base.sd
            if (zResp ?? 0) > 1.6 || rr > 20.0 {
                abnormalCount += 1
            }
        }

        let spo2Abnormal = (spo2Median != nil && (spo2Median ?? 98) < 95.0) || spo2LowCount >= 2
        if spo2Abnormal {
            abnormalCount += 1
        }

        let sVital: Double? = {
            guard zTemp != nil || zResp != nil || spo2Median != nil else { return nil }
            var v = 92.0
            if let delta = adjTempDeltaC {
                v -= 28.0 * max(0.0, abs(delta) - 0.35)
            }
            if let zt = zTemp {
                v -= 14.0 * max(0.0, abs(zt) - 1.2)
            }
            if let zr = zResp {
                v -= 15.0 * max(0.0, zr - 1.3)
            }
            if let medO2 = spo2Median, medO2 < 95.5 {
                v -= 12.0 * (95.5 - medO2)
            }
            if spo2LowCount >= 2 {
                v -= min(18.0, Double(spo2LowCount - 1) * 5.0)
            }
            return min(100.0, max(10.0, v))
        }()

        // Proportional Weight Redistribution across available Readiness pillars
        var wSum = 0.27 * sSleepDebt
        var wActive = 0.27

        if let sHRV {
            wSum += 0.28 * sHRV
            wActive += 0.28
        }
        if let sRHR {
            wSum += 0.20 * sRHR
            wActive += 0.20
        }
        if let sLoad {
            wSum += 0.13 * sLoad
            wActive += 0.13
        }
        if let sVital {
            wSum += 0.12 * sVital
            wActive += 0.12
        }

        var rawReadiness = wActive > 0 ? (wSum / wActive) : Double(sleepScore)

        // Confounder & Immune Stress Hard Gate (with SpO2 & Watch-without-WristTemp fallback)
        if phase != .calibrating {
            let hasTempFeverGate = (adjTempDeltaC ?? 0) > 0.5 && (zRHR ?? 0) > 1.5 && (zResp ?? 0) > 1.2
            let fallbackFeverGate = adjTempDeltaC == nil && (zRHR ?? 0) > 2.2 && (zResp ?? 0) > 1.8 && (zHRV ?? 0) < -1.5
            let severeHypoxiaGate = (spo2Median ?? 98.0) < 92.5 && (zRHR ?? 0) > 1.2
            if hasTempFeverGate || fallbackFeverGate || severeHypoxiaGate {
                rawReadiness = min(rawReadiness, 38.0)
                confounders.append(.immuneStress)
            } else if let nadir = hrNadirRatio, nadir > 0.75, (zHRV ?? 0) < -0.9 {
                confounders.append(.lateMetabolicLoad)
            }
        }

        let finalScore = min(100, max(1, Int(rawReadiness.rounded())))
        let conf: SleepConfidenceLevel
        if sHRV != nil && sRHR != nil {
            conf = .high
        } else if sRHR != nil || sHRV != nil {
            conf = .moderate
        } else {
            conf = .basic
        }

        return SleepReadinessResult(
            score: finalScore,
            grade: SleepReadinessGrade.from(score: finalScore),
            calibrationPhase: phase,
            baselineNights: totalNights,
            confidence: conf,
            hrvSubscore: sHRV,
            rhrSubscore: sRHR,
            sleepDebtSubscore: sSleepDebt,
            loadSubscore: sLoad,
            vitalsSubscore: sVital,
            nocturnalHRVMilliseconds: displayedHRVMs,
            nocturnalHRVMetricLabel: displayedHRVLabel,
            restingOrSleepingBPM: sleepingBPM,
            wristTempDeltaCelsius: tempDeltaC,
            respiratoryRateBrpm: respRate,
            spo2MedianPercent: spo2Median,
            spo2MinPercent: spo2Min,
            spo2LowCount: spo2LowCount,
            abnormalVitalsCount: abnormalCount,
            acwr: acwr,
            confounders: confounders
        )
    }

    // MARK: - Robust Statistics Helpers

    static func robustMedian(_ values: [Double]) -> Double? {
        let finite = values.filter(\.isFinite).sorted()
        guard !finite.isEmpty else { return nil }
        let mid = finite.count / 2
        if finite.count % 2 == 1 {
            return finite[mid]
        }
        return (finite[mid - 1] + finite[mid]) * 0.5
    }

    static func robustSD(_ values: [Double], center: Double? = nil) -> Double? {
        let finite = values.filter(\.isFinite)
        guard finite.count >= 2, let med = center ?? robustMedian(finite) else { return nil }
        let absDevs = finite.map { abs($0 - med) }
        guard let mad = robustMedian(absDevs) else { return nil }
        let scaledMAD = 1.4826 * mad
        if scaledMAD > 1e-6 {
            return scaledMAD
        }
        // Fallback to sample SD when MAD collapses on quantized measurements
        let variance = finite.reduce(0.0) { $0 + ($1 - med) * ($1 - med) } / Double(finite.count - 1)
        return sqrt(max(0.0, variance))
    }

    private static func computeEWMA(values: [Double], span: Int) -> Double {
        guard let first = values.first else { return 0.0 }
        let alpha = 2.0 / Double(max(2, span + 1))
        var cur = first
        for v in values.dropFirst() {
            cur = alpha * v + (1.0 - alpha) * cur
        }
        return cur
    }
}
