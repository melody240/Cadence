import Combine
import CoreMotion
import Foundation
import HealthKit
import WatchConnectivity
import WatchKit

@MainActor
final class WatchStressController: NSObject, ObservableObject {
    enum MeasurementPhase: Equatable {
        case idle, preparing, measuring, saving, completed, failed
    }

    private static let monitoringKey = "CadenceWatchStressObserverEnabled"
    private static let legacyMonitoringKey = "ClauseWatchStressObserverEnabled"
    static let refreshIdentifier = "cn.cadence.reader.stress.refresh"
    private static let measurementDuration: TimeInterval = 180

    @Published private(set) var fields: [String: Any] = [:]
    @Published private(set) var monitoringEnabled = false
    @Published private(set) var phase: MeasurementPhase = .idle
    @Published private(set) var secondsRemaining = 180
    @Published private(set) var motionRatio: Double?
    @Published private(set) var statusMessage: String?

    private let healthKit = HealthKitService.shared
    private let motionManager = CMMotionManager()
    private var stressQueries: [HKObserverQuery] = []
    private var startingObservers = false
    private var refreshTask: Task<Void, Never>?
    private var needsRefresh = false
    private var measurementTask: Task<Void, Never>?
    private var runtimeSession: WKExtendedRuntimeSession?
    private var measurementStart: Date?
    private var motionWindow: [Double] = []
    private var totalMotionWindows = 0
    private var movingWindows = 0
    private var motionUnavailable = false
    private var currentlyMoving = false

    private var requestsURL: URL { StressLocalFiles.directory.appendingPathComponent("breathing.plist") }
    private var resultURL: URL { StressLocalFiles.directory.appendingPathComponent("latest-results.plist") }

