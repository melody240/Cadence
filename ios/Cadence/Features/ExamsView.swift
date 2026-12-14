import SwiftUI

struct ExamSearchView: View {
    @Environment(Store.self) private var store
    @Environment(\.cadenceTheme) private var theme
    @FocusState private var editing: Bool
    @State private var showImage = false
    @State private var showCoverage = false
    @State private var showHistory = false
    @State private var onlyBookmarks = false
    @State private var results: [ExamHit] = []
    @State private var finished: Request?
    @State private var displayed = 20
    @State private var assistance: Task<Void, Never>?
    @State private var generation = 0
    @State private var aiNote: String?
    @State private var aiError: String?
    let openSettings: () -> Void

    private struct Request: Equatable {
        let input: String
        let category, year, kind: String
        let saved: [String]?
        let ready: Bool

        var lookup: ExamLookup {
            ExamLookup(input, category: category, year: Int(year), kind: kind)
        }
    }

    private var request: Request {
        Request(input: Grammar.clean(store.query), category: store.state.examCategory, year: store.state.examYear,
                kind: store.state.examKind, saved: onlyBookmarks ? store.state.examShelf.bookmarks : nil,
                ready: store.libraryReady)
    }

    private var filtered: Bool {
        !store.state.examYear.isEmpty || !store.state.examKind.isEmpty || !store.state.examCategory.isEmpty
    }

