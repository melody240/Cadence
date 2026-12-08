import Foundation

struct StressBreathingRequest: Codable, Equatable, Sendable {
    let startedAt: Date
    var latestSessionStart: Date { startedAt.addingTimeInterval(20 * 60) }
    var expiresAt: Date { latestSessionStart.addingTimeInterval(10 * 60) }

    func matches(_ session: StressMindfulInterval) -> Bool {
        session.startDate >= startedAt && session.startDate <= latestSessionStart
            && session.endDate.timeIntervalSince(session.startDate) >= 175
            && session.endDate.timeIntervalSince(session.startDate) <= 10 * 60
    }
}

struct StressLocalResult: Codable, Sendable {
    static let currentAlgorithmVersion = 5

    let snapshot: StressScoreSnapshot
    let trial: StressAlertTrial
    let algorithmVersion: Int

    init(
        snapshot: StressScoreSnapshot,
        trial: StressAlertTrial,
        algorithmVersion: Int = Self.currentAlgorithmVersion
    ) {
        self.snapshot = snapshot
        self.trial = trial
        self.algorithmVersion = algorithmVersion
    }

    private enum CodingKeys: String, CodingKey {
        case snapshot, trial, algorithmVersion
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        snapshot = try c.decode(StressScoreSnapshot.self, forKey: .snapshot)
        trial = try c.decode(StressAlertTrial.self, forKey: .trial)
        algorithmVersion = (try? c.decode(Int.self, forKey: .algorithmVersion)) ?? 1
    }
}

private extension StressScoreResult {
    var hasHighQualityForAlert: Bool {
        pairingQuality == .inWindow && motionVerifiedStill
            && signalQuality?.grade == .high && baseline?.measurementMethod == .background
    }
}

struct StressAlertTrial: Codable, Sendable {
    private struct Observation: Codable, Sendable {
        let id: String
        let time: Date
        let source: String
        let metric: String
    }
    private var first: Observation?
    private var lastSeen: Date?
    private var inEpisode = false
    private(set) var candidates: [Date] = []

    /// Late activity records can invalidate either of the supporting readings.
    mutating func reconcile(with results: [StressScoreResult], realtime: [StressTrendPoint] = []) {
        guard let first else { return }
        let eligible: Bool
        if first.metric == "realtime" {
            eligible = realtime.contains { $0.slot == StressRealtimeEngine.slot(for: first.time) && $0.source == first.source
                && $0.canSupportAlert && ($0.score ?? 0) >= 90 }
        } else {
            eligible = results.contains {
                $0.hrvSampleID == first.id && $0.measuredAt == first.time && ($0.score ?? 0) >= 90
                    && $0.hasHighQualityForAlert
            }
        }
        if !eligible { self.first = nil }
    }

    mutating func observe(_ result: StressScoreResult, now: Date) {
        guard !result.isSleeping,
              let time = result.measuredAt, time <= now,
              now.timeIntervalSince(time) <= PhysiologicalStressScorer.Constants.staleReadingThresholdSeconds,
              result.status == .valid, result.hasHighQualityForAlert,
              let id = result.hrvSampleID, let score = result.score, let baseline = result.baseline else {
            first = nil
            return
        }
        record(Observation(id: id, time: time, source: baseline.deviceSource, metric: baseline.metric.rawValue),
               score: score, startedAt: result.measurementStart ?? time, now: now)
    }

    mutating func observe(_ point: StressTrendPoint, now: Date) {
        guard point.time <= now, now.timeIntervalSince(point.time) <= point.lifetime,
              point.canSupportAlert, let score = point.score, let source = point.source,
              let start = point.windowStart else {
            first = nil
            return
        }
        record(Observation(id: String(point.time.timeIntervalSince1970), time: point.time, source: source, metric: "realtime"),
               score: score, startedAt: start, now: now)
    }

    private mutating func record(_ current: Observation, score: Int, startedAt: Date, now: Date) {
        let time = current.time
        guard lastSeen.map({ time > $0 }) ?? true else { return }
        lastSeen = time
        candidates.removeAll { now.timeIntervalSince($0) > 28 * 86_400 }
        if score < 75 { inEpisode = false }
        guard score >= 90, !inEpisode else { first = nil; return }
        if let first, first.id != current.id, first.source == current.source, first.metric == current.metric {
            let gap = time.timeIntervalSince(first.time)
            let minimum: TimeInterval = current.metric == "realtime" ? StressRealtimeEngine.cadence : 5 * 60
            if gap < minimum || startedAt < first.time { return }
            if gap <= 30 * 60 {
                inEpisode = true
                self.first = nil
                if candidates.last.map({ time.timeIntervalSince($0) >= 2 * 3600 }) ?? true {
                    candidates.append(time)
                }
                return
            }
        }
        first = current
    }

}

struct StressBeatQualityAssessment {
    let rmssd: Double?
    let quality: StressSignalQuality
}

enum StressBeatQuality {
    /// Initial quality gates for system heartbeat series. Gaps never create a successive difference.
    static func assess(_ beats: [(time: TimeInterval, precededByGap: Bool)], duration: TimeInterval) -> StressBeatQualityAssessment {
        guard duration.isFinite, duration >= 30, beats.count >= 12 else {
            return StressBeatQualityAssessment(rmssd: nil, quality: StressSignalQuality(
                durationSeconds: max(0, duration), coverage: 0, artifactRatio: 1, longestCleanSeconds: 0))
        }

        // Build contiguous physiological NN interval runs (300...2000 ms, breaking on sensor gaps).
        var runs: [[Double]] = []
        var currentRun: [Double] = []
        for idx in 1..<beats.count {
            if beats[idx].precededByGap {
                if currentRun.count >= 2 { runs.append(currentRun) }
                currentRun.removeAll(keepingCapacity: true)
                continue
            }
            let nnMs = (beats[idx].time - beats[idx - 1].time) * 1000.0
            if nnMs >= 300.0 && nnMs <= 2000.0 {
                currentRun.append(nnMs)
            } else {
                if currentRun.count >= 2 { runs.append(currentRun) }
                currentRun.removeAll(keepingCapacity: true)
            }
        }
        if currentRun.count >= 2 { runs.append(currentRun) }

        let allNN = runs.flatMap { $0 }
        guard allNN.count >= 11 else {
            return StressBeatQualityAssessment(rmssd: nil, quality: StressSignalQuality(
                durationSeconds: duration, coverage: 0, artifactRatio: 1, longestCleanSeconds: 0))
        }
        let medianNN = PhysiologicalStressScorer.median(allNN)
        guard medianNN.isFinite, medianNN > 0 else {
            return StressBeatQualityAssessment(rmssd: nil, quality: StressSignalQuality(
                durationSeconds: duration, coverage: 0, artifactRatio: 1, longestCleanSeconds: 0))
        }

        // Exclude ectopic beats (>20% deviation from series median) without bridging across removed beats.
        var sumSqDiff = 0.0
        var diffCount = 0
        var acceptedCount = 0
        var acceptedSeconds = 0.0
        var longestCleanSeconds = 0.0
        for run in runs {
            var prevValid: Double? = nil
            var cleanSeconds = 0.0
            for nn in run {
                if abs(nn - medianNN) / medianNN <= 0.20 {
                    acceptedCount += 1
                    acceptedSeconds += nn / 1000
                    cleanSeconds += nn / 1000
                    longestCleanSeconds = max(longestCleanSeconds, cleanSeconds)
                    if let prev = prevValid {
                        let diff = nn - prev
                        sumSqDiff += diff * diff
                        diffCount += 1
                    }
                    prevValid = nn
                } else {
                    prevValid = nil
                    cleanSeconds = 0
                }
            }
        }

        let coverage = min(1, acceptedSeconds / duration)
        let totalIntervals = max(1, beats.count - 1)
        let artifactRatio = min(1, max(0, 1 - Double(acceptedCount) / Double(totalIntervals)))
        let quality = StressSignalQuality(durationSeconds: duration, coverage: coverage,
                                          artifactRatio: artifactRatio, longestCleanSeconds: longestCleanSeconds)
        guard diffCount >= 10, acceptedSeconds >= 30, coverage >= 0.80 else {
            return StressBeatQualityAssessment(rmssd: nil, quality: quality)
        }
        return StressBeatQualityAssessment(rmssd: sqrt(sumSqDiff / Double(diffCount)), quality: quality)
    }

