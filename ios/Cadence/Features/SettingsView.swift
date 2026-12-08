import SwiftUI

struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(HealthStore.self) private var healthStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var showReset = false
    @State private var error: String?
    @State private var activeSample: String?

    private let hapticSamples: [(id: String, title: String, icon: String, event: StudyHaptic)] = [
        ("press", "轻点", "hand.point.up.left", .press),
        ("submit", "发送", "paperplane.fill", .submit),
        ("expand", "展开", "rectangle.expand.vertical", .expand),
        ("arrive", "完成", "square.stack.3d.down.right.fill", .arrive(5)),
    ]

    var body: some View {
        Form {
            Section("通用") {
                Picker(selection: Binding(
                    get: { store.launchModule },
                    set: { next in
                        store.playHaptic(.selection)
                        store.updateLaunchModule(next)
                    }
                )) {
                    ForEach(LaunchModulePreference.allCases) { option in
                        Text(option.title).tag(option)
                    }
                } label: {
                    Label("启动时打开", systemImage: "arrow.up.forward.app")
                }
                .accessibilityIdentifier("settings.launchModule")

                NavigationLink {
                    ModelSettingsView()
                } label: {
                    LabeledContent {
                        Text(store.aiAllowed ? store.aiLabel : "已关闭")
                            .lineLimit(1)
                    } label: {
                        HStack(spacing: 8) {
                            GeminiSparkleIcon(size: 15, animating: store.aiAllowed && !store.reduceMotionEnabled && !systemReduceMotion)
                            Text("在线模型")
                        }
                    }
                }
            }

            Section("英语学习") {
                NavigationLink {
                    MemoSettingsView()
                } label: {
                    LabeledContent {
                        Text(store.memoToken.isEmpty ? store.book.title : "已连接 · \(store.book.title)")
                            .lineLimit(1)
                    } label: {
                        Label("墨墨与比对词本", systemImage: "books.vertical")
                    }
                }
            }

            Section("健康") {
                Picker(selection: Binding(
                    get: { healthStore.sleepGoalHours },
                    set: { value in
                        store.playHaptic(.selection)
                        Task { await healthStore.setSleepGoalHours(value) }
                    }
                )) {
                    ForEach(HealthStore.sleepGoalOptions, id: \.self) { hours in
                        Text(Self.formatSleepGoal(hours)).tag(hours)
                    }
                } label: {
                    Label("睡眠目标", systemImage: "bed.double.fill")
                }
                .accessibilityIdentifier("settings.sleepGoal")

                Toggle(isOn: Binding(
                    get: { healthStore.stressAlertsEnabled },
                    set: { enabled in
                        store.playHaptic(.toggle(enabled))
                        Task { await healthStore.setStressAlertsEnabled(enabled) }
                    }
                )) {
                    Label("高压力提醒", systemImage: "waveform.path.ecg")
                }
                .accessibilityIdentifier("settings.stressAlerts")

                if let alertMsg = healthStore.stressAlertMessage {
                    InlineError(message: alertMsg)
                }
            }

            Section("日程与提醒") {
                NavigationLink {
                    ScheduleSettingsView()
                } label: {
                    LabeledContent {
                        Text(ScheduleAlertPresets.summaryText(for: scheduleStore.preferences.defaultReminderAlertOffsets) ?? "不提醒")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } label: {
                        Label("日程与提醒", systemImage: "calendar.day.timeline.left")
                    }
                }
                .accessibilityIdentifier("settings.schedule")
            }

            Section {
                Toggle(isOn: Binding(get: { store.reduceMotionEnabled || systemReduceMotion }, set: { enabled in
                    store.state.reduceMotion = enabled
                    store.persist()
                    store.playHaptic(.toggle(enabled))
                })) {
                    Label("减弱动态效果", systemImage: "sparkles.rectangle.stack")
                }
                .disabled(systemReduceMotion)
                .accessibilityIdentifier("settings.reduceMotion")

                Toggle(isOn: Binding(get: { store.hapticsEnabled }, set: { enabled in
                    store.state.hapticsEnabled = enabled
                    store.persist()
                    if enabled { store.playHaptic(.toggle(true)) }
                })) {
                    Label("触感反馈", systemImage: "waveform")
                }
                .accessibilityIdentifier("settings.haptics")

                if store.hapticsEnabled {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(hapticSamples, id: \.id) { sample in
                            let highlighted = activeSample == sample.id
                            Button {
                                activeSample = sample.id
                                store.playHaptic(sample.event)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: sample.icon)
                                        .font(.caption.weight(.semibold))
                                    Text(sample.title)
                                        .font(.caption.weight(.semibold))
                                }
                                .foregroundStyle(highlighted ? store.activeTheme.tint : Color.primary)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .background(
                                    highlighted ? store.activeTheme.tintSoft : store.activeTheme.subtleCard,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                            }
                            .buttonStyle(CadencePressStyle(scale: 0.94))
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("动效与触感")
            } footer: {
                if systemReduceMotion {
                    Text("减弱动态效果已跟随系统设置")
                }
            }

            Section("隐私与数据") {
                NavigationLink {
                    PrivacyView()
                } label: {
                    Label("隐私与数据", systemImage: "hand.raised.fill")
                }
                Button(role: .destructive) {
                    store.playHaptic(.warning)
                    showReset = true
                } label: {
                    Label("清除本机内容与凭证", systemImage: "trash")
                }
                if let message = error ?? store.persistenceError { InlineError(message: message) }
            }
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") {
                    store.playHaptic(.soft)
                    dismiss()
                }
            }
        }
        .confirmationDialog("清除本机内容与凭证？", isPresented: $showReset, titleVisibility: .visible) {
            Button("清除本机数据", role: .destructive) {
                do {
                    store.playHaptic(.delete)
                    try store.clearWorkspace()
                    scheduleStore.clearLocalData()
                    healthStore.clearLocalData()
                    dismiss()
                } catch {
                    self.error = error.localizedDescription
                    store.playHaptic(.error)
                }
            }
        } message: {
            Text("将清除草稿、上次分析、保存的 API Key 和墨墨凭证，并取消定时通知、删除跑步打卡。不会删除系统日历、提醒事项或 Apple 健康数据。")
        }
    }

    private static func formatSleepGoal(_ hours: Double) -> String {
        if abs(hours.rounded() - hours) < 0.01 {
            return "\(Int(hours.rounded())) 小时"
        }
        return String(format: "%.1f 小时", hours)
    }
}

