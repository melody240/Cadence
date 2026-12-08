import Foundation
import BackgroundTasks
import HealthKit
import Observation
import OSLog
import UIKit

@MainActor @Observable
final class HealthStore {
    var runningState: HealthLoadState<[RunningWorkoutRecord]> = .idle
    var runningNeedsExpandedAuthorization = false
    var sleepState: HealthLoadState<[SleepNightSummary]> = .idle
    var sleepNeedsExpandedAuthorization = false
    var sleepRecoverySnapshot: SleepRecoverySnapshot?
    var sleepGoalHours: Double = HealthStore.defaultSleepGoalHours
    var sleepCalibrations: [String: SleepNightCalibration] = [:]
    var stressState: HealthLoadState<StressScoreSnapshot> = .idle

    static let defaultSleepGoalHours: Double = 7.5
    static let sleepGoalOptions: [Double] = [6.0, 6.5, 7.0, 7.5, 8.0, 8.5, 9.0, 9.5, 10.0]

    private(set) var breathingRequest: StressBreathingRequest?
    private(set) var backgroundMonitoringMessage: String?
    private(set) var stressAlertMessage: String?
    private(set) var stressAlertsEnabled = false
    @ObservationIgnored private var sleepObserverQuery: HKObserverQuery?
    @ObservationIgnored private var stressQueries: [HKObserverQuery] = []
    @ObservationIgnored private var stressObserverStart: Task<Void, Never>?
    @ObservationIgnored private var stressFallback: Task<Void, Never>?
    @ObservationIgnored private var stressBackgroundRefreshRegistered = false
    @ObservationIgnored private var stressRefresh: Task<Void, Never>?
    @ObservationIgnored private var stressNeedsRefresh = false
    @ObservationIgnored private var stressObserverDebounce: Task<Void, Never>?
    @ObservationIgnored private var lastStressRefreshAt: Date = .distantPast
    @ObservationIgnored private let watchDisplay = StressWatchDisplay()
    var checkInRecords: [RunningCheckInRecord] = []
    var currentDayKey: String = RunningCheckInRepository.localDayKey(for: Date())
    var checkInBanner: String?

    @ObservationIgnored private let healthKit: HealthKitService
    @ObservationIgnored private let checkInRepo: RunningCheckInRepository
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var bannerTask: Task<Void, Never>?

    init(
        healthKit: HealthKitService? = nil,
        checkInRepo: RunningCheckInRepository? = nil
    ) {
        self.healthKit = healthKit ?? .shared
        let repo = checkInRepo ?? RunningCheckInRepository()
        self.checkInRepo = repo
        self.checkInRecords = repo.records
        Self.migrateLegacyDefaultsIfNeeded()
        let savedGoal = UserDefaults.standard.double(forKey: Self.sleepGoalKey)
        if savedGoal >= 6.0 && savedGoal <= 10.0 {
            self.sleepGoalHours = savedGoal
        }
        if let savedCal = try? StressLocalFiles.load([String: SleepNightCalibration].self, at: sleepCalibrationsURL) {
            self.sleepCalibrations = savedCal
        }
        stressAlertsEnabled = UserDefaults.standard.bool(forKey: Self.alertsKey)
        watchDisplay.onBreathingRequest = { [weak self] startedAt, mergeOverlapping in
            await self?.requestBreathingMeasurement(startedAt: startedAt, mergeOverlapping: mergeOverlapping)
        }
        restoreCachedSleep()
        restoreCachedStress()
        registerDayObservers()
        registerStressBackgroundRefresh()
        if UserDefaults.standard.bool(forKey: Self.monitoringKey) { startStressObservers() }
    }

    var isHealthDataAvailable: Bool {
        healthKit.isHealthDataAvailable
    }

    var todayCheckIn: RunningCheckInRecord? {
        checkInRecords.first(where: { $0.dayKey == currentDayKey })
    }

    var isCheckedInToday: Bool {
        todayCheckIn != nil
    }