    static func rmssd(_ beats: [(time: TimeInterval, precededByGap: Bool)], duration: TimeInterval) -> Double? {
        assess(beats, duration: duration).rmssd
    }
}

struct StressRejectedHRVSample: Equatable, Sendable, Codable {
    let id: String
    let startDate: Date
    let endDate: Date
    let metric: StressHRVMetric
    let deviceSource: String
    let quality: StressSignalQuality
}

enum StressObservation: Codable {
    case hrv(StressHRVSample)
    case rejectedHRV(StressRejectedHRVSample)
    case heart(StressHeartRateSample)
    case steps(StressStepSample)
    case sleep(StressSleepInterval)
    case workout(StressWorkoutInterval)
    case mindful(StressMindfulInterval, source: String)
}

enum StressSnapshotBuilder {
    static func make(from observations: [StressObservation], requests: [StressBreathingRequest],
                     calendar: Calendar, recentCutoff: Date, evaluatedAt: Date,
                     contextComplete: Bool, hasReadFailures: Bool,
                     stepDataAvailable: Bool = true) -> StressScoreSnapshot {
        var hr: [StressHeartRateSample] = []
        var hrv: [StressHRVSample] = []
        var rejected: [StressRejectedHRVSample] = []
        var steps: [StressStepSample] = []
        var sleep: [StressSleepInterval] = []
        var workouts: [StressWorkoutInterval] = []
        var mindful: [(interval: StressMindfulInterval, source: String)] = []
        for row in observations {
            switch row {
            case let .hrv(v): hrv.append(v)
            case let .rejectedHRV(v): rejected.append(v)
            case let .heart(v): hr.append(v)
            case let .steps(v): steps.append(v)
            case let .sleep(v): sleep.append(v)
            case let .workout(v): workouts.append(v)
            case let .mindful(v, source): mindful.append((v, source))
            }
        }

        var activeIDs = Set<String>()
        var latestRequestIDs = Set<String>()
        let latestRequest = requests.last
        let requestedSessions = requests.compactMap { request in
            mindful.filter { !$0.source.isEmpty && request.matches($0.interval) }
                .min { $0.interval.startDate < $1.interval.startDate }
                .map { (request, $0) }
        }
        // HRV can arrive before the matching mindfulness session. Quarantine that
        // window until the association is known to avoid contaminating passive scores.
        let awaitingSession = requests.filter { request in
            !requestedSessions.contains { $0.0 == request }
        }
        let candidates = hrv.filter { sample in
            !awaitingSession.contains { request in
                sample.startDate >= request.startedAt && sample.endDate <= request.latestSessionStart.addingTimeInterval(600)
            }
        }
        let tagged = candidates.map { sample -> StressHRVSample in
            guard sample.measurementMethod == .background,
                  mindful.contains(where: { sample.endDate >= $0.interval.startDate && sample.startDate <= $0.interval.endDate })
            else { return sample }
            var activeMotionRatio: Double?
            for (request, session) in requestedSessions where sample.deviceSource == session.source
                && sample.startDate >= session.interval.startDate && sample.endDate <= session.interval.endDate {
                activeIDs.insert(sample.id)
                activeMotionRatio = session.interval.motionRatio
                if request == latestRequest { latestRequestIDs.insert(sample.id) }
            }
            return StressHRVSample(id: sample.id, startDate: sample.startDate, endDate: sample.endDate,
                                   milliseconds: sample.milliseconds, metric: sample.metric,
                                   deviceSource: sample.deviceSource, measurementMethod: .mindfulBreathe,
                                   signalQuality: sample.signalQuality?.replacingMotionRatio(activeMotionRatio))
        }
        // Merge contiguous/briefly-interrupted asleep stages (<=20 min micro-arousal gap) for clean visual sleep bands & continuous sleep state
        let consolidatedSleep = consolidateSleepIntervals(sleep, maxGapSeconds: 20 * 60)
        let context = StressActivityContext(activeBreathingSampleIDs: activeIDs,
                                           isActivityStateConfirmed: contextComplete,
                                           sleepIntervals: consolidatedSleep, workouts: workouts, mindfulIntervals: mindful.map(\.interval),
                                           stepData: stepDataAvailable ? .available(steps) : .missing)
        let scorer = PhysiologicalStressScorer(calendar: calendar)
        // An old last sample must still be visible with its complete historical baseline,
        // when one is available in the journal.
        let lastPassive = tagged.filter { !activeIDs.contains($0.id) }.map(\.endDate).max()
        let calibrationCutoff = calendar.date(byAdding: .day, value: -29, to: calendar.startOfDay(for: evaluatedAt)) ?? recentCutoff
        let results = scorer.evaluateAll(resultsSince: min(calibrationCutoff, lastPassive ?? calibrationCutoff),
                                         hrvSamples: tagged, heartRates: hr, activityContext: context, evaluatedAt: evaluatedAt)
        let passive = results.filter { !activeIDs.contains($0.hrvSampleID ?? "") }
        var latest = scorer.latestResult(in: passive, evaluatedAt: evaluatedAt)
        let activeRejected = rejected.filter { failure in
            requestedSessions.contains { _, session in
                failure.deviceSource == session.source && failure.startDate >= session.interval.startDate
                    && failure.endDate <= session.interval.endDate
            }
        }
        func qualityFailure(_ failure: StressRejectedHRVSample) -> StressScoreResult {
            StressScoreResult(hrvSampleID: failure.id, score: nil, grade: nil,
                              measuredAt: failure.endDate, status: .insufficientSignalQuality,
                              pairingQuality: nil,
                              isStale: evaluatedAt.timeIntervalSince(failure.endDate) > PhysiologicalStressScorer.Constants.staleReadingThresholdSeconds,
                              pairedHeartRateBPM: nil, hrvMilliseconds: nil, hrvMetric: failure.metric,
                              baseline: nil, diagnostics: nil, measurementStart: failure.startDate,
                              signalQuality: failure.quality)
        }
        if let failure = rejected.filter({ !activeRejected.contains($0) && $0.endDate <= evaluatedAt }).max(by: { $0.endDate < $1.endDate }),
           failure.endDate > (latest.measuredAt ?? .distantPast) {
            latest = qualityFailure(failure)
        }
        let recent = passive.reversed().filter { $0.score != nil && ($0.measuredAt ?? .distantPast) >= recentCutoff }
        let grouped = Dictionary(grouping: recent, by: \.measuredAt)
        let history = grouped.values.map { scorer.latestResult(in: $0, evaluatedAt: evaluatedAt) }
            .sorted { ($0.measuredAt ?? .distantPast) > ($1.measuredAt ?? .distantPast) }
        let active = results.filter { latestRequestIDs.contains($0.hrvSampleID ?? "") }
        var breathingResult = active.isEmpty ? nil : scorer.latestResult(in: active, evaluatedAt: evaluatedAt)
        if let latestRequest, let matched = requestedSessions.first(where: { $0.0 == latestRequest }),
           let failure = activeRejected.filter({
               $0.deviceSource == matched.1.source && $0.startDate >= matched.1.interval.startDate
                   && $0.endDate <= matched.1.interval.endDate && $0.endDate <= evaluatedAt
           }).max(by: { $0.endDate < $1.endDate }),
           failure.endDate > (breathingResult?.measuredAt ?? .distantPast) {
            breathingResult = qualityFailure(failure)
        }
        var snapshot = StressScoreSnapshot(latest: latest, recentScored: Array(history.prefix(24)), evaluatedAt: evaluatedAt,
                                   breathingResult: breathingResult, hasReadFailures: hasReadFailures)
        let unique = Dictionary(hrv.filter { $0.isValid && $0.endDate <= evaluatedAt }.map { ($0.id, $0) },
                                uniquingKeysWith: { first, _ in first })
        snapshot.rawReadings = unique.values.filter { $0.endDate >= recentCutoff }.sorted {
            ($0.endDate, $0.id) < ($1.endDate, $1.id)
        }
        snapshot.rawBaselines = Dictionary(uniqueKeysWithValues: results.compactMap { result -> (String, Double)? in
            guard let id = result.hrvSampleID, let baseline = result.baseline else { return nil }
            return (id, baseline.medianHRV)
        })
        // The raw page can show a matching historical reference even when the
        // current sample has no paired HR. Only compare the same method/source.
        for metric in [StressHRVMetric.recoveryRMSSD, .rmssd, .sdnn] {
            guard let raw = snapshot.rawReadings?.last(where: { $0.metric == metric }),
                  snapshot.rawBaselines?[raw.id] == nil,
                  let target = tagged.first(where: { $0.id == raw.id }) else { continue }
            let day = calendar.startOfDay(for: raw.endDate)
            guard let start = calendar.date(byAdding: .day, value: -28, to: day) else { continue }
            let prior = tagged.filter { $0.isValid && $0.metric == metric && $0.deviceSource == target.deviceSource
                && $0.measurementMethod == target.measurementMethod && $0.endDate >= start && $0.endDate < day }
            let hours = Dictionary(grouping: prior) { calendar.dateInterval(of: .hour, for: $0.endDate)?.start ?? $0.endDate }
            let medians = hours.mapValues { PhysiologicalStressScorer.median($0.map(\.milliseconds)) }
            let bucket = StressCircadianBucket.bucket(for: raw.endDate, calendar: calendar)
            let sameTime = medians.filter { StressCircadianBucket.bucket(for: $0.key, calendar: calendar) == bucket }
            let awakeMedians = bucket == .overnight
                ? medians
                : medians.filter { StressCircadianBucket.bucket(for: $0.key, calendar: calendar) != .overnight }
            for (reference, minCount) in [(sameTime, 10), (awakeMedians, 14), (medians, 20)] where reference.count >= minCount &&
                Set(reference.keys.map { calendar.startOfDay(for: $0) }).count >= 5 {
                snapshot.rawBaselines?[raw.id] = PhysiologicalStressScorer.median(Array(reference.values))
                break
            }
        }
        let pending = awaitingSession.map { StressExplicitActivityInterval(startDate: $0.startedAt, endDate: $0.expiresAt) }
        let engine = StressRealtimeEngine(calendar: calendar)
        let historyOutput = engine.timelineWithHistory(
            hearts: hr,
            results: passive,
            samples: tagged,
            context: context,
            pending: pending,
            now: evaluatedAt,
            lookbackDays: 14
        )
        let realtimeCutoff = evaluatedAt.addingTimeInterval(-86_400)
        snapshot.realtime = historyOutput.points.filter { $0.time >= realtimeCutoff }
        let sleepBandCutoff = evaluatedAt.addingTimeInterval(-2 * 86_400)
        snapshot.recentSleepIntervals = consolidatedSleep.filter {
            $0.endDate >= sleepBandCutoff && $0.startDate <= evaluatedAt
        }
        snapshot.dailySummaries = buildDailySummaries(
            evaluatedAt: evaluatedAt,
            calendar: calendar,
            historyPoints: historyOutput.points,
            dailyQuietHR: historyOutput.dailyQuietHR,
            passiveResults: passive,
            rawReadings: snapshot.rawReadings ?? [],
            rawBaselines: snapshot.rawBaselines ?? [:],
            sleepIntervals: consolidatedSleep
        )
        return snapshot
    }