struct ModelSettingsView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var configuration = ModelPreference()
    @State private var key = ""
    @State private var consent = false
    @State private var loaded = false
    @State private var visible = false
    @State private var models: [String] = []
    @State private var message: String?
    @State private var fetch: Task<Void, Never>?
    @State private var consentAutoReset = false
    @State private var manualConsentOff = false
    @State private var confirmEnableAI = false

    var body: some View {
        Form {
            Section {
                Toggle("允许使用在线 AI", isOn: Binding(
                    get: { consent },
                    set: { value in
                        consent = value
                        manualConsentOff = !value
                        if value { consentAutoReset = false }
                        store.playHaptic(.toggle(value))
                    }
                ))
            } footer: {
                Text(disclosure)
            }
            Section("模型") {
                Picker("服务商", selection: $configuration.provider) {
                    ForEach(ModelProvider.allCases) { Text($0.title).tag($0) }
                }
                TextField("HTTPS 服务地址", text: $configuration.baseUrl)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("模型名称", text: $configuration.model)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                if !models.isEmpty {
                    Picker("可用模型", selection: $configuration.model) {
                        if !models.contains(configuration.model) {
                            Text(configuration.model.isEmpty ? "手动填写" : configuration.model).tag(configuration.model)
                        }
                        ForEach(models, id: \.self) { Text($0).tag($0) }
                    }
                }
                if fetch != nil {
                    WorkProgress(title: "读取模型列表", cancel: { fetch?.cancel() })
                } else {
                    Button("获取模型列表", action: fetchModels)
                        .disabled(!consent && Grammar.clean(key).isEmpty)
                }
            }
            .disabled(fetch != nil)
            Section {
                if visible {
                    TextField("API Key", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
                } else {
                    SecureField("API Key", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                Toggle("显示 API Key", isOn: Binding(
                    get: { visible },
                    set: { value in
                        visible = value
                        store.playHaptic(.toggle(value))
                    }
                ))
                PasteButton(payloadType: String.self) {
                    if let value = $0.first {
                        key = Grammar.clean(value)
                        store.playHaptic(.copy)
                    }
                }
                Toggle("在本机记住 API Key", isOn: Binding(
                    get: { configuration.remember },
                    set: { value in
                        configuration.remember = value
                        store.playHaptic(.toggle(value))
                    }
                ))
            } footer: {
                Text(Grammar.clean(key).isEmpty && configuration.provider != .deepseek
                     ? "未填写 API Key 时将使用服务器默认 DeepSeek 模型；如需使用所选服务商，请填写对应 API Key。"
                     : "留空使用服务器的默认 DeepSeek 模型。记住的密钥储存在本机钥匙串。")
            }
            if let message { Section { InlineError(message: message) } }
        }
        .navigationTitle("模型设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存", action: save).disabled(fetch != nil)
            }
        }
        .onAppear {
            guard !loaded else { return }
            configuration = store.state.model
            key = store.modelKey
            consent = store.aiAllowed
            loaded = true
        }
        .onChange(of: configuration.provider) { old, new in
            guard loaded, old != new, new != store.state.model.provider || configuration != store.state.model else { return }
            store.playHaptic(.selection)
            configuration.baseUrl = new.defaults.url
            configuration.model = new.defaults.model
            if consent { consentAutoReset = true }
            manualConsentOff = false
            consent = false
            models = []
            fetch?.cancel()
        }
        .onChange(of: configuration.baseUrl) { old, new in
            if loaded, old != new, new != store.state.model.baseUrl {
                if consent { consentAutoReset = true }
                manualConsentOff = false
                consent = false
                models = []
            }
        }
        .onChange(of: key.isEmpty) { _, empty in
            if loaded, empty != store.modelKey.isEmpty {
                if consent { consentAutoReset = true }
                manualConsentOff = false
                consent = false
            }
        }
        .confirmationDialog("是否同时开启在线 AI？", isPresented: $confirmEnableAI, titleVisibility: .visible) {
            Button("开启在线 AI 并保存") {
                consent = true
                commitSave(consent: true)
            }
            Button("仅保存配置（暂不开启）") {
                commitSave(consent: false)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(disclosure)
        }
        .onDisappear { fetch?.cancel() }
    }

    private var disclosure: String {
        if Grammar.clean(key).isEmpty {
            return "使用服务器默认模型时，Cadence 服务会将分析、查词或找题所需的材料转发给 DeepSeek。选择「在线识别」时会发送选定区域的图片。"
        }
        return "使用个人 Key 时，App 直接连接\(configuration.provider.title) · \(Grammar.clean(configuration.baseUrl))，发送 AI 功能所需的文字或选定图片。Key 仅随请求发送给该地址。"
    }

    private func save() {
        let secret = Grammar.clean(key)
        var config = configuration
        config.baseUrl = Grammar.clean(config.baseUrl)
        config.model = Grammar.clean(config.model)
        if !secret.isEmpty {
            guard let url = URL(string: config.baseUrl), Client.isSecure(url),
                  !config.model.isEmpty, config.model.count <= 160 else {
                message = ClientError.invalidConnection.localizedDescription
                store.playHaptic(.error)
                return
            }
        }
        let changedConfig = secret != store.modelKey
            || config.baseUrl != store.state.model.baseUrl
            || config.model != store.state.model.model
            || config.provider != store.state.model.provider
        if !consent, !manualConsentOff,
           consentAutoReset || (!store.aiAllowed && (!secret.isEmpty || changedConfig)) {
            confirmEnableAI = true
            return
        }
        commitSave(consent: consent)
    }

    private func commitSave(consent: Bool) {
        do {
            var config = configuration
            config.baseUrl = Grammar.clean(config.baseUrl)
            config.model = Grammar.clean(config.model)
            try store.updateModel(config, key: Grammar.clean(key), consent: consent)
            store.playHaptic(.success)
            dismiss()
        } catch {
            message = error.localizedDescription
            store.playHaptic(.error)
        }
    }

    private func fetchModels() {
        let secret = Grammar.clean(key)
        var config = configuration
        config.baseUrl = Grammar.clean(config.baseUrl)
        let connection = config.connection(key: secret)
        if connection != nil, URL(string: config.baseUrl).map(Client.isSecure) != true {
            message = ClientError.invalidConnection.localizedDescription
            store.playHaptic(.warning)
            return
        }
        store.playHaptic(.submit)
        message = nil
        fetch = Task {
            defer { fetch = nil }
            do {
                let response: Client.Models = try await store.client.modelList(using: connection)
                models = response.models
                store.playHaptic(.arrive(min(5, response.models.count)))
            } catch is CancellationError {} catch {
                message = error.localizedDescription
                store.playHaptic(.error)
            }
        }
    }
}

struct MemoSettingsView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var token = ""
    @State private var visible = false
    @State private var consent = false
    @State private var book = Book.core
    @State private var books: [Book] = []
    @State private var request: Task<Void, Never>?
    @State private var error: String?
    @State private var loaded = false
    @State private var manualConsentOff = false
    @State private var confirmEnableMemo = false

    var body: some View {
        Form {
            Section {
                Toggle("允许与墨墨交换数据", isOn: Binding(
                    get: { consent },
                    set: { value in
                        consent = value
                        manualConsentOff = !value
                        store.playHaptic(.toggle(value))
                    }
                ))
                if visible {
                    TextField("墨墨 API 凭证", text: $token)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } else {
                    SecureField("墨墨 API 凭证", text: $token)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                Toggle("显示凭证", isOn: Binding(
                    get: { visible },
                    set: { value in
                        visible = value
                        store.playHaptic(.toggle(value))
                    }
                ))
                PasteButton(payloadType: String.self) {
                    if let value = $0.first {
                        token = Grammar.clean(value)
                        store.playHaptic(.copy)
                    }
                }
            } footer: {
                Text("连接时，例句管理与顽固词同步由 App 直连墨墨开放接口（open.maimemo.com），云词本比对与新增入计划经 Cadence 服务转发。凭证保存在本机钥匙串。")
            }
            Section("比对词本") {
                Picker("选择词本", selection: $book) {
                    ForEach(choices) { Text($0.title).tag($0) }
                }
                .disabled(!consent || token.isEmpty)
                if request != nil {
                    WorkProgress(title: "读取云词本", cancel: { request?.cancel() })
                } else {
                    Button("读取云词本", action: loadBooks).disabled(!consent || Grammar.clean(token).isEmpty)
                }
            }
            if let error { Section { InlineError(message: error) } }
        }
        .navigationTitle("墨墨与词本")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存", action: saveMemo)
                    .disabled(request != nil)
            }
        }
        .confirmationDialog("是否开启墨墨数据交换并保存凭证？", isPresented: $confirmEnableMemo, titleVisibility: .visible) {
            Button("开启墨墨联动并保存") {
                consent = true
                commitSaveMemo(consent: true)
            }
            Button("不保存凭证并关闭联动", role: .destructive) {
                commitSaveMemo(consent: false)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("未开启「允许与墨墨交换数据」时，墨墨凭证不会保存在本机。")
        }
        .onAppear {
            guard !loaded else { return }
            token = store.memoToken
            consent = store.state.memoAllowed
            book = store.book
            loaded = true
        }
        .onChange(of: token) { _, value in
            guard loaded, value != store.memoToken else { return }
            if !Grammar.clean(value).isEmpty { manualConsentOff = false }
            request?.cancel()
            books = []
            book = .core
        }
        .onDisappear { request?.cancel() }
    }

    private func saveMemo() {
        let cleanToken = Grammar.clean(token)
        guard cleanToken.utf16.count <= 4096, !cleanToken.contains(where: \.isWhitespace) else {
            error = "请填写有效的墨墨 API 凭证。"
            store.playHaptic(.error)
            return
        }
        if !consent, !manualConsentOff, !cleanToken.isEmpty {
            confirmEnableMemo = true
            return
        }
        commitSaveMemo(consent: consent)
    }

    private func commitSaveMemo(consent: Bool) {
        do {
            try store.updateMemo(token: Grammar.clean(token), consent: consent, preferredBook: book)
            store.playHaptic(.success)
            dismiss()
        } catch {
            self.error = error.localizedDescription
            store.playHaptic(.error)
        }
    }

    private var choices: [Book] {
        var seen = Set<String>()
        return ([.core] + books + [book]).filter { seen.insert($0.id).inserted }
    }

    private func loadBooks() {
        let value = Grammar.clean(token)
        error = nil
        store.playHaptic(.submit)
        request = Task {
            defer { request = nil }
            do {
                let result: Client.Books = try await store.client.post(.article, .init(action: "books", token: value))
                books = result.books
                store.playHaptic(.arrive(min(5, result.books.count)))
            } catch is CancellationError {} catch {
                self.error = error.localizedDescription
                store.playHaptic(.error)
            }
        }
    }
}

