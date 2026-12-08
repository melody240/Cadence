import SwiftUI

struct SentenceView: View {
    @Environment(Store.self) private var store
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    let openSettings: () -> Void
    var resetToken: Int = 0

    @State private var mode = ReadingMode.split
    @State private var showImage = false
    @State private var job: Task<Void, Never>?
    @State private var submittingSentence = ""
    @State private var composerExpanded = true
    @State private var error: String?
    @State private var notice: String?
    @State private var cloud: [ArticleWord] = []
    @State private var cloudError: String?
    @State private var resultVersion = 0
    @State private var stagePaletteIndex = 0
    @State private var handledStudyTrigger = 0
    @State private var analyzeRequestID = 0
    @FocusState private var editing: Bool

    private enum ReadingMode: String, CaseIterable, Hashable {
        case split = "句法精读"
        case translation = "纯净译读"
    }

    private struct VocabularyInput: Equatable {
        let book: Book
        let account: Int
        let sentence: String
    }

    private var result: Analysis? { store.state.analysis }
    private var isCompactComposer: Bool {
        sizeClass != .regular && result != nil && !composerExpanded && job == nil
    }
    private var vocabularyInput: VocabularyInput {
        VocabularyInput(book: store.book, account: store.accountRevision, sentence: result?.sentence ?? "")
    }