    func refreshDayAnchor(forceReloadDisk: Bool = false) {
        let nowKey = RunningCheckInRepository.localDayKey(for: Date())
        let dayChanged = currentDayKey != nowKey
        if dayChanged {
            currentDayKey = nowKey
        }
        if forceReloadDisk || dayChanged {
            checkInRepo.reload()
            checkInRecords = checkInRepo.records
        }
    }

    /// Always available locally regardless of HealthKit availability or read permission.
    @discardableResult
    func checkInToday() -> Bool {
        refreshDayAnchor()
        let ok = checkInRepo.checkIn(on: Date())
        checkInRecords = checkInRepo.records
        showBanner(ok ? "已完成今日跑步打卡（\(currentDayKey)）" : "今日已打过卡，同一天只记录一次。")
        return ok
    }

    @discardableResult
    func undoTodayCheckIn() -> Bool {
        refreshDayAnchor()
        let ok = checkInRepo.undo(on: Date())
        checkInRecords = checkInRepo.records
        showBanner(ok ? "已撤销今日跑步打卡" : "今日尚未打卡")
        return ok
    }

    private func isAlreadyLoaded(_ module: HealthModule) -> Bool {
        switch module {
        case .running:
            if case .loaded = runningState { return true }
        case .sleep:
            if case .loaded = sleepState { return true }
        case .stress:
            if case .loaded = stressState { return true }
        }
        return false
    }

    func loadModule(_ module: HealthModule, requestIfNeeded: Bool = false, forceRefresh: Bool = false) async {
        refreshDayAnchor()
        let alreadyLoaded = isAlreadyLoaded(module)
        if alreadyLoaded && !forceRefresh && !requestIfNeeded {
            return
        }

        guard healthKit.isHealthDataAvailable else {
            let msg = "当前设备不支持 Apple 健康（HealthKit）。"
            setUnsupported(for: module, message: msg)
            return
        }

        do {
            if module == .running {
                let basicStatus = try await healthKit.basicRunningAuthorizationRequestStatus()
                let fullStatus = try await healthKit.authorizationRequestStatus(for: .running)
                if basicStatus == .shouldRequest {
                    if requestIfNeeded {
                        if !alreadyLoaded { setLoading(for: module) }
                        try await healthKit.requestReadAuthorization(for: .running)
                        runningNeedsExpandedAuthorization = false
                    } else {
                        setNeedsAuth(for: .running)
                        return
                    }
                } else if fullStatus == .shouldRequest {
                    if requestIfNeeded {
                        try await healthKit.requestReadAuthorization(for: .running)
                        runningNeedsExpandedAuthorization = false
                    } else {
                        // Basic running data is already authorized — load immediately and offer inline upgrade.
                        runningNeedsExpandedAuthorization = true
                    }
                } else {
                    runningNeedsExpandedAuthorization = false
                }
            } else if module == .sleep {
                let basicStatus = try await healthKit.basicSleepAuthorizationRequestStatus()
                let fullStatus = try await healthKit.authorizationRequestStatus(for: .sleep)
                if basicStatus == .shouldRequest {
                    if requestIfNeeded {
                        if !alreadyLoaded { setLoading(for: .sleep) }
                        try await healthKit.requestReadAuthorization(for: .sleep)
                        sleepNeedsExpandedAuthorization = false
                    } else {
                        setNeedsAuth(for: .sleep)
                        return
                    }
                } else if fullStatus == .shouldRequest {
                    if requestIfNeeded {
                        try await healthKit.requestReadAuthorization(for: .sleep)
                        sleepNeedsExpandedAuthorization = false
                    } else {
                        sleepNeedsExpandedAuthorization = true
                    }
                } else {
                    sleepNeedsExpandedAuthorization = false
                }
            } else {
                let status = try await healthKit.authorizationRequestStatus(for: module)
                if status == .shouldRequest {
                    if requestIfNeeded {
                        if !alreadyLoaded { setLoading(for: module) }
                        try await healthKit.requestReadAuthorization(for: module)
                    } else {
                        setNeedsAuth(for: module)
                        return
                    }
                }
            }
        } catch {
            if !alreadyLoaded {
                setFailed(for: module, message: "检查健康权限失败：\(error.localizedDescription)")
            }
            return
        }

        if !alreadyLoaded {
            setLoading(for: module)
        }
        do {
            switch module {
            case .running:
                let workouts = try await healthKit.fetchRunningWorkouts()
                runningState = .loaded(workouts)
            case .sleep:
                ensureSleepObserver()
                let snapshot = try await healthKit.fetchSleepRecoverySnapshot(
                    days: 45,
                    maxNights: 35,
                    baseSleepNeedHours: sleepGoalHours,
                    calibrations: sleepCalibrations
                )
                sleepRecoverySnapshot = snapshot
                sleepState = .loaded(Array(snapshot.nights.prefix(7)))
                let sleepURL = sleepSnapshotURL
                Task.detached(priority: .utility) {
                    try? StressLocalFiles.save(snapshot, at: sleepURL)
                }
            case .stress:
                startStressObservers()
                await refreshStress()
            }
        } catch {
            if !alreadyLoaded {
                setFailed(for: module, message: "读取健康数据失败：\(error.localizedDescription)")
            }
        }
    }

