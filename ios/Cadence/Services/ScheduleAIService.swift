import AVFoundation
import Foundation
import Observation
import Speech
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Natural-language AI parser for Reminders and Alarms:
/// 1) User's configured cloud LLM (`ModelConnection`) when AI permission + API key are active
/// 2) On-device Apple Intelligence (`FoundationModels`) on supported iOS 26+ devices
/// 3) Deterministic offline Chinese/English engine (`SchedulePlannerEngine`)
struct ScheduleAIService: Sendable {
    enum ParseSource: Equatable, Sendable {
        case aiModel(String)
        case appleIntelligence
        case offlineFallback(String?)

        var isAI: Bool {
            switch self {
            case .aiModel, .appleIntelligence: true
            case .offlineFallback: false
            }
        }

        var badge: String {
            switch self {
            case let .aiModel(name): "AI · \(name)"
            case .appleIntelligence: "Apple AI"
            case .offlineFallback: "本地解析"
            }
        }

        var shortBadge: String {
            switch self {
            case .aiModel: "AI"
            case .appleIntelligence: "Apple AI"
            case .offlineFallback: "本地"
            }
        }
    }

    static var supportsAppleIntelligence: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            return SystemLanguageModel.default.isAvailable
        }
        #endif
        return false
    }

    struct ParseOutcome: Equatable, Sendable {
        let items: [ScheduleAIItemDraft]
        let source: ParseSource
    }

    private struct EnvelopePayload: Decodable {
        let items: [ItemPayload]
    }

    private struct RecurrencePayload: Decodable {
        let frequency: String?
        let weekdays: [Int]?
        let daysOfWeek: [Int]?
        let endDate: String?
    }

    private struct ItemPayload: Decodable {
        let kind: String?
        let title: String?
        let date: String?
        let relativeDayOffset: Int?
        let relativeMinutesFromNow: Int?
        let hour: Int?
        let minute: Int?
        let notes: String?
        let alertMinutesBefore: Int?
        let alertOffsetsMinutes: [Int]?
        let priority: String?
        let recurrence: RecurrencePayload?
        let keyFragments: [String]?
        let distilledText: String?
    }

    func parse(
        text: String,
        model: ModelConnection?,
        preferRemindersOnly: Bool = false,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) async -> ParseOutcome {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ParseOutcome(items: [], source: .offlineFallback(nil))
        }

        var cloudFailureReason: String?

        // Tier 1: Configured cloud LLM (DeepSeek / OpenAI / Gemini / Anthropic / Custom)
        if let model {
            do {
                let parsed = try await parseWithModel(
                    trimmed,
                    model: model,
                    preferRemindersOnly: preferRemindersOnly,
                    referenceDate: referenceDate,
                    calendar: calendar
                )
                if !parsed.isEmpty {
                    return ParseOutcome(items: parsed, source: .aiModel(model.model))
                }
            } catch {
                cloudFailureReason = error.localizedDescription
            }
        }

        // Tier 2: On-device Apple Intelligence (FoundationModels) when available
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable {
            if let parsed = try? await parseWithAppleIntelligence(
                trimmed,
                preferRemindersOnly: preferRemindersOnly,
                referenceDate: referenceDate,
                calendar: calendar
            ), !parsed.isEmpty {
                return ParseOutcome(items: parsed, source: .appleIntelligence)
            }
        }
        #endif

        // Tier 3: Deterministic offline Chinese/English engine
        let offline = preferRemindersOnly
            ? SchedulePlannerEngine.parseVoiceRemindersOffline(trimmed, referenceDate: referenceDate, calendar: calendar)
            : SchedulePlannerEngine.parseNaturalLanguageOffline(trimmed, referenceDate: referenceDate, calendar: calendar)
        return ParseOutcome(items: offline, source: .offlineFallback(cloudFailureReason))
    }

    private func parseWithModel(
        _ text: String,
        model: ModelConnection,
        preferRemindersOnly: Bool,
        referenceDate: Date,
        calendar: Calendar
    ) async throws -> [ScheduleAIItemDraft] {
        let input = buildInputDictionary(text: text, preferRemindersOnly: preferRemindersOnly, referenceDate: referenceDate, calendar: calendar)
        let client = Client()
        let response: EnvelopePayload = try await client.structuredCompletion(
            model,
            prompt: Self.reminderParsePrompt,
            input: input,
            limit: 1800,
            timeout: 22
        )
        return mapPayloads(
            response.items,
            preferRemindersOnly: preferRemindersOnly,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private func parseWithAppleIntelligence(
        _ text: String,
        preferRemindersOnly: Bool,
        referenceDate: Date,
        calendar: Calendar
    ) async throws -> [ScheduleAIItemDraft] {
        let input = buildInputDictionary(text: text, preferRemindersOnly: preferRemindersOnly, referenceDate: referenceDate, calendar: calendar)
        guard let jsonData = try? JSONSerialization.data(withJSONObject: input),
              let jsonString = String(data: jsonData, encoding: .utf8) else {
            return []
        }
        let session = LanguageModelSession(instructions: Self.reminderParsePrompt)
        let response = try await session.respond(
            to: Prompt(jsonString),
            options: GenerationOptions(temperature: 0.1)
        )
        guard let extracted = Self.extractJSONObject(from: response.content),
              let data = extracted.data(using: .utf8),
              let envelope = try? JSONDecoder().decode(EnvelopePayload.self, from: data) else {
            return []
        }
        return mapPayloads(
            envelope.items,
            preferRemindersOnly: preferRemindersOnly,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }
    #endif

    private func buildInputDictionary(
        text: String,
        preferRemindersOnly: Bool,
        referenceDate: Date,
        calendar: Calendar
    ) -> [String: Any] {
        let todayKey = SchedulePlannerEngine.dayKey(for: referenceDate, calendar: calendar)
        let weekdayNum = calendar.component(.weekday, from: referenceDate)
        let weekdayNames = [1: "周日", 2: "周一", 3: "周二", 4: "周三", 5: "周四", 6: "周五", 7: "周六"]
        let nowHour = calendar.component(.hour, from: referenceDate)
        let nowMin = calendar.component(.minute, from: referenceDate)

        return [
            "text": text,
            "today": todayKey,
            "weekday": weekdayNames[weekdayNum] ?? "",
            "nowTime": String(format: "%02d:%02d", nowHour, nowMin),
            "remindersOnly": preferRemindersOnly,
        ]
    }

    private func mapPayloads(
        _ payloads: [ItemPayload],
        preferRemindersOnly: Bool,
        referenceDate: Date,
        calendar: Calendar
    ) -> [ScheduleAIItemDraft] {
        payloads.compactMap { item in
            let title = (item.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }

            let kind: ScheduleCreateKind = .reminder

            let resolved: (date: Date, hasSpecificTime: Bool)? = {
                if let relMin = item.relativeMinutesFromNow, relMin > 0, relMin <= 10_080 {
                    return (referenceDate.addingTimeInterval(TimeInterval(relMin * 60)), true)
                }
                return SchedulePlannerEngine.resolveStructuredTime(
                    dateString: item.date,
                    relativeDayOffset: item.relativeDayOffset,
                    hour: item.hour,
                    minute: item.minute,
                    referenceDate: referenceDate,
                    calendar: calendar
                )
            }()

            let recurrence: ScheduleRecurrenceRule = {
                guard let r = item.recurrence, let f = r.frequency?.lowercased(),
                      let freq = ScheduleRecurrenceFrequency(rawValue: f) else { return .none }
                let endDate: Date? = r.endDate.flatMap { str in
                    SchedulePlannerEngine.resolveStructuredTime(
                        dateString: str, relativeDayOffset: nil, hour: 23, minute: 59,
                        referenceDate: referenceDate, calendar: calendar
                    )?.date
                }
                let days = r.weekdays ?? r.daysOfWeek ?? []
                return ScheduleRecurrenceRule(frequency: freq, weekdays: days, endDate: endDate)
            }()

            let priority: SchedulePriority = {
                switch (item.priority ?? "").lowercased() {
                case "high": return .high
                case "medium": return .medium
                case "low": return .low
                default: return .none
                }
            }()

            let offsets: [Int] = {
                if let multi = item.alertOffsetsMinutes, !multi.isEmpty {
                    return ScheduleAlertPresets.normalizedOffsets(multi)
                }
                if let m = item.alertMinutesBefore {
                    return ScheduleAlertPresets.normalizedOffsets([m])
                }
                if resolved != nil {
                    return [0]
                }
                return []
            }()

            let keyFragments = (item.keyFragments ?? [])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let rawDistilled = (item.distilledText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let distilledSummary = rawDistilled.isEmpty
                ? SchedulePlannerEngine.formatDistilledSummary(
                    title: title,
                    dueDate: resolved?.date,
                    hasSpecificTime: resolved?.hasSpecificTime ?? false,
                    referenceDate: referenceDate,
                    calendar: calendar
                )
                : rawDistilled

            return ScheduleAIItemDraft(
                kind: kind,
                isSelected: true,
                title: title,
                dueDate: resolved?.date,
                hasSpecificTime: resolved?.hasSpecificTime ?? false,
                notes: (item.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                alertOffsetsMinutes: offsets,
                recurrence: recurrence,
                priority: priority,
                keyFragments: keyFragments,
                distilledDisplayText: distilledSummary
            )
        }
    }

    private static func extractJSONObject(from raw: String) -> String? {
        guard let start = raw.firstIndex(of: "{"),
              let end = raw.lastIndex(of: "}") else { return nil }
        guard start <= end else { return nil }
        return String(raw[start...end])
    }

    private static let reminderParsePrompt = """
    你是自然语言提醒提炼引擎。请把用户的口语或文字整理成简洁、自然的中文提醒事项。
    规则：
    1. 结合 today、weekday、nowTime 精确推算时间：
       - 若表达“半小时后/15分钟后”等相对时长，填 relativeMinutesFromNow（正整数分钟）。
       - 否则填 date (YYYY-MM-DD) 或 relativeDayOffset（0=今天，1=明天，2=后天），24小时制填 hour (0-23) 与 minute (0-59)；无具体时刻时 hour/minute 填 null。
    2. title 写成自然简短的动作短语（如把“有一个会议”润色为“参加会议”，不含时间词和口头禅）。
    3. keyFragments 必须是用户原文中真正出现过的 1–3 个关键子串（如原文“今天下午有一个会议，在今天下午2:00的时候提醒我” -> keyFragments: ["会议", "2:00"]），用于界面保留关键文字、消散多余词。
    4. distilledText 写成一句最简洁自然的最终展示短句（如“今天 14:00 参加会议”）。
    5. 识别提前提醒 alertOffsetsMinutes（分钟数组，有具体时间默认 [0]）、重复 recurrence、重要程度 priority (none/low/medium/high)。
    只输出严格 JSON 对象，不要解释或代码块：
    {"items":[{"kind":"reminder","title":"参加会议","date":"2026-12-08","relativeDayOffset":0,"relativeMinutesFromNow":null,"hour":14,"minute":0,"notes":"","alertOffsetsMinutes":[0],"priority":"none","recurrence":null,"keyFragments":["会议","2:00"],"distilledText":"今天 14:00 参加会议"}]}
    """
}

// MARK: - On-Device Voice Recognition Controller (Zero-Allocation 3-Band Telemetry)

struct VoiceAcousticFrame: Equatable, Sendable {
    var level: CGFloat = 0
    var low: CGFloat = 0
    var mid: CGFloat = 0
    var high: CGFloat = 0
    var syllablePulse: CGFloat = 0

    static let zero = VoiceAcousticFrame()
}

@MainActor @Observable
final class ScheduleVoiceRecognizer {
    enum Phase: Equatable {
        case idle
        case preparing
        case listening
        case committing
        case permissionDenied(String)
        case error(String)
    }

    var phase: Phase = .idle
    var transcript: String = ""
    @ObservationIgnored var audioLevel: CGFloat = 0
    @ObservationIgnored var acoustic: VoiceAcousticFrame = .zero

    var isListening: Bool {
        phase == .listening || phase == .preparing
    }

    nonisolated private static let audioHardwareQueue = DispatchQueue(
        label: "cn.cadence.voice.audio-hardware",
        qos: .userInitiated
    )

    @ObservationIgnored var onAutoSilenceFinish: (@MainActor (String) -> Void)?
    @ObservationIgnored private var audioEngine: AVAudioEngine?
    @ObservationIgnored private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var recognitionTask: SFSpeechRecognitionTask?
    @ObservationIgnored private var silenceWatchTask: Task<Void, Never>?
    @ObservationIgnored private var sessionToken = UUID()
    @ObservationIgnored private var lastMeterUpdate: TimeInterval = 0
    @ObservationIgnored private var lastVoiceActivityUptime: TimeInterval = 0
    @ObservationIgnored private var previousRawLevel: CGFloat = 0

    func startListening() async -> Bool {
        guard !isListening else { return true }
        stopAudioPipeline(clearTranscript: true)
        phase = .preparing

        // A cancelled permission sheet must not start recording after the orb closed.
        let token = sessionToken
        guard await ensurePermissions(for: token), sessionToken == token, !Task.isCancelled else { return false }

        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")) ?? SFSpeechRecognizer(locale: .current),
              recognizer.isAvailable else {
            phase = .error("语音识别暂不可用")
            return false
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

        let weakBox = WeakVoiceBox(self)

        // Spin up AVAudioSession + AVAudioEngine completely off MainActor so the 120Hz opening spring never hitches!
        let startupResult: Result<AVAudioEngine, Error> = await withCheckedContinuation { continuation in
            Self.audioHardwareQueue.async {
                do {
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
                    try session.setActive(true, options: .notifyOthersOnDeactivation)

                    let engine = AVAudioEngine()
                    let inputNode = engine.inputNode
                    let recordingFormat = inputNode.outputFormat(forBus: 0)
                    guard recordingFormat.sampleRate > 0, recordingFormat.channelCount > 0 else {
                        try? session.setActive(false, options: .notifyOthersOnDeactivation)
                        throw NSError(domain: "CadenceVoice", code: -2, userInfo: [NSLocalizedDescriptionKey: "未检测到可用麦克风"])
                    }

                    let sampleRate = Float(recordingFormat.sampleRate)
                    inputNode.removeTap(onBus: 0)
                    inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
                        request.append(buffer)
                        let now = ProcessInfo.processInfo.systemUptime
                        guard weakBox.shouldDispatchMeter(at: now) else { return }
                        let frame = Self.computeAcousticFrame(buffer, sampleRate: sampleRate)
                        Task { @MainActor in
                            weakBox.target?.ingestAcousticFrame(frame, token: token)
                        }
                    }

                    engine.prepare()
                    try engine.start()
                    continuation.resume(returning: .success(engine))
                } catch {
                    continuation.resume(returning: .failure(error))
                }
            }
        }

        // Guard against user cancelling while hardware was spinning up
        guard sessionToken == token else {
            if case let .success(orphanEngine) = startupResult {
                Self.teardownHardwareAsync(engine: orphanEngine)
            }
            return false
        }

        switch startupResult {
        case let .success(engine):
            audioEngine = engine
            recognitionRequest = request
            phase = .listening
            lastVoiceActivityUptime = ProcessInfo.processInfo.systemUptime
            startSilenceWatcher(token: token)

            recognitionTask = recognizer.recognitionTask(with: request) { result, error in
                let text = result?.bestTranscription.formattedString
                let isFinal = result?.isFinal ?? false
                let errDesc = error?.localizedDescription
                Task { @MainActor in
                    guard let owner = weakBox.target, owner.sessionToken == token else { return }
                    if let text, !text.isEmpty {
                        if text != owner.transcript {
                            owner.transcript = text
                            owner.lastVoiceActivityUptime = ProcessInfo.processInfo.systemUptime
                        }
                    }
                    if isFinal, owner.phase == .listening {
                        let captured = owner.finishAndCaptureTranscript()
                        owner.onAutoSilenceFinish?(captured)
                    } else if let errDesc, !isFinal, owner.phase == .listening {
                        if owner.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            owner.stopAudioPipeline(clearTranscript: false)
                            owner.phase = .error(errDesc)
                        }
                    }
                }
            }
            return true

        case let .failure(error):
            stopAudioPipeline(clearTranscript: false)
            phase = .error(error.localizedDescription)
            return false
        }
    }

    func finishAndCaptureTranscript() -> String {
        let captured = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        stopAudioPipeline(clearTranscript: false)
        return captured
    }

    func cancel() {
        stopAudioPipeline(clearTranscript: true)
        phase = .idle
    }

    func resetToIdle() {
        stopAudioPipeline(clearTranscript: true)
        phase = .idle
    }

    private func startSilenceWatcher(token: UUID) {
        silenceWatchTask?.cancel()
        silenceWatchTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(220))
                guard let self, self.sessionToken == token, self.phase == .listening else { break }
                let trimmed = self.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed.count >= 2 else { continue }
                let silentFor = ProcessInfo.processInfo.systemUptime - self.lastVoiceActivityUptime
                if silentFor >= 1.28 {
                    let captured = self.finishAndCaptureTranscript()
                    if !captured.isEmpty {
                        self.onAutoSilenceFinish?(captured)
                    }
                    break
                }
            }
        }
    }

    private func stopAudioPipeline(clearTranscript: Bool) {
        silenceWatchTask?.cancel()
        silenceWatchTask = nil
        sessionToken = UUID()

        let oldEngine = audioEngine
        audioEngine = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        audioLevel = 0
        acoustic = .zero
        previousRawLevel = 0
        if clearTranscript {
            transcript = ""
        }
        Self.teardownHardwareAsync(engine: oldEngine)
    }

    nonisolated private static func teardownHardwareAsync(engine: AVAudioEngine?) {
        audioHardwareQueue.async {
            if let engine {
                engine.stop()
                engine.inputNode.removeTap(onBus: 0)
            }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private func ingestAcousticFrame(_ raw: VoiceAcousticFrame, token: UUID) {
        guard sessionToken == token, phase == .listening else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastMeterUpdate >= 0.033 else { return }
        lastMeterUpdate = now

        func smooth(_ current: CGFloat, _ target: CGFloat) -> CGFloat {
            let next = target > current
                ? current * 0.32 + target * 0.68
                : current * 0.76 + target * 0.24
            return min(1.0, max(0.0, next))
        }

        let onset = max(0, (raw.level - previousRawLevel) * 2.6)
        previousRawLevel = raw.level
        let nextPulse = onset > acoustic.syllablePulse
            ? min(1.0, onset)
            : max(0.0, acoustic.syllablePulse * 0.78)

        let next = VoiceAcousticFrame(
            level: smooth(acoustic.level, raw.level),
            low: smooth(acoustic.low, raw.low),
            mid: smooth(acoustic.mid, raw.mid),
            high: smooth(acoustic.high, raw.high),
            syllablePulse: nextPulse
        )
        acoustic = next
        audioLevel = next.level
        if next.level > 0.36 || nextPulse > 0.26 {
            lastVoiceActivityUptime = now
        }
    }

    private func ensurePermissions(for token: UUID) async -> Bool {
        let micGranted = await AVAudioApplication.requestRecordPermission()
        guard sessionToken == token, !Task.isCancelled else { return false }
        guard micGranted else {
            phase = .permissionDenied("未开启麦克风权限")
            return false
        }

        let speechStatus: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
        guard sessionToken == token, !Task.isCancelled else { return false }
        guard speechStatus == .authorized else {
            phase = .permissionDenied("未开启语音识别权限")
            return false
        }
        return true
    }

    /// Zero-allocation 3-band perceptual IIR crossover (~2 µs on audio thread).
    nonisolated private static func computeAcousticFrame(_ buffer: AVAudioPCMBuffer, sampleRate: Float) -> VoiceAcousticFrame {
        guard let channelData = buffer.floatChannelData?[0] else { return .zero }
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return .zero }

        let count = min(frameLength, 512)
        let sr = max(8000.0, sampleRate)
        let twoPi = Float.pi * 2.0
        let alphaLow = (twoPi * 420.0 / sr) / (1.0 + twoPi * 420.0 / sr)
        let alphaMid = (twoPi * 2200.0 / sr) / (1.0 + twoPi * 2200.0 / sr)

        var lp1: Float = 0
        var lp2: Float = 0
        var sumTotal: Float = 0
        var sumLow: Float = 0
        var sumMid: Float = 0
        var sumHigh: Float = 0

        for idx in 0..<count {
            let x = channelData[idx]
            lp1 += alphaLow * (x - lp1)
            lp2 += alphaMid * (x - lp2)
            let mid = lp2 - lp1
            let high = x - lp2

            sumTotal += x * x
            sumLow += lp1 * lp1
            sumMid += mid * mid
            sumHigh += high * high
        }

        let invN = 1.0 / Float(count)
        func normDB(_ meanSq: Float, floorDB: Float, spanDB: Float) -> CGFloat {
            let rms = sqrt(meanSq)
            let db = 20.0 * log10(max(rms, 1e-5))
            return CGFloat(min(1.0, max(0.0, (db - floorDB) / spanDB)))
        }

        return VoiceAcousticFrame(
            level: normDB(sumTotal * invN, floorDB: -50.0, spanDB: 40.0),
            low: normDB(sumLow * invN, floorDB: -52.0, spanDB: 40.0),
            mid: normDB(sumMid * invN, floorDB: -50.0, spanDB: 38.0),
            high: normDB(sumHigh * invN, floorDB: -58.0, spanDB: 38.0),
            syllablePulse: 0
        )
    }
}

private final class WeakVoiceBox: @unchecked Sendable {
    weak var target: ScheduleVoiceRecognizer?
    private var lastDispatchUptime: TimeInterval = 0

    init(_ target: ScheduleVoiceRecognizer) {
        self.target = target
    }

    func shouldDispatchMeter(at now: TimeInterval) -> Bool {
        guard now - lastDispatchUptime >= 0.026 else { return false }
        lastDispatchUptime = now
        return true
    }
}