    /// Merges overlapping or briefly interrupted (`<= maxGapSeconds`) asleep segments into continuous sleep episodes.
    static func consolidateSleepIntervals(_ raw: [StressSleepInterval], maxGapSeconds: TimeInterval = 20 * 60) -> [StressSleepInterval] {
        let valid = raw
            .filter { $0.isAsleep && $0.endDate > $0.startDate }
            .sorted {
                if $0.startDate != $1.startDate { return $0.startDate < $1.startDate }
                return $0.endDate < $1.endDate
            }
        guard !valid.isEmpty else { return [] }
        var merged: [StressSleepInterval] = []
        merged.reserveCapacity(valid.count)
        for seg in valid {
            if let last = merged.last, seg.startDate.timeIntervalSince(last.endDate) <= maxGapSeconds {
                merged[merged.count - 1] = StressSleepInterval(
                    startDate: last.startDate,
                    endDate: max(last.endDate, seg.endDate),
                    isAsleep: true
                )
            } else {
                merged.append(StressSleepInterval(startDate: seg.startDate, endDate: seg.endDate, isAsleep: true))
            }
        }
        return merged
    }

    private static func localDayKey(for dayStart: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: dayStart)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private static func preferredPrimaryMetric(
        rawReadings: [StressHRVSample],
        passiveResults: [StressScoreResult],
        calendar: Calendar
    ) -> StressHRVMetric? {
        let order: [StressHRVMetric] = [.recoveryRMSSD, .rmssd, .sdnn]
        for metric in order {
            let days = Set(rawReadings.filter { $0.metric == metric }.map { calendar.startOfDay(for: $0.endDate) })
            if days.count >= 3 { return metric }
        }
        if let latestScoredMetric = passiveResults.last(where: { $0.score != nil })?.hrvMetric {
            return latestScoredMetric
        }
        return rawReadings.last?.metric
    }

