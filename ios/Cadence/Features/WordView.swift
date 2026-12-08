import SwiftUI

struct WordView: View {
    @Environment(Store.self) private var store
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    let selection: WordSelection

    @State private var lesson: WordTranslation?
    @State private var membership: BookMembership?
    @State private var saved: [Example] = []
    @State private var plan: Bool?
    @State private var checked = false
    @State private var includeOriginal = true
    @State private var showCustomExample = false
    @State private var draftText = ""
    @State private var draftTranslation = ""
    @State private var message: String?
    @State private var lookupError: String?
    @State private var memoError: String?
    @State private var membershipError: String?
    @State private var busy = false
    @State private var translating = false
    @State private var confirmAdd = false
    @State private var confirmDeleteExample: Example?
    @State private var job: Task<Void, Never>?
    @State private var version = 0

    private static let singleWordPattern = try! NSRegularExpression(pattern: #"^[\p{Latin}\p{M}]+(?:[-'][\p{Latin}\p{M}]+)*$"#)
    private static let asciiWordPattern = try! NSRegularExpression(pattern: #"^[A-Za-z]+(?:[-'][A-Za-z]+)*$"#)

    private var lemma: String { selection.lemma ?? lesson?.lemma ?? Grammar.key(selection.form) }
    private var singleWord: Bool {
        let range = NSRange(location: 0, length: (lemma as NSString).length)
        return Self.singleWordPattern.firstMatch(in: lemma, range: range) != nil
    }
    private var asciiWord: Bool {
        let range = NSRange(location: 0, length: (lemma as NSString).length)
        return Self.asciiWordPattern.firstMatch(in: lemma, range: range) != nil
    }
    private var originalTranslation: String? { selection.translation ?? lesson?.sentenceTranslation }
    private var original: ExampleDraft? {
        guard !selection.sentence.isEmpty, let originalTranslation else { return nil }
        return ExampleDraft(text: selection.sentence, translation: originalTranslation, origin: selection.origin)
    }
    private var pending: Bool {
        store.state.pendingAdds.contains(store.pendingKey(token: store.memoToken, word: lemma))
    }
    private var awaitingLemma: Bool {
        translating && selection.lemma == nil && lesson == nil
    }
    private var visibleExamples: [(example: Example, custom: Bool)] {
        Grammar.visibleExamples(defaults: lesson?.examples ?? [], saved: saved)
    }
    private struct TranslateKey: Equatable {
        let allowed: Bool
        let modelRevision: Int
    }
    private struct LookupKey: Equatable {
        let book: Book
        let account, revision: Int
        let lemma: String
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                heroCard
                if !selection.sentence.isEmpty { originalSentenceCard }
                ZStack(alignment: .topLeading) {
                    if translating && visibleExamples.isEmpty {
                        CadenceShimmerCard(lines: 3)
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.985, anchor: .top)))
                    } else if !visibleExamples.isEmpty {
                        examplesCard
                            .cadenceFocusReveal(trigger: visibleExamples.count)
                    }
                }
                .animation(reduceMotion ? nil : CadenceMotion.focusReveal, value: translating && visibleExamples.isEmpty)
                if singleWord { memoCard }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .background {
            CadenceAmbientBackground(active: translating || busy, busy: translating || busy, visible: true)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("语境查词")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") {
                    store.playHaptic(.soft)
                    store.dismissWordLookup()
                }
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("收起键盘") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .task(id: TranslateKey(allowed: store.aiAllowed, modelRevision: store.modelRevision)) {
            if store.aiAllowed, lesson == nil, canTranslate { await translate() }
        }
        .task(id: LookupKey(book: store.book, account: store.accountRevision, revision: version, lemma: lemma)) {
            await refreshMemo()
        }
        .onAppear { if draftText.isEmpty { draftText = selection.sentence } }
        .onDisappear {
            job?.cancel()
            store.endThinkingHaptics()
        }
        .confirmationDialog("将 \(lemma) 加入墨墨？", isPresented: $confirmAdd, titleVisibility: .visible) {
            Button("确认添加") { addWord() }
        } message: {
            if includeOriginal && original != nil {
                Text(store.memoFillThreeExamples && asciiWord
                     ? "同时同步原文例句，并用Cadence例句补齐至 3 条（在墨墨中显示 3 条例句）。"
                     : "同时同步这条原文例句和译文。")
            }
        }
        .confirmationDialog(
            "从墨墨删除这条例句？",
            isPresented: Binding(
                get: { confirmDeleteExample != nil },
                set: { if !$0 { confirmDeleteExample = nil } }
            ),
            titleVisibility: .visible,
            presenting: confirmDeleteExample
        ) { example in
            Button("删除例句", role: .destructive) {
                confirmDeleteExample = nil
                deleteExample(example)
            }
            Button("取消", role: .cancel) {
                confirmDeleteExample = nil
            }
        } message: { example in
            Text(example.text)
        }
    }

    private var heroCard: some View {
        CadenceCard(padding: 16, cornerRadius: 20, scrollSpring: false) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(selection.form)
                        .font(.system(.largeTitle, design: .serif, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    if let lesson {
                        CadencePill(text: lesson.partOfSpeech, tone: .gemini)
                    }
                    Spacer()
                    CadenceCopyButton(text: selection.form, label: "复制")
                }
                if lemma != Grammar.key(selection.form) {
                    Text("原形 · \(lemma)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let meaning = lesson?.meaning ?? selection.definition, !meaning.isEmpty {
                    Text(meaning)
                        .font(.body.weight(.medium))
                        .textSelection(.enabled)
                } else if translating {
                    CadenceShimmerLine(widthFraction: 0.72, height: 16)
                }
                if let lesson, !lesson.usage.isEmpty {
                    HStack(alignment: .top, spacing: 6) {
                        GeminiSparkleIcon(size: 13)
                            .padding(.top, 2)
                        Text(lesson.usage)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineSpacing(3)
                            .textSelection(.enabled)
                    }
                }
            }

            if let membership, membership.included {
                HStack(spacing: 8) {
                    if let frequency = membership.frequency {
                        CadencePill(text: "\(store.book.title) · \(frequency)", tone: .accent)
                    } else if let options = membership.candidates {
                        CadencePill(text: "待确认 · " + options.joined(separator: " / "), tone: .neutral)
                    } else {
                        CadencePill(text: store.book.title, tone: .accent)
                    }
                }
            }
            if let membershipError { InlineError(message: membershipError) }

            if translating {
                WorkProgress(title: "查词中…")
            } else if canTranslate && store.aiAllowed && (lesson == nil || lesson?.examples == nil) {
                Button {
                    store.playHaptic(.submit)
                    startTranslation()
                } label: {
                    HStack(spacing: 6) {
                        GeminiSparkleIcon(size: 14)
                        Text(lesson == nil ? "查词与例句" : "重试获取三条例句")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.tint)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(theme.tintSoft, in: Capsule())
                }
                .buttonStyle(CadencePressStyle(scale: 0.95))
            } else if !store.aiAllowed && canTranslate {
                NavigationLink {
                    ModelSettingsView()
                } label: {
                    HStack(spacing: 6) {
                        GeminiSparkleIcon(size: 14)
                        Text("开启在线查词与例句")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.tint)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(theme.tintSoft, in: Capsule())
                }
                .buttonStyle(CadencePressStyle(scale: 0.95))
            } else if !canTranslate && selection.sentence.utf16.count > Analysis.limit {
                Text("例句过长")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let lookupError { InlineError(message: lookupError) }
        }
        .cadenceAfterglow(trigger: lesson != nil, resting: 0, cornerRadius: 20, spread: 12)
    }

    private var originalSentenceCard: some View {
        CadenceCard(padding: 15, cornerRadius: 16, scrollSpring: false) {
            CadenceReadableText(
                text: selection.sentence,
                fontTextStyle: .body,
                lineSpacing: 5,
                origin: selection.origin,
                translation: originalTranslation,
                allowSentenceStudy: canTranslate
            )
            if let originalTranslation {
                Text(originalTranslation)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            } else if translating {
                CadenceShimmerLine(widthFraction: 0.85, height: 13)
            }
            HStack(spacing: 8) {
                CadenceCopyButton(text: selection.sentence, label: "复制原句")
                if selection.origin != "Cadence · 句子精读", canTranslate {
                    Button {
                        store.openInSentenceStudy(selection.sentence)
                    } label: {
                        HStack(spacing: 5) {
                            GeminiSparkleIcon(size: 12)
                            Text("句子精读")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.tint)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(theme.tintSoft, in: Capsule())
                    }
                    .buttonStyle(CadencePressStyle(scale: 0.94))
                }
                Spacer()
            }
        }
    }

    private var examplesCard: some View {
        CadenceCard(padding: 15, cornerRadius: 16, scrollSpring: false) {
            Text("例句")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(Array(visibleExamples.enumerated()), id: \.element.example) { index, item in
                VStack(alignment: .leading, spacing: 5) {
                    if item.custom {
                        HStack(spacing: 8) {
                            CadencePill(text: "墨墨自编", tone: .accent)
                            if let origin = item.example.origin, !origin.isEmpty {
                                Text(origin)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if item.example.id != nil, !store.memoToken.isEmpty {
                                Button(role: .destructive) {
                                    store.playHaptic(.press)
                                    confirmDeleteExample = item.example
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 28, height: 28)
                                        .background(theme.subtleCard, in: Circle())
                                }
                                .buttonStyle(CadencePressStyle(scale: 0.92))
                                .disabled(busy)
                                .accessibilityLabel("删除墨墨自编例句")
                            }
                        }
                    }
                    CadenceReadableText(
                        text: item.example.text,
                        fontTextStyle: .subheadline,
                        lineSpacing: 4,
                        origin: "Cadence · 例句",
                        translation: item.example.translation.isEmpty ? nil : item.example.translation
                    )
                    if !item.example.translation.isEmpty {
                        Text(item.example.translation)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                if index < visibleExamples.count - 1 {
                    Divider().overlay(Color.cadenceLine)
                }
            }
            if !store.memoToken.isEmpty, asciiWord, saved.count > 0, saved.count < 3,
               let defaults = lesson?.examples, !defaults.isEmpty {
                Divider().overlay(Color.cadenceLine)
                Button {
                    fillMissingExamplesToMemo()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.up.on.square")
                            .font(.caption.weight(.semibold))
                        Text("补齐至 3 条到墨墨（当前 \(saved.count)/3）")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(theme.tint)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6.5)
                    .background(theme.tintSoft, in: Capsule())
                }
                .buttonStyle(CadencePressStyle(scale: 0.95))
                .disabled(busy)
            }
        }
    }

    private var memoCard: some View {
        CadenceCard(padding: 15, cornerRadius: 16) {
            Text("墨墨学习计划")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if store.memoToken.isEmpty {
                NavigationLink {
                    MemoSettingsView()
                } label: {
                    Label("连接墨墨账号", systemImage: "link")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.tint)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(theme.tintSoft, in: Capsule())
                }
                .buttonStyle(CadencePressStyle(scale: 0.95))
            } else {
                if let message { Text(message).font(.subheadline).foregroundStyle(.secondary) }
                if let memoError { InlineError(message: memoError) }
                if !checked {
                    WorkProgress(title: "核对学习记录")
                } else if plan == true {
                    Label("已在墨墨学习计划中", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(theme.tint)
                } else if pending {
                    InlineError(message: ClientError.unconfirmed.localizedDescription)
                    Button("重新核对学习记录") {
                        store.playHaptic(.press)
                        version += 1
                    }
                    .disabled(busy)
                } else if plan == nil && memoError != nil {
                    Button("重新核对学习记录") {
                        store.playHaptic(.press)
                        version += 1
                    }
                    .font(.subheadline.weight(.medium))
                    .disabled(busy)
                } else {
                    if let original, !original.text.isEmpty {
                        Toggle(isOn: Binding(
                            get: { includeOriginal },
                            set: { value in
                                includeOriginal = value
                                store.playHaptic(.toggle(value))
                            }
                        )) {
                            Text("同时保存原文例句")
                                .font(.subheadline)
                        }
                        if includeOriginal && asciiWord {
                            Toggle("同步时补齐至 3 条例句", isOn: fillThreeBinding)
                                .font(.subheadline)
                        }
                    }
                    Button {
                        store.playHaptic(.press)
                        confirmAdd = true
                    } label: {
                        Label("加入墨墨学习计划", systemImage: "plus.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(theme.solidButton, in: Capsule())
                    }
                    .buttonStyle(CadencePressStyle(scale: 0.95))
                    .disabled(busy || awaitingLemma)
                }

                if asciiWord {
                    Divider().overlay(Color.cadenceLine)
                    CadenceAccordion(isExpanded: $showCustomExample) {
                        Text("自定义墨墨例句")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                    } content: {
                        VStack(alignment: .leading, spacing: 10) {
                            TextField("英文例句", text: $draftText, axis: .vertical)
                                .autocorrectionDisabled()
                                .padding(10)
                                .background(theme.subtleCard, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            TextField("中文译文", text: $draftTranslation, axis: .vertical)
                                .padding(10)
                                .background(theme.subtleCard, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            if draftTranslation.isEmpty, draftText == selection.sentence, let originalTranslation {
                                Button("填入原文译文") {
                                    store.playHaptic(.press)
                                    draftTranslation = originalTranslation
                                }
                                .font(.caption.weight(.semibold))
                            }
                            Toggle("同步时补齐至 3 条例句", isOn: fillThreeBinding)
                                .font(.subheadline)
                            Button("保存到墨墨", action: saveExample)
                                .font(.subheadline.weight(.semibold))
                                .disabled(busy || awaitingLemma || Grammar.clean(draftText).isEmpty || Grammar.clean(draftTranslation).isEmpty)
                            Text("不支持义项标注")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if memoError != nil {
                                Button("重新读取墨墨") {
                                    store.playHaptic(.press)
                                    version += 1
                                }
                                .font(.caption)
                                .disabled(busy)
                            }
                        }
                    }
                }
                if busy { WorkProgress(title: "等待墨墨确认") }
            }
        }
    }

    private var canTranslate: Bool {
        !selection.sentence.isEmpty && selection.sentence.utf16.count <= Analysis.limit
    }

    private func startTranslation() {
        guard job == nil else { return }
        job = Task { defer { job = nil }; await translate() }
    }

    private func translate() async {
        guard !translating && canTranslate else { return }
        translating = true
        lookupError = nil
        store.beginThinkingHaptics()
        defer {
            store.endThinkingHaptics()
            translating = false
        }
        do {
            let modelRev = store.modelRevision
            let settings = try store.aiSettings()
            let result = try await store.wordLookupCache.lookup(selection) {
                try await store.client.translateWord(
                    word: selection.form, sentence: selection.sentence, reading: selection.reading, using: settings
                )
            }
            guard !Task.isCancelled, store.modelRevision == modelRev, store.aiAllowed else { return }
            if reduceMotion { lesson = result }
            else { withAnimation(CadenceMotion.morph) { lesson = result } }
            if result.examples == nil {
                lookupError = "模型暂未返回三条有效例句，可重试或自填。"
                store.playHaptic(.warning)
            } else {
                store.playHaptic(.arrive((result.examples?.count ?? 2) + 1))
            }
        } catch is CancellationError {} catch {
            lookupError = error.localizedDescription
            store.playHaptic(.error)
        }
    }

    private func refreshMemo() async {
        let token = store.memoToken
        let word = lemma
        membershipError = nil
        memoError = nil
        membership = nil
        saved = []
        checked = token.isEmpty || !singleWord
        plan = nil
        async let membershipRead: Void = refreshMembership(book: store.book, token: token, word: word)
        async let planRead: Void = refreshPlan(token: token, word: word)
        async let examplesRead: Void = refreshExamples(token: token, word: word)
        _ = await (membershipRead, planRead, examplesRead)
    }

    private func refreshMembership(book: Book, token: String, word: String) async {
        if book == .core {
            let queryForm = selection.form
            let entries = await Task.detached(priority: .userInitiated) { Library.shared.coreEntries(queryForm) }.value
            guard !Task.isCancelled else { return }
            if let chosen = entries.first(where: { Grammar.key($0.word) == Grammar.key(word) }) ?? (entries.count == 1 ? entries.first : nil) {
                membership = BookMembership(included: true, frequency: chosen.frequency, matchedWord: chosen.word, candidates: nil)
            } else if !entries.isEmpty {
                membership = BookMembership(included: true, frequency: nil, matchedWord: nil, candidates: entries.map(\.word))
            } else {
                membership = BookMembership(included: false, frequency: nil, matchedWord: nil, candidates: nil)
            }
        } else if !token.isEmpty {
            do {
                membership = try await store.client.post(.article, .init(
                    action: "book-word", token: token, book: book.id, spelling: selection.form, lemma: word
                ))
            } catch is CancellationError { return } catch { membershipError = error.localizedDescription }
        }
    }

    private func refreshPlan(token: String, word: String) async {
        guard !token.isEmpty, singleWord else { return }
        do {
            if selection.knownInPlan && version == 0 && !pending {
                plan = true
            } else {
                plan = try await store.queryPlan(word)
            }
        } catch is CancellationError { return } catch { memoError = error.localizedDescription }
        checked = true
    }

    private var fillThreeBinding: Binding<Bool> {
        Binding(
            get: { store.memoFillThreeExamples },
            set: { value in
                store.state.memoFillThreeExamples = value
                store.persist()
                store.playHaptic(.toggle(value))
            }
        )
    }

    private func refreshExamples(token: String, word: String) async {
        guard !token.isEmpty, singleWord, asciiWord else { return }
        do {
            let items = try await store.client.listMemoPhrases(spelling: word, token: token)
            let newExamples = items.filter { item in !saved.contains { Grammar.key($0.text) == Grammar.key(item.text) } }
            saved.append(contentsOf: newExamples)
        } catch is CancellationError {} catch { memoError = memoError ?? error.localizedDescription }
    }

    private func buildSyncDrafts(primary: ExampleDraft?, fillThree: Bool) -> [ExampleDraft] {
        var existingKeys = Set(saved.map { Grammar.key($0.text) })
        var primaryNeeded = false
        if let primary {
            let pk = Grammar.key(primary.text)
            if !pk.isEmpty && !existingKeys.contains(pk) {
                primaryNeeded = true
                existingKeys.insert(pk)
            }
        }
        let totalSlots = fillThree ? max(0, 3 - saved.count) : (primaryNeeded ? 1 : 0)
        let supplementarySlots = max(0, totalSlots - (primaryNeeded ? 1 : 0))

        var supplementary: [ExampleDraft] = []
        if supplementarySlots > 0, let defaults = lesson?.examples {
            for item in defaults {
                let text = Grammar.clean(item.text)
                let trans = Grammar.clean(item.translation)
                let k = Grammar.key(text)
                guard !k.isEmpty, !trans.isEmpty, existingKeys.insert(k).inserted else { continue }
                supplementary.append(ExampleDraft(text: text, translation: trans, origin: "Cadence · 参考例句"))
                if supplementary.count >= supplementarySlots { break }
            }
        }

        var ordered = Array(supplementary.reversed())
        if primaryNeeded, let primary {
            ordered.append(primary)
        }
        return ordered
    }

    private func addWord() {
        let word = lemma
        let primary = includeOriginal ? original : nil
        let fillThree = store.memoFillThreeExamples && asciiWord
        runMemoAction {
            let result = try await store.addToMemo(word: word, example: nil)
            switch result.status {
            case "added", "existing":
                plan = true
                let baseStatus = result.status == "added" ? "已加入学习计划。" : "墨墨已有此词的学习记录。"
                if let primary {
                    let drafts = buildSyncDrafts(primary: primary, fillThree: fillThree)
                    if !drafts.isEmpty {
                        do {
                            let token = try store.memoCredential()
                            let sync = try await store.client.saveMemoPhrases(spelling: word, drafts: drafts, token: token)
                            for ex in sync.saved { insertExample(ex) }
                            if let err = sync.firstError { memoError = err }
                            if sync.saved.isEmpty {
                                message = baseStatus
                                store.playHaptic(.warning)
                            } else {
                                message = "\(baseStatus)已同步 \(sync.saved.count) 条例句。"
                                store.playHaptic(sync.failedCount > 0 ? .warning : .success)
                            }
                        } catch is CancellationError {
                            throw CancellationError()
                        } catch {
                            memoError = error.localizedDescription
                            message = baseStatus
                            store.playHaptic(.warning)
                        }
                    } else {
                        message = baseStatus
                        if result.status == "added" { store.playHaptic(.success) }
                    }
                } else {
                    message = baseStatus
                    if result.status == "added" { store.playHaptic(.success) }
                }
            case "not_added":
                message = "墨墨未新增此词，请在墨墨同步后再核对。"
                store.playHaptic(.warning)
            default: throw ClientError.unconfirmed
            }
        }
    }

    private func saveExample() {
        let text = Grammar.clean(draftText)
        let translation = Grammar.clean(draftTranslation)
        let word = lemma
        guard text.count <= 600, translation.count <= 600 else {
            memoError = "英文例句与中文译文均需在 600 字符以内。"
            store.playHaptic(.warning)
            return
        }
        guard Client.containsWord(text, form: selection.form, lemma: word) else {
            memoError = "英文例句中需包含当前单词（\(word) 或其词形变化），否则墨墨无法关联。"
            store.playHaptic(.warning)
            return
        }
        let draft = ExampleDraft(
            text: text, translation: translation,
            origin: text == selection.sentence ? selection.origin : "Cadence · 自定义"
        )
        let drafts = buildSyncDrafts(primary: draft, fillThree: store.memoFillThreeExamples)
        runMemoAction {
            guard !drafts.isEmpty else {
                message = "这条例句已在墨墨中。"
                store.playHaptic(.soft)
                return
            }
            let token = try store.memoCredential()
            let sync = try await store.client.saveMemoPhrases(spelling: word, drafts: drafts, token: token)
            for ex in sync.saved { insertExample(ex) }
            if let err = sync.firstError { memoError = err }
            if !sync.saved.isEmpty {
                message = sync.saved.count > 1 ? "已同步 \(sync.saved.count) 条例句到墨墨。" : "例句已同步到墨墨。"
                store.playHaptic(sync.failedCount > 0 ? .warning : .success)
            } else {
                if memoError == nil {
                    memoError = "墨墨未保存该例句，请稍后重试。"
                }
                store.playHaptic(.warning)
            }
        }
    }

    private func fillMissingExamplesToMemo() {
        let word = lemma
        let drafts = buildSyncDrafts(primary: nil, fillThree: true)
        guard !drafts.isEmpty else { return }
        runMemoAction {
            let token = try store.memoCredential()
            let sync = try await store.client.saveMemoPhrases(spelling: word, drafts: drafts, token: token)
            for ex in sync.saved { insertExample(ex) }
            if let err = sync.firstError { memoError = err }
            if !sync.saved.isEmpty {
                message = "已补齐 \(sync.saved.count) 条例句到墨墨。"
                store.playHaptic(sync.failedCount > 0 ? .warning : .success)
            } else {
                store.playHaptic(.warning)
            }
        }
    }

    private func deleteExample(_ example: Example) {
        guard let id = example.id, !id.isEmpty else { return }
        runMemoAction {
            let token = try store.memoCredential()
            try await store.client.deleteMemoPhrase(id: id, token: token)
            CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                saved.removeAll { $0.id == id || Grammar.key($0.text) == Grammar.key(example.text) }
            }
            message = saved.isEmpty ? "已删除自编例句，墨墨将恢复展示默认例句。" : "已从墨墨删除该例句。"
            store.playHaptic(.delete)
        }
    }

    private func insertExample(_ example: Example) {
        saved.removeAll { Grammar.key($0.text) == Grammar.key(example.text) }
        saved.insert(example, at: 0)
    }

    private func runMemoAction(_ operation: @escaping () async throws -> Void) {
        guard !busy else { return }
        store.playHaptic(.submit)
        busy = true
        memoError = nil
        message = nil
        Task {
            defer { busy = false }
            do { try await operation() }
            catch is CancellationError {}
            catch {
                memoError = error.localizedDescription
                store.playHaptic(.error)
            }
        }
    }
}