    var body: some View {
        let inKinetic = sizeClass != .regular && job == nil && result == nil
        let modalOpen = store.activeWord != nil || showImage
        ScrollViewReader { proxy in
            Group {
                if sizeClass == .regular {
                    HStack(alignment: .top, spacing: 20) {
                        ScrollView {
                            VStack(spacing: 0) {
                                Color.clear.frame(height: 0).id("sentence.scroll.top")
                                fullComposerCard.padding(20)
                            }
                        }
                        .frame(maxWidth: 430)
                        ScrollView { readingColumn(proxy: proxy).padding(20) }
                    }
                } else {
                    GeometryReader { geo in
                        ScrollView {
                            VStack(spacing: 0) {
                                Color.clear
                                    .frame(height: 0)
                                    .id("sentence.scroll.top")
                                VStack(alignment: .leading, spacing: 14) {
                                    composerSection
                                        .cadenceLaunchChrome()
                                if inKinetic {
                                    Spacer(minLength: 14)
                                    CadenceKineticStage(
                                        items: store.sentenceKineticItems,
                                        active: store.isEnglishModuleActive(.sentence) && !editing && !modalOpen,
                                        paletteIndex: $stagePaletteIndex,
                                        onSelect: { item in
                                            editing = false
                                            store.openWord(WordSelection(
                                                form: item.title,
                                                lemma: item.title,
                                                definition: item.subtitle.isEmpty ? nil : item.subtitle,
                                                sentence: "",
                                                origin: "Cadence · 顽固词",
                                                translation: nil,
                                                reading: nil,
                                                knownInPlan: true
                                            ))
                                        }
                                    )
                                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
                                } else {
                                    readingColumn(proxy: proxy)
                                }
                            }
                            .frame(minHeight: max(0, geo.size.height - 20), alignment: .top)
                            .padding(.horizontal, 16)
                            .padding(.top, 10)
                            .padding(.bottom, inKinetic ? 8 : 24)
                            .background {
                                if editing {
                                    Color.clear
                                        .contentShape(Rectangle())
                                        .onTapGesture { editing = false }
                                }
                            }
                            .animation(reduceMotion ? nil : CadenceMotion.morph, value: inKinetic)
                            }
                        }
                        .scrollDisabled(inKinetic && !editing)
                    }
                }
            }
            .background {
                CadenceKineticBackdrop(
                    paletteIndex: stagePaletteIndex,
                    inKineticMode: inKinetic,
                    active: editing,
                    busy: job != nil,
                    visible: store.isEnglishModuleActive(.sentence)
                )
            }
            .onChange(of: resultVersion) {
                let anchor = isCompactComposer ? "sentence-top" : "sentence-stage"
                if reduceMotion {
                    proxy.scrollTo(anchor, anchor: .top)
                } else {
                    withAnimation(CadenceMotion.morph) {
                        proxy.scrollTo(anchor, anchor: .top)
                    }
                }
            }
            .onChange(of: resetToken) { _, _ in
                editing = false
                showImage = false
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    proxy.scrollTo("sentence.scroll.top", anchor: .top)
                }
            }
        }
        .onChange(of: editing) { _, focused in
            if focused { store.wakeServiceIfNeeded() }
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            if store.sentenceStudyTrigger != handledStudyTrigger {
                handleExternalSentenceStudyIfNeeded()
            } else if result != nil && store.sentence == result?.sentence {
                composerExpanded = false
            }
        }
        .onChange(of: store.sentenceStudyTrigger) { _, _ in
            handleExternalSentenceStudyIfNeeded()
        }
        .onChange(of: store.isEnglishModuleActive(.sentence)) { wasActive, isNowActive in
            guard !wasActive && isNowActive else { return }
            if store.sentenceStudyTrigger != handledStudyTrigger {
                handleExternalSentenceStudyIfNeeded()
            }
        }
        .onChange(of: result == nil) { _, isEmpty in
            if isEmpty { composerExpanded = true }
        }
        .sheet(isPresented: $showImage) {
            ImageImportView { text in
                store.sentence = Grammar.prefix(text, utf16Limit: Analysis.limit)
                CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) { composerExpanded = true }
                notice = text.utf16.count > Analysis.limit ? "超出 1,600 字" : nil
                error = nil
            }
            .environment(\.cadenceReduceMotion, reduceMotion)
        }
        .task(id: vocabularyInput) { await loadVocabulary(vocabularyInput) }
    }

    // MARK: - Smart Auto-Compacting Composer

    @ViewBuilder
    private var composerSection: some View {
        ZStack {
            if isCompactComposer {
                compactComposerBar
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .opacity.combined(with: .move(edge: .top)).combined(with: .scale(scale: 0.98, anchor: .top)),
                                removal: .opacity.combined(with: .scale(scale: 0.98, anchor: .top))
                            )
                    )
            } else {
                fullComposerCard
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .opacity.combined(with: .scale(scale: 0.98, anchor: .top)),
                                removal: .opacity.combined(with: .scale(scale: 0.97, anchor: .top))
                            )
                    )
            }
        }
        .id("sentence-top")
    }

    private var compactComposerBar: some View {
        let cleanDraft = Grammar.clean(store.sentence)
        let cleanResult = Grammar.clean(result?.sentence ?? "")
        let isModifiedDraft = !cleanDraft.isEmpty && cleanDraft != cleanResult
        let preview = cleanDraft.isEmpty ? cleanResult : cleanDraft
        return HStack(spacing: 10) {
            Button {
                store.playHaptic(.expand)
                CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) { composerExpanded = true }
                Task { @MainActor in editing = true }
            } label: {
                HStack(spacing: 8) {
                    CadencePill(text: isModifiedDraft ? "草稿 · 待拆解" : "原句", tone: isModifiedDraft ? .neutral : .accent)
                    Text(preview)
                        .font(.system(.subheadline, design: .serif))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(CadencePressStyle(scale: 0.985))

            HStack(spacing: 6) {
                Button {
                    store.playHaptic(.press)
                    showImage = true
                } label: {
                    CadenceMorphIcon(.viewfinder, size: 14, strokeWidth: 1.9, spring: .snappy)
                        .foregroundStyle(theme.tint)
                        .frame(width: 30, height: 30)
                        .background(theme.tintSoft, in: Circle())
                }
                .buttonStyle(CadencePressStyle(scale: 0.92))
                .accessibilityLabel("图片取字")

                Button {
                    store.playHaptic(.expand)
                    store.sentence = ""
                    error = nil
                    notice = nil
                    cloud = []
                    cloudError = nil
                    CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) {
                        store.state.analysis = nil
                        composerExpanded = true
                    }
                    Task { @MainActor in editing = true }
                } label: {
                    Label("新句", systemImage: "plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.tint)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6.5)
                        .background(theme.tintSoft, in: Capsule())
                }
                .buttonStyle(CadencePressStyle(scale: 0.94))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.cadenceLine, lineWidth: 1)
        }
        .cadenceScrollSpring()
    }

    private var fullComposerCard: some View {
        @Bindable var store = store
        let canCollapse = sizeClass != .regular && result != nil && job == nil
        let hasText = !Grammar.clean(store.sentence).isEmpty
        return VStack(alignment: .leading, spacing: 10) {
            if canCollapse {
                HStack(spacing: 8) {
                    Spacer(minLength: 4)

                    Button {
                        editing = false
                        store.playHaptic(.collapse)
                        CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) { composerExpanded = false }
                    } label: {
                        HStack(spacing: 4) {
                            Text("收起")
                            CadenceMorphIcon(.chevronUp, size: 12, strokeWidth: 2.0, spring: .snappy)
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(theme.subtleCard, in: Capsule())
                    }
                    .buttonStyle(CadencePressStyle(scale: 0.94))
                }
            }

            DraftEditor(
                text: $store.sentence,
                title: "英文句子",
                prompt: "....",
                maxLines: 5,
                editorFocus: $editing,
                visible: store.isEnglishModuleActive(.sentence),
                disabled: job != nil,
                onImage: { showImage = true },
                onSubmit: { if store.aiAllowed && hasText { analyze() } }
            )

            if job != nil || hasText {
                if store.aiAllowed || job != nil {
                    CadenceActionMorphBar(
                        title: "拆解句法",
                        icon: "sparkles",
                        luminous: true,
                        busy: job != nil,
                        disabled: !hasText,
                        busyStages: ["拆解中", "译文中"],
                        action: analyze,
                        cancel: { job?.cancel() }
                    )
                    .keyboardShortcut(.return, modifiers: .command)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                } else {
                    StudyAction(title: "开启 AI", icon: "sparkles", luminous: true, action: openSettings)
                        .transition(.opacity)
                }
            }

            if let error { InlineError(message: error) }
            if let notice { Text(notice).font(.footnote).foregroundStyle(.secondary) }
        }
        .animation(reduceMotion ? nil : CadenceMotion.morph, value: hasText || job != nil)
    }

    // MARK: - Unified Continuous Reading Stage

    @ViewBuilder
    private func readingColumn(proxy: ScrollViewProxy) -> some View {
        if job != nil || result != nil {
            VStack(alignment: .leading, spacing: 14) {
                unifiedStageCard
                    .id("sentence-stage")

                if job != nil {
                    VStack(alignment: .leading, spacing: 10) {
                        CadenceShimmerCard(lines: 2)
                        CadenceShimmerCard(lines: 2)
                    }
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.985, anchor: .top)))
                } else if let result {
                    if mode == .split {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("意群拆解")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)

                            ForEach(Array(result.clauses.enumerated()), id: \.element.id) { index, part in
                                ClauseChunkCard(
                                    index: index + 1,
                                    text: result.text(for: part),
                                    part: part,
                                    initiallyExpanded: index == 0
                                )
                                .cadenceStagger(index: index, trigger: resultVersion)
                            }
                        }
                    }

                    vocabularySection(result)
                }
            }
            .animation(reduceMotion ? nil : CadenceMotion.focusReveal, value: job != nil)
            .animation(reduceMotion ? nil : CadenceMotion.snappy, value: mode)
        }
    }

    @ViewBuilder
    private var unifiedStageCard: some View {
        let activeAnalyzing = job != nil
        CadenceCard(padding: 18, cornerRadius: 22, scrollSpring: false) {
            if activeAnalyzing {
                Text(submittingSentence.isEmpty ? store.sentence : submittingSentence)
                    .font(.system(.title3, design: .serif))
                    .lineSpacing(4)
                    .lineLimit(4)
                CadenceShimmerLine(height: 3, cornerRadius: 2, accent: true)
                CadenceShimmerLine(widthFraction: 0.94, height: 15)
                CadenceShimmerLine(widthFraction: 0.68, height: 14)
            } else if let result {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        CadenceSlidingTabs(
                            options: ReadingMode.allCases.map { ($0, $0.rawValue) },
                            selection: $mode
                        )
                        Spacer(minLength: 4)
                        let exportText = shareText(result)
                        CadenceCopyButton(text: exportText)
                        ShareLink(item: exportText) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 30, height: 30)
                                .background(theme.subtleCard, in: Circle())
                        }
                        .buttonStyle(CadencePressStyle(scale: 0.92))
                        .accessibilityLabel("分享分析")
                    }

                    if mode == .split {
                        SentenceMarkup(
                            result: result,
                            select: { select($0, from: result) },
                            studySentence: { store.openInSentenceStudy($0) },
                            copySentence: { store.copySentence($0) }
                        )
                        legendBar
                    } else {
                        CadenceReadableText(
                            text: result.sentence,
                            fontTextStyle: .title3,
                            lineSpacing: 7,
                            origin: "Cadence · 句子精读",
                            translation: result.translation,
                            customTapWord: { select($0, from: result) }
                        )
                    }

                    Divider().overlay(Color.cadenceLine)

                    Text(result.translation)
                        .font(.body)
                        .lineSpacing(5)
                        .textSelection(.enabled)

                    if !result.grammarTip.isEmpty {
                        HStack(alignment: .top, spacing: 9) {
                            GeminiSparkleIcon(size: 14, animating: false)
                                .padding(.top, 3)
                            Text(result.grammarTip)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineSpacing(4)
                                .textSelection(.enabled)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            theme.subtleWash(opacity: 0.10),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                    }
                }
                .cadenceFocusReveal(trigger: resultVersion)
            }
        }
        .cadenceAfterglow(
            trigger: resultVersion,
            resting: activeAnalyzing ? 0.62 : 0,
            cornerRadius: 22,
            spread: 13
        )
    }

    @ViewBuilder
    private func vocabularySection(_ result: Analysis) -> some View {
        let words = definitions(result)
        if !words.isEmpty || cloudError != nil {
            VStack(alignment: .leading, spacing: 8) {
                Text(store.book.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)

                if let cloudError {
                    CadenceCard(padding: 14, cornerRadius: 16) {
                        InlineError(message: cloudError)
                    }
                }

                LazyVStack(spacing: 8) {
                    ForEach(Array(words.enumerated()), id: \.element.id) { index, definition in
                        let coreFreq = store.libraryReady
                            ? Library.shared.coreEntries(definition.word).first?.frequency
                            : nil
                        Button {
                            if let token = matchToken(for: definition.word, in: result) {
                                select(token, from: result, definition: definition)
                            } else {
                                store.openWord(WordSelection(
                                    form: definition.word, lemma: definition.word, definition: definition.meaning,
                                    sentence: result.sentence, origin: "Cadence · 句子精读",
                                    translation: result.translation, reading: nil
                                ))
                            }
                        } label: {
                            CadenceCard(padding: 14, cornerRadius: 16) {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 8) {
                                            Text(definition.word)
                                                .font(.system(.headline, design: .serif))
                                                .foregroundStyle(.primary)
                                            if let coreFreq, !coreFreq.isEmpty {
                                                CadencePill(text: coreFreq, tone: .neutral)
                                            }
                                        }
                                        if !definition.meaning.isEmpty {
                                            Text(definition.meaning)
                                                .font(.subheadline)
                                                .foregroundStyle(.secondary)
                                                .multilineTextAlignment(.leading)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .buttonStyle(CadencePressStyle(scale: 0.985))
                        .cadenceStagger(index: min(result.clauses.count + index, 5), trigger: resultVersion)
                    }
                }
            }
        }
    }

    private var legendBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                Text("△").font(.caption.weight(.bold)).foregroundStyle(theme.tint)
                Text("谓语").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 4) {
                Text("·").font(.caption.weight(.bold)).foregroundStyle(Color.cadenceGoldAccent)
                Text("非谓语").font(.caption).foregroundStyle(.secondary)
            }
            Text("连接词").font(.caption).underline(color: .cadenceConnector.opacity(0.75))
                .foregroundStyle(Color.cadenceConnector)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(theme.subtleCard.opacity(0.68), in: Capsule())
    }

    // MARK: - Actions & Data

    private func matchToken(for word: String, in result: Analysis) -> Token? {
        let forms = cloud.first(where: { Grammar.key($0.word) == Grammar.key(word) })?.forms ?? []
        return result.tokens.first { token in
            let key = Grammar.key(token.text)
            if key == Grammar.key(word) { return true }
            if forms.contains(where: { Grammar.key($0) == key }) { return true }
            return store.libraryReady && Library.shared.coreEntries(token.text).contains { $0.word == word }
        }
    }

    private func handleExternalSentenceStudyIfNeeded() {
        guard store.sentenceStudyTrigger != handledStudyTrigger else { return }
        handledStudyTrigger = store.sentenceStudyTrigger
        if job != nil {
            analyzeRequestID &+= 1
            job?.cancel()
            job = nil
            store.endThinkingHaptics()
        }
        error = nil
        notice = nil
        composerExpanded = true
        if store.aiAllowed && !Grammar.clean(store.sentence).isEmpty {
            analyze()
        }
    }

    private func analyze() {
        let text = Grammar.clean(store.sentence)
        guard job == nil, !text.isEmpty else { return }
        guard text.utf16.count <= Analysis.limit, text.range(of: "[A-Za-z]", options: .regularExpression) != nil else {
            error = "限 1,600 字英文"
            store.playHaptic(.warning)
            return
        }
        do {
            let settings = try store.aiSettings()
            let revision = store.workspaceRevision
            let modelRev = store.modelRevision
            analyzeRequestID &+= 1
            let currentID = analyzeRequestID
            submittingSentence = text
            store.playHaptic(.submit)
            store.beginThinkingHaptics()
            editing = false
            error = nil
            notice = nil
            let task = Task {
                defer {
                    if analyzeRequestID == currentID {
                        store.endThinkingHaptics()
                        CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) {
                            job = nil
                        }
                    }
                }
                do {
                    let value: Analysis = try await store.client.analyze(text, using: settings)
                    guard !Task.isCancelled,
                          analyzeRequestID == currentID,
                          store.workspaceRevision == revision,
                          store.modelRevision == modelRev,
                          store.aiAllowed else { return }
                    let validated = try value.validated(for: text)
                    CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) {
                        store.state.analysis = validated
                        composerExpanded = false
                    }
                    store.persist()
                    resultVersion += 1
                    if store.isEnglishModuleActive(.sentence) {
                        store.playHaptic(.arrive(validated.clauses.count + 1))
                    }
                } catch is CancellationError {
                    // User cancelled silently.
                } catch {
                    guard analyzeRequestID == currentID else { return }
                    self.error = error.localizedDescription
                    if store.isEnglishModuleActive(.sentence) { store.playHaptic(.error) }
                }
            }
            CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) {
                job = task
            }
        } catch {
            self.error = error.localizedDescription
            store.playHaptic(.warning)
        }
    }

    private func loadVocabulary(_ input: VocabularyInput) async {
        cloud = []
        cloudError = nil
        guard input.book != .core, !input.sentence.isEmpty else { return }
        do {
            let response: Client.Match = try await store.client.post(.article, .init(
                action: "match", token: try store.memoCredential(), book: input.book.id, article: input.sentence
            ))
            cloud = response.matches
        } catch is CancellationError {} catch { cloudError = error.localizedDescription }
    }

    private func definitions(_ value: Analysis) -> [Definition] {
        store.book == .core ? value.vocabulary : cloud.map { row in
            Definition(word: row.word, meaning: value.vocabulary.first(where: { $0.word == row.word })?.meaning ?? row.meaning ?? "")
        }
    }

    private func select(_ token: Token, from result: Analysis, definition: Definition? = nil) {
        let candidate = definition ?? result.vocabulary.first { Grammar.key($0.word) == Grammar.key(token.text) }
            ?? result.vocabulary.first {
                let entries = store.libraryReady ? Library.shared.coreEntries(token.text) : []
                let entry = entries.first { Grammar.key($0.word) == Grammar.key(token.text) } ?? entries.first
                return Grammar.key($0.word) == Grammar.key(entry?.word ?? "")
            }
        store.openWord(
            token: token,
            in: result.sentence,
            origin: "Cadence · 句子精读",
            translation: result.translation,
            definition: candidate
        )
    }

    private func shareText(_ result: Analysis) -> String {
        let parts = result.clauses.map(result.text(for:)).joined(separator: " / ")
        let verbs = result.predicates.map { result.tokens[$0].text }.joined(separator: " · ")
        let meanings = definitions(result).map { "\($0.word) · \($0.meaning)" }.joined(separator: "\n")
        return "\(parts)\n谓语 · \(verbs)\n\(result.translation)\n\(result.grammarTip)\n\(meanings)"
    }
}