    private static func buildDailySummaries(
        evaluatedAt: Date,
        calendar: Calendar,
        historyPoints: [StressTrendPoint],
        dailyQuietHR: [Date: StressRealtimeEngine.DailyQuietHR],
        passiveResults: [StressScoreResult],
        rawReadings: [StressHRVSample],
        rawBaselines: [String: Double],
        sleepIntervals: [StressSleepInterval]
    ) -> [StressDaySummary] {
        let todayStart = calendar.startOfDay(for: evaluatedAt)
        let summaryStart = calendar.date(byAdding: .day, value: -29, to: todayStart) ?? todayStart
        let intradayStart = calendar.date(byAdding: .day, value: -13, to: todayStart) ?? todayStart
        let primaryMetric = preferredPrimaryMetric(rawReadings: rawReadings, passiveResults: passiveResults, calendar: calendar)

        // Deduplicate passive scored results by HRV sample ID (deterministic order)
        let scoredPassiveByID = Dictionary(
            passiveResults.compactMap { res -> (String, StressScoreResult)? in
                guard res.score != nil, let id = res.hrvSampleID, let m = res.measuredAt, m <= evaluatedAt else { return nil }
                return (id, res)
            },
            uniquingKeysWith: { first, _ in first }
        )
        let scoredPassive = scoredPassiveByID.values.sorted {
            let t0 = $0.measuredAt ?? .distantPast
            let t1 = $1.measuredAt ?? .distantPast
            if t0 != t1 { return t0 > t1 }
            return ($0.hrvSampleID ?? "") < ($1.hrvSampleID ?? "")
        }

        let pointsByDay = Dictionary(grouping: historyPoints) { calendar.startOfDay(for: $0.time) }
        let measuredByDay = Dictionary(grouping: scoredPassive) { calendar.startOfDay(for: $0.measuredAt ?? evaluatedAt) }
        let rawByDay = Dictionary(grouping: rawReadings) { calendar.startOfDay(for: $0.endDate) }

        var activeDays = Set<Date>()
        for d in pointsByDay.keys where d >= summaryStart && d <= todayStart { activeDays.insert(d) }
        for d in measuredByDay.keys where d >= summaryStart && d <= todayStart { activeDays.insert(d) }
        for d in rawByDay.keys where d >= summaryStart && d <= todayStart { activeDays.insert(d) }
        for d in dailyQuietHR.keys where d >= summaryStart && d <= todayStart { activeDays.insert(d) }
        if !activeDays.isEmpty {
            activeDays.insert(todayStart)
        }

        let sortedDays = activeDays.sorted(by: >)
        let cadenceMinutes = Int(StressRealtimeEngine.cadence / 60)

        return sortedDays.map { dayStart in
            let nextDayStart = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
            let dayPoints = (pointsByDay[dayStart] ?? []).sorted { $0.time < $1.time }
            let scoredPoints = dayPoints.filter { $0.score != nil }
            let dayMeasured = measuredByDay[dayStart] ?? []

            let allSamples: [(time: Date, score: Int, isSleeping: Bool)] = !scoredPoints.isEmpty
                ? scoredPoints.compactMap { pt in pt.score.map { (pt.time, $0, pt.isSleeping) } }
                : dayMeasured.compactMap { res in
                    guard let s = res.score, let t = res.measuredAt else { return nil }
                    return (t, s, res.isSleeping)
                }

            let awakeSamples = allSamples.filter { !$0.isSleeping }
            let sleepSamples = allSamples.filter { $0.isSleeping }
            // Option B: Daily stress headline & zone distribution reflect awake stress (falling back to allSamples only before any awake reading arrives today).
            let primarySamples = !awakeSamples.isEmpty ? awakeSamples : allSamples
            let primaryScores = primarySamples.map(\.score)

            let averageScore: Int? = primaryScores.isEmpty
                ? nil
                : Int((Double(primaryScores.reduce(0, +)) / Double(primaryScores.count)).rounded())

            let sleepScores = sleepSamples.map(\.score)
            let sleepAverageScore: Int? = sleepScores.isEmpty
                ? nil
                : Int((Double(sleepScores.reduce(0, +)) / Double(sleepScores.count)).rounded())

            // Full 24h peak & min envelope matches the 24h continuous curve
            let peakPool = !awakeSamples.isEmpty ? awakeSamples : allSamples
            let peakEntry = peakPool.max { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score < rhs.score }
                return lhs.time < rhs.time
            } ?? allSamples.max { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score < rhs.score }
                return lhs.time < rhs.time
            }
            let minScore = allSamples.map(\.score).min()

            var lowCount = 0
            var dailyCount = 0
            var slightlyHighCount = 0
            var highCount = 0
            var veryHighCount = 0
            for s in primaryScores {
                switch StressGrade.from(score: s) {
                case .low: lowCount += 1
                case .daily: dailyCount += 1
                case .slightlyHigh: slightlyHighCount += 1
                case .high: highCount += 1
                case .veryHigh: veryHighCount += 1
                }
            }

            let elevatedMinutes: Int
            let calmMinutes: Int
            if !scoredPoints.isEmpty {
                elevatedMinutes = (slightlyHighCount + highCount + veryHighCount) * cadenceMinutes
                calmMinutes = lowCount * cadenceMinutes
            } else {
                elevatedMinutes = 0
                calmMinutes = 0
            }

            func bucketAvg(_ bucket: StressCircadianBucket) -> Int? {
                let vals = allSamples.filter { StressCircadianBucket.bucket(for: $0.time, calendar: calendar) == bucket }.map(\.score)
                guard !vals.isEmpty else { return nil }
                return Int((Double(vals.reduce(0, +)) / Double(vals.count)).rounded())
            }

            // Clip consolidated sleep intervals to [dayStart, min(nextDayStart, evaluatedAt)]
            let daySleepBoundEnd = min(nextDayStart, evaluatedAt)
            let clippedSleep: [StressSleepInterval] = sleepIntervals.compactMap { seg in
                let s = max(dayStart, seg.startDate)
                let e = min(daySleepBoundEnd, seg.endDate)
                guard e > s else { return nil }
                return StressSleepInterval(startDate: s, endDate: e, isAsleep: true)
            }
            let sleepMinutes = Int((clippedSleep.reduce(0.0) { $0 + $1.endDate.timeIntervalSince($1.startDate) } / 60.0).rounded())

            // Consistent HRV metric median & baseline for this day (prefer awake samples if available so daytime corridor matches)
            let dayRaw = rawByDay[dayStart] ?? []
            let metricSamples: [StressHRVSample]
            let chosenMetric: StressHRVMetric?
            if let primaryMetric {
                let matching = dayRaw.filter { $0.metric == primaryMetric }
                if !matching.isEmpty {
                    metricSamples = matching
                    chosenMetric = primaryMetric
                } else {
                    metricSamples = []
                    chosenMetric = nil
                }
            } else {
                metricSamples = []
                chosenMetric = nil
            }
            let medianHRV: Double? = metricSamples.isEmpty
                ? nil
                : PhysiologicalStressScorer.median(metricSamples.map(\.milliseconds))
            let awakeMeasured = dayMeasured.filter { !$0.isSleeping }
            let baselinePool = awakeMeasured.isEmpty ? dayMeasured : awakeMeasured
            let hrvBaseline: Double? = baselinePool.compactMap { $0.baseline?.medianHRV }.first
                ?? {
                    let bs = metricSamples.compactMap { rawBaselines[$0.id] }
                    return bs.isEmpty ? nil : PhysiologicalStressScorer.median(bs)
                }()

