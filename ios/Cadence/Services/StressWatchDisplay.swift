import Foundation
import WatchConnectivity

/// Publishes the latest phone result and receives durable breathing requests from Watch.
@MainActor
final class StressWatchDisplay: NSObject, WCSessionDelegate {
    private var pending: [String: Any]?
    private var breathingStartedAt: Date?
    private var needsResetTransfer = false
    var onBreathingRequest: ((Date, Bool) async -> Void)?

    override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func publish(_ snapshot: StressScoreSnapshot?) {
        var fields = snapshot?.watchFields ?? ["status": "等待 iPhone 更新"]
        if let breathingStartedAt { fields["breathingStartedAt"] = breathingStartedAt }
        pending = fields
        flush()
    }

    func publishBreathingRequest(_ request: StressBreathingRequest?) {
        breathingStartedAt = request?.startedAt
        var fields = pending ?? ["status": "等待 iPhone 更新"]
        fields["breathingStartedAt"] = request?.startedAt
        pending = fields
        flush()
    }

    func clear() {
        breathingStartedAt = nil
        needsResetTransfer = true
        pending = ["status": "已清除本机数据"]
        flush()
    }

    private func flush() {
        guard WCSession.isSupported(), let pending else { return }
        let session = WCSession.default
        guard session.activationState == .activated && session.isPaired && session.isWatchAppInstalled else { return }
        if needsResetTransfer {
            session.transferUserInfo(["kind": "reset"])
            needsResetTransfer = false
        }
        guard !NSDictionary(dictionary: session.applicationContext).isEqual(to: pending) else { return }
        do {
            try session.updateApplicationContext(pending)
            // Keep the latest context for a later watch installation or pairing.
        } catch { /* Retain for activation, reachability change, or next reading. */ }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in flush() }
    }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) { Task { @MainActor in flush() } }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) { Task { @MainActor in flush() } }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        receive(userInfo)
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        receive(message)
    }

    nonisolated private func receive(_ fields: [String: Any]) {
        guard fields["kind"] as? String == "breathingRequest", let startedAt = fields["startedAt"] as? Date else { return }
        let mergeOverlapping = fields["mergeOverlapping"] as? Bool ?? true
        Task { @MainActor in await onBreathingRequest?(startedAt, mergeOverlapping) }
    }
}