    var body: some View {
        let current = request
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    finder.id("finder")
                    filters
                    if let aiNote {
                        Text(aiNote).font(.footnote).foregroundStyle(.secondary).padding(.bottom, 12)
                    }
                    if let aiError { InlineError(message: aiError).padding(.bottom, 12) }
                    if !current.ready || current != finished {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 44)
                    } else {
                        if !filtered && current.input.isEmpty && !onlyBookmarks && !editing {
                            recentSection
                        }
                        matches(current)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 40)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: store.englishTabResetToken) { _, _ in
                guard store.englishPath.isEmpty else { return }
                editing = false
                proxy.scrollTo("finder", anchor: .top)
            }
        }
        .background(StudyPaper.canvas.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .task(id: current) { await update(current) }
        .onChange(of: store.modelRevision) { _, _ in cancelAI() }
        .onDisappear { editing = false; cancelAI() }
        .sheet(isPresented: $showImage) {
            ImageImportView { text in
                store.query = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            }
        }
        .alert("题库收录范围", isPresented: $showCoverage) {
            Button("知道了", role: .cancel) {}
        } message: { Text(Library.shared.coverageSummaryText) }
    }

    private var finder: some View {
        @Bindable var store = store
        return VStack(spacing: 4) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(theme.tint).padding(.top, 10)
                TextField("输入题干、原文或关键词", text: $store.query, axis: .vertical)
                    .lineLimit(1...4).padding(.vertical, 9)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.search).onSubmit { editing = false }
                    .focused($editing)
                    .accessibilityLabel("查找真题").accessibilityIdentifier("exam.query")
                if !store.query.isEmpty {
                    Button { store.query = ""; editing = true } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                    }.accessibilityLabel("清空搜索")
                    if editing {
                        Button("查题") { editing = false }
                            .font(.subheadline.bold()).frame(minWidth: 44, minHeight: 44)
                            .keyboardShortcut(.return, modifiers: .command)
                    }
                }
            }
            Divider()
            ViewThatFits(in: .horizontal) {
                searchActions
                searchActions.labelStyle(.iconOnly)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(editing ? theme.tint : Color(uiColor: .separator), lineWidth: editing ? 1.5 : 0.5)
        }
        .anchorPreference(key: CadenceComposerAnchorKey.self, value: .bounds) { $0 }
        .padding(.top, 10).padding(.bottom, 14)
    }

    private var searchActions: some View {
        HStack(spacing: 16) {
            PasteButton(payloadType: String.self) { items in
                store.query = items.joined(separator: " ")
                editing = false
                store.playHaptic(.copy)
            }
            .labelStyle(.iconOnly).buttonBorderShape(.circle).tint(theme.tint)
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityLabel("粘贴查题")
            Button { editing = false; showImage = true } label: {
                Label("图片查题", systemImage: "text.viewfinder").frame(minWidth: 44, minHeight: 44)
            }.accessibilityIdentifier("exam.image")
            Spacer(minLength: 0)
            if assistance != nil {
                Button { cancelAI() } label: {
                    HStack { ProgressView(); Text("取消") }.frame(minHeight: 44)
                }
            } else {
                Button { store.aiAllowed ? assist() : openSettings() } label: {
                    Label("联想查题", systemImage: "sparkles").frame(minWidth: 44, minHeight: 44)
                }
                .disabled(store.aiAllowed && (request.input.isEmpty || finished != request))
                .accessibilityIdentifier("exam.assist")
            }
        }
        .font(.subheadline.weight(.medium))
        .lineLimit(1)
    }

    private var filters: some View {
        @Bindable var store = store
        let category = ExamCategory(rawValue: store.state.examCategory)
        let years = store.libraryReady ? Library.shared.availableYears(for: category) : []
        let kinds = store.libraryReady ? Library.shared.availableKinds(for: category) : []
        return VStack(alignment: .leading, spacing: 4) {
            Picker("题库", selection: $store.state.examCategory) {
                Text("全部").tag("").accessibilityIdentifier("exam.category.all")
                ForEach(ExamCategory.allCases) { item in
                    Text(item.shortTitle).tag(item.rawValue).accessibilityIdentifier("exam.category.\(item.rawValue)")
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: store.state.examCategory) { _, next in
                guard store.libraryReady else { return }
                let bank = ExamCategory(rawValue: next)
                if let year = Int(store.state.examYear), !Library.shared.availableYears(for: bank).contains(year) {
                    store.state.examYear = ""
                }
                if !Library.shared.availableKinds(for: bank).contains(store.state.examKind) { store.state.examKind = "" }
                store.playHaptic(.selection)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 18) {
                    Menu {
                        Picker("年份", selection: $store.state.examYear) {
                            Text("全部年份").tag("")
                            ForEach(years, id: \.self) { Text(String($0) + " 年").tag(String($0)) }
                        }
                    } label: { filterLabel(store.state.examYear, empty: "年份") }
                    .accessibilityIdentifier("exam.year")
                    Menu {
                        Picker("题型", selection: $store.state.examKind) {
                            Text("全部题型").tag("")
                            ForEach(kinds, id: \.self) { Text($0).tag($0) }
                        }
                    } label: { filterLabel(store.state.examKind, empty: "题型") }
                    .accessibilityIdentifier("exam.kind")
                    Button { onlyBookmarks.toggle() } label: {
                        Label("收藏", systemImage: onlyBookmarks ? "bookmark.fill" : "bookmark")
                            .foregroundStyle(onlyBookmarks ? theme.tint : .secondary)
                            .frame(minHeight: 44)
                    }.accessibilityAddTraits(onlyBookmarks ? .isSelected : [])
                    if filtered || onlyBookmarks {
                        Button("重置", action: resetFilters).frame(minHeight: 44)
                    }
                }.font(.subheadline.weight(.medium))
            }
        }
        .padding(.bottom, 6)
    }

    private func filterLabel(_ value: String, empty: String) -> some View {
        HStack(spacing: 5) {
            Text(value.isEmpty ? empty : value)
            Image(systemName: "chevron.down").font(.caption2.weight(.bold))
        }
        .frame(minWidth: 44, minHeight: 44)
        .foregroundStyle(value.isEmpty ? Color.secondary : theme.tint)
        .accessibilityLabel(value.isEmpty ? "筛选\(empty)" : "已选\(empty) \(value)")
    }

    @ViewBuilder private var recentSection: some View {
        let recent = store.state.examShelf.recent.compactMap { Library.shared.hit(for: $0) }
        if !recent.isEmpty {
            HStack {
                Text("最近查看").font(.headline)
                Spacer()
                if recent.count > 1 {
                    Button(showHistory ? "收起" : "全部 \(recent.count) 篇") { showHistory.toggle() }
                        .font(.subheadline).frame(minHeight: 44)
                }
                Menu {
                    Button("清空查看记录", role: .destructive) {
                        store.state.examShelf.clearRecent()
                        store.persist()
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44)
                }.accessibilityLabel("管理最近查看")
            }
            ForEach(recent.prefix(showHistory ? recent.count : 1)) { examRow($0) }
            Color.clear.frame(height: 12)
        }
    }

    @ViewBuilder private func matches(_ current: Request) -> some View {
        HStack {
            Text(onlyBookmarks ? "我的收藏" : current.input.isEmpty ? "真题目录" : "查找结果")
                .font(.headline).accessibilityAddTraits(.isHeader)
            Text("\(results.count)").monospacedDigit().foregroundStyle(.secondary)
            Spacer()
            Button { showCoverage = true } label: {
                Image(systemName: "info.circle").frame(width: 44, height: 44)
            }.accessibilityLabel("题库收录范围").accessibilityIdentifier("exam.coverage")
        }
        if results.isEmpty {
            ContentUnavailableView {
                Label(onlyBookmarks && store.state.examShelf.bookmarks.isEmpty ? "还没有收藏" : "没找到匹配的真题",
                      systemImage: onlyBookmarks ? "bookmark" : "magnifyingglass")
            } description: {
                Text(onlyBookmarks && store.state.examShelf.bookmarks.isEmpty
                     ? "在真题页点书签即可收藏。"
                     : current.lookup.conflict ? "搜索内容和筛选条件不一致。" : "试试更短的关键词。")
            } actions: {
                if filtered || onlyBookmarks { Button("清除筛选", action: resetFilters) }
            }
        } else {
            ForEach(results.prefix(displayed)) { hit in examRow(hit) }
            if results.count > displayed {
                Button("查看更多") { displayed += 30 }.frame(maxWidth: .infinity, minHeight: 52)
            }
        }
    }

    private func examRow(_ hit: ExamHit) -> some View {
        let saved = store.state.examShelf.bookmarks.contains(hit.id)
        return NavigationLink(value: EnglishRoute.paper(hit)) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Text(hit.category.shortTitle).foregroundStyle(theme.tint).fontWeight(.semibold)
                    Text(hit.displayHeadline == hit.sectionLabel ? hit.reference : hit.reference + " · " + hit.sectionLabel)
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if saved { Image(systemName: "bookmark.fill").foregroundStyle(theme.tint).accessibilityLabel("已收藏") }
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }.font(.caption)
                Text(hit.displayHeadline).font(.system(.headline, design: .serif)).lineSpacing(3)
                    .lineLimit(3).foregroundStyle(.primary)
                if hit.displayHeadline == hit.sectionLabel && !hit.hints.isEmpty {
                    Text(hit.hints).font(.subheadline).lineLimit(1).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading)
            .multilineTextAlignment(.leading).contentShape(Rectangle())
            .overlay(alignment: .bottom) { Rectangle().fill(Color(uiColor: .separator)).frame(height: 0.5) }
        }
        .buttonStyle(.plain)
        .contextMenu { bookmarkButton(hit) }
        .accessibilityIdentifier("exam.hit.\(hit.id)")
    }

    private func bookmarkButton(_ hit: ExamHit) -> some View {
        Button { store.bookmarkExam(hit.id) } label: {
            Label(store.state.examShelf.bookmarks.contains(hit.id) ? "取消收藏" : "收藏真题", systemImage: "bookmark")
        }
    }

    private func resetFilters() {
        store.state.examYear = ""
        store.state.examKind = ""
        store.state.examCategory = ""
        onlyBookmarks = false
    }

    private func update(_ request: Request) async {
        cancelAI()
        guard request != finished else { return }
        displayed = 20
        aiNote = nil
        aiError = nil
        guard request.ready else { return }
        if !request.input.isEmpty {
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
        }
        let rows = await Task.detached(priority: .userInitiated) {
            let lookup = request.lookup
            let library = Library.shared
            let matches = library.lookup(lookup)
            guard let saved = request.saved else { return matches }
            let ids = Set(matches.map(\.id))
            return saved.filter(ids.contains).compactMap { library.hit(for: $0) }
        }.value
        guard !Task.isCancelled, self.request == request else { return }
        results = rows
        finished = request
    }

    private func cancelAI() {
        generation &+= 1
        assistance?.cancel()
        assistance = nil
    }

    private func assist() {
        let current = request
        let lookup = current.lookup
        guard !lookup.conflict, !lookup.text.isEmpty else { aiError = "请先输入题干或关键词。"; return }
        guard lookup.text.utf16.count <= 500 else { aiError = "联想查题最多使用 500 字，请缩短内容。本地结果已保留。"; return }
        editing = false
        cancelAI()
        aiNote = nil
        aiError = nil
        let id = generation
        let revision = store.modelRevision
        assistance = Task {
            defer { if id == generation { assistance = nil } }
            do {
                let response = try await store.client.searchExams(
                    lookup.text, kind: lookup.kind, category: lookup.category, year: lookup.year, using: try store.aiSettings()
                )
                guard !Task.isCancelled, id == generation, store.modelRevision == revision, current == request else { return }
                var seen = Set<String>()
                results = (response.hits + results).filter {
                    lookup.accepts($0) && current.saved?.contains($0.id) != false && seen.insert($0.id).inserted
                }
                aiNote = response.assisted ? "含联想结果" : nil
                store.playHaptic(.arrive(results.count))
            } catch {
                guard !Task.isCancelled, id == generation, current == request else { return }
                aiError = "联想失败，仍显示本地结果。"
            }
        }
    }
}

struct ExamDetailView: View {
    @Environment(Store.self) private var store
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    let hit: ExamHit