            // Quiet / paired heart rate median & baseline (awake quiet HR first)
            let quietHR = dailyQuietHR[dayStart]
            let pairedHRs = baselinePool.compactMap(\.pairedHeartRateBPM)
            let medianRestingHR: Double? = quietHR?.medianBPM ?? (pairedHRs.isEmpty ? nil : PhysiologicalStressScorer.median(pairedHRs))
            let measuredHRBaselines = baselinePool.compactMap { $0.baseline?.medianHR }
            let restingHRBaseline: Double? = quietHR?.baselineBPM ?? (measuredHRBaselines.isEmpty ? nil : PhysiologicalStressScorer.median(measuredHRBaselines))

            let keepIntraday = dayStart >= intradayStart
            return StressDaySummary(
                id: localDayKey(for: dayStart, calendar: calendar),
                dayStart: dayStart,
                averageScore: averageScore,
                peakScore: peakEntry?.score,
                peakTime: peakEntry?.time,
                minScore: minScore,
                elevatedMinutes: elevatedMinutes,
                calmMinutes: calmMinutes,
                lowCount: lowCount,
                dailyCount: dailyCount,
                slightlyHighCount: slightlyHighCount,
                highCount: highCount,
                veryHighCount: veryHighCount,
                measuredCount: dayMeasured.count,
                medianHRV: medianHRV,
                hrvBaseline: hrvBaseline,
                hrvMetric: chosenMetric,
                medianRestingHR: medianRestingHR,
                restingHRBaseline: restingHRBaseline,
                overnightAvg: bucketAvg(.overnight),
                morningAvg: bucketAvg(.morning),
                daytimeAvg: bucketAvg(.daytime),
                eveningAvg: bucketAvg(.evening),
                intradayPoints: keepIntraday ? dayPoints : [],
                measuredResults: keepIntraday ? Array(dayMeasured.prefix(32)) : [],
                sleepAverageScore: sleepAverageScore,
                sleepMinutes: sleepMinutes,
                sleepIntervals: keepIntraday ? clippedSleep : []
            )
        }
    }
}

struct StressTrendPoint: Codable, Equatable, Sendable, Identifiable {
    enum Kind: String, Codable {
        case measured = "HRV 实测"
        case blended = "心率＋近期 HRV 估算" // Stored by older builds.
        case calibrated = "实时压力 · 历史 HRV 校准"
        case heart = "仅心率估算"
        case gap = "等待安静样本"
    }
    let time: Date
    let score: Int?
    let kind: Kind
    var referenceTime: Date?
    var allDay = false
    var source: String?
    var verifiedStill: Bool?
    var windowStart: Date?
    var reason: String?
    var isSleeping = false
    var id: Date { time }
    var slot: Int { StressRealtimeEngine.slot(for: time) }
    var isActivityExcluded: Bool { kind == .gap && reason == "活动中" }
    var canSupportAlert: Bool {
        !isSleeping && (kind == .calibrated || kind == .heart) && verifiedStill == true && source != nil && windowStart != nil
    }
    var lifetime: TimeInterval { kind == .measured ? 900 : 720 }
}

struct StressRealtimeEngine {
    let calendar: Calendar
    private struct Window {
        let time: Date
        let bpm: Double?
        let verifiedStill: Bool
        let isSleeping: Bool
        let activityExcluded: Bool
    }
    private struct Baseline {
        let center: Double
        let scale: Double
        let allDay: Bool
    }
    private struct Pair {
        let time: Date
        let bpm: Double
        let hrv: Double
        let metric: StressHRVMetric
        let source: String
        let isSleeping: Bool
    }

    static let cadence: TimeInterval = 6 * 60

    static func slot(for date: Date) -> Int {
        Int(floor(date.timeIntervalSince1970 / cadence))
    }

    static func estimate(
        heartDeviation: Double,
        hrvResponse: Double?,
        recentMeasuredU: Double? = nil,
        recencyWeight: Double = 0.0
    ) -> Int {
        let clampedHR = max(-3.0, min(3.0, heartDeviation))
        // Dampen moderate positive HR-only excursions (talking / digestion / posture) while letting genuine
        // high-confidence autonomic elevation (>= +2.0 SD) and nocturnal parasympathetic drops pass cleanly.
        let shrunkHR: Double
        if clampedHR <= 0 {
            shrunkHR = clampedHR * 0.92
        } else if clampedHR < 1.8 {
            shrunkHR = clampedHR * 0.72
        } else if clampedHR < 2.6 {
            let ramp = (clampedHR - 1.8) / 0.8
            shrunkHR = clampedHR * (0.72 + 0.24 * ramp)
        } else {
            shrunkHR = clampedHR * 0.96
        }

        let clampedResp = hrvResponse.map { max(-3.0, min(3.0, $0)) }
        let baseU = clampedResp.map { 0.78 * shrunkHR + 0.22 * $0 } ?? shrunkHR
        let w = min(0.42, max(0.0, recencyWeight))
        let u: Double
        if let recentMeasuredU, w > 0 {
            u = (1.0 - w) * baseU + w * recentMeasuredU
        } else {
            u = baseU
        }
        return min(100, max(1, Int(PhysiologicalStressScorer.interpolateScore(u: u).rounded())))
    }

    struct DailyQuietHR: Equatable, Sendable {
        let medianBPM: Double
        let baselineBPM: Double?
    }

    struct TimelineOutput {
        let points: [StressTrendPoint]
        let dailyQuietHR: [Date: DailyQuietHR]
    }

    func timeline(hearts: [StressHeartRateSample], results: [StressScoreResult], samples: [StressHRVSample] = [],
                  context: StressActivityContext, pending: [StressExplicitActivityInterval], now: Date) -> [StressTrendPoint] {
        timelineWithHistory(
            hearts: hearts,
            results: results,
            samples: samples,
            context: context,
            pending: pending,
            now: now,
            lookbackSeconds: 86_400
        ).points
    }

    func timelineWithHistory(
        hearts: [StressHeartRateSample],
        results: [StressScoreResult],
        samples: [StressHRVSample] = [],
        context: StressActivityContext,
        pending: [StressExplicitActivityInterval],
        now: Date,
        lookbackDays: Int
    ) -> TimelineOutput {
        let todayStart = calendar.startOfDay(for: now)
        let startDay = calendar.date(byAdding: .day, value: -(max(1, lookbackDays) - 1), to: todayStart) ?? now.addingTimeInterval(-86_400)
        let lookbackSeconds = max(86_400, now.timeIntervalSince(startDay))
        return timelineWithHistory(
            hearts: hearts,
            results: results,
            samples: samples,
            context: context,
            pending: pending,
            now: now,
            lookbackSeconds: lookbackSeconds
        )
    }