    func authorizeAndLoad(_ module: HealthModule) async {
        guard healthKit.isHealthDataAvailable else {
            setUnsupported(for: module, message: "当前设备不支持 Apple 健康（HealthKit）。")
            return
        }
        setLoading(for: module)
        do {
            try await healthKit.requestReadAuthorization(for: module)
            if module == .running {
                runningNeedsExpandedAuthorization = false
            } else if module == .sleep {
                sleepNeedsExpandedAuthorization = false
            }
            await loadModule(module, requestIfNeeded: false, forceRefresh: true)
        } catch {
            setFailed(for: module, message: "请求健康权限失败：\(error.localizedDescription)")
        }
    }

    func authorizeExpandedRunningMetrics() async {
        guard healthKit.isHealthDataAvailable else { return }
        do {
            try await healthKit.requestReadAuthorization(for: .running)
            runningNeedsExpandedAuthorization = false
            let workouts = try await healthKit.fetchRunningWorkouts()
            runningState = .loaded(workouts)
        } catch {
            // Keep existing loaded workouts intact
        }
    }

    func authorizeExpandedSleepMetrics() async {
        guard healthKit.isHealthDataAvailable else { return }
        do {
            try await healthKit.requestReadAuthorization(for: .sleep)
            sleepNeedsExpandedAuthorization = false
            let snapshot = try await healthKit.fetchSleepRecoverySnapshot(
                days: 45,
                maxNights: 35,
                baseSleepNeedHours: sleepGoalHours,
                calibrations: sleepCalibrations
            )
            sleepRecoverySnapshot = snapshot
            sleepState = .loaded(Array(snapshot.nights.prefix(7)))
            let sleepURL = sleepSnapshotURL
            Task.detached(priority: .utility) {
                try? StressLocalFiles.save(snapshot, at: sleepURL)
            }
        } catch {
            // Keep existing loaded sleep summaries intact
        }
    }

    func setSleepGoalHours(_ hours: Double) async {
        let clamped = min(10.0, max(6.0, (hours * 2.0).rounded() / 2.0))
        guard abs(clamped - sleepGoalHours) > 0.01 else { return }
        sleepGoalHours = clamped
        UserDefaults.standard.set(clamped, forKey: Self.sleepGoalKey)
        guard case .loaded = sleepState else { return }
        await refreshSleepInBackground()
    }

    func sleepCalibration(for nightKey: String) -> SleepNightCalibration {
        sleepCalibrations[nightKey] ?? SleepNightCalibration(nightKey: nightKey)
    }

    func saveSleepCalibration(_ calibration: SleepNightCalibration) async {
        if calibration.isEmpty {
            sleepCalibrations.removeValue(forKey: calibration.nightKey)
        } else {
            sleepCalibrations[calibration.nightKey] = calibration
        }
        let calCopy = sleepCalibrations
        let calURL = sleepCalibrationsURL
        Task.detached(priority: .utility) {
            try? StressLocalFiles.save(calCopy, at: calURL)
        }
        await refreshSleepInBackground()
    }

