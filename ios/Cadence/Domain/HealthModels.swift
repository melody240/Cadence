import Foundation

enum HealthModule: String, CaseIterable, Identifiable, Hashable, Sendable {
    case running
    case sleep
    case stress

    var id: String { rawValue }

    var title: String {
        switch self {
        case .running: "跑步"
        case .sleep: "睡眠"
        case .stress: "压力"
        }
    }

    var subtitle: String {
        switch self {
        case .running: "跑步记录与趋势"
        case .sleep: "睡眠评分、欠睡与恢复"
        case .stress: "日常压力与心率变异性"
        }
    }

    var systemImage: String {
        switch self {
        case .running: "figure.run"
        case .sleep: "bed.double.fill"
        case .stress: "waveform.path.ecg"
        }
    }

    var permissionSummary: String {
        switch self {
        case .running: "仅请求只读访问系统「体能训练（跑步）」与「步行+跑步距离」。"
        case .sleep: "仅请求只读访问睡眠分期及夜间心率、HRV、呼吸率与腕温等恢复数据。"
        case .stress: "仅请求只读访问用于计算个人压力评分的系统健康数据。"
        }
    }
}

enum HealthLoadState<Value: Equatable>: Equatable {
    case idle
    case needsAuthorization
    case loading
    case unsupported(String)
    case loaded(Value)
    case failed(String)
}

// MARK: - Running & Daily Check-In

struct RunningWorkoutRecord: Identifiable, Equatable, Sendable {
    let id: UUID
    let startDate: Date
    let endDate: Date
    let duration: TimeInterval
    let distanceMeters: Double?
    let sourceName: String
    let activeEnergyKcal: Double?
    let averageHeartRate: Double?
    let maxHeartRate: Double?
    let cadenceSpm: Double?
    let strideLengthMeters: Double?
    let groundContactTimeMs: Double?
    let verticalOscillationCm: Double?
    let runningPowerWatts: Double?
    let elevationAscendedMeters: Double?
    let isIndoor: Bool

    init(
        id: UUID,
        startDate: Date,
        endDate: Date,
        duration: TimeInterval,
        distanceMeters: Double?,
        sourceName: String,
        activeEnergyKcal: Double? = nil,
        averageHeartRate: Double? = nil,
        maxHeartRate: Double? = nil,
        cadenceSpm: Double? = nil,
        strideLengthMeters: Double? = nil,
        groundContactTimeMs: Double? = nil,
        verticalOscillationCm: Double? = nil,
        runningPowerWatts: Double? = nil,
        elevationAscendedMeters: Double? = nil,
        isIndoor: Bool = false
    ) {
        self.id = id
        self.startDate = startDate
        self.endDate = endDate
        self.duration = duration
        self.distanceMeters = distanceMeters
        self.sourceName = sourceName
        self.activeEnergyKcal = activeEnergyKcal
        self.averageHeartRate = averageHeartRate
        self.maxHeartRate = maxHeartRate
        self.cadenceSpm = cadenceSpm
        self.strideLengthMeters = strideLengthMeters
        self.groundContactTimeMs = groundContactTimeMs
        self.verticalOscillationCm = verticalOscillationCm
        self.runningPowerWatts = runningPowerWatts
        self.elevationAscendedMeters = elevationAscendedMeters
        self.isIndoor = isIndoor
    }

    var distanceKm: Double? {
        guard let distanceMeters, distanceMeters > 0 else { return nil }
        return distanceMeters / 1000.0
    }

    /// Computable pace in seconds per kilometer; nil if distance is missing or too short (< 50 m).
    var paceSecondsPerKm: Double? {
        guard let distanceMeters, distanceMeters >= 50, duration > 0 else { return nil }
        return duration / (distanceMeters / 1000.0)
    }

    var formattedDistance: String {
        guard let km = distanceKm else { return "未记录距离" }
        return String(format: "%.2f 公里", km)
    }

    var formattedDistanceShort: String {
        guard let km = distanceKm else { return "—" }
        return String(format: "%.2f km", km)
    }

    var formattedDuration: String {
        Self.formatDuration(duration)
    }

    var formattedPace: String {
        guard let secPerKm = paceSecondsPerKm else { return "—" }
        return Self.formatPace(secPerKm)
    }

    var formattedHeartRate: String? {
        guard let hr = averageHeartRate, hr > 0 else { return nil }
        return "\(Int(hr.rounded())) bpm"
    }

    var formattedCadence: String? {
        guard let spm = cadenceSpm, spm > 0 else { return nil }
        return "\(Int(spm.rounded())) spm"
    }

    var formattedEnergy: String? {
        guard let kcal = activeEnergyKcal, kcal > 0 else { return nil }
        return "\(Int(kcal.rounded())) 千卡"
    }

    static func formatPace(_ secPerKm: Double, includeUnit: Bool = true) -> String {
        guard secPerKm.isFinite, secPerKm > 0 else { return "—" }
        let total = Int(secPerKm.rounded())
        let mins = total / 60
        let secs = total % 60
        return includeUnit
            ? String(format: "%d'%02d\"/km", mins, secs)
            : String(format: "%d'%02d\"", mins, secs)
    }

    static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

struct RunningRouteCoordinate: Equatable, Sendable {
    let latitude: Double
    let longitude: Double
}

struct RunningTimeSeriesPoint: Identifiable, Equatable, Sendable {
    var id: TimeInterval { offsetSeconds }
    let offsetSeconds: TimeInterval
    let value: Double
}

struct RunningWorkoutDetailPayload: Equatable, Sendable {
    let workoutId: UUID
    let routePoints: [RunningRouteCoordinate]
    let heartRateSeries: [RunningTimeSeriesPoint]
    let paceSeries: [RunningTimeSeriesPoint]
    let cadenceSeries: [RunningTimeSeriesPoint]
}

enum RunningTrendRange: String, CaseIterable, Identifiable, Sendable {
    case days7
    case days15
    case days30
    case months3
    case months6
    case year1

    var id: String { rawValue }

    var label: String {
        switch self {
        case .days7: "7天"
        case .days15: "15天"
        case .days30: "30天"
        case .months3: "3个月"
        case .months6: "6个月"
        case .year1: "1年"
        }
    }