    private enum StudySection: String, CaseIterable, Hashable {
        case passage = "原文"
        case questions = "题目"
        case vocab = "词汇"
        case guide = "解析"
    }

    @State private var section = StudySection.passage
    @State private var passage: ExamDetail?
    @State private var exam: ExamDetail?
    @State private var attempt = 0
    @State private var answersAttempt = 0
    @State private var loadingAnswers = false
    @State private var passageError: String?
    @State private var answersError: String?
    @State private var openQuestion: Int?
    @State private var highlights: [Int: [ExamLocation.Evidence.Span]] = [:]
    @State private var focusParagraphs: Set<Int> = []
    @State private var summary: String?
    @State private var translation: [ExamTranslation]?
    @State private var rating: ExamRating?
    @State private var readingExplanation: String?
    @State private var lessons: [Int: ExamLesson] = [:]
    @State private var enrichment: Enrichment?
    @State private var activeTask: Task<Void, Never>?
    @State private var enrichmentError: String?
    @State private var questionErrors: [Int: String] = [:]
    @State private var showBasis = false
    @State private var showSummary = true
    @State private var showTranslation = true
    @State private var showWordBank = false
    @State private var showReview = false
    @State private var expandedExplain: Set<String> = []
    @State private var expandedVocab: Set<Int> = []
    @State private var restored = false
    @State private var showAllAnswers = false
    @State private var matchedNumber: Int?

    private enum Enrichment: Equatable {
        case summary, translation, rating, explanation, question(Int)

        var label: String {
            switch self {
            case .summary: "文章大意"
            case .translation: "重点段句翻译"
            case .rating: "难度评级"
            case .explanation: "解释难点"
            case .question: "详细解析"
            }
        }

        var progressLabel: String {
            switch self {
            case .summary: "概括中"
            case .translation: "翻译中"
            case .rating: "评估中"
            case .explanation: "解释难点中"
            case .question: "解析中"
            }
        }

        var isGuideTask: Bool {
            switch self {
            case .summary, .translation, .rating, .explanation: true
            case .question: false
            }
        }
    }

    private var content: ExamDetail? { exam ?? passage }
    private var usesLocalReadingRating: Bool {
        CarefulReadingScorer.supports(category: hit.category, kind: hit.kind)
    }
    private var canExplainReading: Bool { store.aiAllowed && !store.modelKey.isEmpty }
    private var activeQuestionModel: ExamQuestion? {
        guard let openQuestion else { return nil }
        return content?.questions.first { $0.no == openQuestion }
    }