    override init() {
        super.init()
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.monitoringKey) == nil,
           let legacy = defaults.object(forKey: Self.legacyMonitoringKey) {
            defaults.set(legacy, forKey: Self.monitoringKey)
        }
        monitoringEnabled = defaults.bool(forKey: Self.monitoringKey)
        restoreCache()
        WCSession.default.delegate = self
        WCSession.default.activate()
        if monitoringEnabled {
            Task { [weak self] in
                await self?.startObservers()
                await self?.refresh()
                self?.scheduleBackgroundRefresh()
            }
        }
    }

    var isMeasuring: Bool { phase == .preparing || phase == .measuring || phase == .saving }

    func enableMonitoring() async {
        statusMessage = nil
        do {
            try await healthKit.requestReadAuthorization(for: .stress)
            monitoringEnabled = true
            UserDefaults.standard.set(true, forKey: Self.monitoringKey)
            await startObservers()
            await refresh()
            scheduleBackgroundRefresh()
        } catch {
            statusMessage = "无法启用监测：\(error.localizedDescription)"
        }
    }

    func receive(_ applicationContext: [String: Any]) {
        if applicationContext["reset"] as? Bool == true {
            Task { [weak self] in await self?.clearLocalData() }
            return
        }
        mergeDisplay(applicationContext)
        if let startedAt = applicationContext["breathingStartedAt"] as? Date {
            Task { [weak self] in await self?.mergeRequest(startedAt: startedAt, refreshAfterwards: true) }
        }
    }

    func handleBackgroundRefresh() async {
        await refresh()
        scheduleBackgroundRefresh()
    }

    private func clearLocalData() async {
        monitoringEnabled = false
        UserDefaults.standard.set(false, forKey: Self.monitoringKey)
        UserDefaults.standard.removeObject(forKey: Self.legacyMonitoringKey)
        measurementTask?.cancel()
        measurementTask = nil
        stopMotionAndRuntimeSession()
        measurementStart = nil
        phase = .idle
        secondsRemaining = 180
        motionRatio = nil
        healthKit.stopStressObservers(stressQueries)
        stressQueries = []
        await healthKit.disableStressBackgroundDelivery()
        refreshTask?.cancel()
        refreshTask = nil
        needsRefresh = false
        try? StressLocalFiles.remove(StressLocalFiles.directory)
        fields = ["status": "已清除本机数据"]
        statusMessage = nil
    }

    func scheduleBackgroundRefresh() {
        guard monitoringEnabled else { return }
        let preferredDate = Date().addingTimeInterval(15 * 60)
        WKApplication.shared().scheduleBackgroundRefresh(
            withPreferredDate: preferredDate,
            userInfo: Self.refreshIdentifier as NSString
        ) { [weak self] error in
            guard error != nil else { return }
            Task { @MainActor in
                self?.statusMessage = "后台刷新暂未安排，将在下次启动或 HealthKit 唤醒时重试。"
            }
        }
    }

    func startActiveMeasurement() {
        guard !isMeasuring, healthKit.isHealthDataAvailable else { return }
        phase = .preparing
        statusMessage = nil
        measurementTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.healthKit.requestActiveMeasurementAuthorization()
                guard !Task.isCancelled else { return }
                self.beginMotionAndRuntimeSession()
            } catch {
                guard !Task.isCancelled else { return }
                self.phase = .failed
                self.statusMessage = "主动测量授权失败：\(error.localizedDescription)"
            }
        }
    }

    func cancelActiveMeasurement() {
        measurementTask?.cancel()
        measurementTask = nil
        stopMotionAndRuntimeSession()
        measurementStart = nil
        phase = .idle
        secondsRemaining = 180
        motionRatio = nil
        statusMessage = "本次测量已取消，未保存会话。"
    }

    private func beginMotionAndRuntimeSession() {
        guard motionManager.isDeviceMotionAvailable else {
            phase = .failed
            statusMessage = "无法读取手表运动传感器，本次未开始测量。"
            return
        }
        measurementStart = Date()
        secondsRemaining = 180
        motionRatio = nil
        motionWindow.removeAll(keepingCapacity: true)
        totalMotionWindows = 0
        movingWindows = 0
        motionUnavailable = false
        currentlyMoving = false
        phase = .measuring
        statusMessage = "保持自然呼吸和手腕静止"

        let session = WKExtendedRuntimeSession()
        session.delegate = self
        runtimeSession = session
        session.start()

        motionManager.deviceMotionUpdateInterval = 1.0 / 50.0
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, error in
            Task { @MainActor in
                if let motion { self?.recordMotion(motion.userAcceleration) }
                else if error != nil { self?.motionUnavailable = true }
            }
        }
        measurementTask = Task { @MainActor [weak self] in
            guard let self else { return }
            while !Task.isCancelled, let start = self.measurementStart, Date() < start.addingTimeInterval(Self.measurementDuration) {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                let elapsed = Date().timeIntervalSince(start)
                self.secondsRemaining = max(0, Int(ceil(Self.measurementDuration - elapsed)))
            }
            guard !Task.isCancelled else { return }
            await self.finishActiveMeasurement()
        }
    }

    private func recordMotion(_ acceleration: CMAcceleration) {
        guard phase == .measuring else { return }
        let magnitude = sqrt(acceleration.x * acceleration.x + acceleration.y * acceleration.y + acceleration.z * acceleration.z)
        motionWindow.append(magnitude)
        guard motionWindow.count >= 50 else { return }
        let window = motionWindow
        motionWindow.removeAll(keepingCapacity: true)
        let rms = sqrt(window.reduce(0) { $0 + $1 * $1 } / Double(window.count))
        let sorted = window.sorted()
        let p95 = sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.95))]
        currentlyMoving = p95 > 0.08 || rms > 0.035
        totalMotionWindows += 1
        if currentlyMoving { movingWindows += 1 }
        motionRatio = Double(movingWindows) / Double(totalMotionWindows)
        statusMessage = currentlyMoving ? "检测到动作，请保持手腕静止" : "保持自然呼吸和手腕静止"
    }

    private func finishActiveMeasurement() async {
        guard phase == .measuring, let start = measurementStart else { return }
        let end = Date()
        phase = .saving
        measurementTask = nil
        stopMotionAndRuntimeSession()
        let elapsed = end.timeIntervalSince(start)
        let ratio = motionRatio ?? 1
        guard elapsed >= 175, totalMotionWindows >= 170, !motionUnavailable else {
            phase = .failed
            statusMessage = "未获取到足够的静止数据，本次未保存。"
            return
        }
        guard ratio <= 0.10 else {
            phase = .failed
            statusMessage = "手腕晃动较多（\(Int((ratio * 100).rounded()))%），本次未保存，请保持静止后重试。"
            return
        }
        do {
            try await healthKit.saveActiveMindfulSession(start: start, end: end, motionRatio: ratio)
            await mergeRequest(startedAt: start, mergeOverlapping: false, refreshAfterwards: false)
            sendBreathingRequest(startedAt: start)
            phase = .completed
            statusMessage = "测量已完成，稍后同步 HRV 后会更新结果。"
            await refresh()
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled else { return }
                await self?.refresh()
            }
        } catch {
            phase = .failed
            statusMessage = "会话保存失败：\(error.localizedDescription)"
        }
    }

    private func stopMotionAndRuntimeSession() {
        motionManager.stopDeviceMotionUpdates()
        runtimeSession?.invalidate()
        runtimeSession = nil
    }

    private func sendBreathingRequest(startedAt: Date) {
        let payload: [String: Any] = ["kind": "breathingRequest", "startedAt": startedAt, "mergeOverlapping": false]
        let session = WCSession.default
        guard session.activationState == .activated else {
            session.transferUserInfo(payload)
            return
        }
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil) { _ in
                session.transferUserInfo(payload)
            }
        } else {
            session.transferUserInfo(payload)
        }
    }

    private func mergeRequest(startedAt: Date, mergeOverlapping: Bool = true, refreshAfterwards: Bool) async {
        let now = Date()
        guard startedAt <= now.addingTimeInterval(60), now.timeIntervalSince(startedAt) < 45 * 86_400 else { return }
        do {
            var requests = try StressLocalFiles.load([StressBreathingRequest].self, at: requestsURL) ?? []
            requests.removeAll { now.timeIntervalSince($0.startedAt) > 45 * 86_400 }
            let exactDuplicate = requests.contains { $0.startedAt == startedAt }
            if !exactDuplicate && (!mergeOverlapping || !requests.contains(where: { $0.startedAt <= startedAt && startedAt <= $0.latestSessionStart })) {
                requests.append(StressBreathingRequest(startedAt: startedAt))
                requests.sort { $0.startedAt < $1.startedAt }
                try StressLocalFiles.save(requests, at: requestsURL)
            }
            if refreshAfterwards { await refresh() }
        } catch {
            statusMessage = "测量请求保存失败：\(error.localizedDescription)"
        }
    }

    private func startObservers() async {
        guard monitoringEnabled, healthKit.isHealthDataAvailable, stressQueries.isEmpty, !startingObservers else { return }
        startingObservers = true
        defer { startingObservers = false }
        do {
            let queries = try await healthKit.observeStressChanges(onChange: { [weak self] in
                await self?.refresh()
            }, onError: { [weak self] error in
                await self?.noteObserverError(error)
            })
            guard monitoringEnabled else {
                healthKit.stopStressObservers(queries)
                await healthKit.disableStressBackgroundDelivery()
                return
            }
            stressQueries = queries
            statusMessage = nil
        } catch {
            statusMessage = "后台观察未完整启用，将尝试系统定时补算：\(error.localizedDescription)"
        }
    }

    private func noteObserverError(_ error: Error) {
        statusMessage = "HealthKit 观察器错误：\(error.localizedDescription)"
    }

    private func refresh() async {
        guard monitoringEnabled else { return }
        if let refreshTask {
            needsRefresh = true
            await refreshTask.value
            return
        }
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            repeat {
                self.needsRefresh = false
                do {
                    let requests = try StressLocalFiles.load([StressBreathingRequest].self, at: self.requestsURL) ?? []
                    let snapshot = try await self.healthKit.fetchStressScoreSnapshot(requests: requests)
                    try Task.checkCancellation()
                    let previous = try StressLocalFiles.load(StressLocalResult.self, at: self.resultURL)
                    var trial = previous?.trial ?? StressAlertTrial()
                    trial.reconcile(with: snapshot.recentScored)
                    try StressLocalFiles.save(StressLocalResult(snapshot: snapshot, trial: trial), at: self.resultURL)
                    self.mergeDisplay(snapshot.watchFields)
                } catch {
                    if !Task.isCancelled { self.statusMessage = "刷新失败，保留最后有效结果：\(error.localizedDescription)" }
                }
            } while self.needsRefresh && !Task.isCancelled
            self.refreshTask = nil
        }
        refreshTask = task
        await task.value
    }

    private func restoreCache() {
        guard let cached = try? StressLocalFiles.load(StressLocalResult.self, at: resultURL) else { return }
        mergeDisplay(cached.snapshot.watchFields)
    }

    private func mergeDisplay(_ newFields: [String: Any]) {
        let incomingDate = newFields["measuredAt"] as? Date
        let existingDate = fields["measuredAt"] as? Date
        if let incomingDate, let existingDate, incomingDate < existingDate, newFields["score"] != nil { return }
        for key in ["score", "grade", "measuredAt", "metric", "quality", "motionRatio", "lifetime", "referenceTime", "rawTime", "rawMs", "rawMetric", "rawBaseline"] {
            fields.removeValue(forKey: key)
        }
        fields.merge(newFields) { _, new in new }
    }


}