private struct PrivacyView: View {
    var body: some View {
        List {
            Section("本机处理") {
                Text("识图默认使用设备上的 Vision。相册仅共享你选中的图片。句子、文章草稿、最近分析、偏好和跑步打卡记录保存在 App 沙盒；选择记住的 API Key 和连接凭证保存在本机钥匙串。经你按需授权的系统日历、系统提醒事项、定时通知以及 Apple 健康只读数据（跑步、睡眠、HRV 与静息心率）均仅在设备端读写和展示，不上传至任何服务器。")
            }
            Section("在线服务") {
                Text("使用个人 API Key 时，App 直接向模型设置中的地址发送 AI 请求；真题原文与参考答案由 App 直接从公开真题出处（english-exam.lazynote.cn）按题目编号读取；墨墨例句管理与顽固词读取直连墨墨开放接口（open.maimemo.com），服务器默认模型与其余词本接口使用 Cadence 服务。在线 AI 及墨墨数据交换由设置中的开关控制。")
                if let value = (Bundle.main.object(forInfoDictionaryKey: "CadencePrivacyPolicyURL") as? String)
                    ?? (Bundle.main.object(forInfoDictionaryKey: "ClausePrivacyPolicyURL") as? String),
                   let url = URL(string: value), Client.isSecure(url) {
                    Link("查看发布版隐私政策", destination: url)
                }
            }
            Section("管理数据") {
                Text("可在设置中撤回在线 AI 或墨墨权限，也可清除本机数据。已同步的学习记录和例句可在墨墨中管理。")
            }
        }
        .navigationTitle("隐私与数据")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ScheduleSettingsView: View {
    @Environment(Store.self) private var store
    @Environment(ScheduleStore.self) private var scheduleStore
    @State private var prefs = SchedulePreferences()

    private let snoozeOptions = [10, 15, 30, 60]

    var body: some View {
        Form {
            Section("语音与输入") {
                NavigationLink {
                    ModelSettingsView()
                } label: {
                    LabeledContent {
                        Text(store.aiAllowed ? store.aiLabel : (ScheduleAIService.supportsAppleIntelligence ? "系统自带" : "本机"))
                            .lineLimit(1)
                            .foregroundStyle(.secondary)
                    } label: {
                        Label("语音模型", systemImage: "mic")
                    }
                }
            }

            Section("系统权限") {
                permissionRow(
                    title: "系统日历",
                    systemImage: "calendar",
                    state: scheduleStore.calendarPermission,
                    request: { _ = await scheduleStore.requestCalendarAccess() }
                )
                permissionRow(
                    title: "系统提醒事项",
                    systemImage: "checklist",
                    state: scheduleStore.reminderPermission,
                    request: { _ = await scheduleStore.requestReminderAccess() }
                )
                permissionRow(
                    title: "通知",
                    systemImage: "bell.badge",
                    state: scheduleStore.notificationPermission,
                    request: { _ = await scheduleStore.requestNotificationAccess() }
                )
            }

            Section("新建日程默认设置") {
                ScheduleMultiAlertSelector(offsetsMinutes: $prefs.defaultEventAlertOffsets)
                if !prefs.defaultEventAlertOffsets.isEmpty {
                    Picker("通知方式", selection: $prefs.defaultEventUseSystemAlert) {
                        Text("应用内通知").tag(false)
                        Text("系统日历通知").tag(true)
                    }
                }
            }

            Section("新建提醒默认设置") {
                ScheduleMultiAlertSelector(offsetsMinutes: $prefs.defaultReminderAlertOffsets)
                if !prefs.defaultReminderAlertOffsets.isEmpty {
                    Picker("通知方式", selection: $prefs.defaultReminderUseSystemAlert) {
                        Text("应用内通知").tag(false)
                        Text("系统提醒通知").tag(true)
                    }
                }
                Picker("稍后提醒时长", selection: $prefs.defaultSnoozeMinutes) {
                    ForEach(snoozeOptions, id: \.self) { mins in
                        Text("\(mins) 分钟").tag(mins)
                    }
                }
            }

            if !scheduleStore.writableCalendars.isEmpty || !scheduleStore.writableReminderLists.isEmpty {
                Section("默认归属") {
                    if !scheduleStore.writableCalendars.isEmpty {
                        Picker("默认日历", selection: Binding(
                            get: { prefs.defaultCalendarIdentifier ?? scheduleStore.writableCalendars.first?.id ?? "" },
                            set: { prefs.defaultCalendarIdentifier = $0 }
                        )) {
                            ForEach(scheduleStore.writableCalendars) { cal in
                                Text(cal.title).tag(cal.id)
                            }
                        }
                    }
                    if !scheduleStore.writableReminderLists.isEmpty {
                        Picker("默认提醒列表", selection: Binding(
                            get: { prefs.defaultReminderListIdentifier ?? scheduleStore.writableReminderLists.first?.id ?? "" },
                            set: { prefs.defaultReminderListIdentifier = $0 }
                        )) {
                            ForEach(scheduleStore.writableReminderLists) { list in
                                Text(list.title).tag(list.id)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("日程与提醒")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            prefs = scheduleStore.preferences
            Task { await scheduleStore.refreshIfStale() }
        }
        .onChange(of: prefs) { _, next in
            scheduleStore.updatePreferences(next)
        }
    }

    private func permissionRow(
        title: String,
        systemImage: String,
        state: SchedulePermissionState,
        request: @escaping () async -> Void
    ) -> some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer()
            if state == .authorized {
                Text(state.label)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Button(state == .denied ? "去设置" : "授权") {
                    store.playHaptic(.press)
                    if state == .denied {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } else {
                        Task { await request() }
                    }
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
    }
}