    private func timelineWithHistory(
        hearts: [StressHeartRateSample],
        results: [StressScoreResult],
        samples: [StressHRVSample],
        context: StressActivityContext,
        pending: [StressExplicitActivityInterval],
        now: Date,
        lookbackSeconds: TimeInterval
    ) -> TimelineOutput {
        let cutoff = now.addingTimeInterval(-lookbackSeconds)
        var points: [Date: StressTrendPoint] = [:]
        var dailyQuietHR: [Date: DailyQuietHR] = [:]
        let scorer = PhysiologicalStressScorer(calendar: calendar)
        func offer(_ point: StressTrendPoint) {
            if let old = points[point.time] {
                func rank(_ p: StressTrendPoint) -> Int {
                    switch p.kind { case .measured: 3; case .calibrated, .blended: 2; case .heart: 1; case .gap: 0 }
                }
                if rank(old) >= rank(point) { return }
            }
            points[point.time] = point
        }
        let byID = Dictionary(samples.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let pairs = results.compactMap { result -> Pair? in
            guard result.pairingQuality == .inWindow, (result.score != nil || result.status == .buildingBaseline),
                  let id = result.hrvSampleID, let sample = byID[id], sample.measurementMethod == .background,
                  let bpm = result.pairedHeartRateBPM,
                  sample.isValid else { return nil }
            return Pair(time: sample.endDate, bpm: bpm, hrv: log(sample.milliseconds),
                        metric: sample.metric, source: sample.deviceSource, isSleeping: result.isSleeping)
        }
        for result in results where (result.measuredAt ?? .distantPast) >= cutoff {
            guard let t = result.measuredAt, t <= now else { continue }
            if let score = result.score {
                offer(StressTrendPoint(time: t, score: score, kind: .measured, isSleeping: result.isSleeping))
            } else {
                offer(StressTrendPoint(time: t, score: nil, kind: .gap, reason: result.status.label, isSleeping: result.isSleeping))
            }
        }
        guard context.isActivityStateConfirmed, case let .available(steps) = context.stepData else {
            if let t = hearts.filter({ $0.isValid && $0.endDate >= cutoff && $0.endDate <= now }).map(\.endDate).max() {
                offer(.init(time: t, score: nil, kind: .gap, reason: "部分健康数据暂不可读"))
            }
            return TimelineOutput(points: points.values.sorted { $0.time < $1.time }, dailyQuietHR: dailyQuietHR)
        }
        let asleepIntervals = context.sleepIntervals.filter { $0.isAsleep && $0.endDate >= $0.startDate }
        let sleepIndex = StressWindowIndex(asleepIntervals, start: \.startDate, end: \.endDate)
        var exclusions = pending + context.explicitActivityIntervals
        for session in context.mindfulIntervals {
            exclusions.append(.init(startDate: session.startDate, endDate: session.endDate))
        }
        for workout in context.workouts {
            exclusions.append(.init(startDate: workout.startDate, endDate: workout.endDate.addingTimeInterval(
                workout.hasReliableHighIntensityRecord ? 3600 : 1800)))
        }
        let blocked = StressWindowIndex(exclusions, start: \.startDate, end: \.endDate)
        let stepIndex = StressWindowIndex(steps, start: \.startDate, end: \.endDate)
        let devices = Dictionary(grouping: hearts.filter { $0.isValid && $0.endDate <= now }, by: \.deviceSource)
        var realtimeSlots: [Int: StressTrendPoint] = [:]
        var dailyQuietSamplesByDay: [Date: [Double]] = [:]
        var dailyBaselineSamplesByDay: [Date: [Double]] = [:]
        let summaryHorizonStart = calendar.date(byAdding: .day, value: -29, to: calendar.startOfDay(for: now)) ?? cutoff
        for source in devices.keys.sorted() {
            guard let readings = devices[source] else { continue }
            let unique = Dictionary(readings.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let minutes = Dictionary(grouping: unique.values) { Int(floor($0.endDate.timeIntervalSince1970 / 60)) }
            let hrIndex = StressWindowIndex(Array(unique.values), start: \.startDate, end: \.endDate)
            var windows: [Window] = []
            var hourly: [Date: Window] = [:]
            var hourlySleep: [Date: Window] = [:]
            for minute in minutes.keys.sorted() {
                guard let t = minutes[minute]?.map(\.endDate).max() else { continue }
                let start = t.addingTimeInterval(-300)
                let extendedStepStart = t.addingTimeInterval(-600)
                let cooldownStart = t.addingTimeInterval(-180)
                let rows = hrIndex.overlapping(start, t).filter { $0.endDate <= t && $0.startDate >= start }
                let localSteps = stepIndex.overlapping(extendedStepStart, t)
                // Strict 60s sleep overlap so waking up & standing out of bed isn't mis-scored as sleeping for 5 minutes.
                let inSleep = !sleepIndex.overlapping(t.addingTimeInterval(-60), t).isEmpty
                let groups = Dictionary(grouping: rows) { Int(floor($0.endDate.timeIntervalSince1970 / 60)) }
                let verified = !rows.isEmpty && rows.allSatisfy { $0.motionContext == .sedentary }
                let steps5m = scorer.sumSteps(inWindowStart: start, windowEnd: t, samples: localSteps)
                let steps10m = scorer.sumSteps(inWindowStart: extendedStepStart, windowEnd: t, samples: localSteps)
                let stepsCooldown = scorer.sumSteps(inWindowStart: cooldownStart, windowEnd: t, samples: localSteps)
                let hasActiveHR = rows.contains { $0.motionContext == .active }
                let isBlocked = !blocked.overlapping(start, t).isEmpty
                let isMotionExcluded = isBlocked || hasActiveHR || steps5m >= 15 || steps10m >= 35 || stepsCooldown >= 10

                let quietAwake = !inSleep
                    && !isMotionExcluded
                    && (groups.count >= 2 || verified)
                    && (rows.contains { $0.motionContext == .sedentary } || !localSteps.isEmpty || groups.count >= 2)
                let quietSleep = inSleep
                    && !isMotionExcluded
                    && !rows.isEmpty
                let quiet = quietAwake || quietSleep
                let bpm: Double? = quiet ? {
                    let perMinute = groups.values.map { minuteRows -> Double in
                        let sed = minuteRows.filter { $0.motionContext == .sedentary }
                        return PhysiologicalStressScorer.median((sed.isEmpty ? minuteRows : sed).map(\.bpm))
                    }
                    return PhysiologicalStressScorer.median(perMinute)
                }() : nil
                let window = Window(
                    time: t,
                    bpm: bpm,
                    verifiedStill: verified,
                    isSleeping: inSleep,
                    activityExcluded: !quiet && !rows.isEmpty && isMotionExcluded
                )
                if t >= cutoff { windows.append(window) }
                guard quiet, let hour = calendar.dateInterval(of: .hour, for: t) else { continue }
                let mid = hour.start.addingTimeInterval(hour.duration / 2)
                if inSleep {
                    if let old = hourlySleep[hour.start], abs(old.time.timeIntervalSince(mid)) <= abs(t.timeIntervalSince(mid)) { continue }
                    hourlySleep[hour.start] = window
                } else {
                    if let old = hourly[hour.start], abs(old.time.timeIntervalSince(mid)) <= abs(t.timeIntervalSince(mid)) { continue }
                    hourly[hour.start] = window
                }
            }
            let awakeSourcePairs = pairs.filter { $0.source == source && !$0.isSleeping }
            let measuredAnchors: [(time: Date, u: Double, isSleeping: Bool)] = results.compactMap { res in
                guard let t = res.measuredAt, let diag = res.diagnostics,
                      res.baseline?.deviceSource == source, res.score != nil else { return nil }
                return (t, diag.u, res.isSleeping)
            }.sorted { $0.time < $1.time }
            var baseCache: [Date: [StressCircadianBucket: Baseline]] = [:]
            var responseCache: [Date: [StressCircadianBucket: Double]] = [:]
            var unifiedAwakeBaseCache: [Date: Baseline] = [:]
            var unifiedAwakeResponseCache: [Date: Double] = [:]
            var slotPoints: [Int: StressTrendPoint] = [:]
            func buildDayBaseline(for day: Date) {
                guard baseCache[day] == nil else { return }
                let begin = calendar.date(byAdding: .day, value: -28, to: day)!
                let prior = hourly.values.filter { $0.time >= begin && $0.time < day }
                func baseline(_ sample: [Window], minCount: Int = 30, minDays: Int = 7, allDay: Bool) -> Baseline? {
                    guard sample.count >= minCount, Set(sample.map { calendar.startOfDay(for: $0.time) }).count >= minDays else { return nil }
                    let values = sample.compactMap(\.bpm)
                    let center = PhysiologicalStressScorer.median(values)
                    let minScale = PhysiologicalStressScorer.Constants.minHRScale
                    return Baseline(center: center, scale: max(minScale, 1.4826 * PhysiologicalStressScorer.mad(values, median: center)), allDay: allDay)
                }
                let awakePrior = prior.filter { StressCircadianBucket.bucket(for: $0.time, calendar: calendar) != .overnight }
                let sleepPrior = Array(hourlySleep.values.filter { $0.time >= begin && $0.time < day })
                let awakeFallback = baseline(awakePrior, minCount: 20, minDays: 6, allDay: true)
                    ?? baseline(prior, minCount: 16, minDays: 4, allDay: true)
                    ?? baseline(prior + sleepPrior, minCount: 12, minDays: 3, allDay: true)
                let overnightFallback = awakeFallback ?? baseline(prior, allDay: true)
                var table: [StressCircadianBucket: Baseline] = [:]
                for bucket in StressCircadianBucket.allCases {
                    let same = prior.filter { StressCircadianBucket.bucket(for: $0.time, calendar: calendar) == bucket }
                    let ref = bucket == .overnight ? overnightFallback : awakeFallback
                    if let fullBucket = baseline(same, minCount: 24, minDays: 6, allDay: false) {
                        if let ref {
                            // Shrink circadian bucket gently toward unified awake anchor so bucket transitions stay seamless.
                            let blendedCenter = ref.center * 0.35 + fullBucket.center * 0.65
                            let blendedScale = max(PhysiologicalStressScorer.Constants.minHRScale, ref.scale * 0.35 + fullBucket.scale * 0.65)
                            table[bucket] = Baseline(center: blendedCenter, scale: blendedScale, allDay: false)
                        } else {
                            table[bucket] = fullBucket
                        }
                    } else if let ref, let partial = baseline(same, minCount: 12, minDays: 5, allDay: false) {
                        let w = min(0.65, Double(same.count) / 36.0)
                        let blendedCenter = ref.center + (partial.center - ref.center) * w
                        let blendedScale = max(PhysiologicalStressScorer.Constants.minHRScale, ref.scale + (partial.scale - ref.scale) * w)
                        table[bucket] = Baseline(center: blendedCenter, scale: blendedScale, allDay: false)
                    } else {
                        table[bucket] = ref
                    }
                }
                baseCache[day] = table
                let pairHistory = awakeSourcePairs.filter { $0.time >= begin && $0.time < day }
                let awakePairHistory = pairHistory.filter { StressCircadianBucket.bucket(for: $0.time, calendar: calendar) != .overnight }
                var responses: [StressCircadianBucket: Double] = [:]
                for (bucket, base) in table {
                    let sameTime = pairHistory.filter { StressCircadianBucket.bucket(for: $0.time, calendar: calendar) == bucket }
                    let fallbackPool = bucket == .overnight ? pairHistory : (awakePairHistory.count >= 12 ? awakePairHistory : pairHistory)
                    responses[bucket] = responseSlope(sameTime, baseline: base) ?? responseSlope(fallbackPool, baseline: base)
                }
                responseCache[day] = responses

                // Unified awake resting anchor used during sleep so deep sleep naturally registers 4%–15% low physiological load.
                if let unifiedBase = awakeFallback {
                    unifiedAwakeBaseCache[day] = unifiedBase
                    let pool = awakePairHistory.count >= 12 ? awakePairHistory : pairHistory
                    unifiedAwakeResponseCache[day] = responseSlope(pool, baseline: unifiedBase)
                }
            }

            // Aggregate all quiet minute readings per 6-minute slot (lower-40th percentile rejects upward motion/posture glitches).
            let windowsBySlot = Dictionary(grouping: windows) { Self.slot(for: $0.time) }
            struct RawSlotEval {
                let slot: Int
                let time: Date
                let score: Int?
                let kind: StressTrendPoint.Kind
                let allDay: Bool
                let verifiedStill: Bool
                let isSleeping: Bool
                let reason: String?
            }
            var rawEvaluations: [RawSlotEval] = []
            rawEvaluations.reserveCapacity(windowsBySlot.count)

            for slot in windowsBySlot.keys.sorted() {
                guard let slotWins = windowsBySlot[slot], !slotWins.isEmpty else { continue }
                let quietWins = slotWins.filter { $0.bpm != nil }
                if quietWins.isEmpty {
                    let lastWin = slotWins.last!
                    let wasActivity = slotWins.contains(where: \.activityExcluded)
                    rawEvaluations.append(RawSlotEval(
                        slot: slot,
                        time: lastWin.time,
                        score: nil,
                        kind: .gap,
                        allDay: false,
                        verifiedStill: false,
                        isSleeping: lastWin.isSleeping,
                        reason: wasActivity ? "活动中" : nil
                    ))
                    continue
                }

                let sortedBPMs = quietWins.compactMap(\.bpm).sorted()
                let slotBPM: Double = {
                    if sortedBPMs.count >= 3 {
                        let idx40 = max(0, min(sortedBPMs.count - 1, Int(floor(Double(sortedBPMs.count - 1) * 0.40))))
                        return sortedBPMs[idx40]
                    }
                    return PhysiologicalStressScorer.median(sortedBPMs)
                }()
                let t = quietWins.last!.time
                let slotSleeping = quietWins.filter(\.isSleeping).count * 2 >= quietWins.count
                let slotVerified = quietWins.contains(where: \.verifiedStill)
                let day = calendar.startOfDay(for: t)
                buildDayBaseline(for: day)

                let resolvedBase: Baseline?
                let resolvedSlope: Double?
                if slotSleeping {
                    resolvedBase = unifiedAwakeBaseCache[day]
                    resolvedSlope = unifiedAwakeResponseCache[day]
                } else {
                    let bucket = StressCircadianBucket.bucket(for: t, calendar: calendar)
                    resolvedBase = baseCache[day]?[bucket]
                    resolvedSlope = responseCache[day]?[bucket]
                }
                guard let base = resolvedBase else {
                    rawEvaluations.append(RawSlotEval(
                        slot: slot,
                        time: t,
                        score: nil,
                        kind: .gap,
                        allDay: false,
                        verifiedStill: false,
                        isSleeping: slotSleeping,
                        reason: "正在建立静息心率基线"
                    ))
                    continue
                }

                let a = max(-3.0, min(3.0, (slotBPM - base.center) / base.scale))
                let response = resolvedSlope.map { a * $0 }

                // Smoothly anchor toward the most recent valid measured HRV reading within 75 min in the same sleep/awake state
                var recentU: Double? = nil
                var recencyW = 0.0
                if a < 2.0, let anchor = measuredAnchors.last(where: {
                    $0.isSleeping == slotSleeping && $0.time <= t && t.timeIntervalSince($0.time) <= 4500
                }) {
                    let age = max(0, t.timeIntervalSince(anchor.time))
                    recentU = anchor.u
                    recencyW = 0.38 * exp(-age / 2700.0)
                }

                let score = Self.estimate(
                    heartDeviation: a,
                    hrvResponse: response,
                    recentMeasuredU: recentU,
                    recencyWeight: recencyW
                )
                rawEvaluations.append(RawSlotEval(
                    slot: slot,
                    time: t,
                    score: score,
                    kind: response == nil ? .heart : .calibrated,
                    allDay: base.allDay,
                    verifiedStill: slotVerified,
                    isSleeping: slotSleeping,
                    reason: nil
                ))
            }

            // Edge-preserving 3-slot temporal smoothing across contiguous quiet slots (never crosses activity gaps;
            // preserves genuine high-confidence seated acute stress spikes while removing single-sample jitter).
            let maxNeighborGap: TimeInterval = 18 * 60
            for idx in rawEvaluations.indices {
                let cur = rawEvaluations[idx]
                guard let sCur = cur.score else {
                    slotPoints[cur.slot] = .init(
                        time: cur.time,
                        score: nil,
                        kind: .gap,
                        source: source,
                        reason: cur.reason,
                        isSleeping: cur.isSleeping
                    )
                    continue
                }

                let prevScore: Int? = {
                    guard idx > 0 else { return nil }
                    let p = rawEvaluations[idx - 1]
                    guard let ps = p.score, cur.time.timeIntervalSince(p.time) <= maxNeighborGap else { return nil }
                    return ps
                }()
                let nextScore: Int? = {
                    guard idx + 1 < rawEvaluations.count else { return nil }
                    let n = rawEvaluations[idx + 1]
                    guard let ns = n.score, n.time.timeIntervalSince(cur.time) <= maxNeighborGap else { return nil }
                    return ns
                }()

                let smoothedScore: Int
                if let p = prevScore, let n = nextScore {
                    let nbrAvg = 0.5 * Double(p + n)
                    let isVerifiedSpike = sCur >= 50 && cur.verifiedStill && (Double(sCur) - nbrAvg) >= 18.0
                    let wCenter = isVerifiedSpike ? 0.80 : 0.56
                    let wSide = (1.0 - wCenter) * 0.5
                    smoothedScore = min(100, max(1, Int((wSide * Double(p) + wCenter * Double(sCur) + wSide * Double(n)).rounded())))
                } else if let nbr = prevScore ?? nextScore {
                    let isVerifiedSpike = sCur >= 50 && cur.verifiedStill && (Double(sCur) - Double(nbr)) >= 18.0
                    let wCenter = isVerifiedSpike ? 0.85 : 0.70
                    smoothedScore = min(100, max(1, Int((wCenter * Double(sCur) + (1.0 - wCenter) * Double(nbr)).rounded())))
                } else {
                    smoothedScore = sCur
                }

                slotPoints[cur.slot] = .init(
                    time: cur.time,
                    score: smoothedScore,
                    kind: cur.kind,
                    allDay: cur.allDay,
                    source: source,
                    verifiedStill: cur.verifiedStill,
                    windowStart: cur.time.addingTimeInterval(-300),
                    isSleeping: cur.isSleeping
                )
            }
            // Collect per-day quiet HR medians & baselines over the 30-day summary horizon
            let hourlyByDay = Dictionary(grouping: hourly.values.filter { $0.time >= summaryHorizonStart }) {
                calendar.startOfDay(for: $0.time)
            }
            for day in hourlyByDay.keys.sorted() {
                guard let dayWindows = hourlyByDay[day] else { continue }
                let awake = dayWindows.filter { StressCircadianBucket.bucket(for: $0.time, calendar: calendar) != .overnight }
                let chosen = awake.isEmpty ? dayWindows : awake
                let bpms = chosen.compactMap(\.bpm)
                guard !bpms.isEmpty else { continue }
                dailyQuietSamplesByDay[day, default: []].append(PhysiologicalStressScorer.median(bpms))
                buildDayBaseline(for: day)
                if let refCenter = baseCache[day]?[.daytime]?.center ?? baseCache[day]?[.morning]?.center ?? baseCache[day]?[.evening]?.center {
                    dailyBaselineSamplesByDay[day, default: []].append(refCenter)
                }
            }
            for (slot, point) in slotPoints {
                if let existing = realtimeSlots[slot], existing.time > point.time { continue }
                realtimeSlots[slot] = point
            }
        }
        for day in dailyQuietSamplesByDay.keys.sorted() {
            guard let samples = dailyQuietSamplesByDay[day], !samples.isEmpty else { continue }
            let med = PhysiologicalStressScorer.median(samples)
            let base = dailyBaselineSamplesByDay[day].flatMap { $0.isEmpty ? nil : PhysiologicalStressScorer.median($0) }
            dailyQuietHR[day] = DailyQuietHR(medianBPM: med, baselineBPM: base)
        }
        realtimeSlots.values.forEach(offer)
        return TimelineOutput(points: points.values.sorted { $0.time < $1.time }, dailyQuietHR: dailyQuietHR)
    }

    /// Fit a small, shrunk within-person response using paired historical values.
    /// Each fit uses one HRV metric and at most one record per hour.
    private func responseSlope(_ pairs: [Pair], baseline: Baseline) -> Double? {
        for metric in [StressHRVMetric.recoveryRMSSD, .rmssd, .sdnn] {
            let groups = Dictionary(grouping: pairs.filter { $0.metric == metric }) {
                calendar.dateInterval(of: .hour, for: $0.time)?.start ?? $0.time
            }
            guard groups.count >= 12, Set(groups.keys.map { calendar.startOfDay(for: $0) }).count >= 5 else { continue }
            let hourly = groups.keys.sorted().compactMap { hour -> (Double, Double)? in
                guard let records = groups[hour] else { return nil }
                return (PhysiologicalStressScorer.median(records.map(\.bpm)), PhysiologicalStressScorer.median(records.map(\.hrv)))
            }
            let medianHRV = PhysiologicalStressScorer.median(hourly.map { $0.1 })
            let scale = max(PhysiologicalStressScorer.Constants.minLnHRVScale, 1.4826 * PhysiologicalStressScorer.mad(hourly.map { $0.1 }, median: medianHRV))
            let medianHR = PhysiologicalStressScorer.median(hourly.map { $0.0 })
            var product = 0.0
            var power = 8.0
            for (bpm, hrv) in hourly {
                let a = min(3, max(-3, (bpm - medianHR) / baseline.scale))
                let b = min(3, max(-3, (medianHRV - hrv) / scale))
                product += a * b
                power += a * a
            }
            return max(0, min(0.85, product / power))
        }
        return nil
    }

}
