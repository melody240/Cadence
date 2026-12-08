import Foundation

/// Focused executable checks against the scoring files used by the app target.
@main
struct StressPipelineChecks {
    static func main() throws {
        let grades: [(Int, StressGrade)] = [(1,.low), (29,.low), (30,.daily), (59,.daily), (60,.slightlyHigh),
                                            (74,.slightlyHigh), (75,.high), (89,.high), (90,.veryHigh), (100,.veryHigh)]
        for (score, grade) in grades { precondition(StressGrade.from(score: score) == grade) }
        let now = Date(timeIntervalSince1970: 1_785_585_600)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let scorer = PhysiologicalStressScorer(calendar: calendar)
        func sample(_ t: Date, metric: StressHRVMetric = .sdnn, method: StressMeasurementMethod = .background) -> StressHRVSample {
            StressHRVSample(startDate: t.addingTimeInterval(-60), endDate: t, milliseconds: 40,
                            metric: metric, deviceSource: "watch", measurementMethod: method)
        }
        func heart(_ t: Date, motion: StressHeartRateMotionContext = .sedentary) -> StressHeartRateSample {
            StressHeartRateSample(startDate: t, bpm: 65, deviceSource: "watch", motionContext: motion)
        }
        let history = (1...20).map { sample(now.addingTimeInterval(Double(-$0) * 86_400)) }
        let historyHR = history.map { heart($0.endDate) }
        let current = sample(now)
        let quiet = StressActivityContext(stepData: .available([]))
        func evaluate(_ extra: [StressHeartRateSample], _ context: StressActivityContext = StressActivityContext(stepData: .available([])),
                      at clock: Date = now) -> StressScoreResult {
            scorer.evaluate(sample: current, allHRVSamples: history, heartRates: historyHR + extra,
                            activityContext: context, evaluatedAt: clock)
        }
        precondition(evaluate([]).score == nil)
        let valid = evaluate([heart(now)])
        precondition(valid.score == 36 && valid.grade == .daily && valid.baseline?.pairCount == 20)
        precondition(evaluate([heart(now)], at: now.addingTimeInterval(901)).status == .historical)
        precondition(valid.measuredAt == current.endDate)
        precondition(evaluate([heart(now)], StressActivityContext(isActivityStateConfirmed: false, stepData: .available([]))).status == .activityStateUnknown)
        precondition(evaluate([heart(now, motion: .unknown)]).status == .activityStateUnknown)
        precondition(evaluate([heart(now, motion: .active)]).status == .pausedHighActivity)
        let later = StressHeartRateSample(startDate: now.addingTimeInterval(-10), endDate: now.addingTimeInterval(1),
                                          bpm: 65, deviceSource: "watch", motionContext: .sedentary)
        precondition(evaluate([later]).score == nil)
        let olderRMSSD = history.map { sample($0.endDate, metric: .rmssd) }
        let latest = scorer.evaluateLatest(hrvSamples: history + olderRMSSD + [current, current],
                                           heartRates: historyHR + [heart(now)], activityContext: quiet, evaluatedAt: now)
        precondition(latest.hrvSampleID == current.id && latest.score == 36)
        let native = sample(now, metric: .recoveryRMSSD)
        let isolated = scorer.evaluate(sample: native, allHRVSamples: olderRMSSD, heartRates: historyHR + [heart(now)],
                                       activityContext: quiet, evaluatedAt: now)
        precondition(isolated.status == .buildingBaseline)
        let breath = sample(now, method: .mindfulBreathe)
        let session = StressMindfulInterval(startDate: now.addingTimeInterval(-180), endDate: now)
        let request = StressBreathingRequest(startedAt: session.startDate.addingTimeInterval(-30))
        precondition(request.matches(session))
        precondition(!StressBreathingRequest(startedAt: now).matches(session))
        let lateBreathingRequest = StressBreathingRequest(startedAt: now)
        let lateSession = StressMindfulInterval(startDate: now.addingTimeInterval(15 * 60),
                                                endDate: now.addingTimeInterval(18 * 60))
        precondition(lateBreathingRequest.matches(lateSession))
        precondition(lateBreathingRequest.expiresAt == lateBreathingRequest.startedAt.addingTimeInterval(30 * 60))
        precondition(!lateBreathingRequest.matches(StressMindfulInterval(startDate: now.addingTimeInterval(21 * 60),
                                                                         endDate: now.addingTimeInterval(24 * 60))))
        for allowed in [false, true] {
            let context = StressActivityContext(activeBreathingSampleIDs: allowed ? [breath.id] : [],
                                                mindfulIntervals: [session], stepData: .available([]))
            let result = scorer.evaluate(sample: breath, allHRVSamples: history, heartRates: historyHR + [heart(now)],
                                         activityContext: context, evaluatedAt: now)
            precondition(result.status == (allowed ? .buildingBaseline : .pausedMindfulSession))
            precondition(result.hrvMilliseconds == 40 && result.pairedHeartRateBPM == 65)
        }
        let beats = (0...60).map { (time: Double($0) + Double($0 % 2) * 0.02, precededByGap: false) }
        precondition(abs((StressBeatQuality.rmssd(beats, duration: 60) ?? 0) - 40) < 0.001)
        precondition(StressBeatQuality.assess(Array(beats.prefix(60)), duration: 60).quality.grade == .high)
        precondition(StressSignalQuality(durationSeconds: 60, coverage: 0.98, artifactRatio: 0.02,
                                         longestCleanSeconds: 53).grade == .limited)
        precondition(StressBeatQuality.rmssd(Array(beats.prefix(12)), duration: 60) == nil)
        precondition(StressBeatQuality.rmssd(beats, duration: 120) == nil)

        func high(_ minutes: Int, quality: StressSignalQuality? = StressSignalQuality(
            durationSeconds: 60, coverage: 0.98, artifactRatio: 0.02,
            longestCleanSeconds: 60, motionRatio: 0)) -> StressScoreResult {
            let t = now.addingTimeInterval(Double(minutes * 60))
            let hrv = StressHRVSample(startDate: t.addingTimeInterval(-60), endDate: t, milliseconds: 10,
                                      metric: quality == nil ? .sdnn : .rmssd, deviceSource: "watch", signalQuality: quality)
            let hr = StressHeartRateSample(startDate: t, bpm: 98, deviceSource: "watch", motionContext: .sedentary)
            return scorer.evaluate(sample: hrv, allHRVSamples: quality == nil ? history : olderRMSSD, heartRates: historyHR + [hr],
                                   activityContext: quiet, evaluatedAt: t)
        }
        var trial = StressAlertTrial()
        let first = high(0)
        precondition(first.grade == .veryHigh)
        trial.observe(first, now: now)
        trial.observe(first, now: now)
        precondition(trial.candidates.isEmpty)
        let second = high(6)
        trial.observe(second, now: second.measuredAt!)
        trial.observe(high(12), now: now.addingTimeInterval(720))
        precondition(trial.candidates == [second.measuredAt!])
        var tooFar = StressAlertTrial()
        tooFar.observe(first, now: now)
        tooFar.observe(high(31), now: now.addingTimeInterval(31 * 60))
        precondition(tooFar.candidates.isEmpty)
        var late = StressAlertTrial()
        late.observe(first, now: now.addingTimeInterval(901))
        late.observe(second, now: second.measuredAt!)
        precondition(late.candidates.isEmpty)
        var unverified = StressAlertTrial()
        unverified.observe(high(0, quality: nil), now: now)
        unverified.observe(high(6, quality: nil), now: now.addingTimeInterval(360))
        precondition(unverified.candidates.isEmpty)
        var moving = StressAlertTrial()
        let movingQuality = StressSignalQuality(durationSeconds: 60, coverage: 0.98, artifactRatio: 0.02,
                                                longestCleanSeconds: 60, motionRatio: 0.45)
        let movingFirst = high(0, quality: movingQuality)
        precondition(movingFirst.status == .pausedHighActivity)
        moving.observe(movingFirst, now: now)
        moving.observe(high(6, quality: movingQuality), now: now.addingTimeInterval(360))
        precondition(moving.candidates.isEmpty)
        let snapshot = StressScoreSnapshot(latest: latest, recentScored: [latest], evaluatedAt: now)
        // The same snapshot builder is called after each successful HealthKit journal read.
        // Replay arrivals in different orders and withdraw rows without using personal data.
        let oldRows = history.map(StressObservation.hrv) + historyHR.map(StressObservation.heart)
            + [.steps(StressStepSample(startDate: now.addingTimeInterval(-3600), endDate: now.addingTimeInterval(-3590), count: 5))]
        let measurement: [StressObservation] = [.hrv(current), .heart(heart(now))]
        func snapshotFor(_ extra: [StressObservation], requests: [StressBreathingRequest] = [],
                         contextComplete: Bool = true) -> StressScoreSnapshot {
            StressSnapshotBuilder.make(from: oldRows + extra, requests: requests, calendar: calendar,
                                       recentCutoff: now.addingTimeInterval(-14 * 86_400), evaluatedAt: now,
                                       contextComplete: contextComplete, hasReadFailures: !contextComplete)
        }
        let beforePair = snapshotFor([.hrv(current)])
        precondition(beforePair.latest.score == nil)
        let afterPair = snapshotFor(measurement)
        precondition(afterPair.latest.score == 36 && afterPair.latest.measuredAt == current.endDate)
        precondition(snapshotFor(measurement + measurement) == afterPair)
        precondition(snapshotFor(measurement.reversed()) == afterPair)
        let workout = StressWorkoutInterval(startDate: now.addingTimeInterval(-90), endDate: now)
        let withWorkout = snapshotFor(measurement + [.workout(workout)])
        precondition(withWorkout.latest.status == .pausedWorkout)
        precondition(!withWorkout.recentScored.contains { $0.hrvSampleID == current.id })
        // Sleep interval without prior sleep baseline waits for dedicated sleep baseline (`.buildingBaseline`),
        // and once sleep baseline exists, scores sleep independently without contaminating awake baseline or awake daily average.
        let withSleep = snapshotFor(measurement + [.sleep(StressSleepInterval(startDate: session.startDate, endDate: now))])
        precondition(withSleep.latest.status == .buildingBaseline && withSleep.latest.isSleeping)

        var sleepHistoryObs: [StressObservation] = []
        for d in 1...10 {
            let sleepStart = now.addingTimeInterval(Double(-d * 86_400) - 6 * 3600)
            let sleepEnd = now.addingTimeInterval(Double(-d * 86_400) - 2 * 3600)
            let sleepSampleTime = sleepStart.addingTimeInterval(2 * 3600)
            sleepHistoryObs.append(.sleep(StressSleepInterval(startDate: sleepStart, endDate: sleepEnd)))
            sleepHistoryObs.append(.hrv(StressHRVSample(startDate: sleepSampleTime.addingTimeInterval(-60),
                                                        endDate: sleepSampleTime, milliseconds: 68,
                                                        metric: .sdnn, deviceSource: "watch")))
            sleepHistoryObs.append(.heart(StressHeartRateSample(startDate: sleepSampleTime, bpm: 52,
                                                                deviceSource: "watch", motionContext: .unknown)))
        }
        let todaySleepStart = now.addingTimeInterval(-5 * 3600)
        let todaySleepEnd = now.addingTimeInterval(-1 * 3600)
        let restfulSleepTime = now.addingTimeInterval(-3 * 3600)
        let restfulSleepHRV = StressHRVSample(startDate: restfulSleepTime.addingTimeInterval(-60), endDate: restfulSleepTime,
                                              milliseconds: 72, metric: .sdnn, deviceSource: "watch")
        let restfulSleepHR = StressHeartRateSample(startDate: restfulSleepTime, bpm: 51, deviceSource: "watch", motionContext: .unknown)
        let dualSleepAwake = snapshotFor(
            sleepHistoryObs + [
                .sleep(StressSleepInterval(startDate: todaySleepStart, endDate: todaySleepEnd)),
                .hrv(restfulSleepHRV),
                .heart(restfulSleepHR),
            ] + measurement
        )
        // Awake reading at `now` (40ms / 65bpm) still scores 36% (zero contamination from 68ms / 52bpm sleep history!)
        precondition(dualSleepAwake.latest.score == 36 && !dualSleepAwake.latest.isSleeping)
        let scoredSleepRes = dualSleepAwake.recentScored.first { $0.hrvSampleID == restfulSleepHRV.id }
        precondition(scoredSleepRes != nil && scoredSleepRes?.isSleeping == true && scoredSleepRes?.baseline?.scope == .sleep)
        precondition((scoredSleepRes?.score ?? 100) <= 36)
        // Option B check: daily `averageScore` reflects awake reading (36), while `sleepAverageScore` tracks sleep separately
        if let todaySummary = dualSleepAwake.dailySummaries?.first {
            precondition(todaySummary.averageScore == 36)
            precondition(todaySummary.sleepAverageScore == scoredSleepRes?.score)
            precondition(!todaySummary.sleepIntervals.isEmpty)
        }
        let deleted = snapshotFor([.heart(heart(now))])
        precondition(deleted.latest.hrvSampleID != current.id)
        precondition(!deleted.recentScored.contains { $0.hrvSampleID == current.id })
        let unreadable = snapshotFor(measurement, contextComplete: false)
        precondition(unreadable.hasReadFailures && unreadable.latest.score == nil)
        let rowsWithoutSteps = history.map(StressObservation.hrv) + historyHR.map(StressObservation.heart) + measurement
        let zeroSteps = StressSnapshotBuilder.make(from: rowsWithoutSteps, requests: [], calendar: calendar,
                                                   recentCutoff: now.addingTimeInterval(-14 * 86_400), evaluatedAt: now,
                                                   contextComplete: true, hasReadFailures: false, stepDataAvailable: true)
        precondition(zeroSteps.latest.score == 36)
        let missingSteps = StressSnapshotBuilder.make(from: rowsWithoutSteps, requests: [], calendar: calendar,
                                                      recentCutoff: now.addingTimeInterval(-14 * 86_400), evaluatedAt: now,
                                                      contextComplete: false, hasReadFailures: true, stepDataAvailable: false)
        precondition(missingSteps.latest.status == .activityStateUnknown)
        let rejected = StressRejectedHRVSample(id: "rejected", startDate: now.addingTimeInterval(-59), endDate: now.addingTimeInterval(1),
                                               metric: .rmssd, deviceSource: "watch",
                                               quality: StressSignalQuality(durationSeconds: 30, coverage: 0.4,
                                                                            artifactRatio: 0.6, longestCleanSeconds: 8))
        let rejectedSnapshot = StressSnapshotBuilder.make(from: oldRows + measurement + [.rejectedHRV(rejected)], requests: [],
                                                          calendar: calendar, recentCutoff: now.addingTimeInterval(-14 * 86_400),
                                                          evaluatedAt: now.addingTimeInterval(1), contextComplete: true,
                                                          hasReadFailures: false)
        precondition(rejectedSnapshot.latest.status == .insufficientSignalQuality)
        precondition(rejectedSnapshot.latest.signalQuality == rejected.quality)
        let activeRequest = StressBreathingRequest(startedAt: now)
        let activeSession = StressMindfulInterval(startDate: now.addingTimeInterval(60), endDate: now.addingTimeInterval(240))
        let activeRejected = StressRejectedHRVSample(id: "active-rejected", startDate: now.addingTimeInterval(90),
                                                     endDate: now.addingTimeInterval(150), metric: .rmssd, deviceSource: "watch",
                                                     quality: StressSignalQuality(durationSeconds: 30, coverage: 0.4,
                                                                                  artifactRatio: 0.6, longestCleanSeconds: 8))
        let activeRejectionSnapshot = StressSnapshotBuilder.make(
            from: oldRows + measurement + [.mindful(activeSession, source: "watch"), .rejectedHRV(activeRejected)],
            requests: [activeRequest], calendar: calendar, recentCutoff: now.addingTimeInterval(-14 * 86_400),
            evaluatedAt: now.addingTimeInterval(300), contextComplete: true, hasReadFailures: false)
        precondition(activeRejectionSnapshot.breathingResult?.status == .insufficientSignalQuality)
        precondition(activeRejectionSnapshot.latest.hrvSampleID == current.id)
        let waiting = snapshotFor(measurement, requests: [request])
        precondition(waiting.latest.hrvSampleID != current.id && waiting.breathingResult == nil)
        let sessionRow: StressObservation = .mindful(session, source: "watch")
        let passiveMindful = snapshotFor(measurement + [sessionRow])
        precondition(passiveMindful.latest.status == .pausedMindfulSession)
        let activeMindful = snapshotFor(measurement + [sessionRow], requests: [request])
        precondition(activeMindful.breathingResult?.status == .buildingBaseline)
        precondition(activeMindful.breathingResult?.measuredAt == current.endDate)
        precondition(activeMindful.latest.hrvSampleID != current.id)
        let wrongWatch = snapshotFor(measurement + [.mindful(session, source: "another watch")], requests: [request])
        precondition(wrongWatch.breathingResult == nil)
        let oldSessions = history.map { StressMindfulInterval(startDate: $0.endDate.addingTimeInterval(-180), endDate: $0.endDate) }
        let requests = oldSessions.map { StressBreathingRequest(startedAt: $0.startDate.addingTimeInterval(-5)) } + [request]
        let independent = snapshotFor(measurement + [sessionRow] + oldSessions.map { .mindful($0, source: "watch") }, requests: requests)
        precondition(independent.breathingResult?.score == 36 && independent.breathingResult?.baseline?.measurementMethod == .mindfulBreathe)
        precondition(independent.recentScored.isEmpty)

        // Calibration Check 1: Strong parasympathetic HRV relaxation with +1 bpm HR must reach `.low (<30)` (no upward ratchet)
        let relaxedHRV = StressHRVSample(startDate: now.addingTimeInterval(-60), endDate: now, milliseconds: 68,
                                         metric: .sdnn, deviceSource: "watch")
        let slightWarmHR = StressHeartRateSample(startDate: now, bpm: 66.5, deviceSource: "watch", motionContext: .sedentary)
        let relaxedRes = scorer.evaluate(sample: relaxedHRV, allHRVSamples: history, heartRates: historyHR + [slightWarmHR],
                                         activityContext: quiet, evaluatedAt: now)
        precondition((relaxedRes.score ?? 100) < 30 && relaxedRes.grade == .low)

        // Calibration Check 2: Post-meal sitting HR bump (+11 bpm) with healthy HRV (42 ms vs 40 ms) stays `.daily (<60)`
        let postMealHRV = StressHRVSample(startDate: now.addingTimeInterval(-60), endDate: now, milliseconds: 42,
                                          metric: .sdnn, deviceSource: "watch")
        let postMealHR = StressHeartRateSample(startDate: now, bpm: 76, deviceSource: "watch", motionContext: .sedentary)
        let postMealRes = scorer.evaluate(sample: postMealHRV, allHRVSamples: history, heartRates: historyHR + [postMealHR],
                                          activityContext: quiet, evaluatedAt: now)
        precondition((postMealRes.score ?? 100) < 60 && postMealRes.grade == .daily)

        // Calibration Check 3: Unlogged 02:00 overnight high-HRV samples must NOT contaminate 14:00 daytime awake baseline
        let dayAnchor = calendar.startOfDay(for: now)
        var mixedHRV: [StressHRVSample] = []
        var mixedHR: [StressHeartRateSample] = []
        for d in 1...16 {
            let nightT = dayAnchor.addingTimeInterval(Double(-d * 86_400) + 2 * 3600)
            mixedHRV.append(StressHRVSample(startDate: nightT.addingTimeInterval(-60), endDate: nightT, milliseconds: 92, metric: .rmssd, deviceSource: "watch"))
            mixedHR.append(StressHeartRateSample(startDate: nightT, bpm: 50, deviceSource: "watch", motionContext: .sedentary))
            let awakeHour = (d % 2 == 0) ? 9 : 19 // spread across morning & evening so 14:00 uses awake fallback!
            let dayT = dayAnchor.addingTimeInterval(Double(-d * 86_400 + awakeHour * 3600))
            mixedHRV.append(StressHRVSample(startDate: dayT.addingTimeInterval(-60), endDate: dayT, milliseconds: 42, metric: .rmssd, deviceSource: "watch"))
            mixedHR.append(StressHeartRateSample(startDate: dayT, bpm: 68, deviceSource: "watch", motionContext: .sedentary))
        }
        let afternoonT = dayAnchor.addingTimeInterval(14 * 3600)
        let afternoonSample = StressHRVSample(startDate: afternoonT.addingTimeInterval(-60), endDate: afternoonT, milliseconds: 42, metric: .rmssd, deviceSource: "watch")
        let afternoonHR = StressHeartRateSample(startDate: afternoonT, bpm: 68, deviceSource: "watch", motionContext: .sedentary)
        let afternoonRes = scorer.evaluate(sample: afternoonSample, allHRVSamples: mixedHRV, heartRates: mixedHR + [afternoonHR],
                                           activityContext: quiet, evaluatedAt: afternoonT)
        precondition(afternoonRes.score == 36 && afternoonRes.grade == .daily)
        var retracted = StressAlertTrial()
        retracted.observe(first, now: now)
        retracted.reconcile(with: [])
        retracted.observe(second, now: second.measuredAt!)
        precondition(retracted.candidates.isEmpty)


        let data = try PropertyListEncoder().encode(StressLocalResult(snapshot: snapshot, trial: trial))
        let restored = try PropertyListDecoder().decode(StressLocalResult.self, from: data)
        precondition(restored.snapshot == snapshot && restored.trial.candidates == trial.candidates)
        try dualModeChecks()
        print("Stress pipeline checks passed")
    }
    private static func dualModeChecks() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let end = Date(timeIntervalSince1970: 1_800_000_000)
        let engine = StressRealtimeEngine(calendar: cal)
        let quiet = StressActivityContext(stepData: .available([]))
        let day = cal.startOfDay(for: end)
        func hr(_ t: Date, _ bpm: Double = 65) -> StressHeartRateSample {
            StressHeartRateSample(startDate: t, bpm: bpm, deviceSource: "watch", motionContext: .sedentary)
        }
        var hearts: [StressHeartRateSample] = []
        for daysAgo in 1...10 {
            for hour in 10...12 {
                let t = day.addingTimeInterval(Double(-daysAgo * 86400 + hour * 3600))
                hearts += [hr(t), hr(t.addingTimeInterval(90))]
            }
        }
        let current = hearts + [hr(end.addingTimeInterval(-100), 85), hr(end, 85)]
        let estimate = engine.timeline(hearts: current, results: [], context: quiet, pending: [], now: end)
        precondition(estimate.last?.kind == .heart && (estimate.last?.score ?? 0) >= 95)
        precondition(estimate.last?.lifetime == 720 && estimate.last?.referenceTime == nil)
        let baselineRows = (1...20).map { offset in
            StressHRVSample(startDate: end.addingTimeInterval(Double(-offset * 86400) - 60),
                            endDate: end.addingTimeInterval(Double(-offset * 86400)),
                            milliseconds: 45, metric: .sdnn, deviceSource: "watch")
        }
        let anchorTime = end.addingTimeInterval(-3 * 3600)
        let anchor = StressHRVSample(startDate: anchorTime.addingTimeInterval(-60), endDate: anchorTime,
                                     milliseconds: 30, metric: .sdnn, deviceSource: "watch")
        var inputs = (current + [hr(anchorTime, 85), hr(anchorTime.addingTimeInterval(-60), 85),
                                 hr(end.addingTimeInterval(-240), 85)]).map(StressObservation.heart)
        for row in baselineRows { inputs += [.hrv(row), .heart(hr(row.endDate))] }
        inputs.append(.hrv(anchor))
        func build(_ rows: [StressObservation]) -> StressScoreSnapshot {
            StressSnapshotBuilder.make(from: rows, requests: [], calendar: cal, recentCutoff: day.addingTimeInterval(-86400),
                                       evaluatedAt: end, contextComplete: true, hasReadFailures: false)
        }
        let fused = build(inputs)
        precondition(fused.realtime?.last?.kind == .calibrated && (fused.realtime?.last?.score ?? 0) >= 95)
        precondition(fused.realtime?.last?.referenceTime == nil)
        precondition(fused.rawReadings?.last?.endDate == anchorTime && fused.latest.measuredAt == anchorTime)
        precondition(fused.recentScored.allSatisfy { $0.measuredAt != end })
        precondition(fused.watchFields["status"] as? String == StressTrendPoint.Kind.calibrated.rawValue)
        let withMindful = build(inputs + [.mindful(.init(startDate: anchorTime.addingTimeInterval(1),
                                                          endDate: anchorTime.addingTimeInterval(5)), source: "watch")])
        precondition(withMindful.realtime?.last?.kind == .calibrated)
        let early = engine.timeline(hearts: Array(current.suffix(2)), results: [], context: quiet, pending: [], now: end)
        precondition(early.last?.score == nil)
        let blocked = StressActivityContext(workouts: [.init(startDate: end.addingTimeInterval(-150), endDate: end)],
                                            stepData: .available([]))
        precondition(engine.timeline(hearts: current, results: [], context: blocked, pending: [], now: end).last?.score == nil)
        precondition(StressRealtimeEngine.estimate(heartDeviation: 0, hrvResponse: nil) == 36)
        precondition(StressRealtimeEngine.estimate(heartDeviation: 3, hrvResponse: nil) == 100)
        precondition(StressRealtimeEngine.estimate(heartDeviation: -3, hrvResponse: nil) == 4)
        precondition((60...78).contains(StressRealtimeEngine.estimate(heartDeviation: 2, hrvResponse: 0)))
        func point(_ date: Date, score: Int = 96, verified: Bool = true) -> StressTrendPoint {
            .init(time: date, score: score, kind: .calibrated, source: "watch", verifiedStill: verified,
                  windowStart: date.addingTimeInterval(-300))
        }
        let first = point(end.addingTimeInterval(-360))
        let second = point(end)
        var alert = StressAlertTrial()
        alert.observe(first, now: first.time)
        alert.observe(first, now: first.time)
        precondition(alert.candidates.isEmpty)
        alert.reconcile(with: [], realtime: [first, second])
        alert.observe(second, now: end)
        precondition(alert.candidates == [end])
        var movingAlert = StressAlertTrial()
        movingAlert.observe(first, now: first.time)
        movingAlert.observe(point(end, verified: false), now: end)
        precondition(movingAlert.candidates.isEmpty)
        var withdrawn = StressAlertTrial()
        withdrawn.observe(first, now: first.time)
        withdrawn.reconcile(with: [], realtime: [second])
        withdrawn.observe(second, now: end)
        precondition(withdrawn.candidates.isEmpty)
        let retro = engine.timeline(hearts: current + [hr(end.addingTimeInterval(361), 85)],
                                    results: [], context: quiet, pending: [], now: end)
        precondition(retro.last?.time == end)
        let sdnn = StressHRVSample(startDate: end, endDate: end, milliseconds: 42, metric: .sdnn, deviceSource: "watch")
        let raw = StressSnapshotBuilder.make(from: [.hrv(sdnn), .hrv(sdnn)], requests: [], calendar: cal,
                                             recentCutoff: day, evaluatedAt: end, contextComplete: false, hasReadFailures: true)
        precondition(raw.rawReadings == [sdnn] && raw.latest.score == nil)
        precondition(raw.watchFields["rawMs"] as? Double == 42)
        let restored = try PropertyListDecoder().decode(StressScoreSnapshot.self, from: PropertyListEncoder().encode(raw))
        precondition(restored == raw)

        // Multi-day StressDaySummary aggregation, intraday partitioning, and PropertyList round-trip checks
        let dailySummaries = fused.dailySummaries ?? []
        precondition(!dailySummaries.isEmpty)
        precondition(dailySummaries.first?.dayStart == day)
        precondition(zip(dailySummaries, dailySummaries.dropFirst()).allSatisfy { $0.dayStart > $1.dayStart })
        if let todaySummary = dailySummaries.first {
            precondition(todaySummary.averageScore != nil && todaySummary.peakScore != nil)
            precondition(todaySummary.totalZoneCount > 0)
            precondition(!todaySummary.intradayPoints.isEmpty)
            precondition(todaySummary.intradayPoints.allSatisfy { cal.isDate($0.time, inSameDayAs: day) })
            precondition(todaySummary.medianHRV != nil)
            precondition(todaySummary.medianRestingHR != nil)
        }
        let fusedEncoded = try PropertyListEncoder().encode(fused)
        let fusedDecoded = try PropertyListDecoder().decode(StressScoreSnapshot.self, from: fusedEncoded)
        precondition(fusedDecoded == fused)
        let reversedFused = build(inputs.reversed())
        precondition(reversedFused == fused)
    }
}
