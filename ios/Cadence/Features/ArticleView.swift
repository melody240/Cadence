import SwiftUI
import UniformTypeIdentifiers

struct ArticleView: View {
    @Environment(Store.self) private var store
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass

    let openSettings: () -> Void
    var resetToken: Int = 0
    @State private var result: ArticleResult?
    @State private var displayedRows: [ArticleWord] = []
    @State private var highlightedForms: [String] = []
    @State private var cachedWordCount = 0
    @State private var sortBy = Sort.book
    @State private var showRecorded = false
    @State private var showExcluded = false
    @State private var showAmbiguous = false
    @State private var composerExpanded = true
    @State private var showImage = false
    @State private var chooseText = false
    @State private var resultPane = ResultPane.words
    @State private var job: Task<Void, Never>?
    @State private var error: String?
    @State private var notice: String?
    @State private var version = 0
    @State private var extractID = 0
    @State private var stagePaletteIndex = 0
    @FocusState private var editing: Bool

    private enum ResultPane: String, CaseIterable, Hashable {
        case words = "生词列表"
        case reading = "原文阅读"
    }

    private enum Sort: String, CaseIterable, Hashable {
        case book = "按词频"
        case article = "按次数"
    }

    private var isCompactComposer: Bool {
        sizeClass != .regular && result != nil && !composerExpanded && job == nil
    }