    var daySpan: Int {
        switch self {
        case .days7: 7
        case .days15: 15
        case .days30: 30
        case .months3: 90
        case .months6: 180
        case .year1: 365
        }
    }

    var aggregationLabel: String {
        switch self {
        case .days7, .days15, .days30: "按单次跑步"
        case .months3, .months6: "按周聚合"
        case .year1: "按月聚合"
        }
    }
}

enum RunningTrendMetric: String, CaseIterable, Identifiable, Sendable {
    case distance
    case pace
    case heartRate
    case cadence

    var id: String { rawValue }

    var label: String {
        switch self {
        case .distance: "里程"
        case .pace: "配速"
        case .heartRate: "心率"
        case .cadence: "步频"
        }
    }

    var unit: String {
        switch self {
        case .distance: "km"
        case .pace: "/km"
        case .heartRate: "bpm"
        case .cadence: "spm"
        }
    }

    /// Pace is faster when seconds/km is smaller, so higher Y = faster pace.
    var isInvertedY: Bool {
        self == .pace
    }

    func formatValue(_ value: Double, compact: Bool = false) -> String {
        switch self {
        case .distance:
            return compact ? String(format: "%.1f", value) : String(format: "%.2f km", value)
        case .pace:
            return RunningWorkoutRecord.formatPace(value, includeUnit: !compact)
        case .heartRate:
            return compact ? "\(Int(value.rounded()))" : "\(Int(value.rounded())) bpm"
        case .cadence:
            return compact ? "\(Int(value.rounded()))" : "\(Int(value.rounded())) spm"
        }
    }
}

struct RunningTrendPoint: Identifiable, Equatable, Sendable {
    let id: String
    let date: Date
    let label: String
    let value: Double
    let workoutCount: Int
    let workoutId: UUID?
}

struct RunningMetricCardData: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let valueText: String
    let unit: String
    let subtitle: String
    let sparkline: [Double]
    let rangeNote: String
    let normalizedPosition: Double?
    let systemImage: String
    let tintKind: RunningBiomechanicsTint
}

enum RunningBiomechanicsTint: Sendable, Equatable {
    case indigo
    case mint
    case sky
    case tangerine
    case coral
    case teal
}

struct RunningAnalyticsSummary: Equatable, Sendable {
    let workoutCount: Int
    let totalDistanceKm: Double
    let totalDurationSeconds: TimeInterval
    let averagePaceSecPerKm: Double?
    let averageHeartRate: Double?
    let averageCadence: Double?
    let trendPoints: [RunningTrendPoint]
    let biomechanicsCards: [RunningMetricCardData]
    let biomechanicsFallbackAllTime: Bool
}

enum RunningAnalyticsEngine {
    static func analyze(
        allWorkouts: [RunningWorkoutRecord],
        metric: RunningTrendMetric,
        range: RunningTrendRange,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> RunningAnalyticsSummary {
        let cutoff = calendar.date(byAdding: .day, value: -range.daySpan, to: now) ?? now.addingTimeInterval(-Double(range.daySpan) * 86_400)
        let scoped = allWorkouts
            .filter { $0.startDate >= cutoff && $0.startDate <= now.addingTimeInterval(3600) }
            .sorted { $0.startDate < $1.startDate }

        let totalMeters = scoped.reduce(0.0) { $0 + max(0, $1.distanceMeters ?? 0) }
        let totalDuration = scoped.reduce(0.0) { $0 + max(0, $1.duration) }
        let avgPace: Double? = (totalMeters >= 50 && totalDuration > 0)
            ? totalDuration / (totalMeters / 1000.0)
            : nil
        let avgHR = weightedAverage(scoped, value: \.averageHeartRate)
        let avgCad = weightedAverage(scoped, value: \.cadenceSpm)

        let points = buildPoints(scoped: scoped, metric: metric, range: range, calendar: calendar)

        let rangeBioCards = buildBiomechanicsCards(from: scoped, scopeLabel: range.label)
        let bioCards: [RunningMetricCardData]
        let usedFallback: Bool
        if rangeBioCards.isEmpty && !allWorkouts.isEmpty {
            let sortedAll = allWorkouts.sorted { $0.startDate < $1.startDate }
            bioCards = buildBiomechanicsCards(from: Array(sortedAll.suffix(24)), scopeLabel: "近期")
            usedFallback = !bioCards.isEmpty
        } else {
            bioCards = rangeBioCards
            usedFallback = false
        }

        return RunningAnalyticsSummary(
            workoutCount: scoped.count,
            totalDistanceKm: totalMeters / 1000.0,
            totalDurationSeconds: totalDuration,
            averagePaceSecPerKm: avgPace,
            averageHeartRate: avgHR,
            averageCadence: avgCad,
            trendPoints: points,
            biomechanicsCards: bioCards,
            biomechanicsFallbackAllTime: usedFallback
        )
    }

    private static func weightedAverage(
        _ workouts: [RunningWorkoutRecord],
        value keyPath: KeyPath<RunningWorkoutRecord, Double?>
    ) -> Double? {
        var num = 0.0
        var den = 0.0
        for w in workouts {
            guard let v = w[keyPath: keyPath], v.isFinite, v > 0 else { continue }
            let weight = max(60.0, w.duration)
            num += v * weight
            den += weight
        }
        return den > 0 ? num / den : nil
    }

    private static func buildPoints(
        scoped: [RunningWorkoutRecord],
        metric: RunningTrendMetric,
        range: RunningTrendRange,
        calendar: Calendar
    ) -> [RunningTrendPoint] {
        guard !scoped.isEmpty else { return [] }

        switch range {
        case .days7, .days15, .days30:
            return scoped.compactMap { w in
                guard let v = metricValue(for: w, metric: metric) else { return nil }
                let comps = calendar.dateComponents([.month, .day, .hour, .minute], from: w.startDate)
                let label = String(format: "%d/%d %02d:%02d", comps.month ?? 1, comps.day ?? 1, comps.hour ?? 0, comps.minute ?? 0)
                return RunningTrendPoint(
                    id: w.id.uuidString,
                    date: w.startDate,
                    label: label,
                    value: v,
                    workoutCount: 1,
                    workoutId: w.id
                )
            }

        case .months3, .months6:
            var grouped: [Date: [RunningWorkoutRecord]] = [:]
            for w in scoped {
                let comps = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: w.startDate)
                let weekStart = calendar.date(from: comps) ?? calendar.startOfDay(for: w.startDate)
                grouped[weekStart, default: []].append(w)
            }
            return grouped.keys.sorted().compactMap { weekStart in
                let list = grouped[weekStart] ?? []
                guard let v = aggregateValue(for: list, metric: metric) else { return nil }
                let comps = calendar.dateComponents([.month, .day], from: weekStart)
                let label = "\(comps.month ?? 1)/\(comps.day ?? 1) 周"
                return RunningTrendPoint(
                    id: "w-\(Int(weekStart.timeIntervalSince1970))",
                    date: weekStart,
                    label: label,
                    value: v,
                    workoutCount: list.count,
                    workoutId: list.count == 1 ? list[0].id : nil
                )
            }

        case .year1:
            var grouped: [Date: [RunningWorkoutRecord]] = [:]
            for w in scoped {
                let monthStart = MonthlyRunningHeatmap.startOfMonth(for: w.startDate, calendar: calendar)
                grouped[monthStart, default: []].append(w)
            }
            return grouped.keys.sorted().compactMap { monthStart in
                let list = grouped[monthStart] ?? []
                guard let v = aggregateValue(for: list, metric: metric) else { return nil }
                let comps = calendar.dateComponents([.year, .month], from: monthStart)
                let label = "\(comps.year ?? 2026)年\(comps.month ?? 1)月"
                return RunningTrendPoint(
                    id: "m-\(comps.year ?? 0)-\(comps.month ?? 0)",
                    date: monthStart,
                    label: label,
                    value: v,
                    workoutCount: list.count,
                    workoutId: list.count == 1 ? list[0].id : nil
                )
            }
        }
    }