private struct ClauseChunkCard: View {
    @Environment(Store.self) private var store
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    let index: Int
    let text: String
    let part: ClausePart
    var initiallyExpanded = false
    @State private var showGrammar = false
    @State private var initialized = false

    var body: some View {
        CadenceCard(padding: 15, cornerRadius: 16, scrollSpring: false) {
            Button {
                guard hasDetails else { return }
                let next = !showGrammar
                store.playHaptic(next ? .expand : .collapse)
                if reduceMotion { showGrammar = next }
                else { withAnimation(CadenceMotion.expand) { showGrammar = next } }
            } label: {
                HStack(spacing: 8) {
                    Text(String(format: "%02d", index))
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(theme.tint)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(theme.tintSoft, in: Capsule())
                    CadencePill(text: part.label, tone: .neutral)
                    Spacer()
                    if hasDetails {
                        CadenceMorphIcon(
                            showGrammar ? .chevronUp : .chevronDown,
                            size: 13,
                            strokeWidth: 2.0,
                            spring: .snappy
                        )
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .background(theme.subtleCard.opacity(0.75), in: Circle())
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(CadencePressStyle(scale: 0.985))
            .disabled(!hasDetails)

            CadenceReadableText(
                text: text,
                fontTextStyle: .headline,
                lineSpacing: 4,
                origin: "Cadence · 句子精读",
                translation: part.translation
            )

            Text(part.translation)
                .font(.subheadline)
                .foregroundStyle(.primary.opacity(0.88))
                .lineSpacing(3)
                .textSelection(.enabled)

            if showGrammar, hasDetails {
                Divider().overlay(Color.cadenceLine)
                VStack(alignment: .leading, spacing: 6) {
                    if !part.subject.isEmpty { detailRow("主语", part.subject) }
                    if !part.predicate.isEmpty { detailRow("谓语", part.predicate) }
                    if !part.object.isEmpty { detailRow("宾 / 表", part.object) }
                    if !part.note.isEmpty {
                        Text(part.note)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                    }
                }
                .textSelection(.enabled)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .clipped()
        .onAppear {
            if !initialized {
                initialized = true
                showGrammar = initiallyExpanded && hasDetails
            }
        }
    }

    private var hasDetails: Bool {
        !part.subject.isEmpty || !part.predicate.isEmpty || !part.object.isEmpty || !part.note.isEmpty
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.tint)
                .frame(width: 44, alignment: .leading)
            Text(value)
                .font(.footnote)
                .foregroundStyle(.primary)
        }
    }
}

private struct SentenceMarkup: View {
    struct Unit: Identifiable {
        let token: Token
        var prefix = ""
        var suffix = ""
        let isWord: Bool
        var id: Int { token.id }
    }

    struct PreparedMarkup {
        let units: [Unit]
        let predicates: Set<Int>
        let connectors: Set<Int>
        let nonFinite: Set<Int>

        init(_ result: Analysis) {
            var output: [Unit] = []
            output.reserveCapacity(result.tokens.count)
            let separators = Set(result.clauses.dropLast().map { $0.end - 1 })
            var pendingPrefix = ""
            for (index, token) in result.tokens.enumerated() {
                let wordFlag = Grammar.isWord(token.text)
                if !wordFlag, pendingPrefix.isEmpty, let previous = output.last,
                   previous.token.end + previous.suffix.utf16.count == token.start {
                    output[output.count - 1].suffix += token.text
                } else if !wordFlag,
                          !separators.contains(token.id),
                          index + 1 < result.tokens.count,
                          result.tokens[index + 1].start == token.end {
                    pendingPrefix += token.text
                    continue
                } else {
                    output.append(Unit(token: token, prefix: pendingPrefix, isWord: wordFlag))
                    pendingPrefix = ""
                }
                if separators.contains(token.id) {
                    output[output.count - 1].suffix += " /"
                }
            }
            units = output
            predicates = Set(result.predicates)
            connectors = Set(result.connectors)
            nonFinite = Set(result.nonFinite)
        }
    }

    @Environment(Store.self) private var store
    @Environment(\.cadenceTheme) private var theme
    let result: Analysis
    let select: (Token) -> Void
    let studySentence: (String) -> Void
    let copySentence: (String) -> Void
    @State private var prepared: PreparedMarkup
    @State private var lastTapUnitID: Int?
    @State private var lastTapTime: TimeInterval?
    @State private var pendingWordTap: Task<Void, Never>?
    @State private var selectedSentenceForAction: String?

    init(
        result: Analysis,
        select: @escaping (Token) -> Void,
        studySentence: @escaping (String) -> Void,
        copySentence: @escaping (String) -> Void
    ) {
        self.result = result
        self.select = select
        self.studySentence = studySentence
        self.copySentence = copySentence
        _prepared = State(initialValue: PreparedMarkup(result))
    }

    var body: some View {
        ReadingFlow(spacing: 4) {
            ForEach(prepared.units) { unit in
                if unit.isWord {
                    label(unit)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            handleUnitTap(unit)
                        }
                        .contextMenu {
                            let sentence = Grammar.context(in: result.sentence, offset: unit.token.start).0
                            Button {
                                studySentence(sentence)
                            } label: {
                                Label("句子精读", systemImage: "sparkles")
                            }
                            Button {
                                copySentence(sentence)
                            } label: {
                                Label("复制此句", systemImage: "doc.on.doc")
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel(unit.token.text + roleLabel(unit.token.id))
                        .accessibilityHint("轻点查词，双击或长按选中句子")
                } else {
                    label(unit)
                }
            }
        }
        .onChange(of: result) { _, updated in
            prepared = PreparedMarkup(updated)
        }
        .onDisappear {
            pendingWordTap?.cancel()
        }
        .confirmationDialog(
            "已选中当前句",
            isPresented: Binding(
                get: { selectedSentenceForAction != nil },
                set: { if !$0 { selectedSentenceForAction = nil } }
            ),
            titleVisibility: .visible,
            presenting: selectedSentenceForAction
        ) { sentence in
            Button("句子精读") {
                selectedSentenceForAction = nil
                studySentence(sentence)
            }
            Button("复制此句") {
                selectedSentenceForAction = nil
                copySentence(sentence)
            }
            Button("取消", role: .cancel) {
                selectedSentenceForAction = nil
            }
        } message: { sentence in
            Text(sentence)
        }
    }

    private func handleUnitTap(_ unit: Unit) {
        let now = CACurrentMediaTime()
        if let lastTime = lastTapTime, now - lastTime <= 0.24, lastTapUnitID == unit.id {
            pendingWordTap?.cancel()
            pendingWordTap = nil
            lastTapTime = nil
            lastTapUnitID = nil
            let sentence = Grammar.context(in: result.sentence, offset: unit.token.start).0
            store.playHaptic(.selection)
            selectedSentenceForAction = sentence
            return
        }
        lastTapTime = now
        lastTapUnitID = unit.id
        pendingWordTap?.cancel()
        pendingWordTap = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(190))
            guard !Task.isCancelled else { return }
            select(unit.token)
        }
    }

    private func roleLabel(_ id: Int) -> String {
        if prepared.predicates.contains(id) { return "，谓语" }
        if prepared.connectors.contains(id) { return "，连接词" }
        if prepared.nonFinite.contains(id) { return "，非谓语" }
        return ""
    }

    private func label(_ unit: Unit) -> some View {
        let isPredicate = prepared.predicates.contains(unit.id)
        let isConnector = prepared.connectors.contains(unit.id)
        let isNonFinite = prepared.nonFinite.contains(unit.id)
        let textColor: Color = isPredicate ? theme.tint : isNonFinite ? .cadenceGoldAccent : isConnector ? .cadenceConnector : .primary
        let symbol = isPredicate ? "△" : isNonFinite ? "·" : " "
        let symbolColor: Color = isPredicate ? theme.tint : isNonFinite ? .cadenceGoldAccent : .clear

        return HStack(alignment: .top, spacing: 1) {
            if !unit.prefix.isEmpty {
                Text(unit.prefix)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            VStack(spacing: 1) {
                Text(unit.token.text)
                    .fontWeight(isPredicate ? .semibold : .regular)
                    .foregroundStyle(textColor)
                    .underline(isConnector, color: .cadenceConnector.opacity(0.65))
                Text(symbol)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(symbolColor)
                    .accessibilityHidden(true)
            }
            if !unit.suffix.isEmpty {
                Text(unit.suffix)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .font(.system(.title3, design: .serif))
        .padding(.horizontal, 2)
        .frame(minHeight: 40, alignment: .top)
        .contentShape(Rectangle())
    }
}

private struct ReadingFlow: Layout {
    let spacing: CGFloat

    struct Cache {
        var naturalSizes: [CGSize]
        var width: CGFloat?
        var size = CGSize.zero
        var frames: [CGRect] = []
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache(naturalSizes: subviews.map { $0.sizeThatFits(.unspecified) })
    }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache.naturalSizes = subviews.map { $0.sizeThatFits(.unspecified) }
        cache.width = nil
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews, cache: &cache)
        return cache.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        arrange(width: bounds.width, subviews: subviews, cache: &cache)
        for (view, frame) in zip(subviews, cache.frames) {
            view.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: frame.width, height: nil)
            )
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews, cache: inout Cache) {
        guard cache.width != width else { return }
        cache.width = width
        cache.frames.removeAll(keepingCapacity: true)
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for (view, natural) in zip(subviews, cache.naturalSizes) {
            let measured = natural.width > width
                ? view.sizeThatFits(ProposedViewSize(width: width, height: nil)) : natural
            if x > 0, x + measured.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            cache.frames.append(CGRect(x: x, y: y, width: min(natural.width, width), height: measured.height))
            usedWidth = max(usedWidth, x + measured.width)
            x += measured.width + spacing
            rowHeight = max(rowHeight, measured.height)
        }
        cache.size = CGSize(width: usedWidth, height: y + rowHeight)
    }
}