    func resetSleepCalibration(for nightKey: String) async {
        sleepCalibrations.removeValue(forKey: nightKey)
        let calCopy = sleepCalibrations
        let calURL = sleepCalibrationsURL
        Task.detached(priority: .utility) {
            try? StressLocalFiles.save(calCopy, at: calURL)
        }
        await refreshSleepInBackground()
    }

    func loadRunningWorkoutDetail(for workout: RunningWorkoutRecord) async -> RunningWorkoutDetailPayload {
        await healthKit.fetchRunningWorkoutDetail(
            workoutId: workout.id,
            startDate: workout.startDate,
            endDate: workout.endDate
        )
    }

    private func setLoading(for module: HealthModule) {
        switch module {
        case .running: runningState = .loading
        case .sleep: sleepState = .loading
        case .stress: stressState = .loading
        }
    }

    private func setNeedsAuth(for module: HealthModule) {
        switch module {
        case .running: runningState = .needsAuthorization
        case .sleep: sleepState = .needsAuthorization
        case .stress: stressState = .needsAuthorization
        }
    }

    private func setFailed(for module: HealthModule, message: String) {
        switch module {
        case .running: runningState = .failed(message)
        case .sleep: sleepState = .failed(message)
        case .stress: stressState = .failed(message)
        }
    }

    private func setUnsupported(for module: HealthModule, message: String) {
        switch module {
        case .running: runningState = .unsupported(message)
        case .sleep: sleepState = .unsupported(message)
        case .stress: stressState = .unsupported(message)
        }
    }