extension WatchStressController: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            if let error { statusMessage = "手机连接暂未激活：\(error.localizedDescription)" }
            receive(session.receivedApplicationContext)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in receive(applicationContext) }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard userInfo["kind"] as? String == "reset" else { return }
        Task { @MainActor in await clearLocalData() }
    }
}

extension WatchStressController: WKExtendedRuntimeSessionDelegate {
    nonisolated func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}

    nonisolated func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        Task { @MainActor in
            guard phase == .measuring else { return }
            statusMessage = "延长运行即将到期，正在结束本次测量。"
            await finishActiveMeasurement()
        }
    }

    nonisolated func extendedRuntimeSessionWillStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        Task { @MainActor in statusMessage = "保持自然呼吸和手腕静止" }
    }

    nonisolated func extendedRuntimeSession(_ extendedRuntimeSession: WKExtendedRuntimeSession,
                                            didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason,
                                            error: Error?) {
        Task { @MainActor in
            guard phase == .measuring else { return }
            measurementTask?.cancel()
            measurementTask = nil
            motionManager.stopDeviceMotionUpdates()
            runtimeSession = nil
            phase = .failed
            statusMessage = error.map { "测量被系统中断：\($0.localizedDescription)" } ?? "测量已中断，本次未保存会话。"
        }
    }
}