    private static func metricValue(for workout: RunningWorkoutRecord, metric: RunningTrendMetric) -> Double? {
        switch metric {
        case .distance: return workout.distanceKm
        case .pace: return workout.paceSecondsPerKm
        case .heartRate: return workout.averageHeartRate
        case .cadence: return workout.cadenceSpm
        }
    }

    private static func aggregateValue(for workouts: [RunningWorkoutRecord], metric: RunningTrendMetric) -> Double? {
        switch metric {
        case .distance:
            let totalKm = workouts.reduce(0.0) { $0 + max(0, $1.distanceKm ?? 0) }
            return totalKm > 0 ? totalKm : nil
        case .pace:
            let totalMeters = workouts.reduce(0.0) { $0 + max(0, $1.distanceMeters ?? 0) }
            let totalDur = workouts.reduce(0.0) { $0 + max(0, $1.duration) }
            guard totalMeters >= 50, totalDur > 0 else { return nil }
            return totalDur / (totalMeters / 1000.0)
        case .heartRate:
            return weightedAverage(workouts, value: \.averageHeartRate)
        case .cadence:
            return weightedAverage(workouts, value: \.cadenceSpm)
        }
    }

    static func buildBiomechanicsCards(
        from workouts: [RunningWorkoutRecord],
        scopeLabel: String
    ) -> [RunningMetricCardData] {
        var cards: [RunningMetricCardData] = []

        // 1. Cadence (步频)
        let cadenceSamples = workouts.compactMap(\.cadenceSpm).filter { $0 > 0 }
        if let avg = weightedAverage(workouts, value: \.cadenceSpm) {
            let minV = Int((cadenceSamples.min() ?? avg).rounded())
            let maxV = Int((cadenceSamples.max() ?? avg).rounded())
            let norm = min(1, max(0, (avg - 150.0) / 45.0))
            cards.append(RunningMetricCardData(
                id: "cadence",
                title: "步频",
                valueText: "\(Int(avg.rounded()))",
                unit: "步/分",
                subtitle: "\(scopeLabel)平均",
                sparkline: Array(cadenceSamples.suffix(12)),
                rangeNote: cadenceSamples.count > 1 ? "\(minV)–\(maxV)" : "170–185",
                normalizedPosition: norm,
                systemImage: "metronome.fill",
                tintKind: .indigo
            ))
        }

        // 2. Stride Length (步幅)
        let strideSamples = workouts.compactMap(\.strideLengthMeters).filter { $0 > 0 }
        if let avg = weightedAverage(workouts, value: \.strideLengthMeters) {
            let minV = strideSamples.min() ?? avg
            let maxV = strideSamples.max() ?? avg
            let norm = min(1, max(0, (avg - 0.70) / 0.85))
            cards.append(RunningMetricCardData(
                id: "stride",
                title: "步幅",
                valueText: String(format: "%.2f", avg),
                unit: "米",
                subtitle: "\(scopeLabel)平均",
                sparkline: Array(strideSamples.suffix(12)),
                rangeNote: strideSamples.count > 1 ? String(format: "%.2f–%.2f", minV, maxV) : "",
                normalizedPosition: norm,
                systemImage: "figure.run",
                tintKind: .mint
            ))
        }

        // 3. Ground Contact Time (触地时长)
        let gctSamples = workouts.compactMap(\.groundContactTimeMs).filter { $0 > 0 }
        if let avg = weightedAverage(workouts, value: \.groundContactTimeMs) {
            let minV = Int((gctSamples.min() ?? avg).rounded())
            let maxV = Int((gctSamples.max() ?? avg).rounded())
            let norm = min(1, max(0, 1.0 - (avg - 180.0) / 140.0))
            cards.append(RunningMetricCardData(
                id: "gct",
                title: "触地时长",
                valueText: "\(Int(avg.rounded()))",
                unit: "毫秒",
                subtitle: "\(scopeLabel)平均",
                sparkline: Array(gctSamples.suffix(12)),
                rangeNote: gctSamples.count > 1 ? "\(minV)–\(maxV) ms" : "",
                normalizedPosition: norm,
                systemImage: "shoeprints.fill",
                tintKind: .sky
            ))
        }

        // 4. Vertical Oscillation (上下起伏)
        let voSamples = workouts.compactMap(\.verticalOscillationCm).filter { $0 > 0 }
        if let avg = weightedAverage(workouts, value: \.verticalOscillationCm) {
            let minV = voSamples.min() ?? avg
            let maxV = voSamples.max() ?? avg
            let norm = min(1, max(0, 1.0 - (avg - 5.5) / 6.5))
            cards.append(RunningMetricCardData(
                id: "vo",
                title: "上下起伏",
                valueText: String(format: "%.1f", avg),
                unit: "厘米",
                subtitle: "\(scopeLabel)平均",
                sparkline: Array(voSamples.suffix(12)),
                rangeNote: voSamples.count > 1 ? String(format: "%.1f–%.1f cm", minV, maxV) : "",
                normalizedPosition: norm,
                systemImage: "arrow.up.and.down",
                tintKind: .teal
            ))
        }

        // 5. Running Power (推进功率)
        let powerSamples = workouts.compactMap(\.runningPowerWatts).filter { $0 > 0 }
        if let avg = weightedAverage(workouts, value: \.runningPowerWatts) {
            let minV = Int((powerSamples.min() ?? avg).rounded())
            let maxV = Int((powerSamples.max() ?? avg).rounded())
            let norm = min(1, max(0, (avg - 140.0) / 220.0))
            cards.append(RunningMetricCardData(
                id: "power",
                title: "跑步功率",
                valueText: "\(Int(avg.rounded()))",
                unit: "瓦",
                subtitle: "\(scopeLabel)平均",
                sparkline: Array(powerSamples.suffix(12)),
                rangeNote: powerSamples.count > 1 ? "\(minV)–\(maxV) W" : "",
                normalizedPosition: norm,
                systemImage: "bolt.fill",
                tintKind: .tangerine
            ))
        }

        // 6. Active Energy (跑步消耗)
        let energySamples = workouts.compactMap(\.activeEnergyKcal).filter { $0 > 0 }
        if !energySamples.isEmpty {
            let avg = energySamples.reduce(0, +) / Double(energySamples.count)
            let total = Int(energySamples.reduce(0, +).rounded())
            cards.append(RunningMetricCardData(
                id: "energy",
                title: "跑步消耗",
                valueText: "\(Int(avg.rounded()))",
                unit: "千卡/次",
                subtitle: "\(scopeLabel)累计 \(total) 千卡",
                sparkline: Array(energySamples.suffix(12)),
                rangeNote: "共 \(energySamples.count) 次",
                normalizedPosition: nil,
                systemImage: "flame.fill",
                tintKind: .coral
            ))
        }

        return cards
    }
}

