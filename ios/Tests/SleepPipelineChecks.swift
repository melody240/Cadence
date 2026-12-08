import Foundation

/// Focused executable checks against the rewritten Sleep & Morning Readiness scoring pipeline.
@main
struct SleepPipelineChecks {
    static func main() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!

        func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            var c = DateComponents()
            c.year = year
            c.month = month
            c.day = day
            c.hour = hour
            c.minute = minute
            c.timeZone = calendar.timeZone
            return calendar.date(from: c)!
        }

        // 1. Soft SWC Dead-Zone Continuity (Zero cliff jump around |z| = 0.25)
        let zBefore = SleepRecoveryScorer.softDeadZoneZ(-0.24)
        let zEdge = SleepRecoveryScorer.softDeadZoneZ(-0.25)
        let zAfter = SleepRecoveryScorer.softDeadZoneZ(-0.26)
        precondition(zBefore == 0.0 && zEdge == 0.0)
        precondition(abs(zAfter - (-0.01)) < 1e-9)
        let scoreBefore = 75.0 + 18.0 * zBefore
        let scoreAfter = 75.0 + 18.0 * zAfter
        precondition(abs(scoreBefore - scoreAfter) < 0.25, "SWC dead-zone must be continuous without cliff jump")

        // 2. Multi-Source Arbitration + Awake Clamping + Main Sleep vs Nap Separation
        let s0 = makeDate(2026, 12, 1, 23, 30)
        let s1 = makeDate(2026, 12, 2, 1, 0)
        let s2 = makeDate(2026, 12, 2, 1, 15) // 15m Watch awake bout
        let s3 = makeDate(2026, 12, 2, 3, 0)
        let s4 = makeDate(2026, 12, 2, 5, 0)
        let s5 = makeDate(2026, 12, 2, 7, 0)

        // Pre-sleep & post-sleep awake overhang + Apple Watch native stages + noisy third-party whole-night unspecified/deep
        let multiSourceSamples: [SleepSampleInput] = [
            SleepSampleInput(startDate: makeDate(2026, 12, 1, 23, 10), endDate: s0.addingTimeInterval(300), stage: .awake,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
            SleepSampleInput(startDate: s0, endDate: s1, stage: .deep,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
            SleepSampleInput(startDate: s1, endDate: s2, stage: .awake,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
            SleepSampleInput(startDate: s2, endDate: s3, stage: .core,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
            SleepSampleInput(startDate: s3, endDate: s4, stage: .rem,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
            SleepSampleInput(startDate: s4, endDate: s5, stage: .core,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
            // Third-party app writes whole-night unspecified + fake deep over Watch awake — must lose to Watch tier!
            SleepSampleInput(startDate: makeDate(2026, 12, 1, 23, 0), endDate: makeDate(2026, 12, 2, 7, 20), stage: .unspecified,
                             sourceName: "ThirdPartySleep", sourceBundleIdentifier: "com.example.autosleep", isAppleWatch: false),
            SleepSampleInput(startDate: s1, endDate: s2, stage: .deep,
                             sourceName: "ThirdPartySleep", sourceBundleIdentifier: "com.example.autosleep", isAppleWatch: false),
            // Afternoon 40-min Nap on same day 2026-12-02 (13:10 - 13:50)
            SleepSampleInput(startDate: makeDate(2026, 12, 2, 13, 10), endDate: makeDate(2026, 12, 2, 13, 50), stage: .core,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
        ]

        let snap1 = SleepRecoveryScorer.evaluate(sleepSamples: multiSourceSamples, calendar: calendar)
        precondition(snap1.nights.count == 1)
        let night = snap1.nights[0]
        precondition(night.nightKey == "2026-12-02")
        // Nap must NOT stretch main sleepEnd to 13:50!
        precondition(night.sleepStart == s0 && night.sleepEnd == s5)
        precondition(night.naps.count == 1 && night.naps[0].asleepMinutes == 40)
        // Watch awake (15m = 900s) must survive third-party deep/unspecified override, and pre-sleep awake must be clamped!
        precondition(abs(night.awakeSeconds - 900) < 1.0)
        precondition(abs(night.deepSeconds - 5400) < 1.0)
        precondition(abs(night.remSeconds - 7200) < 1.0)
        precondition(abs(night.totalAsleepSeconds - (7.25 * 3600)) < 1.0)
        precondition(night.timelineStart == s0 && night.timelineEnd == s5)
        precondition(night.significantAwakenings == 1)

        // 3. Shift-Worker Daytime Main Sleep (08:30 -> 16:00 on 2026-12-03, crossing noon cleanly)
        let shiftSamples: [SleepSampleInput] = [
            SleepSampleInput(startDate: makeDate(2026, 12, 3, 8, 30), endDate: makeDate(2026, 12, 3, 10, 0), stage: .deep,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
            SleepSampleInput(startDate: makeDate(2026, 12, 3, 10, 0), endDate: makeDate(2026, 12, 3, 14, 0), stage: .core,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
            SleepSampleInput(startDate: makeDate(2026, 12, 3, 14, 0), endDate: makeDate(2026, 12, 3, 16, 0), stage: .rem,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
        ]
        let shiftSnap = SleepRecoveryScorer.evaluate(sleepSamples: shiftSamples, calendar: calendar)
        precondition(shiftSnap.nights.count == 1)
        precondition(shiftSnap.nights[0].nightKey == "2026-12-03")
        precondition(abs(shiftSnap.nights[0].totalAsleepHours - 7.5) < 0.01)

        // 3B. Watch Fell Off Mid-Night (>90m sensor-off gap, e.g. 00:48-04:05 + 05:55-09:05 = 6h23m) + Afternoon Nap
        let splitWatchOffSamples: [SleepSampleInput] = [
            // Half 1: 00:48 -> 04:05 (3h15m asleep + 2m awake)
            SleepSampleInput(startDate: makeDate(2026, 12, 5, 0, 48), endDate: makeDate(2026, 12, 5, 1, 51), stage: .deep,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
            SleepSampleInput(startDate: makeDate(2026, 12, 5, 1, 51), endDate: makeDate(2026, 12, 5, 1, 53), stage: .awake,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
            SleepSampleInput(startDate: makeDate(2026, 12, 5, 1, 53), endDate: makeDate(2026, 12, 5, 3, 15), stage: .core,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
            SleepSampleInput(startDate: makeDate(2026, 12, 5, 3, 15), endDate: makeDate(2026, 12, 5, 4, 5), stage: .rem,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
            // Watch fell off 04:05 -> 05:55 (1h50m unrecorded gap, zero samples)
            // Half 2: 05:55 -> 09:05 (3h08m asleep + 2m awake)
            SleepSampleInput(startDate: makeDate(2026, 12, 5, 5, 55), endDate: makeDate(2026, 12, 5, 7, 35), stage: .core,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
            SleepSampleInput(startDate: makeDate(2026, 12, 5, 7, 35), endDate: makeDate(2026, 12, 5, 7, 37), stage: .awake,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
            SleepSampleInput(startDate: makeDate(2026, 12, 5, 7, 37), endDate: makeDate(2026, 12, 5, 9, 5), stage: .rem,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
            // Genuine afternoon nap: 14:00 -> 14:40 (40m)
            SleepSampleInput(startDate: makeDate(2026, 12, 5, 14, 0), endDate: makeDate(2026, 12, 5, 14, 40), stage: .core,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
        ]
        let splitSnap = SleepRecoveryScorer.evaluate(sleepSamples: splitWatchOffSamples, calendar: calendar)
        precondition(splitSnap.nights.count == 1)
        let splitNight = splitSnap.nights[0]
        precondition(splitNight.nightKey == "2026-12-05")
        precondition(abs(splitNight.totalAsleepSeconds - (6 * 3600 + 23 * 60)) < 1.0, "Split overnight halves must merge to 6h23m")
        precondition(splitNight.sleepStart == makeDate(2026, 12, 5, 0, 48) && splitNight.sleepEnd == makeDate(2026, 12, 5, 9, 5))
        precondition(abs(splitNight.awakeSeconds - 240) < 1.0, "Watch-off gap must NOT be counted as awake")
        precondition(splitNight.naps.count == 1 && splitNight.naps[0].asleepMinutes == 40, "Afternoon nap must remain separate")
        precondition((splitNight.scoreBreakdown?.sleepEfficiency ?? 0) > 0.95, "Watch-off gap must not falsely crash sleep efficiency")

        // 4. Hampel PPG Spike Filter
        let tBase = makeDate(2026, 12, 2, 2, 0)
        let noisyHR: [SleepHeartRatePoint] = [
            SleepHeartRatePoint(timestamp: tBase, bpm: 52, isSedentary: true, isActive: false),
            SleepHeartRatePoint(timestamp: tBase.addingTimeInterval(300), bpm: 51, isSedentary: true, isActive: false),
            SleepHeartRatePoint(timestamp: tBase.addingTimeInterval(600), bpm: 96, isSedentary: true, isActive: false), // +45 bpm spike
            SleepHeartRatePoint(timestamp: tBase.addingTimeInterval(900), bpm: 52, isSedentary: true, isActive: false),
        ]
        let filteredHR = SleepRecoveryScorer.hampelFilter(points: noisyHR)
        precondition(filteredHR.count == 3 && !filteredHR.contains(where: { $0.bpm > 60 }))

        // 5. 20-Night Longitudinal Progression: Empirical Bayes Smoothness, Sleep Bank Gap Decay, & Illness Gate
        var allSleep: [SleepSampleInput] = []
        var allHR: [SleepHeartRatePoint] = []
        var allHRV: [SleepHRVPoint] = []
        var allTemp: [SleepScalarPoint] = []
        var allResp: [SleepScalarPoint] = []
        var allEnergy: [SleepScalarPoint] = []

        for dayOffset in 1...20 {
            // Skip day 10 completely to verify unworn gap decay (no -7.5h cliff!)
            if dayOffset == 10 { continue }

            let bed = makeDate(2026, 11, 10 + dayOffset, 23, 30)
            let wake = bed.addingTimeInterval(7.5 * 3600)
            allSleep.append(SleepSampleInput(startDate: bed, endDate: bed.addingTimeInterval(1.2 * 3600), stage: .deep,
                                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true))
            allSleep.append(SleepSampleInput(startDate: bed.addingTimeInterval(1.2 * 3600), endDate: bed.addingTimeInterval(5.7 * 3600), stage: .core,
                                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true))
            allSleep.append(SleepSampleInput(startDate: bed.addingTimeInterval(5.7 * 3600), endDate: wake, stage: .rem,
                                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true))

            // Daytime sedentary HR (~62 bpm)
            for h in 0..<8 {
                allHR.append(SleepHeartRatePoint(timestamp: bed.addingTimeInterval(Double(-10 + h) * 3600), bpm: 62, isSedentary: true, isActive: false))
            }

            let isFeverNight = (dayOffset == 19)
            let nightBPM = isFeverNight ? 66.0 : 52.0
            let nightSDNN = isFeverNight ? 22.0 : 50.0
            let nightTemp = isFeverNight ? 37.35 : 36.45 + Double(dayOffset % 3) * 0.05
            let nightResp = isFeverNight ? 18.2 : 14.5 + Double(dayOffset % 2) * 0.2

            for m in stride(from: 10, through: 430, by: 15) {
                let dipOffset = (m >= 160 && m <= 240 && !isFeverNight) ? -2.0 : 0.0
                allHR.append(SleepHeartRatePoint(timestamp: bed.addingTimeInterval(Double(m * 60)), bpm: nightBPM + dipOffset, isSedentary: true, isActive: false))
            }
            allHRV.append(SleepHRVPoint(startDate: bed.addingTimeInterval(3600), endDate: bed.addingTimeInterval(3660), milliseconds: nightSDNN, isRMSSD: false))
            allHRV.append(SleepHRVPoint(startDate: bed.addingTimeInterval(7200), endDate: bed.addingTimeInterval(7260), milliseconds: nightSDNN + 2, isRMSSD: false))
            allTemp.append(SleepScalarPoint(date: bed.addingTimeInterval(4 * 3600), value: nightTemp))
            allResp.append(SleepScalarPoint(date: bed.addingTimeInterval(4 * 3600), value: nightResp))
            allEnergy.append(SleepScalarPoint(date: calendar.startOfDay(for: bed), value: 420))
        }

        let context = SleepPhysiologyContext(
            heartRates: allHR,
            hrvSamples: allHRV,
            respiratoryRates: allResp,
            wristTemperatures: allTemp,
            dailyActiveKilocalories: allEnergy
        )
        let fullSnap = SleepRecoveryScorer.evaluate(
            sleepSamples: allSleep,
            physiology: context,
            maxNights: 20,
            evaluatedAt: makeDate(2026, 12, 1, 9, 0),
            calendar: calendar
        )
        precondition(fullSnap.nights.count == 19) // 20 days minus 1 skipped wear night

        let chronological = Array(fullSnap.nights.reversed())
        precondition(chronological[0].readiness?.calibrationPhase == .calibrating)
        precondition(chronological[5].readiness?.calibrationPhase == .converging)
        precondition(chronological[16].readiness?.calibrationPhase == .personalized)

        // Day 14 -> Day 15 smooth baseline check (adjacent healthy nights differ by <= 3 pts)
        let r13 = chronological[13].readiness!.score
        let r14 = chronological[14].readiness!.score
        precondition(abs(r13 - r14) <= 3, "Empirical Bayes taper must not jump at Day 15")

        // Skipped day 10 must NOT crater Sleep Bank
        let bankAfterGap = chronological[9].sleepBankHours ?? -99
        precondition(bankAfterGap > -1.0, "Missing wear night must decay bank cleanly, not subtract -7.5h")

        // Day 19 fever night must trigger immuneStress hard gate (<= 38) AND Day 20 recovery must rebound cleanly
        let feverNight = chronological[17] // index 17 corresponds to dayOffset 19 (since day 10 was skipped)
        precondition(feverNight.readiness?.confounders.contains(.immuneStress) == true)
        precondition((feverNight.readiness?.score ?? 100) <= 38)

        let postFeverHealthy = chronological[18] // dayOffset 20
        precondition((postFeverHealthy.readiness?.score ?? 0) >= 70, "Fever night must not corrupt healthy personal baseline")
        precondition(postFeverHealthy.heartRateTimeline.count >= 5, "Downsampled nocturnal HR curve must be populated")
        precondition(fullSnap.bedtimeRecommendation != nil, "Bedtime recommendation must be generated from sleep history")

        // 6. AutoSleep-Style Rolling 7-Day Weighted Window Sleep Bank Verification
        let d1 = makeDate(2026, 12, 1, 7, 0)
        let d2 = makeDate(2026, 12, 2, 7, 0)
        let d7 = makeDate(2026, 12, 7, 7, 0)
        let d8 = makeDate(2026, 12, 8, 7, 0)
        // Day 1: -2.0h debt, Day 2: +1.5h surplus -> surplus enters 7-day pool and reduces total debt
        let bankDay1 = SleepRecoveryScorer.rolling7DaySleepBank(entries: [(d1, -2.0)], asOf: d1, calendar: calendar)
        precondition(abs(bankDay1 - (-2.0)) < 0.01)
        let bankDay2 = SleepRecoveryScorer.rolling7DaySleepBank(entries: [(d1, -2.0), (d2, 1.5)], asOf: d2, calendar: calendar)
        precondition(abs(bankDay2 - (-0.3)) < 0.01, "Next day surplus must reduce 7-day weighted debt")
        // Day 1 -3.0h debt fades to 0.4x (-1.2h) on Day 7, then slides completely out on Day 8 (0.0h)
        let bankDay7 = SleepRecoveryScorer.rolling7DaySleepBank(entries: [(d1, -3.0)], asOf: d7, calendar: calendar)
        precondition(abs(bankDay7 - (-1.2)) < 0.01)
        let bankDay8 = SleepRecoveryScorer.rolling7DaySleepBank(entries: [(d1, -3.0)], asOf: d8, calendar: calendar)
        precondition(abs(bankDay8) < 0.001, "Day 1 deficit must slide completely out of 7-day window on Day 8")

        // 7. High-Discrimination Scoring Calibration (6h 21m vs 7.5h goal MUST NOT inflate to 89+)
        let shortBed = makeDate(2026, 12, 4, 0, 48)
        let shortSamples: [SleepSampleInput] = [
            SleepSampleInput(startDate: shortBed, endDate: shortBed.addingTimeInterval(1.5 * 3600), stage: .deep,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
            SleepSampleInput(startDate: shortBed.addingTimeInterval(1.5 * 3600), endDate: shortBed.addingTimeInterval(4.85 * 3600), stage: .core,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
            SleepSampleInput(startDate: shortBed.addingTimeInterval(4.85 * 3600), endDate: shortBed.addingTimeInterval(6.35 * 3600), stage: .rem,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true),
        ]
        let shortSnap = SleepRecoveryScorer.evaluate(
            sleepSamples: shortSamples,
            physiology: SleepPhysiologyContext(baseSleepNeedHours: 7.5),
            calendar: calendar
        )
        let shortScore = shortSnap.nights[0].scoreBreakdown?.totalScore ?? 100
        precondition(shortScore <= 80, "6h21m short sleep must stay <= 80 (was \(shortScore))")

        // 8. Conservative HR-Drop + Zero-Step Unlogged Nap Inference + Rejection of Active Sitting
        let inferDay = makeDate(2026, 12, 6, 0, 0)
        var inferHR: [SleepHeartRatePoint] = []
        // Daytime sedentary baseline ~72 bpm across 09:00..12:00
        for m in stride(from: 9 * 60, through: 12 * 60, by: 10) {
            inferHR.append(SleepHeartRatePoint(timestamp: inferDay.addingTimeInterval(Double(m * 60)), bpm: 72, isSedentary: true, isActive: false))
        }
        // Genuine 45-min afternoon nap (13:30..14:15): HR drops to 58 bpm (-19% drop, tight spread, zero steps)
        for m in stride(from: 13 * 60 + 30, through: 14 * 60 + 15, by: 5) {
            inferHR.append(SleepHeartRatePoint(timestamp: inferDay.addingTimeInterval(Double(m * 60)), bpm: 58, isSedentary: true, isActive: false))
        }
        // False-positive desk reading (16:00..16:45): HR drops to 60 bpm, BUT user walks 12 steps in the middle
        for m in stride(from: 16 * 60, through: 16 * 60 + 45, by: 5) {
            inferHR.append(SleepHeartRatePoint(timestamp: inferDay.addingTimeInterval(Double(m * 60)), bpm: 60, isSedentary: true, isActive: false))
        }
        let inferSteps: [SleepStepInterval] = [
            SleepStepInterval(startDate: inferDay.addingTimeInterval((16 * 60 + 15) * 60), endDate: inferDay.addingTimeInterval((16 * 60 + 20) * 60), steps: 12)
        ]
        let baseNightForNap: [SleepSampleInput] = [
            SleepSampleInput(startDate: makeDate(2026, 12, 5, 23, 30), endDate: makeDate(2026, 12, 6, 7, 0), stage: .core,
                             sourceName: "Watch", sourceBundleIdentifier: "com.apple.health", isAppleWatch: true)
        ]
        let napInferSnap = SleepRecoveryScorer.evaluate(
            sleepSamples: baseNightForNap,
            physiology: SleepPhysiologyContext(heartRates: inferHR, stepIntervals: inferSteps),
            evaluatedAt: makeDate(2026, 12, 6, 20, 0),
            calendar: calendar
        )
        let inferredNaps = napInferSnap.nights.first?.naps ?? []
        precondition(inferredNaps.count == 1 && inferredNaps[0].isInferred, "Must infer exactly 1 zero-step afternoon nap and reject walking window")

        // 9. Single-Night Calibration (Trim + Ignore Inferred Nap + Exclude from Baseline) + SpO2 Aggregation
        let calNightKey = napInferSnap.nights[0].nightKey
        let napIDToIgnore = inferredNaps[0].id
        let calibration = SleepNightCalibration(
            nightKey: calNightKey,
            trimmedStart: makeDate(2026, 12, 6, 0, 0), // trim first 30m
            trimmedEnd: makeDate(2026, 12, 6, 6, 30),  // trim last 30m
            excludedFromBaseline: true,
            ignoredNapIDs: [napIDToIgnore]
        )
        let spo2Pts = [
            SleepScalarPoint(date: makeDate(2026, 12, 6, 1, 30), value: 98.0),
            SleepScalarPoint(date: makeDate(2026, 12, 6, 3, 30), value: 97.0),
            SleepScalarPoint(date: makeDate(2026, 12, 6, 5, 0), value: 93.0), // 1 low reading
        ]
        let calSnap = SleepRecoveryScorer.evaluate(
            sleepSamples: baseNightForNap,
            physiology: SleepPhysiologyContext(
                heartRates: inferHR,
                oxygenSaturations: spo2Pts,
                stepIntervals: inferSteps,
                calibrations: [calNightKey: calibration]
            ),
            evaluatedAt: makeDate(2026, 12, 6, 20, 0),
            calendar: calendar
        )
        let calNight = calSnap.nights[0]
        precondition(calNight.hasManualTrim && calNight.excludedFromBaseline)
        precondition(abs(calNight.totalAsleepHours - 6.5) < 0.02, "Trimmed 00:00–06:30 night must equal 6.5h")
        precondition(calNight.naps.isEmpty, "Ignored inferred nap must be removed")
        precondition(calNight.spo2MedianPercent == 97.0 && calNight.spo2MinPercent == 93.0 && calNight.spo2LowCount == 1)

        // 10. Binary PropertyList Round-Trip Verification
        let encoded = try PropertyListEncoder().encode(fullSnap)
        let decoded = try PropertyListDecoder().decode(SleepRecoverySnapshot.self, from: encoded)
        precondition(decoded == fullSnap)

        print("SleepPipelineChecks passed (\(fullSnap.nights.count) longitudinal nights + arbitration + SWC + illness gates + inference + SpO2 + calibration verified).")
    }
}