    var body: some View {
        let inKinetic = sizeClass != .regular && job == nil && result == nil
        let modalOpen = store.activeWord != nil || showImage || chooseText
        ScrollViewReader { proxy in
            Group {
                if sizeClass == .regular {
                    HStack(alignment: .top, spacing: 20) {
                        ScrollView {
                            VStack(spacing: 0) {
                                Color.clear.frame(height: 0).id("article.scroll.top")
                                fullInputCard.padding(20)
                            }
                        }
                        .frame(maxWidth: 440)
                        ScrollView { resultColumn(proxy: proxy).padding(20) }
                    }
                } else {
                    GeometryReader { geo in
                        ScrollView {
                            VStack(spacing: 0) {
                                Color.clear
                                    .frame(height: 0)
                                    .id("article.scroll.top")
                                VStack(alignment: .leading, spacing: 14) {
                                    composerSection
                                        .cadenceLaunchChrome()
                                if inKinetic {
                                    Spacer(minLength: 14)
                                    CadenceKineticStage(
                                        items: store.articleKineticItems,
                                        active: store.isEnglishModuleActive(.article) && !editing && !modalOpen,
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
                                    resultColumn(proxy: proxy)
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
                    visible: store.isEnglishModuleActive(.article)
                )
            }
            .onAppear { cachedWordCount = Self.countWords(in: store.article) }
            .onChange(of: store.article) { _, newValue in
                cachedWordCount = Self.countWords(in: newValue)
                clearResult()
            }
            .onChange(of: sortBy) { _, _ in refreshDisplayedRows() }
            .onChange(of: showRecorded) { _, _ in refreshDisplayedRows() }
            .onChange(of: version) {
                if reduceMotion { proxy.scrollTo("article-top", anchor: .top) }
                else { withAnimation(CadenceMotion.morph) { proxy.scrollTo("article-top", anchor: .top) } }
            }
            .onChange(of: resetToken) { _, _ in
                editing = false
                showImage = false
                chooseText = false
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    proxy.scrollTo("article.scroll.top", anchor: .top)
                }
            }
        }
        .onChange(of: editing) { _, focused in
            if focused { store.wakeServiceIfNeeded() }
        }
        .scrollDismissesKeyboard(.interactively)
        .sheet(isPresented: $showImage) {
            ImageImportView { append($0) }
                .environment(\.cadenceReduceMotion, reduceMotion)
        }
        .fileImporter(isPresented: $chooseText, allowedContentTypes: [.plainText]) { response in
            do {
                let url = try response.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                guard size <= 512_000 else {
                    error = "文件超过 500 KB"
                    store.playHaptic(.warning)
                    return
                }
                let data = try Data(contentsOf: url)
                guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else {
                    throw ClientError.invalidResponse
                }
                append(text)
                store.playHaptic(.copy)
            } catch {
                self.error = "编码不支持"
                store.playHaptic(.warning)
            }
        }
        .onChange(of: store.book) { clearResult() }
        .onChange(of: store.accountRevision) { clearResult() }
    }

    @ViewBuilder
    private var composerSection: some View {
        ZStack {
            if isCompactComposer {
                compactInputBar
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .opacity.combined(with: .move(edge: .top)).combined(with: .scale(scale: 0.98, anchor: .top)),
                                removal: .opacity.combined(with: .scale(scale: 0.98, anchor: .top))
                            )
                    )
            } else {
                fullInputCard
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
        .id("article-top")
    }

    private var compactInputBar: some View {
        HStack(spacing: 10) {
            Button {
                store.playHaptic(.expand)
                CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) { composerExpanded = true }
                Task { @MainActor in editing = true }
            } label: {
                HStack(spacing: 8) {
                    CadencePill(text: "\(cachedWordCount) 词", tone: .accent)
                    Text(Grammar.clean(store.article))
                        .font(.system(.subheadline, design: .serif))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(CadencePressStyle(scale: 0.985))

            Button {
                store.playHaptic(.press)
                openSettings()
            } label: {
                HStack(spacing: 4) {
                    CadenceMorphIcon(.bookOpen, size: 13.5, strokeWidth: 1.85, spring: .snappy)
                    Text(store.book.title)
                        .lineLimit(1)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(theme.tint)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(theme.tintSoft, in: Capsule())
            }
            .buttonStyle(CadencePressStyle(scale: 0.94))

            Button {
                store.playHaptic(.delete)
                store.article = ""
                CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) { composerExpanded = true }
                Task { @MainActor in editing = true }
            } label: {
                CadenceMorphIcon(.plus, size: 13, strokeWidth: 2.0, spring: .snappy)
                    .foregroundStyle(theme.tint)
                    .frame(width: 30, height: 30)
                    .background(theme.subtleCard, in: Circle())
            }
            .buttonStyle(CadencePressStyle(scale: 0.92))
            .accessibilityLabel("新文章")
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

    private var fullInputCard: some View {
        @Bindable var store = store
        let canCollapse = sizeClass != .regular && result != nil && job == nil
        let hasText = !Grammar.clean(store.article).isEmpty
        return VStack(alignment: .leading, spacing: 10) {
            if canCollapse {
                HStack {
                    Spacer()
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
                text: $store.article,
                title: "英文文章",
                prompt: "....",
                maxLines: 6,
                editorFocus: $editing,
                visible: store.isEnglishModuleActive(.article),
                disabled: job != nil,
                onBook: openSettings,
                bookActive: store.book != .core,
                onImage: { showImage = true },
                onTextFile: { chooseText = true }
            )

            if job != nil || hasText {
                CadenceActionMorphBar(
                    title: "提取生词",
                    icon: "sparkles",
                    luminous: true,
                    busy: job != nil,
                    disabled: !hasText,
                    busyStages: ["分词提取…", "比对词本…", "核对计划…"],
                    action: extract,
                    cancel: { job?.cancel() }
                )
                .keyboardShortcut(.return, modifiers: .command)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }

            if let error { InlineError(message: error) }
            else if let notice {
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .animation(reduceMotion ? nil : CadenceMotion.morph, value: hasText || job != nil)
    }

    @ViewBuilder
    private func resultColumn(proxy: ScrollViewProxy) -> some View {
        ZStack(alignment: .topLeading) {
            if job != nil {
                VStack(alignment: .leading, spacing: 10) {
                    CadenceShimmerCard(lines: 2)
                    ForEach(0..<4, id: \.self) { _ in
                        CadenceCard(padding: 14, cornerRadius: 16) {
                            HStack(spacing: 8) {
                                CadenceShimmerLine(widthFraction: 0.34, height: 16)
                                CadenceShimmerLine(widthFraction: 0.22, height: 16, cornerRadius: 8)
                            }
                            CadenceShimmerLine(widthFraction: 0.78, height: 12)
                        }
                    }
                }
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.985, anchor: .top)))
            } else if let result {
                VStack(alignment: .leading, spacing: 12) {
                    CadenceCard(padding: 15, cornerRadius: 18) {
                        HStack(spacing: 8) {
                            Text(result.matched == 0 ? "未命中" : "\(result.matched) 个词")
                                .font(.headline)
                            Spacer()
                            CadenceSlidingTabs(
                                options: ResultPane.allCases.map { ($0, $0.rawValue) },
                                selection: $resultPane
                            )
                        }

                        if resultPane == .words && !displayedRows.isEmpty {
                            HStack {
                                Spacer()
                                CadenceSlidingTabs(
                                    options: Sort.allCases.map { ($0, $0.rawValue) },
                                    selection: $sortBy
                                )
                            }
                        }

                        if let planError = result.planError { InlineError(message: planError) }
                        if result.planTotal == 0 {
                            Text("墨墨词本为空")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }

                        if let recorded = result.recordedResults, !recorded.isEmpty {
                            HStack(spacing: 8) {
                                recordTab("待学习 · \(result.results.count)", active: !showRecorded) {
                                    CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) { showRecorded = false }
                                }
                                recordTab("已有记录 · \(recorded.count)", active: showRecorded) {
                                    CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) { showRecorded = true }
                                }
                                Spacer()
                            }
                        } else if !result.excludedWords.isEmpty {
                            Divider().overlay(Color.cadenceLine)
                            CadenceAccordion(isExpanded: $showExcluded) {
                                Text("已滤除 · \(result.excludedWords.count)")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                            } content: {
                                Text(result.excludedWords.joined(separator: " · "))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if !result.ambiguous.isEmpty {
                            Divider().overlay(Color.cadenceLine)
                            CadenceAccordion(isExpanded: $showAmbiguous) {
                                Text("歧义 · \(result.ambiguous.count)")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                            } content: {
                                VStack(alignment: .leading, spacing: 4) {
                                    ForEach(result.ambiguous) { word in
                                        Text("\(word.form)（\(word.count) 次） · " + word.candidates.joined(separator: " / "))
                                            .font(.footnote)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                    .id("article-result")
                    .cadenceAfterglow(trigger: version, resting: 0, cornerRadius: 18, spread: 12)
                    .cadenceFocusReveal(trigger: version)

                    if resultPane == .reading {
                        let paragraphs = store.article
                            .components(separatedBy: .newlines)
                            .map(Grammar.clean)
                            .filter { !$0.isEmpty }
                        if !paragraphs.isEmpty {
                            CadenceCard(padding: 16, cornerRadius: 18, scrollSpring: false) {
                                LazyVStack(alignment: .leading, spacing: 12) {
                                    ForEach(Array(paragraphs.enumerated()), id: \.offset) { index, paragraph in
                                        CadenceReadableText(
                                            text: paragraph,
                                            fontTextStyle: .body,
                                            lineSpacing: 7,
                                            origin: "Cadence · 文章提词",
                                            highlightedTerms: highlightedForms
                                        )
                                        if index < paragraphs.count - 1 {
                                            Divider().overlay(Color.cadenceLine.opacity(0.6))
                                        }
                                    }
                                }
                            }
                        }
                    } else if !displayedRows.isEmpty {
                        LazyVStack(spacing: 8) {
                            ForEach(Array(displayedRows.enumerated()), id: \.element.id) { index, row in
                                Button {
                                    store.openWord(Grammar.articleSelection(row, in: store.article, recorded: showRecorded))
                                } label: {
                                    CadenceCard(padding: 14, cornerRadius: 16) {
                                        HStack(spacing: 12) {
                                            VStack(alignment: .leading, spacing: 5) {
                                                HStack(spacing: 8) {
                                                    Text(row.word)
                                                        .font(.system(.headline, design: .serif))
                                                        .foregroundStyle(.primary)
                                                    CadencePill(
                                                        text: row.frequency.map { "\($0) · \(row.count)次" } ?? "\(row.count)次",
                                                        tone: row.rank >= 11 ? .accent : .neutral
                                                    )
                                                }
                                                if let meaning = row.meaning, !meaning.isEmpty {
                                                    Text(meaning)
                                                        .font(.subheadline)
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(2)
                                                        .multilineTextAlignment(.leading)
                                                }
                                            }
                                            Spacer()
                                            if showRecorded {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .foregroundStyle(theme.tint)
                                                    .font(.subheadline)
                                            }
                                            Image(systemName: "chevron.right")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                }
                                .buttonStyle(CadencePressStyle(scale: 0.985))
                                .cadenceStagger(index: index, trigger: version)
                            }
                        }
                    }
                }
                .animation(reduceMotion ? nil : CadenceMotion.morph, value: sortBy)
                .animation(reduceMotion ? nil : CadenceMotion.snappy, value: resultPane)
            }
        }
        .animation(reduceMotion ? nil : CadenceMotion.focusReveal, value: job != nil)
    }

    private func recordTab(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            store.playHaptic(.selection)
            action()
        } label: {
            Text(title)
                .font(.caption.weight(active ? .semibold : .medium))
                .foregroundStyle(active ? theme.tint : Color.secondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(active ? theme.tintSoft : theme.subtleCard, in: Capsule())
        }
        .buttonStyle(CadencePressStyle(scale: 0.95))
    }

    private func append(_ value: String) {
        store.article = [Grammar.clean(store.article), value].filter { !$0.isEmpty }.joined(separator: "\n")
        CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) { composerExpanded = true }
    }

    private func clearResult() {
        extractID &+= 1
        job?.cancel()
        job = nil
        store.endThinkingHaptics()
        if result != nil || !displayedRows.isEmpty {
            CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) {
                result = nil
                displayedRows = []
                highlightedForms = []
                resultPane = .words
            }
        }
        error = nil
        notice = nil
    }

    private func refreshDisplayedRows() {
        let base = (showRecorded ? result?.recordedResults : result?.results) ?? []
        if sortBy == .book {
            displayedRows = base
        } else {
            displayedRows = base.sorted {
                if $0.count != $1.count { return $0.count > $1.count }
                if $0.rank != $1.rank { return $0.rank > $1.rank }
                return $0.word.compare($1.word, locale: Locale(identifier: "en")) == .orderedAscending
            }
        }
    }

    private func extract() {
        let text = Grammar.clean(store.article)
        guard job == nil, !text.isEmpty else { return }
        guard text.utf16.count <= 80_000 else {
            error = "超出 80,000 字"
            store.playHaptic(.warning)
            return
        }
        editing = false
        extractID &+= 1
        let currentID = extractID
        let acctRev = store.accountRevision
        let workRev = store.workspaceRevision
        store.playHaptic(.submit)
        store.beginThinkingHaptics()
        let book = store.book
        let token = store.memoToken
        error = nil
        notice = nil
        let task = Task {
            defer {
                if extractID == currentID {
                    store.endThinkingHaptics()
                    CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) {
                        job = nil
                    }
                }
            }
            do {
                let value: ArticleResult = try await store.client.post(.article, .init(
                    action: "extract", token: token, book: book.id, article: text
                ))
                guard !Task.isCancelled,
                      extractID == currentID,
                      store.accountRevision == acctRev,
                      store.workspaceRevision == workRev else { return }
                var seenForms = Set<String>()
                let forms = (value.results + (value.recordedResults ?? []))
                    .flatMap(\.forms)
                    .filter { seenForms.insert(Grammar.key($0)).inserted }
                showRecorded = value.results.isEmpty && !(value.recordedResults ?? []).isEmpty
                CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) {
                    result = value
                    highlightedForms = forms
                    refreshDisplayedRows()
                    composerExpanded = false
                }
                version += 1
                if store.isEnglishModuleActive(.article) {
                    store.playHaptic(value.matched > 0 ? .arrive(min(8, value.matched + 1)) : .soft)
                }
            } catch is CancellationError {
                // User cancelled silently.
            } catch {
                guard extractID == currentID else { return }
                self.error = error.localizedDescription
                if store.isEnglishModuleActive(.article) { store.playHaptic(.error) }
            }
        }
        CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) {
            result = nil
            displayedRows = []
            highlightedForms = []
            job = task
        }
    }

    /// Single-pass zero-allocation scalar counter replacing `split { ... }.count`.
    private static func countWords(in text: String) -> Int {
        var count = 0
        var inWord = false
        for scalar in text.unicodeScalars {
            let v = scalar.value
            let isWordChar = (v >= 65 && v <= 90)
                || (v >= 97 && v <= 122)
                || v == 39
                || v == 45
                || v == 0x2019
                || CharacterSet.letters.contains(scalar)
            if isWordChar {
                if !inWord {
                    count += 1
                    inWord = true
                }
            } else {
                inWord = false
            }
        }
        return count
    }
}