struct RunningCheckInRecord: Codable, Identifiable, Equatable, Sendable {
    var id: String { dayKey }
    let dayKey: String
    let checkedInAt: Date
    let note: String?
}

final class RunningCheckInRepository {
    private let fileURL: URL
    private let legacyFileURL: URL?
    private(set) var records: [RunningCheckInRecord] = []

    init(storageDirectory: URL? = nil) {
        let root = storageDirectory ?? URL.applicationSupportDirectory.appendingPathComponent("Cadence", isDirectory: true)
        self.fileURL = root.appendingPathComponent("running-checkins-v1.json")
        if storageDirectory == nil {
            self.legacyFileURL = URL.applicationSupportDirectory
                .appendingPathComponent("Clause", isDirectory: true)
                .appendingPathComponent("running-checkins-v1.json")
        } else {
            self.legacyFileURL = nil
        }
        self.records = load()
    }

    static func localDayKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    func record(for date: Date = Date(), calendar: Calendar = .current) -> RunningCheckInRecord? {
        let key = Self.localDayKey(for: date, calendar: calendar)
        return records.first(where: { $0.dayKey == key })
    }

    func isCheckedIn(on date: Date = Date(), calendar: Calendar = .current) -> Bool {
        record(for: date, calendar: calendar) != nil
    }

    /// Records at most one check-in per local calendar date. Returns `false` if already checked in that day.
    @discardableResult
    func checkIn(on date: Date = Date(), note: String? = nil, calendar: Calendar = .current) -> Bool {
        let key = Self.localDayKey(for: date, calendar: calendar)
        guard !records.contains(where: { $0.dayKey == key }) else { return false }
        let entry = RunningCheckInRecord(dayKey: key, checkedInAt: date, note: note)
        records.append(entry)
        records.sort { $0.dayKey > $1.dayKey }
        save()
        return true
    }

    /// Removes the check-in for the given local calendar date. Returns `true` if a record was removed.
    @discardableResult
    func undo(on date: Date = Date(), calendar: Calendar = .current) -> Bool {
        let key = Self.localDayKey(for: date, calendar: calendar)
        let before = records.count
        records.removeAll { $0.dayKey == key }
        guard records.count != before else { return false }
        save()
        return true
    }

    func removeAll() {
        records.removeAll()
        save()
    }

    func reload() {
        records = load()
    }

    private func load() -> [RunningCheckInRecord] {
        let sourceURL: URL
        let migratedFromLegacy: Bool
        if FileManager.default.fileExists(atPath: fileURL.path) {
            sourceURL = fileURL
            migratedFromLegacy = false
        } else if let legacyFileURL, FileManager.default.fileExists(atPath: legacyFileURL.path) {
            sourceURL = legacyFileURL
            migratedFromLegacy = true
        } else {
            return []
        }
        guard let data = try? Data(contentsOf: sourceURL),
              let decoded = try? JSONDecoder().decode([RunningCheckInRecord].self, from: data) else {
            return []
        }
        var seen = Set<String>()
        let normalized = decoded
            .filter { seen.insert($0.dayKey).inserted }
            .sorted { $0.dayKey > $1.dayKey }
        if migratedFromLegacy {
            try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? JSONEncoder().encode(normalized).write(to: fileURL, options: [.atomic, .completeFileProtection])
        }
        return normalized
    }

    private func save() {
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(records).write(to: fileURL, options: [.atomic, .completeFileProtection])
    }
}

// MARK: - Sleep Aggregation, Source Arbitration & Recovery Models

enum SleepStageKind: String, Codable, Equatable, Hashable, Sendable {
    case deep
    case rem
    case core
    case unspecified
    case awake
    case inBed

    var isAsleep: Bool {
        switch self {
        case .deep, .rem, .core, .unspecified: true
        case .awake, .inBed: false
        }
    }

