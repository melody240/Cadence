import Foundation
import OSLog
import HealthKit
import CoreLocation

enum StressHealthMetadata {
    static let motionRatio = "cn.cadence.reader.stress.motion-ratio"
    static let legacyMotionRatio = "cn.clause.reader.stress.motion-ratio"
}

enum HealthKitServiceError: LocalizedError {
    case unavailable
    case dataUnavailable
    case invalidType
    case backgroundDeliveryFailed(String)

    var errorDescription: String? {
        switch self {
        case .unavailable: "当前设备不支持 Apple 健康（HealthKit）。"
        case .dataUnavailable: "暂时无法读取健康数据，请解锁 iPhone 后重试。"
        case .invalidType: "无法初始化所需的健康数据类型。"
        case .backgroundDeliveryFailed(let type): "无法为 \(type) 启用 HealthKit 后台传输。"
        }
    }
}

final class HealthKitService: @unchecked Sendable {
    static let shared = HealthKitService()
    private let store = HKHealthStore()

    var isHealthDataAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    func basicRunningReadTypes() -> Set<HKObjectType> {
        var set: Set<HKObjectType> = [HKObjectType.workoutType()]
        if let dist = HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning) {
            set.insert(dist)
        }
        return set
    }

    func basicSleepReadTypes() -> Set<HKObjectType> {
        if let sleep = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) {
            return [sleep]
        }
        return []
    }

    func readTypes(for module: HealthModule) -> Set<HKObjectType> {
        switch module {
        case .running:
            var set = basicRunningReadTypes()
            set.insert(HKSeriesType.workoutRoute())
            let identifiers: [HKQuantityTypeIdentifier] = [
                .activeEnergyBurned,
                .heartRate,
                .stepCount,
                .runningSpeed,
                .runningPower,
                .runningStrideLength,
                .runningVerticalOscillation,
                .runningGroundContactTime,
            ]
            for id in identifiers {
                if let type = HKQuantityType.quantityType(forIdentifier: id) {
                    set.insert(type)
                }
            }
            return set
        case .sleep:
            var set = basicSleepReadTypes()
            set.insert(HKObjectType.workoutType())
            set.insert(HKSeriesType.heartbeat())
            if #available(iOS 27, watchOS 27, *), let recovery = HKQuantityType.quantityType(forIdentifier: .heartRateVariabilityRMSSD) {
                set.insert(recovery)
            }
            let identifiers: [HKQuantityTypeIdentifier] = [
                .heartRate,
                .heartRateVariabilitySDNN,
                .respiratoryRate,
                .appleSleepingWristTemperature,
                .oxygenSaturation,
                .stepCount,
                .activeEnergyBurned,
            ]
            for id in identifiers {
                if let type = HKQuantityType.quantityType(forIdentifier: id) {
                    set.insert(type)
                }
            }
            return set
        case .stress:
            var set: Set<HKObjectType> = [
                HKObjectType.workoutType(),
                HKSeriesType.heartbeat(),
            ]
            if #available(iOS 27, watchOS 27, *), let recovery = HKQuantityType.quantityType(forIdentifier: .heartRateVariabilityRMSSD) {
                set.insert(recovery)
            }
            if let hrv = HKQuantityType.quantityType(forIdentifier: .heartRateVariabilitySDNN) {
                set.insert(hrv)
            }
            if let hr = HKQuantityType.quantityType(forIdentifier: .heartRate) {
                set.insert(hr)
            }
            if let steps = HKQuantityType.quantityType(forIdentifier: .stepCount) {
                set.insert(steps)
            }
            if let sleep = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) {
                set.insert(sleep)
            }
            if let mindful = HKCategoryType.categoryType(forIdentifier: .mindfulSession) {
                set.insert(mindful)
            }
            return set
        }
    }

    func authorizationRequestStatus(for module: HealthModule) async throws -> HKAuthorizationRequestStatus {
        guard isHealthDataAvailable else { throw HealthKitServiceError.unavailable }
        return try await authorizationRequestStatus(forTypes: readTypes(for: module))
    }

    func basicRunningAuthorizationRequestStatus() async throws -> HKAuthorizationRequestStatus {
        guard isHealthDataAvailable else { throw HealthKitServiceError.unavailable }
        return try await authorizationRequestStatus(forTypes: basicRunningReadTypes())
    }

    func basicSleepAuthorizationRequestStatus() async throws -> HKAuthorizationRequestStatus {
        guard isHealthDataAvailable else { throw HealthKitServiceError.unavailable }
        return try await authorizationRequestStatus(forTypes: basicSleepReadTypes())
    }

    private func authorizationRequestStatus(forTypes types: Set<HKObjectType>) async throws -> HKAuthorizationRequestStatus {
        try await withCheckedThrowingContinuation { continuation in
            store.getRequestStatusForAuthorization(toShare: [], read: types) { status, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: status)
                }
            }
        }
    }

    func requestReadAuthorization(for module: HealthModule) async throws {
        guard isHealthDataAvailable else { throw HealthKitServiceError.unavailable }
        let types = readTypes(for: module)
        try await store.requestAuthorization(toShare: [], read: types)
    }

    func requestActiveMeasurementAuthorization() async throws {
        guard isHealthDataAvailable else { throw HealthKitServiceError.unavailable }
        guard let mindful = HKCategoryType.categoryType(forIdentifier: .mindfulSession) else {
            throw HealthKitServiceError.invalidType
        }
        try await store.requestAuthorization(toShare: [mindful], read: readTypes(for: .stress))
    }

    func saveActiveMindfulSession(start: Date, end: Date, motionRatio: Double) async throws {
        guard let mindful = HKCategoryType.categoryType(forIdentifier: .mindfulSession) else {
            throw HealthKitServiceError.invalidType
        }
        guard end.timeIntervalSince(start) >= 175 else { throw HealthKitServiceError.dataUnavailable }
        let sample = HKCategorySample(type: mindful, value: HKCategoryValue.notApplicable.rawValue,
                                      start: start, end: end,
                                      metadata: [StressHealthMetadata.motionRatio: motionRatio])
        try await store.save(sample)
    }

    func fetchRunningWorkouts(days: Int = 730, limit: Int = HKObjectQueryNoLimit) async throws -> [RunningWorkoutRecord] {
        guard isHealthDataAvailable else { throw HealthKitServiceError.unavailable }
        let start = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date.distantPast
        let datePred = HKQuery.predicateForSamples(withStart: start, end: Date(), options: .strictStartDate)
        let runPred = HKQuery.predicateForWorkouts(with: .running)
        let compound = NSCompoundPredicate(andPredicateWithSubpredicates: [datePred, runPred])
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)

        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: compound,
                limit: limit,
                sortDescriptors: [sort]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let distType = HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning)
                let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned)
                let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate)
                let stepType = HKQuantityType.quantityType(forIdentifier: .stepCount)
                let speedType = HKQuantityType.quantityType(forIdentifier: .runningSpeed)
                let powerType = HKQuantityType.quantityType(forIdentifier: .runningPower)
                let strideType = HKQuantityType.quantityType(forIdentifier: .runningStrideLength)
                let voType = HKQuantityType.quantityType(forIdentifier: .runningVerticalOscillation)
                let gctType = HKQuantityType.quantityType(forIdentifier: .runningGroundContactTime)

                let bpmUnit = HKUnit.count().unitDivided(by: .minute())
                let speedUnit = HKUnit.meter().unitDivided(by: .second())
                let msUnit = HKUnit.secondUnit(with: .milli)
                let cmUnit = HKUnit.meterUnit(with: .centi)

                let workouts = (samples as? [HKWorkout] ?? []).map { workout in
                    let meters: Double? = {
                        if let distType,
                           let sum = workout.statistics(for: distType)?.sumQuantity() {
                            return sum.doubleValue(for: .meter())
                        }
                        return workout.totalDistance?.doubleValue(for: .meter())
                    }()

                    let energyKcal: Double? = {
                        if let energyType,
                           let sum = workout.statistics(for: energyType)?.sumQuantity() {
                            return sum.doubleValue(for: .kilocalorie())
                        }
                        return nil
                    }()

                    let hrStats = hrType.flatMap { workout.statistics(for: $0) }
                    let avgHR = hrStats?.averageQuantity()?.doubleValue(for: bpmUnit)
                    let maxHR = hrStats?.maximumQuantity()?.doubleValue(for: bpmUnit)

                    let strideM = strideType.flatMap { workout.statistics(for: $0)?.averageQuantity()?.doubleValue(for: .meter()) }
                    let gctMs = gctType.flatMap { workout.statistics(for: $0)?.averageQuantity()?.doubleValue(for: msUnit) }
                    let voCm = voType.flatMap { workout.statistics(for: $0)?.averageQuantity()?.doubleValue(for: cmUnit) }
                    let powerW = powerType.flatMap { workout.statistics(for: $0)?.averageQuantity()?.doubleValue(for: .watt()) }
                    let avgSpeedMps = speedType.flatMap { workout.statistics(for: $0)?.averageQuantity()?.doubleValue(for: speedUnit) }

                    let cadenceSpm: Double? = {
                        if let stepType,
                           let steps = workout.statistics(for: stepType)?.sumQuantity()?.doubleValue(for: .count()),
                           workout.duration >= 60 {
                            let spm = steps / (workout.duration / 60.0)
                            if spm >= 100 && spm <= 240 { return spm }
                        }
                        if let avgSpeedMps, let strideM, strideM > 0.3 {
                            let spm = (avgSpeedMps / strideM) * 60.0
                            if spm >= 100 && spm <= 240 { return spm }
                        }
                        return nil
                    }()

                    let elevationM: Double? = {
                        if let qty = workout.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity {
                            let m = qty.doubleValue(for: .meter())
                            return m > 0 ? m : nil
                        }
                        return nil
                    }()

                    let isIndoor = (workout.metadata?[HKMetadataKeyIndoorWorkout] as? Bool) ?? false

                    return RunningWorkoutRecord(
                        id: workout.uuid,
                        startDate: workout.startDate,
                        endDate: workout.endDate,
                        duration: workout.duration,
                        distanceMeters: meters,
                        sourceName: workout.sourceRevision.source.name,
                        activeEnergyKcal: energyKcal,
                        averageHeartRate: avgHR,
                        maxHeartRate: maxHR,
                        cadenceSpm: cadenceSpm,
                        strideLengthMeters: strideM,
                        groundContactTimeMs: gctMs,
                        verticalOscillationCm: voCm,
                        runningPowerWatts: powerW,
                        elevationAscendedMeters: elevationM,
                        isIndoor: isIndoor
                    )
                }
                continuation.resume(returning: workouts)
            }
            store.execute(query)
        }
    }

    func fetchRunningWorkoutDetail(
        workoutId: UUID,
        startDate: Date,
        endDate: Date
    ) async -> RunningWorkoutDetailPayload {
        guard isHealthDataAvailable else {
            return RunningWorkoutDetailPayload(
                workoutId: workoutId,
                routePoints: [],
                heartRateSeries: [],
                paceSeries: [],
                cadenceSeries: []
            )
        }

        async let routeTask = fetchWorkoutRouteCoordinates(workoutId: workoutId)
        async let hrTask = fetchWorkoutQuantitySeries(
            identifier: .heartRate,
            unit: HKUnit.count().unitDivided(by: .minute()),
            startDate: startDate,
            endDate: endDate,
            maxPoints: 56,
            transform: { v in (v >= 40 && v <= 230) ? v : nil }
        )
        async let paceTask = fetchWorkoutQuantitySeries(
            identifier: .runningSpeed,
            unit: HKUnit.meter().unitDivided(by: .second()),
            startDate: startDate,
            endDate: endDate,
            maxPoints: 56,
            transform: { mps in
                guard mps >= 0.8 && mps <= 9.0 else { return nil }
                let secPerKm = 1000.0 / mps
                return (secPerKm >= 150 && secPerKm <= 960) ? secPerKm : nil
            }
        )

        let (route, hrSeries, paceSeries) = await (routeTask, hrTask, paceTask)
        return RunningWorkoutDetailPayload(
            workoutId: workoutId,
            routePoints: route,
            heartRateSeries: hrSeries,
            paceSeries: paceSeries,
            cadenceSeries: []
        )
    }

    private func fetchWorkoutRouteCoordinates(workoutId: UUID) async -> [RunningRouteCoordinate] {
        let workoutPred = HKQuery.predicateForObject(with: workoutId)
        let workout: HKWorkout? = await withCheckedContinuation { continuation in
            let q = HKSampleQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: workoutPred,
                limit: 1,
                sortDescriptors: nil
            ) { _, samples, _ in
                continuation.resume(returning: samples?.first as? HKWorkout)
            }
            store.execute(q)
        }
        guard let workout else { return [] }

        let routePred = HKQuery.predicateForObjects(from: workout)
        let routes: [HKWorkoutRoute] = await withCheckedContinuation { continuation in
            let q = HKSampleQuery(
                sampleType: HKSeriesType.workoutRoute(),
                predicate: routePred,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
            ) { _, samples, _ in
                continuation.resume(returning: samples as? [HKWorkoutRoute] ?? [])
            }
            store.execute(q)
        }
        guard !routes.isEmpty else { return [] }

        var allLocations: [CLLocation] = []
        for route in routes {
            let locs: [CLLocation] = await withCheckedContinuation { continuation in
                var buffer: [CLLocation] = []
                let q = HKWorkoutRouteQuery(route: route) { _, newLocs, done, error in
                    if let newLocs {
                        buffer.append(contentsOf: newLocs)
                    }
                    if done || error != nil {
                        continuation.resume(returning: buffer)
                    }
                }
                store.execute(q)
            }
            allLocations.append(contentsOf: locs)
        }

        guard allLocations.count >= 2 else { return [] }
        let maxCoords = 260
        if allLocations.count <= maxCoords {
            return allLocations.map { RunningRouteCoordinate(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude) }
        }
        let step = Double(allLocations.count - 1) / Double(maxCoords - 1)
        return (0..<maxCoords).map { idx in
            let loc = allLocations[min(allLocations.count - 1, Int((Double(idx) * step).rounded()))]
            return RunningRouteCoordinate(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude)
        }
    }

    private func fetchWorkoutQuantitySeries(
        identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        startDate: Date,
        endDate: Date,
        maxPoints: Int,
        transform: @escaping @Sendable (Double) -> Double?
    ) async -> [RunningTimeSeriesPoint] {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { return [] }
        let pred = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: .strictStartDate)
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)

        let raw: [RunningTimeSeriesPoint] = await withCheckedContinuation { continuation in
            let q = HKSampleQuery(
                sampleType: type,
                predicate: pred,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [sort]
            ) { _, samples, _ in
                let pts = (samples as? [HKQuantitySample] ?? []).compactMap { sample -> RunningTimeSeriesPoint? in
                    let rawVal = sample.quantity.doubleValue(for: unit)
                    guard let val = transform(rawVal), val.isFinite else { return nil }
                    let offset = max(0, sample.startDate.timeIntervalSince(startDate))
                    return RunningTimeSeriesPoint(offsetSeconds: offset, value: val)
                }
                continuation.resume(returning: pts)
            }
            store.execute(q)
        }

        guard raw.count > maxPoints, maxPoints >= 4 else { return raw }
        let bucketSize = Double(raw.count) / Double(maxPoints)
        var reduced: [RunningTimeSeriesPoint] = []
        reduced.reserveCapacity(maxPoints)
        for i in 0..<maxPoints {
            let lo = Int(floor(Double(i) * bucketSize))
            let hi = min(raw.count, max(lo + 1, Int(floor(Double(i + 1) * bucketSize))))
            let slice = raw[lo..<hi]
            let avgOffset = slice.reduce(0.0) { $0 + $1.offsetSeconds } / Double(slice.count)
            let avgVal = slice.reduce(0.0) { $0 + $1.value } / Double(slice.count)
            reduced.append(RunningTimeSeriesPoint(offsetSeconds: avgOffset, value: avgVal))
        }
        return reduced
    }

    func fetchSleepSamples(days: Int = 45) async throws -> [SleepSampleInput] {
        guard isHealthDataAvailable else { throw HealthKitServiceError.unavailable }
        guard let sleepType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) else {
            throw HealthKitServiceError.invalidType
        }
        let start = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date.distantPast
        let predicate = HKQuery.predicateForSamples(withStart: start, end: Date(), options: [])
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)

        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: sleepType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [sort]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let mapped: [SleepSampleInput] = (samples as? [HKCategorySample] ?? []).compactMap { sample in
                    guard let value = HKCategoryValueSleepAnalysis(rawValue: sample.value) else { return nil }
                    let stage: SleepStageKind
                    switch value {
                    case .asleepCore: stage = .core
                    case .asleepDeep: stage = .deep
                    case .asleepREM: stage = .rem
                    case .asleepUnspecified: stage = .unspecified
                    case .awake: stage = .awake
                    case .inBed: stage = .inBed
                    @unknown default: stage = .unspecified
                    }
                    let fromWatch = sample.sourceRevision.productType?.hasPrefix("Watch") == true || sample.device?.model == "Watch"
                    let userEntered = (sample.metadata?[HKMetadataKeyWasUserEntered] as? Bool) == true
                    let tzID = sample.metadata?[HKMetadataKeyTimeZone] as? String
                    return SleepSampleInput(
                        startDate: sample.startDate,
                        endDate: sample.endDate,
                        stage: stage,
                        sourceName: sample.sourceRevision.source.name,
                        sourceBundleIdentifier: sample.sourceRevision.source.bundleIdentifier,
                        isAppleWatch: fromWatch,
                        isUserEntered: userEntered,
                        timeZoneIdentifier: tzID
                    )
                }
                continuation.resume(returning: mapped)
            }
            store.execute(query)
        }
    }

    func fetchSleepRecoverySnapshot(
        days: Int = 45,
        maxNights: Int = 14,
        baseSleepNeedHours: Double = 7.5,
        calibrations: [String: SleepNightCalibration] = [:],
        evaluatedAt: Date = Date()
    ) async throws -> SleepRecoverySnapshot {
        let sleepSamples = try await fetchSleepSamples(days: days)

        let start = Calendar.current.date(byAdding: .day, value: -days, to: evaluatedAt) ?? Date.distantPast
        async let hrTask = fetchSleepHeartRates(start: start, end: evaluatedAt)
        async let hrvTask = fetchSleepHRVPoints(start: start, end: evaluatedAt)
        async let respTask = fetchOptionalScalarSeries(
            identifier: .respiratoryRate,
            unit: HKUnit.count().unitDivided(by: .minute()),
            start: start,
            end: evaluatedAt
        )
        async let tempTask = fetchOptionalScalarSeries(
            identifier: .appleSleepingWristTemperature,
            unit: .degreeCelsius(),
            start: start,
            end: evaluatedAt
        )
        async let spo2Task = fetchOptionalScalarSeries(
            identifier: .oxygenSaturation,
            unit: .percent(),
            start: start,
            end: evaluatedAt
        )
        async let stepsTask = fetchStepIntervals(
            start: max(start, Calendar.current.date(byAdding: .day, value: -14, to: evaluatedAt) ?? start),
            end: evaluatedAt
        )
        async let dailyEnergyTask = fetchDailyActiveEnergySeries(start: start, end: evaluatedAt)
        async let workoutsTask = fetchWorkoutLoads(start: start, end: evaluatedAt)

        let (hr, hrv, resp, temp, spo2Raw, steps, dailyEnergy, workouts) = await (
            hrTask, hrvTask, respTask, tempTask, spo2Task, stepsTask, dailyEnergyTask, workoutsTask
        )

        guard !sleepSamples.isEmpty || !hr.isEmpty else {
            return SleepRecoverySnapshot(
                nights: [],
                latestSleepBankHours: 0,
                regularityMinutesSD: nil,
                latestReadiness: nil,
                evaluatedAt: evaluatedAt
            )
        }

        // Convert HKUnit.percent() (0.0...1.0) into 0...100% range
        let spo2Percent: [SleepScalarPoint] = spo2Raw.compactMap { pt in
            let pct = pt.value <= 1.5 ? pt.value * 100.0 : pt.value
            guard pct >= 70.0 && pct <= 100.0 else { return nil }
            return SleepScalarPoint(date: pt.date, value: pct)
        }

        let context = SleepPhysiologyContext(
            heartRates: hr,
            hrvSamples: hrv,
            respiratoryRates: resp,
            wristTemperatures: temp,
            oxygenSaturations: spo2Percent,
            stepIntervals: steps,
            dailyActiveKilocalories: dailyEnergy,
            workouts: workouts,
            baseSleepNeedHours: baseSleepNeedHours,
            calibrations: calibrations
        )

        return SleepRecoveryScorer.evaluate(
            sleepSamples: sleepSamples,
            physiology: context,
            maxNights: maxNights,
            evaluatedAt: evaluatedAt
        )
    }

    private func fetchStepIntervals(start: Date, end: Date) async -> [SleepStepInterval] {
        guard let stepType = HKQuantityType.quantityType(forIdentifier: .stepCount) else { return [] }
        let pred = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)

        return await withCheckedContinuation { continuation in
            let q = HKSampleQuery(sampleType: stepType, predicate: pred, limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { _, samples, _ in
                let pts = (samples as? [HKQuantitySample] ?? []).compactMap { sample -> SleepStepInterval? in
                    let val = sample.quantity.doubleValue(for: .count())
                    guard val.isFinite && val > 0 && sample.endDate > sample.startDate else { return nil }
                    return SleepStepInterval(startDate: sample.startDate, endDate: sample.endDate, steps: val)
                }
                continuation.resume(returning: pts)
            }
            store.execute(q)
        }
    }

    func observeSleepChanges(onChange: @escaping @Sendable () async -> Void) -> HKObserverQuery? {
        guard isHealthDataAvailable,
              let sleepType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) else {
            return nil
        }
        let query = HKObserverQuery(sampleType: sleepType, predicate: nil) { _, complete, error in
            Task {
                if error == nil { await onChange() }
                complete()
            }
        }
        store.execute(query)
        return query
    }

    private func fetchSleepHeartRates(start: Date, end: Date) async -> [SleepHeartRatePoint] {
        guard let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate) else { return [] }
        let pred = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
        let bpmUnit = HKUnit.count().unitDivided(by: .minute())

        return await withCheckedContinuation { continuation in
            let q = HKSampleQuery(sampleType: hrType, predicate: pred, limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { _, samples, _ in
                let pts = (samples as? [HKQuantitySample] ?? []).compactMap { sample -> SleepHeartRatePoint? in
                    let bpm = sample.quantity.doubleValue(for: bpmUnit)
                    guard bpm.isFinite && bpm >= 30 && bpm <= 220 else { return nil }
                    let rawMotion = (sample.metadata?[HKMetadataKeyHeartRateMotionContext] as? NSNumber)?.intValue
                    let motion = rawMotion.flatMap(HKHeartRateMotionContext.init(rawValue:))
                    return SleepHeartRatePoint(
                        timestamp: sample.endDate,
                        bpm: bpm,
                        isSedentary: motion == .sedentary,
                        isActive: motion == .active
                    )
                }
                continuation.resume(returning: pts)
            }
            store.execute(q)
        }
    }

    private func fetchSleepHRVPoints(start: Date, end: Date) async -> [SleepHRVPoint] {
        var results: [SleepHRVPoint] = []
        let pred = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
        let msUnit = HKUnit.secondUnit(with: .milli)

        if let sdnnType = HKQuantityType.quantityType(forIdentifier: .heartRateVariabilitySDNN) {
            let sdnn: [SleepHRVPoint] = await withCheckedContinuation { continuation in
                let q = HKSampleQuery(sampleType: sdnnType, predicate: pred, limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { _, samples, _ in
                    let pts = (samples as? [HKQuantitySample] ?? []).compactMap { sample -> SleepHRVPoint? in
                        let ms = sample.quantity.doubleValue(for: msUnit)
                        guard ms.isFinite && ms > 4 && ms < 300 else { return nil }
                        return SleepHRVPoint(startDate: sample.startDate, endDate: sample.endDate, milliseconds: ms, isRMSSD: false)
                    }
                    continuation.resume(returning: pts)
                }
                store.execute(q)
            }
            results.append(contentsOf: sdnn)
        }

        if #available(iOS 27, watchOS 27, *),
           let rmssdType = HKQuantityType.quantityType(forIdentifier: .heartRateVariabilityRMSSD) {
            let rmssd: [SleepHRVPoint] = await withCheckedContinuation { continuation in
                let q = HKSampleQuery(sampleType: rmssdType, predicate: pred, limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { _, samples, _ in
                    let pts = (samples as? [HKQuantitySample] ?? []).compactMap { sample -> SleepHRVPoint? in
                        let ms = sample.quantity.doubleValue(for: msUnit)
                        guard ms.isFinite && ms > 4 && ms < 300 else { return nil }
                        return SleepHRVPoint(startDate: sample.startDate, endDate: sample.endDate, milliseconds: ms, isRMSSD: true)
                    }
                    continuation.resume(returning: pts)
                }
                store.execute(q)
            }
            results.append(contentsOf: rmssd)
        }

        // Include recent 14-day beat-to-beat heartbeat series RMSSD when high/valid signal quality exists
        let seriesCutoff = max(start, end.addingTimeInterval(-14 * 86_400))
        let seriesPred = HKQuery.predicateForSamples(withStart: seriesCutoff, end: end, options: [])
        let seriesSort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
        let recentSeries: [HKHeartbeatSeriesSample] = await withCheckedContinuation { continuation in
            let q = HKSampleQuery(
                sampleType: HKSeriesType.heartbeat(),
                predicate: seriesPred,
                limit: 48,
                sortDescriptors: [seriesSort]
            ) { _, samples, _ in
                continuation.resume(returning: samples as? [HKHeartbeatSeriesSample] ?? [])
            }
            store.execute(q)
        }
        for series in recentSeries {
            if let assessment = try? await assessRMSSD(for: series),
               let ms = assessment.rmssd,
               ms.isFinite && ms > 4 && ms < 300 {
                results.append(SleepHRVPoint(
                    startDate: series.startDate,
                    endDate: series.endDate,
                    milliseconds: ms,
                    isRMSSD: true
                ))
            }
        }

        return results
    }

    private func fetchOptionalScalarSeries(
        identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        start: Date,
        end: Date
    ) async -> [SleepScalarPoint] {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { return [] }
        let pred = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)

        return await withCheckedContinuation { continuation in
            let q = HKSampleQuery(sampleType: type, predicate: pred, limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { _, samples, _ in
                let pts = (samples as? [HKQuantitySample] ?? []).compactMap { sample -> SleepScalarPoint? in
                    let val = sample.quantity.doubleValue(for: unit)
                    guard val.isFinite else { return nil }
                    return SleepScalarPoint(date: sample.endDate, value: val)
                }
                continuation.resume(returning: pts)
            }
            store.execute(q)
        }
    }

    private func fetchDailyActiveEnergySeries(start: Date, end: Date) async -> [SleepScalarPoint] {
        guard let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned) else { return [] }
        let cal = Calendar.current
        let anchor = cal.startOfDay(for: start)
        let interval = DateComponents(day: 1)
        let pred = HKQuery.predicateForSamples(withStart: anchor, end: end, options: .strictStartDate)

        return await withCheckedContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType: energyType,
                quantitySamplePredicate: pred,
                options: .cumulativeSum,
                anchorDate: anchor,
                intervalComponents: interval
            )
            query.initialResultsHandler = { _, collection, _ in
                var points: [SleepScalarPoint] = []
                collection?.enumerateStatistics(from: anchor, to: end) { stats, _ in
                    if let kcal = stats.sumQuantity()?.doubleValue(for: .kilocalorie()), kcal > 0 {
                        points.append(SleepScalarPoint(date: stats.startDate, value: kcal))
                    }
                }
                continuation.resume(returning: points)
            }
            store.execute(query)
        }
    }

    private func fetchWorkoutLoads(start: Date, end: Date) async -> [SleepWorkoutLoadInput] {
        let pred = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
        let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned)

        return await withCheckedContinuation { continuation in
            let q = HKSampleQuery(sampleType: HKObjectType.workoutType(), predicate: pred, limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { _, samples, _ in
                let loads = (samples as? [HKWorkout] ?? []).map { workout in
                    let kcal = energyType.flatMap { workout.statistics(for: $0)?.sumQuantity()?.doubleValue(for: .kilocalorie()) }
                        ?? max(0, workout.duration / 60.0 * 5.0)
                    return SleepWorkoutLoadInput(startDate: workout.startDate, endDate: workout.endDate, activeKilocalories: kcal)
                }
                continuation.resume(returning: loads)
            }
            store.execute(q)
        }
    }

    func observeStressChanges(onChange: @escaping @Sendable () async -> Void,
                              onError: @escaping @Sendable (Error) async -> Void) async throws -> [HKObserverQuery] {
        var queries: [HKObserverQuery] = []
        for object in readTypes(for: .stress) {
            guard let type = object as? HKSampleType else { continue }
            let enabled = await withCheckedContinuation { continuation in
                store.enableBackgroundDelivery(for: type, frequency: .immediate) { success, _ in
                    continuation.resume(returning: success)
                }
            }
            guard enabled else {
                stopStressObservers(queries)
                await disableStressBackgroundDelivery()
                throw HealthKitServiceError.backgroundDeliveryFailed(type.identifier)
            }
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, complete, error in
                Task {
                    if let error { await onError(error) } else { await onChange() }
                    complete()
                }
            }
            store.execute(query)
            queries.append(query)
        }
        return queries
    }

    func stopStressObservers(_ queries: [HKObserverQuery]) {
        for query in queries { store.stop(query) }
    }

    func disableStressBackgroundDelivery() async {
        let types = readTypes(for: .stress).compactMap { $0 as? HKSampleType }
        for type in types {
            await withCheckedContinuation { continuation in
                store.disableBackgroundDelivery(for: type) { _, _ in continuation.resume() }
            }
        }
    }

    func fetchStressScoreSnapshot(requests: [StressBreathingRequest], evaluatedAt: Date = Date()) async throws -> StressScoreSnapshot {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: evaluatedAt)
        let recentCutoff = calendar.date(byAdding: .day, value: -29, to: today)!
        let baselineStart = calendar.date(byAdding: .day, value: -28, to: recentCutoff)!
        let cutoff = baselineStart.addingTimeInterval(-3600)
        let journal = StressSampleJournal(store: store)
        let types = readTypes(for: .stress).compactMap { $0 as? HKSampleType }
        var failed = Set<String>()
        var observations: [StressObservation] = []
        try await withThrowingTaskGroup(of: (String, [StressObservation]?).self) { group in
            for type in types {
                group.addTask {
                    do {
                        let rows = try await journal.read(type, since: cutoff, transform: self.observation)
                        return (type.identifier, rows)
                    } catch is CancellationError { throw CancellationError() }
                    catch {
                        let failure = error as NSError
                        Logger(subsystem: "cn.cadence.reader", category: "StressHealthKit")
                            .error("Sample query \(type.identifier, privacy: .public): \(failure.domain, privacy: .public) \(failure.code, privacy: .public)")
                        return (type.identifier, nil)
                    }
                }
            }
            for try await (id, rows) in group {
                if let rows { observations += rows } else { failed.insert(id) }
            }
        }
        try Task.checkCancellation()
        if failed.count == types.count { throw HealthKitServiceError.dataUnavailable }
        let required = [HKCategoryTypeIdentifier.sleepAnalysis.rawValue, HKCategoryTypeIdentifier.mindfulSession.rawValue,
                        HKObjectType.workoutType().identifier, HKQuantityTypeIdentifier.stepCount.rawValue]
        return StressSnapshotBuilder.make(from: observations, requests: requests, calendar: calendar,
            recentCutoff: recentCutoff, evaluatedAt: evaluatedAt,
            contextComplete: failed.isDisjoint(with: required), hasReadFailures: !failed.isEmpty,
            stepDataAvailable: !failed.contains(HKQuantityTypeIdentifier.stepCount.rawValue))
    }

    private func observation(for sample: HKSample) async throws -> StressObservation? {
        let source = Self.deviceSourceKey(for: sample)
        if let series = sample as? HKHeartbeatSeriesSample {
            let assessment = try await assessRMSSD(for: series)
            guard let ms = assessment.rmssd, ms.isFinite && ms > 0 else {
                return .rejectedHRV(StressRejectedHRVSample(
                    id: series.uuid.uuidString, startDate: series.startDate, endDate: series.endDate,
                    metric: .rmssd, deviceSource: source, quality: assessment.quality))
            }
            return .hrv(StressHRVSample(id: series.uuid.uuidString, startDate: series.startDate, endDate: series.endDate,
                                        milliseconds: ms, metric: .rmssd, deviceSource: source,
                                        measurementMethod: Self.method(for: sample), signalQuality: assessment.quality))
        }
        if let quantity = sample as? HKQuantitySample {
            switch quantity.quantityType.identifier {
            case HKQuantityTypeIdentifier.heartRate.rawValue:
                let raw = (sample.metadata?[HKMetadataKeyHeartRateMotionContext] as? NSNumber)?.intValue
                let motion = raw.flatMap(HKHeartRateMotionContext.init(rawValue:))
                return .heart(StressHeartRateSample(id: sample.uuid.uuidString, startDate: sample.startDate,
                    endDate: sample.endDate, bpm: quantity.quantity.doubleValue(for: .count().unitDivided(by: .minute())),
                    deviceSource: source, motionContext: motion == .sedentary ? .sedentary : motion == .active ? .active : .unknown))
            case HKQuantityTypeIdentifier.stepCount.rawValue:
                return .steps(StressStepSample(startDate: sample.startDate, endDate: sample.endDate,
                                               count: quantity.quantity.doubleValue(for: .count())))
            default:
                let metric: StressHRVMetric = quantity.quantityType.identifier == HKQuantityTypeIdentifier.heartRateVariabilitySDNN.rawValue ? .sdnn : .recoveryRMSSD
                return .hrv(StressHRVSample(id: sample.uuid.uuidString, startDate: sample.startDate, endDate: sample.endDate,
                    milliseconds: quantity.quantity.doubleValue(for: .secondUnit(with: .milli)), metric: metric,
                    deviceSource: source, measurementMethod: Self.method(for: sample)))
            }
        }
        if let category = sample as? HKCategorySample {
            if category.categoryType.identifier == HKCategoryTypeIdentifier.mindfulSession.rawValue {
                let fromWatch = sample.sourceRevision.productType?.hasPrefix("Watch") == true || sample.device?.model == "Watch"
                let bundle = sample.sourceRevision.source.bundleIdentifier
                let ownSource = bundle == Bundle.main.bundleIdentifier
                    || Bundle.main.bundleIdentifier.map { "\($0).watchkitapp" } == bundle
                    || bundle == "cn.cadence.reader.watchkitapp"
                    || bundle == "cn.clause.reader.watchkitapp"
                let systemSession = fromWatch && (bundle.hasPrefix("com.apple.") || ownSource)
                let motionRatio = ((sample.metadata?[StressHealthMetadata.motionRatio]
                    ?? sample.metadata?[StressHealthMetadata.legacyMotionRatio]) as? NSNumber)?.doubleValue
                return .mindful(StressMindfulInterval(startDate: sample.startDate, endDate: sample.endDate, motionRatio: motionRatio),
                                source: systemSession ? source : "")
            }
            let asleep = category.value != HKCategoryValueSleepAnalysis.inBed.rawValue
                && category.value != HKCategoryValueSleepAnalysis.awake.rawValue
            return .sleep(StressSleepInterval(startDate: sample.startDate, endDate: sample.endDate, isAsleep: asleep))
        }
        if let workout = sample as? HKWorkout {
            let metsUnit = HKUnit.kilocalorie().unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .hour()))
            let mets = workout.metadata?[HKMetadataKeyAverageMETs] as? HKQuantity
            let stats = HKQuantityType.quantityType(forIdentifier: .heartRate).flatMap { workout.statistics(for: $0) }
            let bpm = HKUnit.count().unitDivided(by: .minute())
            let intenseHR = (stats?.averageQuantity()?.doubleValue(for: bpm) ?? 0) >= 150
                || (stats?.maximumQuantity()?.doubleValue(for: bpm) ?? 0) >= 170
            let intense = workout.workoutActivityType == .highIntensityIntervalTraining
                || (mets?.is(compatibleWith: metsUnit) == true && (mets?.doubleValue(for: metsUnit) ?? 0) >= 6)
                || (workout.duration >= 600 && intenseHR)
            return .workout(StressWorkoutInterval(startDate: sample.startDate, endDate: sample.endDate,
                                                  hasReliableHighIntensityRecord: intense))
        }
        return nil
    }

    private static func deviceSourceKey(for sample: HKSample) -> String {
        let model = sample.sourceRevision.productType ?? sample.device?.hardwareVersion ?? sample.device?.model ?? ""
        return [sample.sourceRevision.source.bundleIdentifier, model].joined(separator: "#")
    }

    private static func method(for sample: HKSample) -> StressMeasurementMethod {
        (sample.metadata?[HKMetadataKeyWasUserEntered] as? Bool) == true ? .manual : .background
    }


    private func assessRMSSD(for series: HKHeartbeatSeriesSample) async throws -> StressBeatQualityAssessment {
        let beats: [(time: TimeInterval, precededByGap: Bool)] = try await withCheckedThrowingContinuation { continuation in
            var collected: [(TimeInterval, Bool)] = []
            var resumed = false
            let query = HKHeartbeatSeriesQuery(heartbeatSeries: series) { _, timeSinceStart, precededByGap, done, error in
                guard !resumed else { return }
                if let error {
                    resumed = true
                    continuation.resume(throwing: error)
                    return
                }
                collected.append((timeSinceStart, precededByGap))
                if done {
                    resumed = true
                    continuation.resume(returning: collected)
                }
            }
            store.execute(query)
        }

        return StressBeatQuality.assess(beats, duration: series.endDate.timeIntervalSince(series.startDate))
    }
}