    private func showBanner(_ message: String) {
        bannerTask?.cancel()
        checkInBanner = message
        bannerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            self?.checkInBanner = nil
        }
    }

    private static let monitoringKey = "CadenceStressObserverEnabled"
    private static let alertsKey = "CadenceStressAlertsEnabled"
    private static let sleepGoalKey = "CadenceSleepGoalHours"
    private static let legacyMonitoringKey = "ClauseStressObserverEnabled"
    private static let legacyAlertsKey = "ClauseStressAlertsEnabled"
    private static let legacySleepGoalKey = "ClauseSleepGoalHours"

    private static func migrateLegacyDefaultsIfNeeded() {
        let defaults = UserDefaults.standard
        for (newKey, oldKey) in [
            (monitoringKey, legacyMonitoringKey),
            (alertsKey, legacyAlertsKey),
            (sleepGoalKey, legacySleepGoalKey)
        ] {
            if defaults.object(forKey: newKey) == nil, let legacy = defaults.object(forKey: oldKey) {
                defaults.set(legacy, forKey: newKey)
            }
        }
    }
    private var stressDirectory: URL { StressLocalFiles.directory }
    private var sleepSnapshotURL: URL { stressDirectory.appendingPathComponent("latest-sleep.plist") }
    private var sleepCalibrationsURL: URL { stressDirectory.appendingPathComponent("sleep-calibrations.plist") }
    private var requestsURL: URL { stressDirectory.appendingPathComponent("breathing.plist") }
    private var resultURL: URL { stressDirectory.appendingPathComponent("latest-results.plist") }
    private var sentAlertsURL: URL { stressDirectory.appendingPathComponent("sent-alerts.plist") }

    private func restoreCachedSleep() {
        let sleepURL = sleepSnapshotURL
        Task { @MainActor [weak self] in
            let cached = await Task.detached(priority: .userInitiated) {
                try? StressLocalFiles.load(SleepRecoverySnapshot.self, at: sleepURL)
            }.value
            guard let self, let cached, !cached.nights.isEmpty, case .idle = self.sleepState else { return }
            self.sleepRecoverySnapshot = cached
            self.sleepState = .loaded(Array(cached.nights.prefix(7)))
        }
    }

    private func ensureSleepObserver() {
        guard sleepObserverQuery == nil else { return }
        sleepObserverQuery = healthKit.observeSleepChanges { [weak self] in
            await self?.refreshSleepInBackground()
        }
    }

    private func refreshSleepInBackground() async {
        guard case .loaded = sleepState else { return }
        if let snapshot = try? await healthKit.fetchSleepRecoverySnapshot(
            days: 45,
            maxNights: 35,
            baseSleepNeedHours: sleepGoalHours,
            calibrations: sleepCalibrations
        ) {
            sleepRecoverySnapshot = snapshot
            sleepState = .loaded(Array(snapshot.nights.prefix(7)))
            let sleepURL = sleepSnapshotURL
            Task.detached(priority: .utility) {
                try? StressLocalFiles.save(snapshot, at: sleepURL)
            }
        }
    }

    private func restoreCachedStress() {
        let resURL = resultURL
        let reqURL = requestsURL
        Task { @MainActor [weak self] in
            let (cached, requests) = await Task.detached(priority: .userInitiated) { () -> (StressLocalResult?, [StressBreathingRequest]?) in
                let c = try? StressLocalFiles.load(StressLocalResult.self, at: resURL)
                let r = try? StressLocalFiles.load([StressBreathingRequest].self, at: reqURL)
                return (c, r)
            }.value
            guard let self else { return }
            if let lastReq = requests?.last {
                self.breathingRequest = lastReq
                self.watchDisplay.publishBreathingRequest(lastReq)
            }
            if let cached {
                if cached.algorithmVersion == StressLocalResult.currentAlgorithmVersion {
                    if case .idle = self.stressState {
                        self.stressState = .loaded(cached.snapshot)
                        self.watchDisplay.publish(cached.snapshot)
                    }
                } else {
                    await self.refreshStress()
                }
            }
        }
    }

    private static let backgroundRefreshIdentifier = "cn.cadence.reader.stress.refresh"

    private func registerStressBackgroundRefresh() {
        guard !stressBackgroundRefreshRegistered else { return }
        stressBackgroundRefreshRegistered = BGTaskScheduler.shared.register(
            forTaskWithIdentifier: Self.backgroundRefreshIdentifier,
            using: nil
        ) { [weak self] task in
            guard let refresh = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            let work = Task { @MainActor [weak self] in await self?.refreshStress() }
            refresh.expirationHandler = { work.cancel() }
            Task { @MainActor [weak self] in
                await work.value
                self?.scheduleStressBackgroundRefresh()
                refresh.setTaskCompleted(success: !work.isCancelled)
            }
        }
    }

    private func scheduleStressBackgroundRefresh() {
        guard UserDefaults.standard.bool(forKey: Self.monitoringKey) else { return }
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.backgroundRefreshIdentifier)
        let request = BGAppRefreshTaskRequest(identifier: Self.backgroundRefreshIdentifier)
        request.earliestBeginDate = Date().addingTimeInterval(15 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            backgroundMonitoringMessage = "系统后台补算暂未安排，将由 HealthKit 唤醒和下次启动补足。"
        }
    }

    func startStressObservers() {
        guard healthKit.isHealthDataAvailable else { return }
        UserDefaults.standard.set(true, forKey: Self.monitoringKey)
        startStressFallback()
        scheduleStressBackgroundRefresh()
        guard stressQueries.isEmpty, stressObserverStart == nil else { return }
        stressObserverStart = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.stressObserverStart = nil }
            do {
                let queries = try await self.healthKit.observeStressChanges(onChange: { [weak self] in
                    await self?.scheduleObserverStressRefresh()
                }, onError: { [weak self] error in
                    await self?.noteObserverError(error)
                })
                if Task.isCancelled {
                    self.healthKit.stopStressObservers(queries)
                    await self.healthKit.disableStressBackgroundDelivery()
                    return
                }
                self.stressQueries = queries
                self.backgroundMonitoringMessage = nil
            } catch {
                guard !Task.isCancelled else { return }
                self.backgroundMonitoringMessage = "后台传输未完整启用，将使用定时补算：\(error.localizedDescription)"
            }
        }
    }

    private func noteObserverError(_ error: Error) {
        backgroundMonitoringMessage = "HealthKit 观察器错误：\(error.localizedDescription)"
    }

    private func scheduleObserverStressRefresh() {
        stressObserverDebounce?.cancel()
        stressObserverDebounce = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(2200))
            guard !Task.isCancelled, let self else { return }
            let sinceLast = Date().timeIntervalSince(self.lastStressRefreshAt)
            if sinceLast < 8.0 {
                try? await Task.sleep(for: .milliseconds(Int(max(0.5, 8.0 - sinceLast) * 1000)))
                guard !Task.isCancelled else { return }
            }
            await self.refreshStress()
        }
    }

    private func startStressFallback() {
        guard stressFallback == nil else { return }
        stressFallback = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15 * 60))
                guard !Task.isCancelled else { return }
                await self?.refreshStress()
            }
        }
    }

    func setStressAlertsEnabled(_ enabled: Bool) async {
        stressAlertMessage = nil
        if enabled {
            do {
                let granted = try await NotificationService.shared.ensureAuthorized()
                guard granted else {
                    stressAlertMessage = "通知权限未开启，请在系统设置中允许通知。"
                    return
                }
                stressAlertsEnabled = true
                UserDefaults.standard.set(true, forKey: Self.alertsKey)
                if case .loaded(let snapshot) = stressState,
                   let previous = try? StressLocalFiles.load(StressLocalResult.self, at: resultURL) {
                    await deliverStressAlerts(snapshot: snapshot, trial: previous.trial)
                }
            } catch {
                stressAlertMessage = "通知授权失败：\(error.localizedDescription)"
            }
        } else {
            stressAlertsEnabled = false
            UserDefaults.standard.set(false, forKey: Self.alertsKey)
            await NotificationService.shared.cancelAllStressAlerts()
        }
    }

    func requestBreathingMeasurement(startedAt: Date = Date(), mergeOverlapping: Bool = false) async {
        do {
            let now = Date()
            guard startedAt <= now.addingTimeInterval(60), now.timeIntervalSince(startedAt) < 45 * 86_400 else { return }
            var requests = try StressLocalFiles.load([StressBreathingRequest].self, at: requestsURL) ?? []
            requests.removeAll { now.timeIntervalSince($0.startedAt) > 45 * 86_400 }
            if let existing = requests.first(where: { $0.startedAt == startedAt }) {
                breathingRequest = existing
                watchDisplay.publishBreathingRequest(existing)
                await refreshStress()
                return
            }
            if mergeOverlapping,
               let existing = requests.last(where: { $0.startedAt <= startedAt && startedAt <= $0.latestSessionStart }) {
                breathingRequest = existing
                watchDisplay.publishBreathingRequest(existing)
                await refreshStress()
                return
            }
            let request = StressBreathingRequest(startedAt: startedAt)
            requests.append(request)
            requests.sort { $0.startedAt < $1.startedAt }
            try StressLocalFiles.save(requests, at: requestsURL)
            breathingRequest = request
            watchDisplay.publishBreathingRequest(request)
            await refreshStress()
        } catch {
            handleStressFailure(error)
        }
    }

    private func refreshStress() async {
        guard UserDefaults.standard.bool(forKey: Self.monitoringKey) else { return }
        if let task = stressRefresh {
            stressNeedsRefresh = true
            await task.value
            return
        }
        let task = Task { @MainActor in
            repeat {
                stressNeedsRefresh = false
                do {
                    let reqURL = requestsURL
                    let resURL = resultURL
                    let (requests, previous) = await Task.detached(priority: .utility) { () -> ([StressBreathingRequest], StressLocalResult?) in
                        let reqs = (try? StressLocalFiles.load([StressBreathingRequest].self, at: reqURL)) ?? []
                        let prev = try? StressLocalFiles.load(StressLocalResult.self, at: resURL)
                        return (reqs, prev)
                    }.value
                    let snapshot = try await healthKit.fetchStressScoreSnapshot(requests: requests)
                    try Task.checkCancellation()
                    var trial = previous?.trial ?? StressAlertTrial()
                    trial.reconcile(with: snapshot.recentScored, realtime: snapshot.realtime ?? [])
                    if let previous {
                        let lastRefresh = previous.snapshot.evaluatedAt
                        if let point = snapshot.realtime?.last, point.kind != .measured,
                           point.time >= (previous.snapshot.realtime?.last?.time ?? lastRefresh.addingTimeInterval(-point.lifetime)) {
                            trial.observe(point, now: Date())
                        } else if let t = snapshot.latest.measuredAt,
                                  t >= (previous.snapshot.latest.measuredAt ?? lastRefresh) {
                            trial.observe(snapshot.latest, now: Date())
                        }
                    }

                    lastStressRefreshAt = Date()
                    if breathingRequest != requests.last {
                        breathingRequest = requests.last
                    }
                    let currentSnapshot: StressScoreSnapshot? = {
                        if case let .loaded(existing) = stressState { return existing }
                        return nil
                    }()
                    if !Self.isSnapshotVisuallyUnchanged(current: currentSnapshot, next: snapshot) {
                        stressState = .loaded(snapshot)
                        watchDisplay.publish(snapshot)
                    }
                    if let breathingRequest { watchDisplay.publishBreathingRequest(breathingRequest) }
                    let localResult = StressLocalResult(snapshot: snapshot, trial: trial)
                    Task.detached(priority: .utility) {
                        try? StressLocalFiles.save(localResult, at: resURL)
                    }
                    await deliverStressAlerts(snapshot: snapshot, trial: trial)
                } catch {
                    guard !Task.isCancelled else { return }
                    handleStressFailure(error)
                }
            } while stressNeedsRefresh && !Task.isCancelled
            stressRefresh = nil
        }
        stressRefresh = task
        await task.value
    }

    private static func isSnapshotVisuallyUnchanged(current: StressScoreSnapshot?, next: StressScoreSnapshot) -> Bool {
        guard let current else { return false }
        guard current.hasReadFailures == next.hasReadFailures,
              current.latest.status == next.latest.status,
              current.latest.score == next.latest.score,
              current.latest.measuredAt == next.latest.measuredAt,
              current.latest.isStale == next.latest.isStale,
              current.breathingResult?.score == next.breathingResult?.score,
              current.breathingResult?.measuredAt == next.breathingResult?.measuredAt,
              current.realtime?.count == next.realtime?.count,
              current.realtime?.last?.time == next.realtime?.last?.time,
              current.realtime?.last?.score == next.realtime?.last?.score,
              current.dailySummaries?.count == next.dailySummaries?.count,
              current.dailySummaries?.first?.id == next.dailySummaries?.first?.id,
              current.dailySummaries?.first?.averageScore == next.dailySummaries?.first?.averageScore,
              current.dailySummaries?.first?.sleepAverageScore == next.dailySummaries?.first?.sleepAverageScore,
              current.dailySummaries?.first?.intradayPoints.count == next.dailySummaries?.first?.intradayPoints.count,
              current.dailySummaries?.first?.medianHRV == next.dailySummaries?.first?.medianHRV,
              current.dailySummaries?.first?.medianRestingHR == next.dailySummaries?.first?.medianRestingHR,
              current.rawReadings?.count == next.rawReadings?.count else {
            return false
        }
        return true
    }


    private func loadStressCache<T: Decodable>(_ type: T.Type, at url: URL) -> T? {
        do {
            return try StressLocalFiles.load(type, at: url)
        } catch {
            logStressFailure(error, stage: "Load snapshot or breathing requests")
            return nil
        }
    }

    private func logStressFailure(_ error: Error, stage: String) {
        let failure = error as NSError
        Logger(subsystem: "cn.cadence.reader", category: "StressHealthKit")
            .error("\(stage, privacy: .public): \(failure.domain, privacy: .public) \(failure.code, privacy: .public)")
    }

    private func handleStressFailure(_ error: Error) {
        logStressFailure(error, stage: "Refresh or breathing request")
        if case .loaded(var cached) = stressState {
            cached.hasReadFailures = true
            stressState = .loaded(cached)
            watchDisplay.publish(cached)
            if let breathingRequest { watchDisplay.publishBreathingRequest(breathingRequest) }
        } else {
            setFailed(for: .stress, message: error.localizedDescription)
            watchDisplay.publish(nil)
        }
    }

    private func deliverStressAlerts(snapshot: StressScoreSnapshot, trial: StressAlertTrial) async {
        guard stressAlertsEnabled else { return }
        let cutoff = Date().addingTimeInterval(-2 * 86_400)
        var sent = Set((try? StressLocalFiles.load([Date].self, at: sentAlertsURL)) ?? [])
        sent = Set(sent.filter { $0 >= cutoff })
        for candidate in trial.candidates {
            let now = Date()
            guard candidate <= now, !sent.contains(candidate) else { continue }
            let plotted = snapshot.realtime?.first { $0.time == candidate }
            let measured = snapshot.recentScored.first { $0.measuredAt == candidate }
            let estimated = plotted?.canSupportAlert == true
            let score = estimated ? plotted?.score : measured?.score
            let lifetime = estimated ? (plotted?.lifetime ?? 0) : PhysiologicalStressScorer.Constants.staleReadingThresholdSeconds
            guard let score, score >= 90, now.timeIntervalSince(candidate) <= lifetime else { continue }
            if let newest = snapshot.realtime?.last, newest.time > candidate, (newest.score ?? 0) < 90 { continue }
            do {
                _ = try await NotificationService.shared.sendStressAlert(
                    at: candidate, score: score, grade: .from(score: score), estimated: estimated)
                sent.insert(candidate)
                try StressLocalFiles.save(Array(sent).sorted(), at: sentAlertsURL)
                stressAlertMessage = nil
            } catch {
                stressAlertMessage = "高压力提醒发送失败：\(error.localizedDescription)"
            }
        }
    }

    func clearLocalData() {
        UserDefaults.standard.removeObject(forKey: Self.monitoringKey)
        UserDefaults.standard.set(false, forKey: Self.alertsKey)
        UserDefaults.standard.removeObject(forKey: Self.sleepGoalKey)
        UserDefaults.standard.removeObject(forKey: Self.legacyMonitoringKey)
        UserDefaults.standard.removeObject(forKey: Self.legacyAlertsKey)
        UserDefaults.standard.removeObject(forKey: Self.legacySleepGoalKey)
        sleepGoalHours = Self.defaultSleepGoalHours
        stressAlertsEnabled = false
        stressAlertMessage = nil
        backgroundMonitoringMessage = nil
        stressObserverStart?.cancel()
        stressObserverStart = nil
        stressObserverDebounce?.cancel()
        stressObserverDebounce = nil
        stressFallback?.cancel()
        stressFallback = nil
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.backgroundRefreshIdentifier)
        healthKit.stopStressObservers(stressQueries)
        stressQueries = []
        if let sleepObserverQuery {
            healthKit.stopStressObservers([sleepObserverQuery])
            self.sleepObserverQuery = nil
        }
        Task { await healthKit.disableStressBackgroundDelivery() }
        Task { await NotificationService.shared.cancelAllStressAlerts() }
        stressRefresh?.cancel()
        stressRefresh = nil
        stressNeedsRefresh = false
        breathingRequest = nil
        watchDisplay.clear()
        try? StressLocalFiles.remove(stressDirectory)
        bannerTask?.cancel()
        checkInBanner = nil
        checkInRepo.removeAll()
        checkInRecords = []
        currentDayKey = RunningCheckInRepository.localDayKey(for: Date())
        runningState = .idle
        runningNeedsExpandedAuthorization = false
        sleepState = .idle
        sleepNeedsExpandedAuthorization = false
        sleepRecoverySnapshot = nil
        stressState = .idle
    }

    private func registerDayObservers() {
        let nc = NotificationCenter.default
        let names: [Notification.Name] = [
            .NSCalendarDayChanged,
            UIApplication.significantTimeChangeNotification,
            .NSSystemTimeZoneDidChange,
        ]
        observers.append(nc.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification,
                                        object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                await self?.refreshStress()
                await self?.refreshSleepInBackground()
            }
        })
        for name in names {
            let token = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshDayAnchor()
                }
            }
            observers.append(token)
        }
    }
}