    var priority: Int {
        switch self {
        case .deep: 4
        case .rem: 3
        case .core: 2
        case .unspecified: 1
        case .awake: 0
        case .inBed: -1
        }
    }
}

struct SleepSampleInput: Codable, Equatable, Sendable {
    let startDate: Date
    let endDate: Date
    let stage: SleepStageKind
    let sourceName: String
    let sourceBundleIdentifier: String
    let isAppleWatch: Bool
    let isUserEntered: Bool
    let timeZoneIdentifier: String?

    init(
        startDate: Date,
        endDate: Date,
        stage: SleepStageKind,
        sourceName: String,
        sourceBundleIdentifier: String = "",
        isAppleWatch: Bool = false,
        isUserEntered: Bool = false,
        timeZoneIdentifier: String? = nil
    ) {
        self.startDate = startDate
        self.endDate = endDate
        self.stage = stage
        self.sourceName = sourceName
        self.sourceBundleIdentifier = sourceBundleIdentifier
        self.isAppleWatch = isAppleWatch
        self.isUserEntered = isUserEntered
        self.timeZoneIdentifier = timeZoneIdentifier
    }

    var arbitrationSourceKey: String {
        let base = sourceBundleIdentifier.isEmpty ? sourceName : sourceBundleIdentifier
        return "\(base)#\(isAppleWatch ? "watch" : "device")"
    }
}

struct SleepStageSegment: Identifiable, Codable, Equatable, Sendable {
    var id: String {
        String(format: "%.3f-%.3f-%@", startDate.timeIntervalSince1970, endDate.timeIntervalSince1970, stage.rawValue)
    }
    let startDate: Date
    let endDate: Date
    let stage: SleepStageKind

    var durationSeconds: TimeInterval {
        max(0, endDate.timeIntervalSince(startDate))
    }
}

struct SleepNightSummary: Identifiable, Codable, Equatable, Sendable {
    var id: String { nightKey }
    let nightKey: String
    let nightDate: Date
    let sleepStart: Date
    let sleepEnd: Date
    let totalAsleepSeconds: TimeInterval
    let coreSeconds: TimeInterval
    let deepSeconds: TimeInterval
    let remSeconds: TimeInterval
    let unspecifiedSeconds: TimeInterval
    let awakeSeconds: TimeInterval
    let segments: [SleepStageSegment]
    var inBedSeconds: TimeInterval?
    var sleepOnsetLatencyMinutes: Double?
    var significantAwakenings: Int
    var naps: [SleepNapSummary]
    var scoreBreakdown: SleepScoreBreakdown?
    var sleepBankHours: Double?
    var readiness: SleepReadinessResult?
    var isInferred: Bool
    var excludedFromBaseline: Bool
    var hasManualTrim: Bool
    var originalSleepStart: Date?
    var originalSleepEnd: Date?
    var heartRateTimeline: [SleepNightHRPoint]
    var spo2MedianPercent: Double?
    var spo2MinPercent: Double?
    var spo2LowCount: Int

    init(
        nightKey: String,
        nightDate: Date,
        sleepStart: Date,
        sleepEnd: Date,
        totalAsleepSeconds: TimeInterval,
        coreSeconds: TimeInterval,
        deepSeconds: TimeInterval,
        remSeconds: TimeInterval,
        unspecifiedSeconds: TimeInterval,
        awakeSeconds: TimeInterval,
        segments: [SleepStageSegment],
        inBedSeconds: TimeInterval? = nil,
        sleepOnsetLatencyMinutes: Double? = nil,
        significantAwakenings: Int = 0,
        naps: [SleepNapSummary] = [],
        scoreBreakdown: SleepScoreBreakdown? = nil,
        sleepBankHours: Double? = nil,
        readiness: SleepReadinessResult? = nil,
        isInferred: Bool = false,
        excludedFromBaseline: Bool = false,
        hasManualTrim: Bool = false,
        originalSleepStart: Date? = nil,
        originalSleepEnd: Date? = nil,
        heartRateTimeline: [SleepNightHRPoint] = [],
        spo2MedianPercent: Double? = nil,
        spo2MinPercent: Double? = nil,
        spo2LowCount: Int = 0
    ) {
        self.nightKey = nightKey
        self.nightDate = nightDate
        self.sleepStart = sleepStart
        self.sleepEnd = sleepEnd
        self.totalAsleepSeconds = totalAsleepSeconds
        self.coreSeconds = coreSeconds
        self.deepSeconds = deepSeconds
        self.remSeconds = remSeconds
        self.unspecifiedSeconds = unspecifiedSeconds
        self.awakeSeconds = awakeSeconds
        self.segments = segments
        self.inBedSeconds = inBedSeconds
        self.sleepOnsetLatencyMinutes = sleepOnsetLatencyMinutes
        self.significantAwakenings = significantAwakenings
        self.naps = naps
        self.scoreBreakdown = scoreBreakdown
        self.sleepBankHours = sleepBankHours
        self.readiness = readiness
        self.isInferred = isInferred
        self.excludedFromBaseline = excludedFromBaseline
        self.hasManualTrim = hasManualTrim
        self.originalSleepStart = originalSleepStart
        self.originalSleepEnd = originalSleepEnd
        self.heartRateTimeline = heartRateTimeline
        self.spo2MedianPercent = spo2MedianPercent
        self.spo2MinPercent = spo2MinPercent
        self.spo2LowCount = spo2LowCount
    }

    var totalAsleepHours: Double { totalAsleepSeconds / 3600.0 }

    /// Only display stage breakdown when real HealthKit stage data (core/deep/REM) exists.
    var hasStageBreakdown: Bool {
        coreSeconds > 0 || deepSeconds > 0 || remSeconds > 0
    }

    var stageSpanSeconds: TimeInterval {
        max(1, totalAsleepSeconds + awakeSeconds)
    }

    var napTotalSeconds: TimeInterval {
        naps.reduce(0.0) { $0 + $1.asleepSeconds }
    }

    var napTotalMinutes: Int {
        Int((napTotalSeconds / 60.0).rounded())
    }

    var timelineStart: Date {
        segments.first?.startDate ?? sleepStart
    }

