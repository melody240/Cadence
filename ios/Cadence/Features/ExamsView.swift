import SwiftUI

struct ExamSearchView: View {
    @Environment(Store.self) private var store
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let openSettings: () -> Void
    var resetToken: Int = 0

    @FocusState private var editing: Bool
    @Namespace private var kindNamespace
    @Namespace private var categoryNamespace
    @State private var hits: [ExamHit]?
    @State private var lastSearchedSignature = ""
    @State private var message: String?
    @State private var hitVersion = 0
    @State private var stagePaletteIndex = 0
    @State private var job: Task<Void, Never>?
    @State private var localSearchTask: Task<Void, Never>?
    @State private var searchRequestID = 0

    private var selectedCategory: ExamCategory? {
        ExamCategory(rawValue: store.state.examCategory)
    }

    private var selectedYearInt: Int? {
        Int(store.state.examYear)
    }

    private var hasActiveFilter: Bool {
        !store.state.examCategory.isEmpty || !store.state.examYear.isEmpty || !store.state.examKind.isEmpty
    }

    private var availableYears: [Int] {
        guard store.libraryReady else { return [] }
        return Library.shared.availableYears(for: selectedCategory)
    }

    private var availableKinds: [(String, String)] {
        let kinds = store.libraryReady
            ? Library.shared.availableKinds(for: selectedCategory)
            : ["仔细阅读", "长篇阅读", "选词填空", "听力", "阅读理解", "完形填空", "新题型", "英译汉"]
        return [("", "全部题型")] + kinds.map { ($0, $0) }
    }

    private var searchSignature: String {
        "\(Grammar.clean(store.query))|\(store.state.examCategory)|\(store.state.examYear)|\(store.state.examKind)"
    }

