import SwiftUI

@main
struct CadenceWatchApp: App {
    @AppStorage("CadenceStressDisplayMode") private var mode = "pressure"
    @StateObject private var stress = WatchStressController()

    init() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "CadenceStressDisplayMode") == nil,
           let legacy = defaults.object(forKey: "ClauseStressDisplayMode") {
            defaults.set(legacy, forKey: "CadenceStressDisplayMode")
        }
    }

    var body: some Scene {
        WindowGroup {
            TimelineView(.periodic(from: .now, by: 1)) { clock in
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("数据模式", selection: $mode) {
                            Text("HRV").tag("hrv")
                            Text("实时压力").tag("pressure")
                        }
                        if mode == "hrv" {
                            if let value = stress.fields["rawMs"] as? Double {
                                Text("\(value.formatted(.number.precision(.fractionLength(1)))) ms").font(.title2)
                                Text(stress.fields["rawMetric"] as? String ?? "HRV")
                                if let t = stress.fields["rawTime"] as? Date {
                                    Text(t.formatted(date: .abbreviated, time: .shortened)).font(.caption2)
                                }
                                if let baseline = stress.fields["rawBaseline"] as? Double {
                                    Text("个人基线 \(baseline.formatted(.number.precision(.fractionLength(1)))) ms").font(.caption2)
                                }
                            } else { Text("等待 HRV 样本") }
                        } else { readingContent(now: clock.date) }
                        Divider()
                        monitoringContent
                        Divider()
                        activeMeasurementContent
                        if let message = stress.statusMessage {
                            Text(message).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .privacySensitive()
                }
            }
        }
        .backgroundTask(.appRefresh(WatchStressController.refreshIdentifier)) { _ in
            await stress.handleBackgroundRefresh()
        }
    }

    @ViewBuilder
    private func readingContent(now: Date) -> some View {
        let fields = stress.fields
        let measured = fields["measuredAt"] as? Date
        let score = fields["score"] as? Int
        if let score {
            Text("\(score)").font(.system(.largeTitle, design: .rounded).weight(.bold))
            Text(fields["grade"] as? String ?? "")
        }
        if score != nil, let measured, now.timeIntervalSince(measured) > (fields["lifetime"] as? Double ?? PhysiologicalStressScorer.Constants.staleReadingThresholdSeconds) {
            Text("历史 · " + (fields["status"] as? String ?? "读数")).foregroundStyle(.secondary)
        } else {
            Text(fields["status"] as? String ?? "等待健康数据").foregroundStyle(.secondary)
        }
        if let measured {
            Text(measured.formatted(date: .abbreviated, time: .shortened)).font(.caption2)
        }
        if let ref = fields["referenceTime"] as? Date { Text("参考 HRV · " + ref.formatted(date: .omitted, time: .shortened)).font(.caption2) }
        if let metric = fields["metric"] as? String { Text(metric).font(.caption2) }
        if let quality = fields["quality"] as? String {
            Text("信号质量：\(quality == "high" ? "高" : "受限")").font(.caption2)
        }
        if let motion = fields["motionRatio"] as? Double {
            Text("动作占比 \(Int((motion * 100).rounded()))%").font(.caption2)
        }
    }

    @ViewBuilder
    private var monitoringContent: some View {
        if stress.monitoringEnabled {
            Label("被动监测已启用", systemImage: "checkmark.circle")
                .font(.caption)
            Button("立即刷新") { Task { await stress.enableMonitoring() } }
                .font(.caption)
        } else {
            Button("启用手表监测") { Task { await stress.enableMonitoring() } }
                .buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    private var activeMeasurementContent: some View {
        switch stress.phase {
        case .idle, .completed, .failed:
            Button("开始 3 分钟主动测压") { stress.startActiveMeasurement() }
                .buttonStyle(.borderedProminent)
        case .preparing:
            ProgressView("准备测量…")
        case .measuring:
            Text("剩余 \(stress.secondsRemaining) 秒")
                .font(.title3.weight(.semibold))
            ProgressView(value: Double(180 - stress.secondsRemaining), total: 180)
            if let ratio = stress.motionRatio {
                Text("动作占比 \(Int((ratio * 100).rounded()))%")
                    .font(.caption2)
                    .foregroundStyle(ratio > 0.10 ? .orange : .secondary)
            }
            Button("取消本次测量", role: .destructive) { stress.cancelActiveMeasurement() }
        case .saving:
            ProgressView("保存并匹配 HRV…")
        }
    }
}