    var timelineEnd: Date {
        segments.last?.endDate ?? sleepEnd
    }

    var formattedTotalDuration: String {
        Self.formatHoursMinutes(totalAsleepSeconds)
    }

    static func formatHoursMinutes(_ seconds: TimeInterval) -> String {
        let mins = max(0, Int((seconds / 60.0).rounded()))
        let h = mins / 60
        let m = mins % 60
        if h > 0 && m > 0 { return "\(h) 小时 \(m) 分钟" }
        if h > 0 { return "\(h) 小时" }
        return "\(m) 分钟"
    }

    static func formatCompactCN(_ seconds: TimeInterval) -> String {
        let mins = max(0, Int((seconds / 60.0).rounded()))
        let h = mins / 60
        let m = mins % 60
        if h > 0 && m > 0 { return "\(h)小时\(m)分" }
        if h > 0 { return "\(h)小时" }
        return "\(m)分"
    }

    static func formatSignedHours(_ hours: Double) -> String {
        let rounded = (hours * 10.0).rounded() / 10.0
        if abs(rounded) < 0.05 { return "0.0h" }
        return rounded > 0 ? String(format: "+%.1fh", rounded) : String(format: "%.1fh", rounded)
    }

    static func formatSignedHoursCN(_ hours: Double) -> String {
        let rounded = (hours * 10.0).rounded() / 10.0
        if abs(rounded) < 0.05 { return "0小时" }
        return rounded > 0 ? String(format: "+%.1f小时", rounded) : String(format: "%.1f小时", rounded)
    }
}

enum SleepAggregator {
    /// Delegates to `SleepRecoveryScorer` for source-tier arbitration, episode clustering,
    /// main-sleep vs nap separation, strict `[sleepStart, sleepEnd]` clamping, and sleep scoring.
    static func summarize(
        samples: [SleepSampleInput],
        maxNights: Int = 7,
        calendar: Calendar = .current
    ) -> [SleepNightSummary] {
        SleepRecoveryScorer.evaluate(
            sleepSamples: samples,
            physiology: .empty,
            maxNights: maxNights,
            calendar: calendar
        ).nights
    }

    static func mergeIntervals(_ raw: [(Date, Date)]) -> [(Date, Date)] {
        let sorted = raw.filter { $0.1 > $0.0 }.sorted { $0.0 < $1.0 }
        var merged: [(Date, Date)] = []
        for interval in sorted {
            if let last = merged.last, interval.0 <= last.1 {
                merged[merged.count - 1] = (last.0, max(last.1, interval.1))
            } else {
                merged.append(interval)
            }
        }
        return merged
    }
}

// MARK: - Stress Score Snapshot & Multi-Day Summary

struct StressDaySummary: Identifiable, Equatable, Sendable, Codable {
    /// Local calendar day key, e.g. `"2026-12-05"`.
    let id: String
    /// Start of local calendar day.
    let dayStart: Date

    let averageScore: Int?
    let peakScore: Int?
    let peakTime: Date?
    let minScore: Int?

    /// Estimated minutes spent in elevated stress (score >= 50).
    let elevatedMinutes: Int
    /// Estimated minutes spent in low/calm stress (score < 25).
    let calmMinutes: Int

    /// Sample/slot counts per stress grade.
    let lowCount: Int
    let dailyCount: Int
    let slightlyHighCount: Int
    let highCount: Int
    let veryHighCount: Int

    /// Number of valid scored passive HRV measurements on this day.
    let measuredCount: Int

    /// Daily median HRV (ms) and personal baseline (ms) for the primary HRV metric.
    let medianHRV: Double?
    let hrvBaseline: Double?
    let hrvMetric: StressHRVMetric?

    /// Daily median quiet/paired heart rate (bpm) and personal baseline (bpm).
    let medianRestingHR: Double?
    let restingHRBaseline: Double?

    /// Circadian period average stress scores.
    let overnightAvg: Int?
    let morningAvg: Int?
    let daytimeAvg: Int?
    let eveningAvg: Int?

    /// Intraday timeline points (populated for the most recent 14 days).
    let intradayPoints: [StressTrendPoint]
    /// Scored passive HRV results on this day (newest first, populated for the most recent 14 days).
    let measuredResults: [StressScoreResult]

    /// Mean stress score during asleep intervals on this day (isolated from awake `averageScore`).
    var sleepAverageScore: Int? = nil
    /// Total minutes of consolidated sleep intervals on this day.
    var sleepMinutes: Int = 0
    /// Clipped consolidated asleep intervals on this local calendar day (populated for recent 14 days).
    var sleepIntervals: [StressSleepInterval] = []

    var averageGrade: StressGrade? {
        averageScore.map { StressGrade.from(score: $0) }
    }

    var peakGrade: StressGrade? {
        peakScore.map { StressGrade.from(score: $0) }
    }

    var totalZoneCount: Int {
        lowCount + dailyCount + slightlyHighCount + highCount + veryHighCount
    }

    func count(for grade: StressGrade) -> Int {
        switch grade {
        case .low: lowCount
        case .daily: dailyCount
        case .slightlyHigh: slightlyHighCount
        case .high: highCount
        case .veryHigh: veryHighCount
        }
    }

    func circadianAverage(for bucket: StressCircadianBucket) -> Int? {
        switch bucket {
        case .overnight: overnightAvg
        case .morning: morningAvg
        case .daytime: daytimeAvg
        case .evening: eveningAvg
        }
    }
}

struct StressScoreSnapshot: Equatable, Sendable, Codable {
    let latest: StressScoreResult
    /// Most recent scored readings (newest first, `score != nil && grade != nil`).
    let recentScored: [StressScoreResult]
    let evaluatedAt: Date

    var rawReadings: [StressHRVSample]?
    var rawBaselines: [String: Double]?
    var realtime: [StressTrendPoint]?
    /// Up to 30 days of daily stress summaries (newest first), with 14-day intraday curves.
    var dailySummaries: [StressDaySummary]? = nil
    /// Consolidated asleep intervals covering the rolling live timeline window.
    var recentSleepIntervals: [StressSleepInterval]? = nil

    var breathingResult: StressScoreResult? = nil
    var hasReadFailures = false