    var body: some View {
        @Bindable var store = store
        let hasQuery = !Grammar.clean(store.query).isEmpty
        let inKinetic = job == nil && hits == nil && !hasActiveFilter
        ScrollViewReader { scrollProxy in
            GeometryReader { geo in
                ScrollView {
                    VStack(spacing: 0) {
                        Color.clear
                            .frame(height: 0)
                            .id("exams.scroll.top")
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            if store.aiAllowed {
                                GeminiSparkleIcon(size: 15, animating: editing || job != nil)
                            } else {
                                CadenceMorphIcon(
                                    editing ? .searchActive : .search,
                                    size: 15.5,
                                    strokeWidth: 1.9,
                                    spring: .snappy
                                )
                                .foregroundStyle(editing ? theme.tint : Color.secondary)
                            }

                            TextField("搜索真题", text: $store.query)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .submitLabel(.search)
                                .onSubmit(search)
                                .focused($editing)
                                .accessibilityIdentifier("exam.query")

                            HStack(spacing: 4) {
                                Menu {
                                    Button {
                                        store.playHaptic(.selection)
                                        store.state.examYear = ""
                                    } label: {
                                        if store.state.examYear.isEmpty {
                                            Label("全部年份", systemImage: "checkmark")
                                        } else {
                                            Text("全部年份")
                                        }
                                    }
                                    ForEach(availableYears, id: \.self) { year in
                                        let val = String(year)
                                        Button {
                                            store.playHaptic(.selection)
                                            store.state.examYear = val
                                        } label: {
                                            if store.state.examYear == val {
                                                Label("\(year) 年", systemImage: "checkmark")
                                            } else {
                                                Text("\(year) 年")
                                            }
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 2) {
                                        Image(systemName: "calendar")
                                            .font(.system(size: 12, weight: .medium))
                                        if !store.state.examYear.isEmpty {
                                            Text(store.state.examYear)
                                                .font(.caption2.monospacedDigit().weight(.semibold))
                                        }
                                    }
                                    .foregroundStyle(store.state.examYear.isEmpty ? Color.secondary : theme.tint)
                                    .padding(.horizontal, store.state.examYear.isEmpty ? 6 : 8)
                                    .frame(minWidth: 30, minHeight: 30)
                                    .background(store.state.examYear.isEmpty ? Color.clear : theme.tintSoft, in: Capsule())
                                }
                                .accessibilityLabel(store.state.examYear.isEmpty ? "筛选年份" : "已选 \(store.state.examYear) 年")

                                Menu {
                                    ForEach(availableKinds, id: \.0) { value, title in
                                        Button {
                                            store.playHaptic(.selection)
                                            store.state.examKind = value
                                        } label: {
                                            if store.state.examKind == value {
                                                Label(title, systemImage: "checkmark")
                                            } else {
                                                Text(title)
                                            }
                                        }
                                    }
                                } label: {
                                    CadenceMorphIcon(
                                        store.state.examKind.isEmpty ? .filter : .filterActive,
                                        size: 16,
                                        strokeWidth: 1.85,
                                        spring: .snappy
                                    )
                                    .foregroundStyle(store.state.examKind.isEmpty ? Color.secondary : theme.tint)
                                    .frame(width: 30, height: 30)
                                    .contentShape(Circle())
                                }
                                .accessibilityLabel(store.state.examKind.isEmpty ? "筛选题型" : "已选题型 \(store.state.examKind)")

                                if !store.aiAllowed {
                                    Button {
                                        store.playHaptic(.press)
                                        openSettings()
                                    } label: {
                                        GeminiSparkleIcon(size: 14)
                                            .frame(width: 28, height: 28)
                                            .contentShape(Circle())
                                    }
                                    .buttonStyle(CadencePressStyle(scale: 0.90))
                                    .accessibilityLabel("开启 AI 联想检索")
                                }

                                if !store.query.isEmpty {
                                    Button {
                                        store.playHaptic(.delete)
                                        store.query = ""
                                    } label: {
                                        CadenceMorphIcon(.xmarkCircle, size: 16, strokeWidth: 1.75, spring: .snappy)
                                            .foregroundStyle(.tertiary)
                                            .frame(width: 28, height: 28)
                                            .contentShape(Circle())
                                    }
                                    .buttonStyle(CadencePressStyle(scale: 0.90))
                                    .transition(reduceMotion ? .opacity : .scale(scale: 0.85).combined(with: .opacity))
                                    .accessibilityLabel("清空搜索")
                                }
                            }
                            .animation(reduceMotion ? nil : CadenceMotion.snappy, value: store.query.isEmpty)
                        }
                        .padding(.leading, 14)
                        .padding(.trailing, 8)
                        .frame(minHeight: 46)
                        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .onTapGesture {
                            if job == nil { editing = true }
                        }
                        .background(
                            CadenceStudioPalette.stageWell,
                            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(
                                    editing ? CadenceStudioPalette.violetAdaptive.opacity(0.75) : CadenceStudioPalette.hairline,
                                    lineWidth: editing ? 1.25 : 0.85
                                )
                        }
                        .anchorPreference(key: CadenceComposerAnchorKey.self, value: .bounds) { anchor in
                            store.isEnglishModuleActive(.exams) ? anchor : nil
                        }

                        categoryFilterRow

                        if store.libraryReady {
                            examCoverageBar
                                .accessibilityIdentifier("exam.coverage")
                        }

                        let queryDirty = searchSignature != lastSearchedSignature
                        if job != nil || (hasQuery && (hits == nil || queryDirty)) {
                            CadenceActionMorphBar(
                                title: "查找真题",
                                icon: store.aiAllowed ? "sparkles" : "magnifyingglass",
                                luminous: true,
                                busy: job != nil,
                                disabled: !hasQuery,
                                busyStages: ["检索中…", "匹配题库…"],
                                action: search,
                                cancel: { job?.cancel() }
                            )
                            .keyboardShortcut(.return, modifiers: .command)
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                        }

                        if let message { InlineError(message: message) }
                    }
                    .cadenceLaunchChrome()
                    .animation(reduceMotion ? nil : CadenceMotion.morph, value: hasQuery || job != nil)

                    if inKinetic {
                        Spacer(minLength: 14)
                        CadenceKineticStage(
                            items: store.examKineticItems,
                            active: store.isEnglishModuleActive(.exams) && !editing && store.activeWord == nil,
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
                        if hits != nil || hasActiveFilter {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(availableKinds, id: \.0) { value, title in
                                        let selected = store.state.examKind == value
                                        Button {
                                            guard store.state.examKind != value else { return }
                                            store.playHaptic(.selection)
                                            if reduceMotion { store.state.examKind = value }
                                            else { withAnimation(CadenceMotion.snappy) { store.state.examKind = value } }
                                        } label: {
                                            Text(title)
                                                .font(.caption.weight(selected ? .semibold : .medium))
                                                .foregroundStyle(selected ? Color.white : Color.primary)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 6.5)
                                                .background {
                                                    if selected {
                                                        Capsule()
                                                            .fill(theme.solidButton)
                                                            .matchedGeometryEffect(id: "exam-kind-pill", in: kindNamespace)
                                                    } else {
                                                        Capsule().fill(theme.subtleCard)
                                                    }
                                                }
                                        }
                                        .buttonStyle(CadencePressStyle(scale: 0.95))
                                        .accessibilityAddTraits(selected ? .isSelected : [])
                                    }
                                }
                            }
                        }

                        ZStack(alignment: .topLeading) {
                            if job != nil && (hits == nil || hits?.isEmpty == true) {
                                VStack(alignment: .leading, spacing: 10) {
                                    CadenceShimmerCard(lines: 2)
                                    CadenceShimmerCard(lines: 2)
                                    CadenceShimmerCard(lines: 2)
                                }
                                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.985, anchor: .top)))
                            } else if let hits {
                                VStack(alignment: .leading, spacing: 10) {
                                    if hits.isEmpty {
                                        CadenceCard {
                                            Text("无匹配真题")
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                        }
                                        .cadenceFocusReveal(trigger: hitVersion)
                                    } else {
                                        ForEach(Array(hits.enumerated()), id: \.element.id) { index, hit in
                                            examRow(hit)
                                                .cadenceAfterglow(
                                                    trigger: hitVersion,
                                                    resting: 0,
                                                    cornerRadius: 16,
                                                    spread: 12
                                                )
                                                .cadenceStagger(index: index, trigger: hitVersion)
                                        }
                                    }
                                }
                            }
                        }
                        .animation(reduceMotion ? nil : CadenceMotion.focusReveal, value: job != nil && (hits == nil || hits?.isEmpty == true))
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
            .onChange(of: resetToken) { _, _ in
                editing = false
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    scrollProxy.scrollTo("exams.scroll.top", anchor: .top)
                }
            }
        }
        .background {
            CadenceKineticBackdrop(
                paletteIndex: stagePaletteIndex,
                inKineticMode: inKinetic,
                active: editing,
                busy: job != nil,
                visible: store.isEnglishModuleActive(.exams)
            )
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            if store.libraryReady && hasActiveFilter && hits == nil && Grammar.clean(store.query).isEmpty {
                browseFiltered()
            }
        }
        .onChange(of: store.libraryReady) { _, ready in
            if ready && hasActiveFilter && hits == nil && Grammar.clean(store.query).isEmpty {
                browseFiltered()
            }
        }
        .onChange(of: editing) { _, focused in
            store.playHaptic(focused ? .press : .soft)
        }
        .onChange(of: store.query) { _, newValue in
            let cleaned = Grammar.clean(newValue)
            if cleaned.isEmpty {
                if hasActiveFilter {
                    browseFiltered()
                } else {
                    resetSearch()
                }
            } else if !store.aiAllowed && hits != nil && searchSignature != lastSearchedSignature {
                let kind = store.state.examKind
                let category = store.state.examCategory
                let year = selectedYearInt
                let sig = searchSignature
                localSearchTask?.cancel()
                localSearchTask = Task {
                    try? await Task.sleep(for: .milliseconds(200))
                    guard !Task.isCancelled else { return }
                    let local = await Task.detached(priority: .userInitiated) {
                        Library.shared.search(query: cleaned, kind: kind, category: category, year: year)
                    }.value
                    guard !Task.isCancelled else { return }
                    let changed = local.map(\.id) != hits?.map(\.id)
                    lastSearchedSignature = sig
                    CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) { hits = local }
                    if changed { hitVersion &+= 1 }
                }
            }
        }
        .onChange(of: store.state.examCategory) { _, _ in
            // Reset incompatible year or kind when switching exam bank.
            if !store.state.examYear.isEmpty,
               let y = Int(store.state.examYear),
               !availableYears.contains(y) {
                store.state.examYear = ""
            }
            if !store.state.examKind.isEmpty,
               !availableKinds.contains(where: { $0.0 == store.state.examKind }) {
                store.state.examKind = ""
            }
            refreshForFilterChange()
        }
        .onChange(of: store.state.examYear) { _, _ in
            refreshForFilterChange()
        }
        .onChange(of: store.state.examKind) { _, _ in
            refreshForFilterChange()
        }
    }

    private var categoryFilterRow: some View {
        let options: [(String, String)] = [("", "全部题库")] + ExamCategory.allCases.map { ($0.rawValue, $0.title) }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(options, id: \.0) { value, title in
                    let selected = store.state.examCategory == value
                    Button {
                        guard store.state.examCategory != value else { return }
                        store.playHaptic(.selection)
                        CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                            store.state.examCategory = value
                        }
                    } label: {
                        Text(title)
                            .font(.caption.weight(selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Color.white : Color.primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6.5)
                            .background {
                                if selected {
                                    Capsule()
                                        .fill(theme.solidButton)
                                        .matchedGeometryEffect(id: "exam-cat-pill", in: categoryNamespace)
                                } else {
                                    Capsule().fill(theme.subtleCard)
                                }
                            }
                    }
                    .buttonStyle(CadencePressStyle(scale: 0.95))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("exam.category.\(value.isEmpty ? "all" : value)")
                }
            }
        }
    }

    private var examCoverageBar: some View {
        HStack(spacing: 6) {
            ForEach(ExamCategory.allCases) { cat in
                if let cov = Library.shared.coverageByCategory[cat], cov.count > 0 {
                    HStack(spacing: 4) {
                        Text(cat.shortTitle)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(CadenceStudioPalette.ink)
                        Text(cov.yearRangeLabel)
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(CadenceStudioPalette.stageWell, in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func refreshForFilterChange() {
        if !Grammar.clean(store.query).isEmpty {
            search()
        } else if hasActiveFilter {
            browseFiltered()
        } else {
            resetSearch()
        }
    }

    private func browseFiltered() {
        searchRequestID &+= 1
        let requestID = searchRequestID
        job?.cancel()
        job = nil
        localSearchTask?.cancel()
        store.endThinkingHaptics()
        message = nil
        let category = store.state.examCategory
        let year = selectedYearInt
        let kind = store.state.examKind
        let sig = searchSignature
        localSearchTask = Task {
            let items = await Task.detached(priority: .userInitiated) {
                Library.shared.browse(category: category, year: year, kind: kind, limit: 30)
            }.value
            guard !Task.isCancelled, searchRequestID == requestID else { return }
            let changed = items.map(\.id) != hits?.map(\.id)
            lastSearchedSignature = sig
            CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) { hits = items }
            if changed { hitVersion &+= 1 }
        }
    }

    private func examRow(_ hit: ExamHit) -> some View {
        NavigationLink(value: hit) {
            CadenceCard(padding: 15, cornerRadius: 16) {
                HStack(spacing: 6) {
                    CadencePill(text: hit.category.title, tone: hit.category == .cet6 ? .neutral : .gemini)
                    CadencePill(text: hit.kind, tone: .accent)
                    Text(hit.reference)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                Text(hit.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                if !hit.hints.isEmpty {
                    Text(hit.hints)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .buttonStyle(CadencePressStyle(scale: 0.98))
        .simultaneousGesture(TapGesture().onEnded { store.playHaptic(.press) })
    }

    private func resetSearch() {
        searchRequestID &+= 1
        job?.cancel()
        job = nil
        localSearchTask?.cancel()
        store.endThinkingHaptics()
        if hits != nil {
            CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) {
                hits = nil
            }
        }
        lastSearchedSignature = ""
        message = nil
    }

    private func search() {
        let query = Grammar.clean(store.query)
        let category = store.state.examCategory
        let year = selectedYearInt
        let kind = store.state.examKind
        let sig = searchSignature
        guard !query.isEmpty else {
            if hasActiveFilter { browseFiltered() }
            return
        }
        guard query.utf16.count <= 500 else {
            message = "限 500 字"
            store.playHaptic(.warning)
            return
        }
        editing = false
        searchRequestID &+= 1
        let requestID = searchRequestID
        let modelRev = store.modelRevision
        if job != nil {
            job?.cancel()
            job = nil
            store.endThinkingHaptics()
        }
        localSearchTask?.cancel()
        lastSearchedSignature = sig
        store.playHaptic(.submit)
        message = nil

        guard store.aiAllowed else {
            localSearchTask = Task {
                let local = await Task.detached(priority: .userInitiated) {
                    Library.shared.search(query: query, kind: kind, category: category, year: year)
                }.value
                guard !Task.isCancelled, searchRequestID == requestID else { return }
                let changed = local.map(\.id) != hits?.map(\.id)
                CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) { hits = local }
                if changed { hitVersion &+= 1 }
                store.playHaptic(local.isEmpty ? .soft : .arrive(local.count))
            }
            return
        }

        store.beginThinkingHaptics()
        let task = Task {
            defer {
                if searchRequestID == requestID {
                    store.endThinkingHaptics()
                    CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) {
                        job = nil
                    }
                }
            }
            let local = await Task.detached(priority: .userInitiated) {
                Library.shared.search(query: query, kind: kind, category: category, year: year)
            }.value
            guard !Task.isCancelled, searchRequestID == requestID else { return }
            let localIDs = local.map(\.id)
            let localChanged = localIDs != hits?.map(\.id)
            CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) { hits = local }
            if localChanged { hitVersion &+= 1 }
            do {
                let result: Client.Search = try await store.client.searchExams(
                    query,
                    kind: kind,
                    category: category,
                    year: year,
                    using: try store.aiSettings()
                )
                guard !Task.isCancelled,
                      searchRequestID == requestID,
                      store.state.examCategory == category,
                      store.state.examKind == kind,
                      store.modelRevision == modelRev else { return }
                let aiChanged = result.hits.map(\.id) != localIDs
                CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) {
                    hits = result.hits
                }
                if aiChanged { hitVersion &+= 1 }
                if store.isEnglishModuleActive(.exams) {
                    store.playHaptic(result.hits.isEmpty ? .soft : .arrive(result.hits.count))
                }
            } catch is CancellationError {} catch {
                guard searchRequestID == requestID else { return }
                message = "本地结果"
                store.playHaptic(.warning)
            }
        }
        CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) {
            job = task
        }
    }
}

struct ExamDetailView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    let hit: ExamHit

    private enum StudySection: String, CaseIterable, Hashable {
        case passage = "原文"
        case questions = "题目"
        case vocab = "词汇"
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
    @State private var programmaticSectionJump = false

    private enum Enrichment: Equatable {
        case summary, translation, rating, question(Int)

        var label: String {
            switch self {
            case .summary: "文章大意"
            case .translation: "两首一尾"
            case .rating: "难度评级"
            case .question: "生成逐题详解"
            }
        }

        var progressLabel: String {
            switch self {
            case .summary: "概括中"
            case .translation: "翻译中"
            case .rating: "评估中"
            case .question: "解析中"
            }
        }

        var isGuideTask: Bool {
            switch self {
            case .summary, .translation, .rating: true
            case .question: false
            }
        }
    }

    private var content: ExamDetail? { exam ?? passage }
    private var isBusy: Bool { enrichment != nil || loadingAnswers || (content == nil && passageError == nil) }
    private var activeQuestionModel: ExamQuestion? {
        guard let openQuestion else { return nil }
        return content?.questions.first { $0.no == openQuestion }
    }

    var body: some View {
        ScrollViewReader { proxy in
            Group {
                if sizeClass == .regular, let content {
                    HStack(alignment: .top, spacing: 20) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 14) {
                                headerCard(content: content)
                                passageCard(content, proxy: proxy)
                            }
                            .padding(18)
                        }
                        ScrollView {
                            VStack(alignment: .leading, spacing: 14) {
                                studyGuideCard(content: content)
                                if let bank = content.wordBank, !bank.isEmpty { wordBankCard(bank) }
                                answersList(content, proxy: proxy)
                                if let vocabulary = content.vocabulary { vocabularyList(vocabulary, content: content, proxy: proxy) }
                                sourcesCard(content)
                            }
                            .padding(18)
                        }
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            headerCard(content: content)
                                .id("exam-page-top")
                            ZStack(alignment: .topLeading) {
                                if let content {
                                    VStack(alignment: .leading, spacing: 14) {
                                        HStack {
                                            CadenceSlidingTabs(
                                                options: StudySection.allCases.map { ($0, $0.rawValue) },
                                                selection: $section
                                            )
                                            Spacer()
                                        }

                                        switch section {
                                        case .passage:
                                            studyGuideCard(content: content)
                                            if let bank = content.wordBank, !bank.isEmpty { wordBankCard(bank) }
                                            passageCard(content, proxy: proxy)
                                            sourcesCard(content)
                                        case .questions:
                                            answersList(content, proxy: proxy)
                                        case .vocab:
                                            if let vocabulary = content.vocabulary {
                                                vocabularyList(vocabulary, content: content, proxy: proxy)
                                            } else {
                                                CadenceCard {
                                                    Text("整理中…")
                                                        .font(.subheadline)
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                        }
                                    }
                                    .cadenceFocusReveal(trigger: content.title)
                                } else if let passageError {
                                    CadenceCard {
                                        InlineError(message: passageError)
                                        HStack(spacing: 12) {
                                            Button("重新读取原文") {
                                                store.playHaptic(.press)
                                                attempt += 1
                                            }
                                            .font(.subheadline.weight(.medium))
                                            if let url = hit.source { Link("打开原文出处", destination: url).font(.subheadline) }
                                        }
                                    }
                                } else {
                                    VStack(alignment: .leading, spacing: 14) {
                                        CadenceShimmerCard(lines: 5)
                                        CadenceShimmerCard(lines: 3)
                                    }
                                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.985, anchor: .top)))
                                }
                            }
                            .animation(reduceMotion ? nil : CadenceMotion.focusReveal, value: content != nil)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 24)
                    }
                    .onChange(of: section) { _, _ in
                        if programmaticSectionJump {
                            programmaticSectionJump = false
                        } else {
                            scrollTo("exam-page-top", proxy: proxy)
                        }
                    }
                    .safeAreaInset(edge: .bottom) {
                        if let question = activeQuestionModel {
                            floatingLocateBar(question: question, proxy: proxy)
                                .padding(.horizontal, 16)
                                .padding(.bottom, 6)
                                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                }
            }
            .background {
                CadenceAmbientBackground(active: enrichment != nil, busy: isBusy, visible: true)
            }
            .animation(reduceMotion ? nil : CadenceMotion.snappy, value: section)
            .animation(reduceMotion ? nil : CadenceMotion.morph, value: openQuestion)
        }
        .navigationTitle("真题精读")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { restoreCache() }
        .onChange(of: store.sentenceStudyTrigger) { _, _ in dismiss() }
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

    private func floatingLocateBar(question: ExamQuestion, proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 8) {
            Text("第 \(question.no) 题")
                .font(.caption.weight(.bold))
                .foregroundStyle(.primary)
            CadencePill(text: question.answer, tone: .marker)
            Spacer(minLength: 4)
            if let firstPara = question.location?.paragraphs.first?.paragraph {
                Button {
                    goToParagraph(firstPara, proxy: proxy)
                } label: {
                    Label("第 \(firstPara) 段", systemImage: "arrow.up.left")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.tint)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(theme.tintSoft, in: Capsule())
                }
                .buttonStyle(CadencePressStyle(scale: 0.94))
            }
            Button {
                goToQuestion(question.no, proxy: proxy)
            } label: {
                Text("回题目")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(theme.subtleCard, in: Capsule())
            }
            .buttonStyle(CadencePressStyle(scale: 0.94))

            Button {
                store.playHaptic(.collapse)
                CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) {
                    openQuestion = nil
                    highlights = [:]
                    focusParagraphs = []
                }
            } label: {
                CadenceMorphIcon(.xmark, size: 11.5, strokeWidth: 2.1, spring: .snappy)
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(theme.subtleCard, in: Circle())
            }
            .buttonStyle(CadencePressStyle(scale: 0.90))
            .accessibilityLabel("关闭题干定位栏")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.card, in: Capsule())
        .overlay {
            Capsule().strokeBorder(Color.cadenceLine, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }

    private var examOrigin: String { "Cadence · \(hit.category.title)真题" }

    private func headerCard(content: ExamDetail?) -> some View {
        CadenceCard(padding: 16, cornerRadius: 18, scrollSpring: false) {
            HStack(spacing: 6) {
                CadencePill(text: hit.category.title, tone: hit.category == .cet6 ? .neutral : .gemini)
                CadencePill(text: hit.kind, tone: .accent)
                Text(hit.reference)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if let content, !content.cefr.isEmpty {
                    CadencePill(text: "CEFR \(content.cefr)", tone: .neutral)
                }
            }
            Text(hit.title)
                .font(.title3.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .cadenceAfterglow(trigger: content != nil, resting: 0, cornerRadius: 18, spread: 13)
    }

    @ViewBuilder
    private func studyGuideCard(content: ExamDetail) -> some View {
        let hasChips = !store.aiAllowed
            || summary == nil
            || translation == nil
            || (rating == nil && content.answersStatus == "ready" && !content.questions.isEmpty)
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
                            if rating == nil && content.answersStatus == "ready" && !content.questions.isEmpty {
                                guideChip(.rating, icon: "sparkles")
                            }
                        } else {
                            NavigationLink {
                                ModelSettingsView()
                            } label: {
                                HStack(spacing: 6) {
                                    GeminiSparkleIcon(size: 13)
                                    Text("开启 AI")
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
                    Text(summary)
                        .font(.subheadline)
                        .lineSpacing(4)
                        .textSelection(.enabled)
                }
            }

            if let translation {
                if hasChips || rating != nil || summary != nil || enrichment?.isGuideTask == true {
                    Divider().overlay(Color.cadenceLine)
                }
                CadenceAccordion(isExpanded: $showTranslation) {
                    Text("首尾译文")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                } content: {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(translation.indices, id: \.self) { index in
                            let item = translation[index]
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.label).font(.caption.weight(.semibold)).foregroundStyle(theme.tint)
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
        let levels = ["容易", "较易", "中等", "偏难", "很难"]
        let starCount = (levels.firstIndex(of: rating.level) ?? -1) + 1
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 5) {
                    GeminiSparkleIcon(size: 13)
                    Text("难度评级").font(.subheadline.weight(.semibold))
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

            HStack(spacing: 12) {
                Button {
                    let next = !showBasis
                    store.playHaptic(next ? .expand : .collapse)
                    CadenceMotion.run(CadenceMotion.expand, reduced: reduceMotion) { showBasis = next }
                } label: {
                    HStack(spacing: 4) {
                        Text(showBasis ? "收起" : "依据")
                        CadenceMorphIcon(
                            showBasis ? .chevronUp : .chevronDown,
                            size: 12.5,
                            strokeWidth: 2.0,
                            spring: .snappy
                        )
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(theme.tint)
                }
                .buttonStyle(CadencePressStyle(scale: 0.95))

                if rating.level == "证据不足", store.aiAllowed {
                    Button {
                        enrich(.rating)
                    } label: {
                        Text("重新评估")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(CadencePressStyle(scale: 0.95))
                    .disabled(enrichment != nil)
                }
            }

            if showBasis {
                VStack(alignment: .leading, spacing: 10) {
                    if !rating.reason.isEmpty {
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
                    if !rating.numbers.isEmpty {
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
                Text("选词词库（\(bank.count) 词）")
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
                                    Text(item.partsOfSpeech.joined(separator: "/"))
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
                Text("真题原文")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                CadenceCopyButton(text: content.paragraphs.joined(separator: "\n\n"), label: "复制全文")
                    .disabled(content.paragraphs.isEmpty)
                    .accessibilityIdentifier("exam.copyPassage")
            }
            .padding(.horizontal, 4)

            CadenceCard(padding: 0, cornerRadius: 20, scrollSpring: false) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(content.paragraphs.indices, id: \.self) { index in
                        let number = index + 1
                        paragraphRow(content.paragraphs[index], number: number, proxy: proxy)
                            .id("exam-paragraph-\(number)")
                        if index < content.paragraphs.count - 1 {
                            Divider().padding(.horizontal, 16).overlay(Color.cadenceLine.opacity(0.65))
                        }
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
                    if isFocused, let question = openQuestion, isHighlighted {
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
            .padding(.horizontal, 15)
            .padding(.vertical, 14)
        }
        .background(isFocused ? theme.tintSoft.opacity(0.45) : Color.clear)
        .accessibilityIdentifier("exam.paragraph.\(number)")
    }

    @ViewBuilder
    private func answersList(_ content: ExamDetail, proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("题目与答案")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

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
                                CadencePill(text: question.answer, tone: .marker)
                                VStack(alignment: .leading, spacing: 2) {
                                    if !question.type.isEmpty {
                                        Text(question.type)
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(.secondary)
                                    }
                                    if !isExpanded, !question.stem.isEmpty {
                                        Text(question.stem)
                                            .font(.system(.subheadline, design: .serif))
                                            .foregroundStyle(.primary)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                    }
                                }
                                Spacer(minLength: 4)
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
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(CadencePressStyle(scale: 0.985))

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
            if !question.stem.isEmpty {
                CadenceReadableText(
                    text: question.stem,
                    fontTextStyle: .subheadline,
                    lineSpacing: 4,
                    origin: examOrigin
                )
            }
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
                                origin: examOrigin
                            )
                            .padding(.horizontal, isCorrect ? 8 : 0)
                            .padding(.vertical, isCorrect ? 3 : 0)
                            .background(
                                isCorrect ? Color.cadenceMarker.opacity(0.65) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                            if let meaning = meanings[letter] {
                                Text(meaning)
                                    .font(.caption)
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
                                    if item.id == "quote" {
                                        CadenceReadableText(
                                            text: item.value,
                                            fontTextStyle: .subheadline,
                                            lineSpacing: 4,
                                            origin: examOrigin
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
                Text(value).font(.subheadline).lineSpacing(3)
            }
        }
    }

    @ViewBuilder
    private func vocabularyList(_ vocabulary: StudyVocabulary, content: ExamDetail, proxy: ScrollViewProxy) -> some View {
        let all = vocabulary.words + vocabulary.phrases
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("核心词汇")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)

                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(all.enumerated()), id: \.offset) { offset, item in
                    CadenceCard(padding: 14, cornerRadius: 16, scrollSpring: false) {
                        CadenceAccordion(isExpanded: Binding(
                            get: { expandedVocab.contains(offset) },
                            set: { open in
                                if open { expandedVocab.insert(offset) }
                                else { expandedVocab.remove(offset) }
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.term)
                                    .font(.system(.headline, design: .serif))
                                    .foregroundStyle(.primary)
                                Text(item.meaning)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        } content: {
                            Divider().overlay(Color.cadenceLine)
                            explain("考点", item.reason)
                            if !item.example.isEmpty {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("原文例句").font(.caption.weight(.semibold)).foregroundStyle(theme.tint)
                                    CadenceReadableText(
                                        text: item.example,
                                        fontTextStyle: .subheadline,
                                        lineSpacing: 4,
                                        origin: examOrigin
                                    )
                                }
                            }
                            if let rewrite = item.rewrite { explain("同义改写", rewrite) }
                            if content.paragraphs.indices.contains(item.paragraph - 1) {
                                HStack(spacing: 10) {
                                    Button {
                                        goToParagraph(item.paragraph, proxy: proxy)
                                    } label: {
                                        Label("第 \(item.paragraph) 段", systemImage: "arrow.up.left")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(theme.tint)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5.5)
                                            .background(theme.tintSoft, in: Capsule())
                                    }
                                    .buttonStyle(CadencePressStyle(scale: 0.94))

                                    Button {
                                        let source = content.paragraphs[item.paragraph - 1]
                                        if let token = Grammar.tokens(in: source).first(where: {
                                            Grammar.key($0.text) == Grammar.key(item.term)
                                        }) {
                                            store.openWord(
                                                token: token,
                                                in: source,
                                                origin: examOrigin,
                                                definition: Definition(word: item.term, meaning: item.meaning)
                                            )
                                        } else {
                                            store.openWord(WordSelection(
                                                form: item.term, lemma: item.term, definition: item.meaning,
                                                sentence: item.example, origin: examOrigin,
                                                translation: nil, reading: nil
                                            ))
                                        }
                                    } label: {
                                        Label("查词 \(item.term)", systemImage: "character.book.closed")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5.5)
                                            .background(theme.subtleCard, in: Capsule())
                                    }
                                    .buttonStyle(CadencePressStyle(scale: 0.94))
                                }
                                .padding(.top, 2)
                            }
                        }
                    }
                }
                }
            }
        }
    }

    private func sourcesCard(_ content: ExamDetail) -> some View {
        CadenceCard(padding: 15, cornerRadius: 16) {
            HStack {
                Text("原文与出处")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(hit.sourceName)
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
                    Text(review.text).font(.subheadline).textSelection(.enabled)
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
        if sizeClass != .regular && section != .passage {
            programmaticSectionJump = true
            section = .passage
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                scrollTo(anchor, proxy: proxy)
            }
        } else {
            scrollTo(anchor, proxy: proxy)
        }
    }

    private func goToQuestion(_ number: Int, proxy: ScrollViewProxy) {
        store.playHaptic(.locate)
        let anchor = "exam-question-\(number)"
        if sizeClass != .regular && section != .questions {
            programmaticSectionJump = true
            section = .questions
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                scrollTo(anchor, proxy: proxy)
            }
        } else {
            scrollTo(anchor, proxy: proxy)
        }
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
        if exam?.answersStatus == "ready" || passage?.answersStatus == "ready" { return }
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
            CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) {
                if passage == nil { passage = loaded }
                exam = loaded
            }
            syncCache()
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

    private func retryAnswersOnly() async {
        guard let base = passage ?? exam, exam?.answersStatus != "ready", passage?.answersStatus != "ready" else { return }
        loadingAnswers = true
        answersError = nil
        defer { loadingAnswers = false }
        do {
            let loaded = try await store.client.loadExamAnswersDirectly(for: base)
            CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) { exam = loaded }
            syncCache()
            store.playHaptic(.arrive(min(6, loaded.questions.count + 1)))
        } catch is CancellationError {} catch {
            answersError = error.localizedDescription
            store.playHaptic(.warning)
        }
    }

    private func enrich(_ item: Enrichment) {
        guard activeTask == nil, let source = content else { return }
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
                case let .question(number):
                    let lesson = try await store.client.examLesson(source, id: hit.id, number: number, using: model)
                    guard !Task.isCancelled, store.modelRevision == modelRev, store.aiAllowed else { return }
                    CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) { lessons[number] = lesson }
                }
                syncCache()
                store.playHaptic(.arrive(3))
            } catch is CancellationError {} catch {
                let displayError: String = {
                    if store.usesServerModel, hit.category != .cet6,
                       case .rejected = error as? ClientError {
                        return "当前默认服务暂未收录该考研题目，可在「设置 → 模型」配置个人 API Key 后继续使用。"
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