    var body: some View {
        ScrollViewReader { proxy in
            Group {
                if let content {
                    if sizeClass == .regular {
                        HStack(alignment: .top, spacing: 0) {
                            passagePage(content, proxy: proxy)
                            Divider()
                            studyPages(content, proxy: proxy, split: true)
                        }
                    } else {
                        studyPages(content, proxy: proxy, split: false)
                            .safeAreaInset(edge: .bottom, spacing: 0) {
                                if section == .passage, let question = activeQuestionModel {
                                    floatingLocateBar(question: question, proxy: proxy)
                                }
                            }
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            headerCard(content: nil)
                            if let passageError {
                                InlineError(message: passageError)
                                Button("重新读取原文") { attempt += 1 }
                                if let url = hit.source { Link("打开原文出处", destination: url) }
                            } else {
                                CadenceShimmerCard(lines: 5)
                                CadenceShimmerCard(lines: 3)
                            }
                        }.padding(18)
                    }
                }
            }
            .background(StudyPaper.canvas.ignoresSafeArea())
        }
        .navigationTitle("真题精读")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { restoreCache() }
        .onChange(of: content?.questions.map(\.no), initial: true) { _, _ in
            matchedNumber = Library.matchedQuestion(store.query, in: content?.questions ?? [])
        }
        .onChange(of: content != nil, initial: true) { _, loaded in
            if loaded { store.visitExam(hit.id) }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                let saved = store.state.examShelf.bookmarks.contains(hit.id)
                Button { store.bookmarkExam(hit.id) } label: {
                    Image(systemName: saved ? "bookmark.fill" : "bookmark")
                        .foregroundStyle(theme.tint).frame(width: 32, height: 36)
                }
                .accessibilityLabel(saved ? "取消收藏" : "收藏真题")
                .accessibilityIdentifier("exam.bookmark")
            }
        }
        .onChange(of: store.modelRevision) { _, _ in
            if enrichment == .explanation { activeTask?.cancel() }
            readingExplanation = nil
            enrichmentError = nil
        }
        .task(id: attempt) { await loadExam() }
        .task(id: answersAttempt) {
            if answersAttempt > 0 { await retryAnswersOnly() }
        }
        .onDisappear {
            if store.activeWord == nil {
                activeTask?.cancel()
                store.endThinkingHaptics()
            }
        }
    }

    private func passagePage(_ content: ExamDetail, proxy: ScrollViewProxy) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                headerCard(content: content)
                if let matchedNumber {
                    Button { goToQuestion(matchedNumber, proxy: proxy) } label: {
                        Label("查看第 \(matchedNumber) 题", systemImage: "text.magnifyingglass")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(theme.tintSoft, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .accessibilityIdentifier("exam.matchedQuestion")
                }
                if let bank = content.wordBank, !bank.isEmpty { wordBankCard(bank) }
                passageCard(content, proxy: proxy)
                sourcesCard(content)
            }
            .padding(.horizontal, 18).padding(.vertical, 16)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    /// The sections own independent scroll views, so checking an answer doesn't reset the article.
    private func studyPages(_ content: ExamDetail, proxy: ScrollViewProxy, split: Bool) -> some View {
        let pages = StudySection.allCases.filter { !split || $0 != .passage }
        let visible: StudySection = split && section == .passage ? .questions : section
        return VStack(spacing: 0) {
            Picker("真题内容", selection: Binding(get: { visible }, set: { section = $0 })) {
                ForEach(pages, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .accessibilityIdentifier("exam.sections")
            Divider()
            ZStack {
                ForEach(pages, id: \.self) { page in
                    Group {
                        if page == .passage {
                            passagePage(content, proxy: proxy)
                        } else {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 12) {
                                    switch page {
                                    case .questions: answersList(content, proxy: proxy)
                                    case .guide: studyGuideCard(content: content)
                                    case .vocab:
                                        if let vocabulary = content.vocabulary, !vocabulary.words.isEmpty || !vocabulary.phrases.isEmpty {
                                            vocabularyList(vocabulary, content: content, proxy: proxy)
                                        } else if loadingAnswers {
                                            ProgressView("整理词汇")
                                        } else {
                                            ContentUnavailableView("暂无词汇", systemImage: "book.closed")
                                        }
                                    case .passage: EmptyView()
                                    }
                                }
                                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .opacity(page == visible ? 1 : 0)
                    .allowsHitTesting(page == visible)
                    .accessibilityHidden(page != visible)
                    .zIndex(page == visible ? 1 : 0)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func floatingLocateBar(question: ExamQuestion, proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            CadenceReadableText(text: question.stem, fontTextStyle: .subheadline, lineSpacing: 3, origin: examOrigin,
                                translation: lessons[question.no]?.meaning ?? question.notes?.meaning, maximumLines: 2)
            HStack(spacing: 12) {
                Button("回第 \(question.no) 题") { goToQuestion(question.no, proxy: proxy) }
                if let paragraph = question.location?.paragraphs.first?.paragraph {
                    Button("定位第 \(paragraph) 段") { goToParagraph(paragraph, proxy: proxy) }
                }
                Spacer()
                Button { showQuestion(question, expanded: false, proxy: proxy) } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }.accessibilityLabel("关闭题干定位栏")
            }.font(.subheadline.weight(.semibold))
        }
        .padding(.horizontal, 18).padding(.top, 10)
        .background(.regularMaterial).overlay(alignment: .top) { Divider() }
    }

    private var examOrigin: String { "Cadence · \(hit.category.title)真题" }

    private func headerCard(content: ExamDetail?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if hit.displayHeadline == hit.sectionLabel {
                Text(hit.sectionLabel).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            } else {
                CadenceReadableText(text: hit.displayHeadline, fontTextStyle: .title2, lineSpacing: 3, origin: examOrigin)
                    .accessibilityAddTraits(.isHeader)
            }
            Text([hit.category.title, hit.reference, hit.displayHeadline == hit.sectionLabel ? nil : hit.sectionLabel, content?.cefr].compactMap { $0 }
                .filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.subheadline).foregroundStyle(.secondary)
            if let rating {
                Button { section = .guide } label: {
                    HStack(spacing: 5) {
                        if let index = ExamLanguage.levels.firstIndex(of: rating.level) {
                            ForEach(0..<5, id: \.self) { i in
                                Image(systemName: i <= index ? "star.fill" : "star")
                                    .foregroundStyle(i <= index ? theme.tint : .secondary.opacity(0.5))
                            }
                        }
                        Text(rating.level)
                        Spacer()
                        Text("查看难点")
                        Image(systemName: "chevron.right")
                    }
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }
                .accessibilityLabel("难度\(rating.level)，查看难点")
            }
            Divider()
        }
    }

    @ViewBuilder
    private func studyGuideCard(content: ExamDetail) -> some View {
        let offerRating = !usesLocalReadingRating && rating == nil && content.answersStatus == "ready" && !content.questions.isEmpty
        let hasChips = !store.aiAllowed || summary == nil || translation == nil || offerRating
        CadenceCard(padding: 15, cornerRadius: 18, scrollSpring: false) {
            if let enrichment, enrichment.isGuideTask {
                WorkProgress(title: enrichment.progressLabel, cancel: { activeTask?.cancel() })
                CadenceShimmerLine(widthFraction: 0.90, height: 12)
                CadenceShimmerLine(widthFraction: 0.62, height: 12)
            } else if hasChips {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if store.aiAllowed {
                            if summary == nil { guideChip(.summary, icon: "text.alignleft") }
                            if translation == nil { guideChip(.translation, icon: "character.book.closed") }
                            if offerRating {
                                guideChip(.rating, icon: "sparkles")
                            }
                        } else {
                            NavigationLink {
                                ModelSettingsView()
                            } label: {
                                HStack(spacing: 6) {
                                    GeminiSparkleIcon(size: 13)
                                    Text("设置在线解析")
                                }
                                .font(.caption.weight(.medium))
                                .foregroundStyle(theme.tint)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(theme.tintSoft, in: Capsule())
                            }
                            .buttonStyle(CadencePressStyle(scale: 0.95))
                        }
                    }
                }
            }

            if let rating {
                if hasChips || enrichment?.isGuideTask == true { Divider().overlay(Color.cadenceLine) }
                ratingBlock(rating)
            }

            if let summary {
                if hasChips || rating != nil || enrichment?.isGuideTask == true { Divider().overlay(Color.cadenceLine) }
                CadenceAccordion(isExpanded: $showSummary) {
                    Text("文章大意")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                } content: {
                    CadenceReadableText(text: summary, fontTextStyle: .subheadline, useSerif: false,
                                        lineSpacing: 4, origin: examOrigin)
                }
            }

            if let translation {
                if hasChips || rating != nil || summary != nil || enrichment?.isGuideTask == true {
                    Divider().overlay(Color.cadenceLine)
                }
                CadenceAccordion(isExpanded: $showTranslation) {
                    Text("重点段句翻译")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                } content: {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(translation.indices, id: \.self) { index in
                            let item = translation[index]
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.label).font(.subheadline.weight(.semibold)).foregroundStyle(theme.tint)
                                CadenceReadableText(
                                    text: item.source,
                                    fontTextStyle: .subheadline,
                                    lineSpacing: 4,
                                    origin: examOrigin,
                                    translation: item.zh
                                )
                                Text(item.zh)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }

            if let enrichmentError { InlineError(message: enrichmentError) }
        }
        .cadenceHalo(
            busy: enrichment?.isGuideTask == true,
            restingGlow: false,
            intensity: enrichment?.isGuideTask == true ? 0.85 : 0,
            cornerRadius: 18,
            spread: 13
        )
        .overlay {
            if enrichment?.isGuideTask == true {
                CadenceLuminousBorder(
                    active: false,
                    busy: true,
                    restingGlow: false,
                    intensity: 0.85,
                    cornerRadius: 18
                )
            }
        }
    }

    private func guideChip(_ item: Enrichment, icon: String) -> some View {
        Button { enrich(item) } label: {
            HStack(spacing: 5) {
                if icon == "sparkles" {
                    GeminiSparkleIcon(size: 13)
                } else {
                    Image(systemName: icon)
                }
                Text(item.label)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(theme.tint)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(theme.tintSoft, in: Capsule())
        }
        .buttonStyle(CadencePressStyle(scale: 0.94))
        .disabled(enrichment != nil)
    }

    @ViewBuilder
    private func ratingBlock(_ rating: ExamRating) -> some View {
        let starCount = (ExamLanguage.levels.firstIndex(of: rating.level) ?? -1) + 1
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 5) {
                    if !usesLocalReadingRating { GeminiSparkleIcon(size: 13) }
                    Text("阅读难度")
                        .font(.subheadline.weight(.semibold))
                }
                Spacer()
                if starCount > 0 {
                    HStack(spacing: 3) {
                        ForEach(0..<5, id: \.self) { index in
                            Image(systemName: index < starCount ? "star.fill" : "star")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(index < starCount ? theme.tint : Color.secondary.opacity(0.4))
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(rating.level)，\(starCount) 颗星")
                }
                CadencePill(
                    text: rating.level,
                    tone: starCount >= 4 ? .warning : starCount > 0 ? .accent : .neutral
                )
            }

            if usesLocalReadingRating {
                CadenceReadableText(text: rating.reason, fontTextStyle: .subheadline, useSerif: false,
                                    lineSpacing: 4, origin: examOrigin)
            }

            if usesLocalReadingRating && starCount == 0 {
                Button("重新读取答案") {
                    store.playHaptic(.press)
                    answersAttempt += 1
                }
                .font(.subheadline.weight(.medium))
                .disabled(loadingAnswers)
            } else {
                HStack(spacing: 12) {
                    Button {
                        let next = !showBasis
                        store.playHaptic(next ? .expand : .collapse)
                        CadenceMotion.run(CadenceMotion.expand, reduced: reduceMotion) { showBasis = next }
                    } label: {
                        HStack(spacing: 4) {
                            Text(showBasis ? "收起" : "评级依据")
                            CadenceMorphIcon(
                                showBasis ? .chevronUp : .chevronDown,
                                size: 12.5,
                                strokeWidth: 2.0,
                                spring: .snappy
                            )
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(theme.tint)
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(CadencePressStyle(scale: 0.95))

                    if usesLocalReadingRating {
                        if canExplainReading && readingExplanation == nil && enrichment != .explanation {
                            guideChip(.explanation, icon: "sparkles")
                        }
                    } else if rating.level == "证据不足", store.aiAllowed {
                        Button("重新评估") { enrich(.rating) }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .buttonStyle(CadencePressStyle(scale: 0.95))
                            .disabled(enrichment != nil)
                    }
                }
            }

            if usesLocalReadingRating, canExplainReading, let readingExplanation {
                Text("难点解析").font(.subheadline.weight(.semibold))
                CadenceReadableText(text: readingExplanation, fontTextStyle: .subheadline, useSerif: false,
                                    lineSpacing: 4, origin: examOrigin)
            }

            if showBasis && (starCount > 0 || !usesLocalReadingRating) {
                VStack(alignment: .leading, spacing: 10) {
                    if !usesLocalReadingRating && !rating.reason.isEmpty {
                        Text(rating.reason)
                            .font(.subheadline)
                            .lineSpacing(3)
                            .textSelection(.enabled)
                    }
                    if let dimensions = rating.dimensions {
                        VStack(spacing: 6) {
                            dimensionBar("语言难度", score: dimensions.language)
                            dimensionBar("改写与推断", score: dimensions.question)
                            if let distractor = dimensions.distractor {
                                dimensionBar("干扰强度", score: distractor)
                            }
                        }
                        .padding(10)
                        .background(theme.subtleCard, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    if let metrics = rating.metrics, !metrics.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(metrics.indices, id: \.self) { index in
                                HStack(alignment: .top, spacing: 8) {
                                    Text(metrics[index].label)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(theme.tint)
                                        .frame(width: 82, alignment: .leading)
                                    Text(metrics[index].detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    if usesLocalReadingRating && !canExplainReading {
                        NavigationLink("设置个人密钥") { ModelSettingsView() }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(theme.tint)
                    }
                    if !usesLocalReadingRating && !rating.numbers.isEmpty {
                        Text("题号 · " + rating.numbers.map(String.init).joined(separator: "、"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 2)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func dimensionBar(_ label: String, score: Double) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .leading)
            ProgressView(value: min(max(score, 0), 5), total: 5)
                .tint(theme.tint)
            Text(String(format: "%.1f", score))
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 28, alignment: .trailing)
        }
    }

    private func wordBankCard(_ bank: [ExamDetail.BankItem]) -> some View {
        CadenceCard(padding: 15, cornerRadius: 16, scrollSpring: false) {
            CadenceAccordion(isExpanded: $showWordBank) {
                Text("备选词（\(bank.count) 词）")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
            } content: {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(bank) { item in
                        Button {
                            store.openWord(WordSelection(
                                form: item.word,
                                lemma: item.word,
                                definition: store.libraryReady ? Library.shared.gloss(for: item.word) : nil,
                                sentence: "",
                                origin: examOrigin,
                                translation: nil,
                                reading: nil
                            ))
                        } label: {
                            HStack(spacing: 4) {
                                Text("\(item.letter).")
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(theme.tint)
                                Text(item.word)
                                    .font(.system(.subheadline, design: .serif))
                                    .foregroundStyle(.primary)
                                if !item.partsOfSpeech.isEmpty {
                                    Text(item.partsOfSpeech.map(StudyChinese.part).joined(separator: "、"))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 3)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(CadencePressStyle(scale: 0.96))
                    }
                }
            }
        }
    }

    private func passageCard(_ content: ExamDetail, proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("原文")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                CadenceCopyButton(text: content.paragraphs.joined(separator: "\n\n"), label: "复制全文")
                    .disabled(content.paragraphs.isEmpty)
                    .accessibilityIdentifier("exam.copyPassage")
            }
            .padding(.horizontal, 4)

            Group {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(content.paragraphs.indices, id: \.self) { index in
                        let number = index + 1
                        paragraphRow(content.paragraphs[index], number: number, proxy: proxy)
                            .id("exam-paragraph-\(number)")
                    }
                }
            }
        }
    }

    private func paragraphRow(_ text: String, number: Int, proxy: ScrollViewProxy) -> some View {
        let isHighlighted = highlights[number] != nil
        let isFocused = focusParagraphs.contains(number)
        return HStack(alignment: .top, spacing: 0) {
            Rectangle()
                .fill(isHighlighted ? Color.cadenceMarker : Color.clear)
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(String(format: "%02d", number))
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(isHighlighted ? theme.tint : Color.secondary)
                    if sizeClass == .regular, isFocused, let question = openQuestion, isHighlighted {
                        Spacer()
                        Button {
                            goToQuestion(question, proxy: proxy)
                        } label: {
                            Label("回到第 \(question) 题", systemImage: "arrow.turn.down.right")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(theme.tint)
                        }
                        .buttonStyle(CadencePressStyle(scale: 0.95))
                    }
                }
                .accessibilityLabel("第 \(number) 段")
                .accessibilityAddTraits(.isHeader)

                CadenceReadableText(
                    text: text,
                    fontTextStyle: .body,
                    lineSpacing: 7,
                    origin: examOrigin,
                    evidence: highlights[number] ?? []
                )
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 10)
        }
        .background(isFocused ? theme.tintSoft.opacity(0.45) : Color.clear)
        .accessibilityIdentifier("exam.paragraph.\(number)")
    }

    @ViewBuilder
    private func answersList(_ content: ExamDetail, proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !content.questions.isEmpty {
                Toggle("显示全部答案", isOn: $showAllAnswers)
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                    .accessibilityIdentifier("exam.showAnswers")
            }

            if loadingAnswers {
                CadenceShimmerCard(lines: 3)
            }
            if let answersError {
                CadenceCard {
                    InlineError(message: answersError)
                    HStack(spacing: 12) {
                        Button("重新读取答案") {
                            store.playHaptic(.press)
                            answersAttempt += 1
                        }
                        .font(.subheadline.weight(.medium))
                        if let url = secure(content.answerUrl) {
                            Link("打开答案出处", destination: url).font(.subheadline)
                        }
                    }
                }
            } else if content.answersStatus == "unavailable" {
                CadenceCard {
                    InlineError(message: "答案出处暂时无法读取。")
                    HStack(spacing: 12) {
                        Button("重新读取答案") {
                            store.playHaptic(.press)
                            answersAttempt += 1
                        }
                        .font(.subheadline.weight(.medium))
                        if let url = secure(content.answerUrl) {
                            Link("打开答案出处", destination: url).font(.subheadline)
                        }
                    }
                }
            }
            if content.questions.isEmpty, content.answersStatus == "ready" {
                CadenceCard { Text("暂无题目").font(.subheadline).foregroundStyle(.secondary) }
            }

            ForEach(content.questions) { question in
                let isExpanded = openQuestion == question.no
                CadenceCard(padding: 15, cornerRadius: 16, scrollSpring: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        Button {
                            let next = !isExpanded
                            store.playHaptic(next ? .expand : .collapse)
                            if reduceMotion {
                                showQuestion(question, expanded: next, proxy: proxy)
                            } else {
                                withAnimation(CadenceMotion.expand) {
                                    showQuestion(question, expanded: next, proxy: proxy)
                                }
                            }
                        } label: {
                            HStack(alignment: .center, spacing: 10) {
                                Text("\(question.no)")
                                    .font(.headline.monospacedDigit())
                                    .foregroundStyle(.primary)
                                    .frame(minWidth: 24, alignment: .leading)
                                if showAllAnswers || isExpanded {
                                    CadencePill(text: question.answer, tone: .marker)
                                }
                                if !question.type.isEmpty {
                                    Text(question.type).font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 4)
                                Text(isExpanded ? "收起" : "查看解析")
                                    .font(.subheadline.weight(.medium)).foregroundStyle(theme.tint)
                                CadenceMorphIcon(
                                    isExpanded ? .chevronUp : .chevronDown,
                                    size: 13,
                                    strokeWidth: 2.0,
                                    spring: .snappy
                                )
                                .foregroundStyle(.secondary)
                                .frame(width: 24, height: 24)
                                .background(theme.subtleCard.opacity(0.75), in: Circle())
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(CadencePressStyle(scale: 0.985))

                        if !question.stem.isEmpty {
                            CadenceReadableText(
                                text: question.stem, fontTextStyle: .body, lineSpacing: 4, origin: examOrigin,
                                translation: lessons[question.no]?.meaning ?? question.notes?.meaning
                            )
                            .padding(.bottom, 6)
                            .accessibilityIdentifier("exam.stem.\(question.no)")
                        }
                        if isExpanded {
                            questionExplanation(question, proxy: proxy)
                                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                        }
                    }
                }
                .clipped()
                .cadenceHalo(busy: enrichment == .question(question.no), cornerRadius: 16, spread: 11)
                .overlay {
                    if enrichment == .question(question.no) {
                        CadenceLuminousBorder(busy: true, cornerRadius: 16)
                    }
                }
                .overlay {
                    if matchedNumber == question.no {
                        RoundedRectangle(cornerRadius: 16).strokeBorder(theme.tint, lineWidth: 1.5)
                            .allowsHitTesting(false)
                    }
                }
                .id("exam-question-\(question.no)")
            }
        }
    }

    @ViewBuilder
    private func questionExplanation(_ question: ExamQuestion, proxy: ScrollViewProxy) -> some View {
        let lesson = lessons[question.no]
        let notes = question.notes
        let meanings = (question.optionMeanings ?? [:]).merging(lesson?.optionMeanings ?? [:]) { source, _ in source }
        let answerLetter = question.answer.prefix(1).uppercased()

        VStack(alignment: .leading, spacing: 12) {
            Divider().overlay(Color.cadenceLine)
            if let meaning = lesson?.meaning ?? notes?.meaning, !meaning.isEmpty {
                Text(meaning)
                    .font(.subheadline.weight(.medium))
                    .textSelection(.enabled)
            }
            if !question.options.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(question.options.indices, id: \.self) { index in
                        let option = question.options[index]
                        let letter = option.prefix(1).uppercased()
                        let isCorrect = letter == answerLetter
                        VStack(alignment: .leading, spacing: 2) {
                            CadenceReadableText(
                                text: option,
                                fontTextStyle: .subheadline,
                                lineSpacing: 4,
                                origin: examOrigin,
                                translation: meanings[letter]
                            )
                            .padding(.horizontal, isCorrect ? 8 : 0)
                            .padding(.vertical, isCorrect ? 3 : 0)
                            .background(
                                isCorrect ? Color.cadenceMarker.opacity(0.65) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                            if let meaning = meanings[letter] {
                                Text(meaning)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
            if let location = question.location {
                HStack(spacing: 10) {
                    switch location.status {
                    case "located":
                        ForEach(location.paragraphs) { evidence in
                            Button {
                                goToParagraph(evidence.paragraph, proxy: proxy)
                            } label: {
                                Label("定位第 \(evidence.paragraph) 段", systemImage: "arrow.up.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(theme.tint)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5.5)
                                    .background(theme.tintSoft, in: Capsule())
                            }
                            .buttonStyle(CadencePressStyle(scale: 0.94))
                        }
                    case "overview":
                        CadencePill(text: "全文主旨", tone: .neutral)
                    default:
                        CadencePill(text: "依据待核实", tone: .neutral)
                    }
                    Spacer()
                    if let source = location.source, let link = secure(source.url) {
                        Link(source.label, destination: link).font(.caption)
                    }
                }
            }
            let explainItems: [(id: String, title: String, value: String)] = [
                ("focus", "考点", notes?.focus ?? ""),
                ("quote", "原文依据", available(lesson?.quote) ?? notes?.quote ?? ""),
                ("translation", "译文", notes?.translation ?? ""),
                ("reason", "答案依据", available(lesson?.reason) ?? question.reason),
                ("trap", "干扰辨析", available(lesson?.trap) ?? question.trap),
            ].filter { !$0.value.isEmpty }
            if !explainItems.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(explainItems.enumerated()), id: \.element.id) { index, item in
                        let key = "\(question.no)-\(item.id)"
                        let open = expandedExplain.contains(key)
                        VStack(alignment: .leading, spacing: 0) {
                            Button {
                                let next = !open
                                store.playHaptic(next ? .expand : .collapse)
                                let toggle = {
                                    if next { expandedExplain.insert(key) }
                                    else { expandedExplain.remove(key) }
                                }
                                if reduceMotion { toggle() }
                                else { withAnimation(CadenceMotion.expand) { toggle() } }
                            } label: {
                                HStack(spacing: 8) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(open ? theme.tint : Color.primary)
                                    Spacer()
                                    CadenceMorphIcon(
                                        open ? .chevronUp : .chevronDown,
                                        size: 12,
                                        strokeWidth: 2.0,
                                        spring: .snappy
                                    )
                                    .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(CadencePressStyle(scale: 0.985))

                            if open {
                                Group {
                                    if item.id == "quote" || item.value.range(of: "[A-Za-z]{2}", options: .regularExpression) != nil {
                                        CadenceReadableText(
                                            text: item.value,
                                            fontTextStyle: .subheadline,
                                            lineSpacing: 4,
                                            origin: examOrigin,
                                            translation: item.id == "quote" && available(lesson?.quote) == nil ? notes?.translation : nil
                                        )
                                    } else {
                                        Text(item.value)
                                            .font(.subheadline)
                                            .foregroundStyle(.primary.opacity(0.92))
                                            .lineSpacing(4)
                                            .textSelection(.enabled)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.bottom, 12)
                                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                            }
                        }
                        if index < explainItems.count - 1 {
                            Divider().padding(.leading, 12).overlay(Color.cadenceLine)
                        }
                    }
                }
                .background(theme.subtleCard.opacity(0.75), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .clipped()
            } else if lesson == nil {
                Text("暂无解析")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if enrichment == .question(question.no) {
                WorkProgress(title: "解析中", cancel: { activeTask?.cancel() })
            } else {
                if let qError = questionErrors[question.no] {
                    InlineError(message: qError)
                }
                if store.aiAllowed && lesson == nil {
                    guideChip(.question(question.no), icon: "sparkles")
                }
            }
        }
        .padding(.top, 10)
    }

    private func available(_ value: String?) -> String? {
        value.flatMap { $0.isEmpty ? nil : $0 }
    }

    @ViewBuilder
    private func explain(_ title: String, _ value: String) -> some View {
        if !value.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(theme.tint)
                CadenceReadableText(text: value, fontTextStyle: .subheadline, useSerif: false, lineSpacing: 3, origin: examOrigin)
            }
        }
    }

    private func lookupVocabulary(_ item: StudyVocabulary.Item, in content: ExamDetail) {
        let source = content.paragraphs.indices.contains(item.paragraph - 1)
            ? content.paragraphs[item.paragraph - 1] : item.example
        if let token = Grammar.lookupTokens(in: source).first(where: { Grammar.key($0.text) == Grammar.key(item.term) }) {
            store.openWord(token: token, in: source, origin: examOrigin,
                           definition: Definition(word: item.term, meaning: item.meaning))
        } else {
            store.openWord(WordSelection(form: item.term, lemma: item.term, definition: item.meaning,
                                         sentence: item.example, origin: examOrigin, translation: nil, reading: nil))
        }
    }

    private func vocabularyList(_ vocabulary: StudyVocabulary, content: ExamDetail, proxy: ScrollViewProxy) -> some View {
        let all = vocabulary.words + vocabulary.phrases
        return LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(all.enumerated()), id: \.offset) { offset, item in
                let expanded = expandedVocab.contains(offset)
                HStack(spacing: 8) {
                    Button { lookupVocabulary(item, in: content) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.term).font(.system(.headline, design: .serif))
                            Text(StudyChinese.meaning(item.meaning)).font(.subheadline).foregroundStyle(.secondary)
                                .lineLimit(expanded ? nil : 2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .multilineTextAlignment(.leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("查词")
                    if !item.example.isEmpty || !item.reason.isEmpty || item.rewrite != nil || content.paragraphs.indices.contains(item.paragraph - 1) {
                        Button {
                            if expanded { expandedVocab.remove(offset) } else { expandedVocab.insert(offset) }
                        } label: {
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .font(.subheadline).frame(width: 44, height: 44)
                        }.accessibilityLabel(expanded ? "收起" : "展开例句与考点")
                    }
                }.padding(.vertical, 10)
                if expanded {
                    VStack(alignment: .leading, spacing: 10) {
                        if !item.example.isEmpty {
                            CadenceReadableText(text: item.example, fontTextStyle: .body, lineSpacing: 4,
                                                origin: examOrigin, highlightedTerms: [item.term])
                        }
                        explain("考点", item.reason)
                        if let rewrite = item.rewrite { explain("同义改写", rewrite) }
                        if content.paragraphs.indices.contains(item.paragraph - 1) {
                            Button("查看第 \(item.paragraph) 段") { goToParagraph(item.paragraph, proxy: proxy) }
                                .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                        }
                    }.padding(.bottom, 10)
                }
                Divider()
            }
        }
    }

    private func sourcesCard(_ content: ExamDetail) -> some View {
        CadenceCard(padding: 15, cornerRadius: 16) {
            HStack {
                Text("来源")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(hit.sourceName == "english-exam.lazynote.cn" ? "懒笔记" : hit.sourceName)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            HStack(spacing: 16) {
                if let url = secure(content.passageSourceUrl ?? content.articleUrl) {
                    Link("真题原文", destination: url).font(.subheadline)
                }
                if let url = secure(content.answerUrl),
                   content.answerUrl != (content.passageSourceUrl ?? content.articleUrl) {
                    Link("题目与参考答案", destination: url).font(.subheadline)
                } else if let url = secure(content.answerUrl),
                          secure(content.passageSourceUrl ?? content.articleUrl) == nil {
                    Link("题目与参考答案", destination: url).font(.subheadline)
                }
            }
            if let review = content.review {
                Divider().overlay(Color.cadenceLine)
                CadenceAccordion(isExpanded: $showReview) {
                    Text(review.label)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                } content: {
                    CadenceReadableText(text: review.text, fontTextStyle: .subheadline, useSerif: false, origin: examOrigin)
                    if let url = secure(review.url) { Link("查看原始讲解", destination: url).font(.caption) }
                }
            }
        }
    }

    private func secure(_ string: String) -> URL? {
        guard let url = URL(string: string), url.scheme == "https", url.host != nil else { return nil }
        return url
    }

    private func showQuestion(_ question: ExamQuestion, expanded: Bool, proxy: ScrollViewProxy) {
        guard expanded else {
            if openQuestion == question.no {
                openQuestion = nil
                highlights = [:]
                focusParagraphs = []
            }
            expandedExplain = expandedExplain.filter { !$0.hasPrefix("\(question.no)-") }
            return
        }
        openQuestion = question.no
        highlights = [:]
        focusParagraphs = []
        if let location = question.location, location.status == "located" {
            highlights = location.paragraphs.reduce(into: [:]) { $0[$1.paragraph, default: []] += $1.spans }
            focusParagraphs = Set(location.paragraphs.map(\.paragraph))
            if sizeClass == .regular, let first = location.paragraphs.first {
                goToParagraph(first.paragraph, proxy: proxy)
            }
        }
    }

    private func goToParagraph(_ number: Int, proxy: ScrollViewProxy) {
        guard number >= 1, content?.paragraphs.indices.contains(number - 1) == true else { return }
        focusParagraphs.insert(number)
        store.playHaptic(.locate)
        let anchor = "exam-paragraph-\(number)"
        if sizeClass != .regular { section = .passage }
        scrollTo(anchor, proxy: proxy)
    }

    private func goToQuestion(_ number: Int, proxy: ScrollViewProxy) {
        store.playHaptic(.locate)
        let anchor = "exam-question-\(number)"
        section = .questions
        scrollTo(anchor, proxy: proxy)
    }

    private func scrollTo(_ anchor: String, proxy: ScrollViewProxy) {
        if reduceMotion { proxy.scrollTo(anchor, anchor: .top) }
        else { withAnimation(CadenceMotion.morph) { proxy.scrollTo(anchor, anchor: .top) } }
    }

    private func restoreCache() {
        guard !restored else { return }
        restored = true
        guard let cached = store.examCache[hit.id] else { return }
        passage = cached.passage
        exam = cached.exam
        summary = cached.summary
        translation = cached.translation
        rating = cached.rating
        lessons = cached.lessons
    }

    private func syncCache() {
        store.cacheExamSession(
            CachedExamSession(
                passage: passage, exam: exam, summary: summary,
                translation: translation, rating: rating, lessons: lessons
            ),
            for: hit.id
        )
    }

    private func loadExam() async {
        restoreCache()
        if let content, content.answersStatus == "ready" {
            if usesLocalReadingRating && rating == nil {
                await presentExam(content, saveMaterial: false)
            }
            return
        }
        if usesLocalReadingRating {
            let cache = store.readingCache
            let id = hit.id
            let saved = await Task.detached(priority: .userInitiated) { cache.load(for: id) }.value
            guard !Task.isCancelled else { return }
            if let saved {
                await presentExam(saved, saveMaterial: false)
                return
            }
        }
        if passage != nil {
            await retryAnswersOnly()
            return
        }
        passageError = nil
        answersError = nil
        loadingAnswers = true
        defer { loadingAnswers = false }
        do {
            let loaded = try await store.client.loadExamDirectly(hit: hit) { partial in
                await MainActor.run {
                    CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) {
                        passage = partial
                    }
                    syncCache()
                }
            }
            await presentExam(loaded, saveMaterial: true)
            guard !Task.isCancelled else { return }
            if loaded.answersStatus == "ready" {
                store.playHaptic(.arrive(min(6, loaded.questions.count + 1)))
            } else {
                store.playHaptic(.warning)
            }
        } catch is CancellationError {} catch {
            if passage == nil {
                passageError = error.localizedDescription
                store.playHaptic(.error)
            } else {
                answersError = error.localizedDescription
                store.playHaptic(.warning)
            }
        }
    }

    private func presentExam(_ loaded: ExamDetail, saveMaterial: Bool) async {
        let revision = store.workspaceRevision
        let localRating: ExamRating?
        if usesLocalReadingRating {
            localRating = await Task.detached(priority: .userInitiated) {
                CarefulReadingScorer.rate(loaded)
            }.value
        } else {
            localRating = nil
        }
        guard !Task.isCancelled, revision == store.workspaceRevision else { return }
        if saveMaterial, let localRating, localRating.dimensions != nil {
            try? store.readingCache.save(loaded, for: hit.id)
        }
        CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) {
            if passage == nil { passage = loaded }
            exam = loaded
            if let localRating {
                rating = localRating
                readingExplanation = nil
            }
        }
        syncCache()
    }

    private func retryAnswersOnly() async {
        guard !loadingAnswers, let base = passage ?? exam,
              content?.answersStatus != "ready" || (usesLocalReadingRating && rating?.level == "证据不足") else { return }
        loadingAnswers = true
        answersError = nil
        defer { loadingAnswers = false }
        do {
            let loaded = try await store.client.loadExamAnswersDirectly(for: base)
            await presentExam(loaded, saveMaterial: true)
            guard !Task.isCancelled else { return }
            store.playHaptic(.arrive(min(6, loaded.questions.count + 1)))
        } catch is CancellationError {} catch {
            answersError = error.localizedDescription
            store.playHaptic(.warning)
        }
    }

    private func enrich(_ item: Enrichment) {
        guard activeTask == nil, let source = content else { return }
        if item == .rating && usesLocalReadingRating { return }
        if item == .explanation && (!usesLocalReadingRating || !canExplainReading) { return }
        let modelRev = store.modelRevision
        store.playHaptic(.submit)
        store.beginThinkingHaptics()
        enrichment = item
        if case let .question(number) = item {
            questionErrors[number] = nil
        } else {
            enrichmentError = nil
        }
        activeTask = Task {
            defer {
                store.endThinkingHaptics()
                enrichment = nil
                activeTask = nil
            }
            do {
                let model = try store.aiSettings()
                switch item {
                case .summary:
                    let result = try await store.client.examSummary(source, id: hit.id, using: model)
                    guard !Task.isCancelled, store.modelRevision == modelRev, store.aiAllowed else { return }
                    CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) { summary = result.summary }
                case .translation:
                    let result = try await store.client.examTranslations(source, id: hit.id, using: model)
                    guard !Task.isCancelled, store.modelRevision == modelRev, store.aiAllowed else { return }
                    CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) { translation = result.parts }
                case .rating:
                    let result = try await store.client.examRating(source, id: hit.id, using: model)
                    guard !Task.isCancelled, store.modelRevision == modelRev, store.aiAllowed else { return }
                    CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) { rating = result.rating }
                case .explanation:
                    guard let model, let rating, !rating.numbers.isEmpty else { return }
                    let text = try await store.client.explainReadingDifficulty(source, numbers: rating.numbers, using: model)
                    guard !Task.isCancelled, store.modelRevision == modelRev, canExplainReading else { return }
                    CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) { readingExplanation = text }
                case let .question(number):
                    let lesson = try await store.client.examLesson(source, id: hit.id, number: number, using: model)
                    guard !Task.isCancelled, store.modelRevision == modelRev, store.aiAllowed else { return }
                    CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) { lessons[number] = lesson }
                }
                syncCache()
                store.playHaptic(.arrive(3))
            } catch is CancellationError {} catch {
                guard !Task.isCancelled, store.modelRevision == modelRev else { return }
                let displayError: String = {
                    if item == .explanation { return "难点解释未完成。\(error.localizedDescription)" }
                    if store.usesServerModel, hit.category != .cet6,
                       case .rejected = error as? ClientError {
                        return "默认服务未收录这道题。可在「设置 → 在线模型」填写个人密钥。"
                    }
                    return error.localizedDescription
                }()
                if case let .question(number) = item {
                    questionErrors[number] = displayError
                } else {
                    enrichmentError = displayError
                }
                store.playHaptic(.error)
            }
        }
    }
}