    var watchFields: [String: Any] {
        var fields: [String: Any] = ["status": latest.status.label]
        fields["score"] = latest.score
        fields["grade"] = latest.grade?.label
        fields["measuredAt"] = latest.measuredAt
        fields["metric"] = latest.hrvMetric?.label
        fields["quality"] = latest.signalQuality?.grade.rawValue
        fields["motionRatio"] = latest.signalQuality?.motionRatio
        if let point = realtime?.last {
            fields["score"] = point.score
            fields["grade"] = point.score.map { StressGrade.from(score: $0).label }
            fields["measuredAt"] = point.time
            fields["status"] = point.reason ?? point.kind.rawValue
            fields["lifetime"] = point.lifetime
            fields["referenceTime"] = point.referenceTime
            if point.kind != .measured || point.time != latest.measuredAt {
                for key in ["metric", "quality", "motionRatio"] { fields.removeValue(forKey: key) }
            }
        }
        if let raw = rawReadings?.last {
            fields["rawMs"] = raw.milliseconds
            fields["rawMetric"] = raw.metric.label
            fields["rawTime"] = raw.endDate
            fields["rawBaseline"] = rawBaselines?[raw.id]
        }
        return fields
    }

    static let empty = StressScoreSnapshot(
        latest: StressScoreResult(
            hrvSampleID: nil,
            score: nil,
            grade: nil,
            measuredAt: nil,
            status: .missingHRVSample,
            pairingQuality: nil,
            isStale: false,
            pairedHeartRateBPM: nil,
            hrvMilliseconds: nil,
            hrvMetric: nil,
            baseline: nil,
            diagnostics: nil
        ),
        recentScored: [],
        evaluatedAt: .distantPast
    )
}

// MARK: - Radial Monthly Running Heatmap Model

struct RunningDaySummary: Identifiable, Equatable, Sendable {
    var id: Int { day }
    let day: Int
    let date: Date
    let dayKey: String
    let distanceMeters: Double
    let durationSeconds: TimeInterval
    let workoutCount: Int
    let isCheckedIn: Bool
    let checkInTime: Date?
    /// 0 = none, 1 = light (<3 km), 2 = moderate (3..<6 km), 3 = strong (6..<10 km), 4 = long (10+ km)
    let intensityLevel: Int
    /// Normalized [0, 1] radial length for sector rendering.
    let normalizedLength: Double
    let averageHeartRate: Double?
    let averageCadence: Double?

    var distanceKm: Double {
        max(0, distanceMeters) / 1000.0
    }

    var formattedDistanceNumber: String {
        String(format: "%.2f", distanceKm)
    }

    var formattedDuration: String {
        guard durationSeconds > 0 else { return "当日无训练" }
        return RunningWorkoutRecord.formatDuration(durationSeconds)
    }

    var formattedPace: String? {
        guard distanceMeters >= 50, durationSeconds > 0 else { return nil }
        let secPerKm = durationSeconds / (distanceMeters / 1000.0)
        guard secPerKm.isFinite, secPerKm > 0 else { return nil }
        let total = Int(secPerKm.rounded())
        return String(format: "%d'%02d\"/km", total / 60, total % 60)
    }
}

struct MonthlyRunningSummary: Equatable, Sendable {
    let year: Int
    let month: Int
    let monthStart: Date
    let days: [RunningDaySummary]
    let totalDistanceMeters: Double
    let totalDurationSeconds: TimeInterval
    let checkedInCount: Int
    let activeRunDays: Int
    let totalWorkoutCount: Int
    let averageHeartRate: Double?
    let averageCadence: Double?

    var totalDistanceKm: Double {
        totalDistanceMeters / 1000.0
    }

    var formattedTotalDuration: String {
        guard totalDurationSeconds > 0 else { return "—" }
        return RunningWorkoutRecord.formatDuration(totalDurationSeconds)
    }

    var formattedAveragePace: String? {
        guard totalDistanceMeters >= 50, totalDurationSeconds > 0 else { return nil }
        let secPerKm = totalDurationSeconds / (totalDistanceMeters / 1000.0)
        guard secPerKm.isFinite, secPerKm > 0 else { return nil }
        return RunningWorkoutRecord.formatPace(secPerKm)
    }
}

enum MonthlyRunningHeatmap {
    static func startOfMonth(for date: Date, calendar: Calendar = .current) -> Date {
        let comps = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: comps) ?? calendar.startOfDay(for: date)
    }

    static func shiftMonth(_ monthStart: Date, by delta: Int, calendar: Calendar = .current) -> Date {
        let base = startOfMonth(for: monthStart, calendar: calendar)
        let shifted = calendar.date(byAdding: .month, value: delta, to: base) ?? base
        return startOfMonth(for: shifted, calendar: calendar)
    }

    static func daysInMonth(for monthStart: Date, calendar: Calendar = .current) -> Int {
        calendar.range(of: .day, in: .month, for: monthStart)?.count ?? 30
    }

    static func clampedSelectedDay(
        preferredDay: Int?,
        in monthStart: Date,
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> Int {
        let total = daysInMonth(for: monthStart, calendar: calendar)
        if calendar.isDate(monthStart, equalTo: today, toGranularity: .month), preferredDay == nil {
            return min(total, max(1, calendar.component(.day, from: today)))
        }
        let raw = preferredDay ?? 1
        return min(total, max(1, raw))
    }

    /// Clockwise sector angles starting at 12 o'clock (-pi / 2) for Day 1 through `totalDays`.
    static func sectorAngles(
        day: Int,
        totalDays: Int,
        gapRadians: Double = 0.020
    ) -> (startRadians: Double, midRadians: Double, endRadians: Double) {
        let count = max(1, totalDays)
        let clampedDay = min(count, max(1, day))
        let step = (.pi * 2.0) / Double(count)
        let halfGap = min(gapRadians * 0.5, step * 0.22)
        let start = -(.pi * 0.5) + Double(clampedDay - 1) * step + halfGap
        let end = -(.pi * 0.5) + Double(clampedDay) * step - halfGap
        return (start, (start + end) * 0.5, end)
    }

    /// Maps a day's running summary onto a 0...maxTiers radial dot count for the circular dot-matrix ring.
    static func dotMatrixCount(for day: RunningDaySummary, maxTiers: Int = 5) -> Int {
        guard day.intensityLevel > 0 || day.distanceMeters > 0 || day.workoutCount > 0 else {
            return 0
        }
        let tiers = max(1, maxTiers)
        let scaled = Int(ceil(day.normalizedLength * Double(tiers)))
        return min(tiers, max(1, scaled))
    }

    /// Maps a tap/drag point back to a 1-based day index [1...totalDays] clockwise from 12 o'clock.
    static func hitTestDay(
        at point: CGPoint,
        center: CGPoint,
        innerHitRadius: CGFloat,
        outerHitRadius: CGFloat,
        totalDays: Int
    ) -> Int? {
        guard totalDays > 0 else { return nil }
        let dx = point.x - center.x
        let dy = point.y - center.y
        let dist = hypot(dx, dy)
        guard dist >= innerHitRadius && dist <= outerHitRadius else { return nil }

        var clockwiseFromTop = Double(atan2(dy, dx)) + (.pi * 0.5)
        if clockwiseFromTop < 0 {
            clockwiseFromTop += .pi * 2.0
        }
        let normalized = min(0.999999, max(0.0, clockwiseFromTop / (.pi * 2.0)))
        return Int(floor(normalized * Double(totalDays))) + 1
    }

    static func summarizeMonth(
        monthAnchor: Date,
        workouts: [RunningWorkoutRecord],
        checkIns: [RunningCheckInRecord],
        calendar: Calendar = .current
    ) -> MonthlyRunningSummary {
        let monthStart = startOfMonth(for: monthAnchor, calendar: calendar)
        let comps = calendar.dateComponents([.year, .month], from: monthStart)
        let year = comps.year ?? 2026
        let month = comps.month ?? 1
        let dayCount = daysInMonth(for: monthStart, calendar: calendar)

        var checkInByKey: [String: Date] = [:]
        for record in checkIns {
            checkInByKey[record.dayKey] = record.checkedInAt
        }

        var workoutAgg: [String: (meters: Double, duration: TimeInterval, count: Int, hrNum: Double, hrDen: Double, cadNum: Double, cadDen: Double)] = [:]
        for w in workouts {
            let key = RunningCheckInRepository.localDayKey(for: w.startDate, calendar: calendar)
            var cur = workoutAgg[key] ?? (0, 0, 0, 0, 0, 0, 0)
            cur.meters += max(0, w.distanceMeters ?? 0)
            cur.duration += max(0, w.duration)
            cur.count += 1
            let weight = max(60.0, w.duration)
            if let hr = w.averageHeartRate, hr > 0 {
                cur.hrNum += hr * weight
                cur.hrDen += weight
            }
            if let cad = w.cadenceSpm, cad > 0 {
                cur.cadNum += cad * weight
                cur.cadDen += weight
            }
            workoutAgg[key] = cur
        }

        var rawDays: [(day: Int, date: Date, key: String, meters: Double, duration: TimeInterval, count: Int, hrNum: Double, hrDen: Double, cadNum: Double, cadDen: Double, checkIn: Date?)] = []
        rawDays.reserveCapacity(dayCount)
        var maxMeters: Double = 0

        for d in 1...dayCount {
            var dc = DateComponents()
            dc.year = year
            dc.month = month
            dc.day = d
            let dayDate = calendar.date(from: dc) ?? monthStart
            let key = String(format: "%04d-%02d-%02d", year, month, d)
            let agg = workoutAgg[key] ?? (0, 0, 0, 0, 0, 0, 0)
            maxMeters = max(maxMeters, agg.meters)
            rawDays.append((d, dayDate, key, agg.meters, agg.duration, agg.count, agg.hrNum, agg.hrDen, agg.cadNum, agg.cadDen, checkInByKey[key]))
        }

        let scaleCeilingMeters = max(8_000.0, maxMeters)
        var totalMeters: Double = 0
        var totalDuration: TimeInterval = 0
        var checkedInCount = 0
        var activeRunDays = 0
        var totalWorkoutCount = 0
        var monthHrNum = 0.0
        var monthHrDen = 0.0
        var monthCadNum = 0.0
        var monthCadDen = 0.0

        let summaries: [RunningDaySummary] = rawDays.map { item in
            totalMeters += item.meters
            totalDuration += item.duration
            totalWorkoutCount += item.count
            monthHrNum += item.hrNum
            monthHrDen += item.hrDen
            monthCadNum += item.cadNum
            monthCadDen += item.cadDen
            if item.checkIn != nil { checkedInCount += 1 }
            if item.count > 0 || item.meters > 0 { activeRunDays += 1 }

            let km = item.meters / 1000.0
            let level: Int
            if item.meters <= 0 && item.count == 0 {
                level = 0
            } else if km < 3.0 {
                level = 1
            } else if km < 6.0 {
                level = 2
            } else if km < 10.0 {
                level = 3
            } else {
                level = 4
            }

            let norm: Double
            if item.meters <= 0 && item.count == 0 {
                norm = 0.0
            } else {
                let ratio = min(1.0, item.meters / scaleCeilingMeters)
                norm = max(0.18, pow(ratio, 0.78))
            }

            return RunningDaySummary(
                day: item.day,
                date: item.date,
                dayKey: item.key,
                distanceMeters: item.meters,
                durationSeconds: item.duration,
                workoutCount: item.count,
                isCheckedIn: item.checkIn != nil,
                checkInTime: item.checkIn,
                intensityLevel: level,
                normalizedLength: norm,
                averageHeartRate: item.hrDen > 0 ? item.hrNum / item.hrDen : nil,
                averageCadence: item.cadDen > 0 ? item.cadNum / item.cadDen : nil
            )
        }

        return MonthlyRunningSummary(
            year: year,
            month: month,
            monthStart: monthStart,
            days: summaries,
            totalDistanceMeters: totalMeters,
            totalDurationSeconds: totalDuration,
            checkedInCount: checkedInCount,
            activeRunDays: activeRunDays,
            totalWorkoutCount: totalWorkoutCount,
            averageHeartRate: monthHrDen > 0 ? monthHrNum / monthHrDen : nil,
            averageCadence: monthCadDen > 0 ? monthCadNum / monthCadDen : nil
        )
    }
}
