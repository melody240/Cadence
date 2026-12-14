import CoreHaptics
import CryptoKit
import Foundation
import Observation
import Security
import UIKit

enum RootTab: String, Codable, Hashable, CaseIterable, Identifiable {
    case english, schedule, health
    var id: String { rawValue }
}

enum LaunchModulePreference: String, Codable, Hashable, CaseIterable, Identifiable, Sendable {
    case health
    case schedule
    case english
    case lastUsed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .health: "健康"
        case .schedule: "提醒"
        case .english: "英语"
        case .lastUsed: "上次打开"
        }
    }

    var systemImage: String {
        switch self {
        case .health: "heart.text.square"
        case .schedule: "checklist.checked"
        case .english: "book.pages"
        case .lastUsed: "clock.arrow.circlepath"
        }
    }

    func resolvedRootTab(lastUsed: RootTab) -> RootTab {
        switch self {
        case .health: .health
        case .schedule: .schedule
        case .english: .english
        case .lastUsed: lastUsed
        }
    }
}

enum EnglishModule: String, Codable, Hashable, CaseIterable, Identifiable {
    case sentence, article, exams
    var id: String { rawValue }

    var title: String {
        switch self {
        case .sentence: "句子精读"
        case .article: "文章提词"
        case .exams: "查题"
        }
    }

    var systemImage: String {
        switch self {
        case .sentence: "text.word.spacing"
        case .article: "character.book.closed"
        case .exams: "doc.text.magnifyingglass"
        }
    }
}

struct WorkspaceState: Codable {
    var schemaVersion = 2
    var rootTab: RootTab = .health
    var launchModule: LaunchModulePreference?
    var englishModule: EnglishModule = .exams
    var examShelf = ExamShelf()
    var sentence = ""
    var sentenceDraftVersion: Int? = 1
    var article = ""
    var query = ""
    var examCategory = ""
    var examYear = ""
    var examKind = ""
    var analysis: Analysis?
    var model = ModelPreference()
    var aiDestination: String?
    var memoAllowed = false
    var memoFillThreeExamples: Bool?
    var hapticsEnabled: Bool?
    var reduceMotion: Bool?
    var book = Book.core
    var pendingAdds: Set<String> = []
    var stubbornStudyWords: [Definition]?

    init() {}

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, rootTab, launchModule, englishModule, tab, examShelf
        case sentence, sentenceDraftVersion, article, query
        case examCategory, examYear, examKind
        case analysis, model, aiDestination
        case memoAllowed, memoFillThreeExamples, hapticsEnabled, reduceMotion
        case book, pendingAdds, stubbornStudyWords
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let legacyTab = try c.decodeIfPresent(EnglishModule.self, forKey: .tab)
        let decodedModule = try c.decodeIfPresent(EnglishModule.self, forKey: .englishModule)
        let decodedRoot = try c.decodeIfPresent(RootTab.self, forKey: .rootTab)

        schemaVersion = max(2, try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 2)
        rootTab = decodedRoot ?? .health
        launchModule = try c.decodeIfPresent(LaunchModulePreference.self, forKey: .launchModule)
        englishModule = decodedModule ?? legacyTab ?? .exams
        examShelf = (try? c.decode(ExamShelf.self, forKey: .examShelf)) ?? ExamShelf()
        sentence = try c.decodeIfPresent(String.self, forKey: .sentence) ?? ""
        sentenceDraftVersion = try c.decodeIfPresent(Int.self, forKey: .sentenceDraftVersion)
        article = try c.decodeIfPresent(String.self, forKey: .article) ?? ""
        query = try c.decodeIfPresent(String.self, forKey: .query) ?? ""
        examCategory = try c.decodeIfPresent(String.self, forKey: .examCategory) ?? ""
        examYear = try c.decodeIfPresent(String.self, forKey: .examYear) ?? ""
        examKind = try c.decodeIfPresent(String.self, forKey: .examKind) ?? ""
        analysis = try c.decodeIfPresent(Analysis.self, forKey: .analysis)
        model = try c.decodeIfPresent(ModelPreference.self, forKey: .model) ?? ModelPreference()
        aiDestination = try c.decodeIfPresent(String.self, forKey: .aiDestination)
        memoAllowed = try c.decodeIfPresent(Bool.self, forKey: .memoAllowed) ?? false
        memoFillThreeExamples = try c.decodeIfPresent(Bool.self, forKey: .memoFillThreeExamples)
        hapticsEnabled = try c.decodeIfPresent(Bool.self, forKey: .hapticsEnabled)
        reduceMotion = try c.decodeIfPresent(Bool.self, forKey: .reduceMotion)
        book = try c.decodeIfPresent(Book.self, forKey: .book) ?? .core
        pendingAdds = try c.decodeIfPresent(Set<String>.self, forKey: .pendingAdds) ?? []
        stubbornStudyWords = try c.decodeIfPresent([Definition].self, forKey: .stubbornStudyWords)
        migrateSentenceDraft()
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(rootTab, forKey: .rootTab)
        try c.encodeIfPresent(launchModule, forKey: .launchModule)
        try c.encode(englishModule, forKey: .englishModule)
        try c.encode(examShelf, forKey: .examShelf)
        try c.encode(sentence, forKey: .sentence)
        try c.encodeIfPresent(sentenceDraftVersion, forKey: .sentenceDraftVersion)
        try c.encode(article, forKey: .article)
        try c.encode(query, forKey: .query)
        try c.encode(examCategory, forKey: .examCategory)
        try c.encode(examYear, forKey: .examYear)
        try c.encode(examKind, forKey: .examKind)
        try c.encodeIfPresent(analysis, forKey: .analysis)
        try c.encode(model, forKey: .model)
        try c.encodeIfPresent(aiDestination, forKey: .aiDestination)
        try c.encode(memoAllowed, forKey: .memoAllowed)
        try c.encodeIfPresent(memoFillThreeExamples, forKey: .memoFillThreeExamples)
        try c.encodeIfPresent(hapticsEnabled, forKey: .hapticsEnabled)
        try c.encodeIfPresent(reduceMotion, forKey: .reduceMotion)
        try c.encode(book, forKey: .book)
        try c.encode(pendingAdds, forKey: .pendingAdds)
        try c.encodeIfPresent(stubbornStudyWords, forKey: .stubbornStudyWords)
    }

    mutating func migrateSentenceDraft() {
        guard sentenceDraftVersion == nil else { return }
        // Earlier releases wrote this example into every new workspace.
        if analysis == nil && sentence == "When we trade, we trade with strangers." {
            sentence = ""
        }
        sentenceDraftVersion = 1
    }
}

enum StudyHaptic {
    case selection, tap, soft, press, preview
    case success, warning, error
    case submit, thinking, copy, expand, collapse, delete, locate
    case typeTick, typeSwap, enterStage, launchSequence
    case bodyImpact(CGFloat)
    case toggle(Bool)
    case arrive(Int)
}

@MainActor @Observable
final class Store {
    var state = WorkspaceState()
    /// Hot draft fields live outside `state` so typing only invalidates views that read the draft itself.
    var sentence = ""
    var article = ""
    var query = ""
    private(set) var libraryReady = false
    var stubbornDeck: [Definition] = []
    var persistenceError: String?
    private(set) var modelKey = ""
    private(set) var memoToken = ""
    private(set) var accountRevision = 0
    private(set) var workspaceRevision = 0
    private(set) var modelRevision = 0
    private(set) var sentenceStudyTrigger = 0
    var pendingSentenceStudy = false
    private(set) var englishTabResetToken = 0
    private(set) var scheduleTabResetToken = 0
    private(set) var healthTabResetToken = 0
    var activeWord: WordSelection?
    var wordStack: [WordSelection] = []
    var englishPath: [EnglishRoute] = [] {
        didSet {
            switch englishPath.last {
            case .sentence: state.englishModule = .sentence
            case .article: state.englishModule = .article
            default: state.englishModule = .exams
            }
        }
    }

    func visitExam(_ id: String) {
        guard state.examShelf.recent.first != id else { return }
        state.examShelf.visit(id)
        persist()
    }

    func bookmarkExam(_ id: String) {
        state.examShelf.toggleBookmark(id)
        playHaptic(.selection)
        persist()
    }
    @ObservationIgnored var lastExtraction: (draft: String, book: Book, result: ArticleResult, forms: [String])?
    @ObservationIgnored var examCache: [String: CachedExamSession] = [:]
    @ObservationIgnored private var examCacheOrder: [String] = []
    @ObservationIgnored private let file: URL
    @ObservationIgnored private let legacyFile: URL
    @ObservationIgnored private var lastServiceWake: ContinuousClock.Instant?
    @ObservationIgnored private var lastStubbornRefresh: ContinuousClock.Instant?
    @ObservationIgnored let wordLookupCache = WordLookupCache()
    @ObservationIgnored let client: Client
    @ObservationIgnored let readingCache: CarefulReadingCache
    @ObservationIgnored private lazy var haptics = HapticPlayer()
    @ObservationIgnored private var thinkingTask: Task<Void, Never>?
    @ObservationIgnored private var memoryObserver: NSObjectProtocol?

    init(client: Client = .shared, storageDirectory: URL? = nil, loadKeychain: Bool = true) {
        self.client = client
        readingCache = CarefulReadingCache(root: storageDirectory ?? .cachesDirectory)
        let root = storageDirectory ?? URL.applicationSupportDirectory.appendingPathComponent("Cadence", isDirectory: true)
        file = root.appendingPathComponent("workspace-v2.json")
        legacyFile = root.appendingPathComponent("workspace-v1.json")
        var legacyCandidates = [legacyFile]
        if storageDirectory == nil {
            let legacyRoot = URL.applicationSupportDirectory.appendingPathComponent("Clause", isDirectory: true)
            legacyCandidates.append(legacyRoot.appendingPathComponent("workspace-v2.json"))
            legacyCandidates.append(legacyRoot.appendingPathComponent("workspace-v1.json"))
        }
        do {
            if FileManager.default.fileExists(atPath: file.path) {
                let data = try Data(contentsOf: file)
                state = try JSONDecoder().decode(WorkspaceState.self, from: data)
                state.migrateSentenceDraft()
            } else if let source = legacyCandidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) {
                let data = try Data(contentsOf: source)
                state = try JSONDecoder().decode(WorkspaceState.self, from: data)
                state.migrateSentenceDraft()
                state.schemaVersion = 2
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                try JSONEncoder().encode(state).write(to: file, options: [.atomic, .completeFileProtection])
            }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // A new workspace starts with an empty draft.
        } catch {
            persistenceError = "无法读取本机草稿。可在设置中查看保存状态。"
        }
        if loadKeychain {
            do {
                if state.model.remember { modelKey = try Keychain.read("model") }
                if state.memoAllowed { memoToken = try Keychain.read("memo") }
            } catch {
                persistenceError = error.localizedDescription
            }
        }
        // Honor user-chosen cold-launch module preference (defaults to Health),
        // always enter English through the exam finder, retaining all saved drafts.
        let savedRootTab = state.rootTab
        state.rootTab = (state.launchModule ?? .health).resolvedRootTab(lastUsed: savedRootTab)
        state.englishModule = .exams
        sentence = state.sentence
        article = state.article
        query = state.query
        let seedPool = (state.memoAllowed && !memoToken.isEmpty) ? (state.stubbornStudyWords ?? []) : []
        stubbornDeck = seedPool.shuffled()
        memoryObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.lastExtraction = nil
                self?.examCache.removeAll()
                self?.examCacheOrder.removeAll()
            }
        }
    }

    /// Decodes the bundled dictionary off the main thread so launch and first render never block on JSON parsing.
    func warmLibrary() {
        guard !libraryReady else { return }
        Task { [weak self] in
            await Task.detached(priority: .utility) { _ = Library.shared.examCount }.value
            self?.libraryReady = true
            await self?.refreshStubbornShowcaseWords()
        }
    }

    var stubbornItems: [CadenceKineticItem] {
        stubbornDeck.map {
            CadenceKineticItem(id: $0.word, title: $0.word, subtitle: $0.meaning)
        }
    }

    func refreshStubbornWordsIfNeeded() {
        guard state.memoAllowed, !memoToken.isEmpty else {
            clearStubbornDeck(persistChange: false)
            return
        }
        let now = ContinuousClock.now
        if let lastStubbornRefresh, lastStubbornRefresh.duration(to: now) < .seconds(900) { return }
        Task { [weak self] in await self?.refreshStubbornShowcaseWords() }
    }

    /// Queries MaiMemo study records and keeps ONLY words added to the user's study plan and tagged `STICKING` (顽固单词).
    func refreshStubbornShowcaseWords() async {
        let token = state.memoAllowed ? memoToken : ""
        guard !token.isEmpty else {
            clearStubbornDeck(persistChange: state.stubbornStudyWords != nil)
            return
        }
        lastStubbornRefresh = ContinuousClock.now

        guard let raw = await client.fetchStubbornStudyWords(token: token) else {
            // Preserve previously verified stubborn words when offline/unreachable.
            return
        }
        guard token == memoToken, !Task.isCancelled else { return }
        guard !raw.isEmpty else {
            clearStubbornDeck(persistChange: true)
            return
        }

        let resolved: [Definition] = await Task.detached(priority: .utility) {
            var list: [Definition] = []
            list.reserveCapacity(min(raw.count, 120))
            for item in raw.prefix(120) {
                let meaning = item.meaning.map(Library.conciseMeaning) ?? Library.shared.gloss(for: item.word) ?? ""
                list.append(Definition(word: item.word, meaning: meaning))
            }
            return list
        }.value

        guard token == memoToken, !Task.isCancelled else { return }
        applyShowcasePool(resolved)
    }

    private func clearStubbornDeck(persistChange: Bool) {
        stubbornDeck = []
        let hadCache = state.stubbornStudyWords != nil
        state.stubbornStudyWords = nil
        if persistChange && hadCache {
            persist()
        }
    }

    private func applyShowcasePool(_ stubborn: [Definition]) {
        let topSlice = Array(stubborn.prefix(80))
        let validKeys = Set(topSlice.map { $0.word.lowercased() })

        func deck(preserving currentFirst: Definition?) -> [Definition] {
            if let first = currentFirst,
               validKeys.contains(first.word.lowercased()),
               let updatedFirst = topSlice.first(where: { $0.word.lowercased() == first.word.lowercased() }) {
                let rest = topSlice.filter { $0.word.lowercased() != updatedFirst.word.lowercased() }.shuffled()
                return [updatedFirst] + rest
            }
            return topSlice.shuffled()
        }

        stubbornDeck = deck(preserving: stubbornDeck.first)
        state.stubbornStudyWords = topSlice
        persist()
    }

    func cacheExamSession(_ session: CachedExamSession, for id: String) {
        examCache[id] = session
        examCacheOrder.removeAll { $0 == id }
        examCacheOrder.append(id)
        if examCacheOrder.count > 24, let oldest = examCacheOrder.first {
            examCacheOrder.removeFirst()
            examCache.removeValue(forKey: oldest)
        }
    }

    func wakeServiceIfNeeded() {
        guard usesServerModel || state.memoAllowed else { return }
        let now = ContinuousClock.now
        if let lastServiceWake, lastServiceWake.duration(to: now) < .seconds(900) { return }
        lastServiceWake = now
        Task { await client.wakeService() }
    }

    var activeTheme: CadenceModuleTheme {
        switch state.rootTab {
        case .english: .forEnglishModule(state.englishModule)
        case .schedule: .schedule
        case .health: .health
        }
    }

    func isEnglishModuleActive(_ module: EnglishModule) -> Bool {
        state.rootTab == .english && state.englishModule == module
    }

    var book: Book { memoToken.isEmpty ? .core : state.book }
    var launchModule: LaunchModulePreference { state.launchModule ?? .health }
    var memoFillThreeExamples: Bool { state.memoFillThreeExamples ?? true }

    func updateLaunchModule(_ next: LaunchModulePreference) {
        state.launchModule = next
        persist()
    }
    var hapticsEnabled: Bool { state.hapticsEnabled ?? true }
    var reduceMotionEnabled: Bool { state.reduceMotion ?? false }
    var aiAllowed: Bool { state.aiDestination == Self.destination(state.model, key: modelKey) }
    var usesServerModel: Bool { aiAllowed && modelKey.isEmpty }
    var aiLabel: String { modelKey.isEmpty ? "服务器默认 DeepSeek" : state.model.model }

    func openWord(_ selection: WordSelection) {
        guard !Grammar.clean(selection.form).isEmpty else { return }
        if let activeWord {
            // Revisit an existing word in this sentence rather than pushing A → B → A.
            func sameContext(_ item: WordSelection) -> Bool {
                Grammar.key(item.form) == Grammar.key(selection.form) && item.sentence == selection.sentence
                    && item.reading?.offset == selection.reading?.offset
            }
            if sameContext(wordStack.last ?? activeWord) { return }
            if sameContext(activeWord) {
                wordStack.removeAll()
            } else if let index = wordStack.lastIndex(where: sameContext) {
                wordStack.removeSubrange((index + 1)...)
            } else {
                wordStack.append(selection)
            }
        } else {
            wordStack.removeAll()
            activeWord = selection
        }
        playHaptic(.press)
    }

    func openWord(
        token: Token,
        in source: String,
        origin: String,
        translation: String? = nil,
        definition: Definition? = nil,
        knownInPlan: Bool = false
    ) {
        let selection = Grammar.wordSelection(
            for: token,
            in: source,
            origin: origin,
            translation: translation,
            definition: definition,
            knownInPlan: knownInPlan,
            libraryReady: libraryReady
        )
        openWord(selection)
    }

    func dismissWordLookup() {
        activeWord = nil
        wordStack.removeAll()
    }

    func copySentence(_ text: String) {
        let cleaned = Grammar.clean(text)
        guard !cleaned.isEmpty else { return }
        UIPasteboard.general.string = cleaned
        playHaptic(.copy)
    }

    func triggerTabReset(for tab: RootTab) {
        switch tab {
        case .english: englishTabResetToken &+= 1
        case .schedule: scheduleTabResetToken &+= 1
        case .health: healthTabResetToken &+= 1
        }
    }

    func openInSentenceStudy(_ rawSentence: String) {
        let cleaned = Grammar.prefix(Grammar.clean(rawSentence), utf16Limit: Analysis.limit)
        guard !cleaned.isEmpty else { return }
        dismissWordLookup()
        sentence = cleaned
        state.analysis = nil
        state.rootTab = .english
        if englishPath.last != .sentence { englishPath.append(.sentence) }
        pendingSentenceStudy = true
        sentenceStudyTrigger &+= 1
        persist()
        playHaptic(.locate)
    }

    func playHaptic(_ event: StudyHaptic) {
        guard hapticsEnabled else { return }
        haptics.play(event)
    }

    func stopLaunchHaptic() {
        haptics.stopLaunch()
    }

    /// A single gentle confirmation pulse while the model is thinking (never repetitive).
    func beginThinkingHaptics() {
        thinkingTask?.cancel()
        guard hapticsEnabled else { return }
        thinkingTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            self?.playHaptic(.thinking)
        }
    }

    func endThinkingHaptics() {
        thinkingTask?.cancel()
        thinkingTask = nil
    }

    static func destination(_ model: ModelPreference, key: String) -> String {
        key.isEmpty ? "default-deepseek" : "\(model.provider.rawValue)|\(model.baseUrl)"
    }

    func aiSettings() throws -> ModelConnection? {
        guard aiAllowed else { throw ClientError.noModelConsent }
        return state.model.connection(key: modelKey)
    }

    func memoCredential() throws -> String {
        guard state.memoAllowed, !memoToken.isEmpty else { throw ClientError.noMemo }
        return memoToken
    }

    func updateModel(_ configuration: ModelPreference, key: String, consent: Bool) throws {
        if !key.isEmpty {
            guard let url = URL(string: configuration.baseUrl), Client.isSecure(url),
                  !configuration.model.isEmpty, configuration.model.count <= 160 else {
                throw ClientError.invalidConnection
            }
        }
        try Keychain.write(configuration.remember ? key : "", account: "model")
        wordLookupCache.clear()
        for examID in Array(examCache.keys) {
            if examCache[examID]?.rating?.level == "证据不足" {
                examCache[examID]?.rating = nil
            }
        }
        modelKey = key
        state.model = configuration
        state.aiDestination = consent ? Self.destination(configuration, key: key) : nil
        modelRevision += 1
        persist()
    }

    func updateMemo(token: String, consent: Bool, preferredBook: Book? = nil) throws {
        guard token.utf16.count <= 4096, !token.contains(where: \.isWhitespace) else {
            throw ClientError.rejected("请填写有效的墨墨 API 凭证。", nil, nil)
        }
        let value = consent ? token : ""
        try Keychain.write(value, account: "memo")
        let tokenChanged = memoToken != value
        if tokenChanged {
            lastExtraction = nil
            accountRevision += 1
        }
        memoToken = value
        state.memoAllowed = consent && !value.isEmpty
        if value.isEmpty {
            state.book = .core
        } else if let preferredBook {
            state.book = preferredBook
        } else if tokenChanged {
            state.book = .core
        }
        lastStubbornRefresh = nil
        if !state.memoAllowed || value.isEmpty || tokenChanged {
            stubbornDeck = []
            state.stubbornStudyWords = nil
        }
        persist()
        Task { [weak self] in await self?.refreshStubbornShowcaseWords() }
    }

    @discardableResult
    func persist() -> Bool {
        do {
            var snapshot = state
            snapshot.schemaVersion = 2
            snapshot.sentence = sentence
            snapshot.article = article
            snapshot.query = query
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(snapshot).write(to: file, options: [.atomic, .completeFileProtection])
            if persistenceError != nil { persistenceError = nil }
            return true
        } catch {
            persistenceError = "无法保存本机学习内容。"
            return false
        }
    }

    func pendingKey(token: String, word: String) -> String {
        SHA256.hash(data: Data((token + "\n" + Grammar.key(word)).utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func addToMemo(word: String, example: ExampleDraft?) async throws -> MemoResult {
        let token = try memoCredential()
        let key = pendingKey(token: token, word: word)
        guard state.pendingAdds.insert(key).inserted else { throw ClientError.unconfirmed }
        guard persist() else {
            state.pendingAdds.remove(key)
            throw ClientError.rejected("无法记录这次操作，尚未提交到墨墨。", nil, nil)
        }
        do {
            let response: MemoResult = try await client.post(.addWord, .init(token: token, spelling: word, example: example))
            if ["added", "existing", "not_added"].contains(response.status) {
                state.pendingAdds.remove(key)
                persist()
            }
            return response
        } catch {
            if (error as? ClientError)?.isConfirmedMemoRejection == true {
                state.pendingAdds.remove(key)
                persist()
            }
            throw error
        }
    }

    func queryPlan(_ word: String) async throws -> Bool {
        let token = try memoCredential()
        let result: Client.Plan = try await client.post(.article, .init(action: "plan", token: token, spelling: word))
        if result.status == "existing" || result.status == "unknown" {
            if state.pendingAdds.remove(pendingKey(token: token, word: word)) != nil {
                persist()
            }
        }
        return result.status == "existing"
    }

    func clearWorkspace() throws {
        try readingCache.clear()
        try Keychain.write("", account: "model")
        try Keychain.write("", account: "memo")
        wordLookupCache.clear()
        modelKey = ""
        memoToken = ""
        accountRevision += 1
        workspaceRevision += 1
        modelRevision += 1
        lastStubbornRefresh = nil
        lastExtraction = nil
        examCache.removeAll()
        examCacheOrder.removeAll()
        activeWord = nil
        wordStack.removeAll()
        englishPath.removeAll()
        pendingSentenceStudy = false
        state = WorkspaceState()
        sentence = ""
        article = ""
        query = ""
        stubbornDeck = []
        try? FileManager.default.removeItem(at: legacyFile)
        persist()
    }
}

struct CachedExamSession {
    var passage: ExamDetail?
    var exam: ExamDetail?
    var summary: String?
    var translation: [ExamTranslation]?
    var rating: ExamRating?
    var lessons: [Int: ExamLesson] = [:]
}

private enum Keychain {
    private static let primaryService = "cn.cadence.reader.credentials"
    private static let legacyService = "cn.clause.reader.credentials"

    private static func query(_ account: String, service: String = primaryService) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    private static func readRaw(_ account: String, service: String) throws -> String? {
        var attributes = query(account, service: service)
        attributes[kSecReturnData as String] = true
        attributes[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(attributes as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data, let value = String(data: data, encoding: .utf8) else {
            throw failure(status)
        }
        return value
    }

    static func read(_ account: String) throws -> String {
        if let value = try readRaw(account, service: primaryService) {
            return value
        }
        if let legacy = try readRaw(account, service: legacyService), !legacy.isEmpty {
            try? write(legacy, account: account)
            return legacy
        }
        return ""
    }

    static func write(_ value: String, account: String) throws {
        let key = query(account)
        if value.isEmpty {
            let status = SecItemDelete(key as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw failure(status) }
            _ = SecItemDelete(query(account, service: legacyService) as CFDictionary)
            return
        }
        let data = Data(value.utf8)
        let status = SecItemUpdate(key as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var added = key
            added[kSecValueData as String] = data
            added[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let result = SecItemAdd(added as CFDictionary, nil)
            guard result == errSecSuccess else { throw failure(result) }
        } else if status != errSecSuccess {
            throw failure(status)
        }
    }

    private static func failure(_ status: OSStatus) -> ClientError {
        .rejected("无法访问本机钥匙串，请解锁设备后重试。", "Keychain \(status)", nil)
    }
}

/// Custom Core Haptics patterns with UIKit fallbacks for devices without a Taptic Engine.
@MainActor
final class HapticPlayer {
    private var engine: CHHapticEngine?
    private var engineRunning = false
    private var supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    private var tickPlayer: CHHapticPatternPlayer?
    private var snapPlayer: CHHapticPatternPlayer?
    private var launchPlayer: CHHapticPatternPlayer?
    private var lastImpactTime: CFTimeInterval = 0
    private lazy var selection = UISelectionFeedbackGenerator()
    private lazy var light = UIImpactFeedbackGenerator(style: .light)
    private lazy var medium = UIImpactFeedbackGenerator(style: .medium)
    private lazy var soft = UIImpactFeedbackGenerator(style: .soft)
    private lazy var rigid = UIImpactFeedbackGenerator(style: .rigid)
    private lazy var notice = UINotificationFeedbackGenerator()

    func play(_ event: StudyHaptic) {
        switch event {
        case .selection:
            selection.selectionChanged()
        case .tap:
            light.impactOccurred(intensity: 0.75)
        case .soft:
            soft.impactOccurred(intensity: 0.68)
        case .preview:
            if !pattern([tick(0, 0.48, 0.72), hum(0.015, 0.11, 0.34, 0.35), tick(0.13, 0.72, 0.85)],
                        curves: [fade(0.015, [(0, 0.5), (0.08, 1), (0.11, 0.2)])]) {
                medium.impactOccurred()
            }
        case .press:
            if !pattern([tick(0, 0.28, 0.78)]) { rigid.impactOccurred(intensity: 0.38) }
        case .locate:
            if !pattern([tick(0, 0.45, 0.82), tick(0.05, 0.66, 0.54)]) { rigid.impactOccurred(intensity: 0.65) }
        case let .toggle(on):
            let events = on ? [tick(0, 0.58, 0.85), tick(0.055, 0.32, 0.92)] : [tick(0, 0.40, 0.28)]
            if !pattern(events) { (on ? rigid : soft).impactOccurred(intensity: on ? 0.7 : 0.5) }
        case .expand:
            if !pattern([tick(0, 0.42, 0.45), hum(0.012, 0.075, 0.22, 0.22)]) { soft.impactOccurred(intensity: 0.6) }
        case .collapse:
            if !pattern([tick(0, 0.35, 0.68)]) { light.impactOccurred(intensity: 0.5) }
        case .copy:
            if !pattern([tick(0, 0.52, 0.9), tick(0.062, 0.34, 0.95)]) { light.impactOccurred() }
        case .delete:
            if !pattern([tick(0, 0.55, 0.5), hum(0.01, 0.14, 0.45, 0.12)],
                        curves: [fade(0.01, [(0, 1), (0.14, 0)])]) { medium.impactOccurred(intensity: 0.6) }
        case .submit:
            // Crisp release followed by a short rising swoosh.
            if !pattern([tick(0, 0.80, 0.9), hum(0.014, 0.20, 0.56, 0.36)],
                        curves: [fade(0.014, [(0, 0.85), (0.06, 1), (0.20, 0)])]) { rigid.impactOccurred(intensity: 0.8) }
        case .thinking:
            if !pattern([tick(0, 0.22, 0.14), tick(0.12, 0.14, 0.10)]) { soft.impactOccurred(intensity: 0.3) }
        case .typeTick:
            if !playCachedTick() { light.impactOccurred(intensity: 0.28) }
        case .typeSwap:
            if !playCachedSnap() { medium.impactOccurred(intensity: 0.48) }
        case .enterStage:
            if !pattern([tick(0, 0.62, 0.84), tick(0.055, 0.38, 0.68)]) { medium.impactOccurred(intensity: 0.62) }
        case .launchSequence:
            playLaunchSequence()
        case let .bodyImpact(rawStrength):
            let now = CACurrentMediaTime()
            guard now - lastImpactTime >= 0.095 else { return }
            lastImpactTime = now
            let s = Float(min(1.0, max(0.0, rawStrength)))
            guard s > 0.22 else { return }
            let intensity = 0.10 + 0.32 * s
            let sharpness = 0.48 + 0.30 * s
            if !pattern([tick(0, intensity, sharpness)]) {
                light.impactOccurred(intensity: CGFloat(intensity))
            }
        case let .arrive(count):
            let n = max(2, min(count, 4))
            var events = [hum(0, 0.08, 0.26, 0.22)]
            for index in 0..<n {
                let i = Float(index)
                events.append(tick(0.08 + Double(index) * 0.048, max(0.20, 0.52 - i * 0.06), min(0.86, 0.52 + i * 0.04)))
            }
            if !pattern(events, curves: [fade(0, [(0, 0.2), (0.08, 1)])]) { notice.notificationOccurred(.success) }
        case .success:
            if !pattern([tick(0, 0.50, 0.55), tick(0.085, 0.90, 0.78)]) { notice.notificationOccurred(.success) }
        case .warning:
            if !pattern([tick(0, 0.70, 0.9), tick(0.13, 0.55, 0.9)]) { notice.notificationOccurred(.warning) }
        case .error:
            if !pattern([tick(0, 0.85, 0.95), tick(0.075, 0.70, 0.95), tick(0.15, 0.55, 0.95)]) {
                notice.notificationOccurred(.error)
            }
        }
    }

    private func tick(_ time: TimeInterval, _ intensity: Float, _ sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
        ], relativeTime: time)
    }

    private func hum(_ time: TimeInterval, _ duration: TimeInterval, _ intensity: Float, _ sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
        ], relativeTime: time, duration: duration)
    }

    private func fade(_ time: TimeInterval, _ points: [(TimeInterval, Float)]) -> CHHapticParameterCurve {
        CHHapticParameterCurve(
            parameterID: .hapticIntensityControl,
            controlPoints: points.map { CHHapticParameterCurve.ControlPoint(relativeTime: $0.0, value: $0.1) },
            relativeTime: time
        )
    }

    private func playCachedTick() -> Bool {
        guard let engine = startedEngine() else { return false }
        do {
            if tickPlayer == nil {
                tickPlayer = try engine.makePlayer(
                    with: CHHapticPattern(events: [tick(0, 0.25, 0.86)], parameters: [])
                )
            }
            try tickPlayer?.start(atTime: CHHapticTimeImmediate)
            return true
        } catch {
            tickPlayer = nil
            engineRunning = false
            return false
        }
    }

    private func playCachedSnap() -> Bool {
        guard let engine = startedEngine() else { return false }
        do {
            if snapPlayer == nil {
                snapPlayer = try engine.makePlayer(
                    with: CHHapticPattern(events: [tick(0, 0.56, 0.88), tick(0.048, 0.30, 0.62)], parameters: [])
                )
            }
            try snapPlayer?.start(atTime: CHHapticTimeImmediate)
            return true
        } catch {
            snapPlayer = nil
            engineRunning = false
            return false
        }
    }

    private func playLaunchSequence() {
        let events: [CHHapticEvent] = [
            tick(0.11, 0.24, 0.68),
            tick(0.24, 0.36, 0.78),
            tick(0.38, 0.56, 0.88),
        ]
        guard let engine = startedEngine() else {
            soft.impactOccurred(intensity: 0.45)
            return
        }
        do {
            let player = try engine.makePlayer(with: CHHapticPattern(events: events, parameterCurves: []))
            launchPlayer = player
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            launchPlayer = nil
            soft.impactOccurred(intensity: 0.45)
        }
    }

    func stopLaunch() {
        try? launchPlayer?.stop(atTime: CHHapticTimeImmediate)
        launchPlayer = nil
    }

    @discardableResult
    private func pattern(_ events: [CHHapticEvent], curves: [CHHapticParameterCurve] = []) -> Bool {
        guard let engine = startedEngine() else { return false }
        do {
            let player = try engine.makePlayer(with: CHHapticPattern(events: events, parameterCurves: curves))
            do {
                try player.start(atTime: CHHapticTimeImmediate)
            } catch {
                try engine.start()
                engineRunning = true
                try player.start(atTime: CHHapticTimeImmediate)
            }
            return true
        } catch {
            engineRunning = false
            return false
        }
    }

    private func startedEngine() -> CHHapticEngine? {
        guard supported else { return nil }
        if let engine {
            if !engineRunning {
                do {
                    try engine.start()
                    engineRunning = true
                } catch {
                    return nil
                }
            }
            return engine
        }
        do {
            let created = try CHHapticEngine()
            created.playsHapticsOnly = true
            created.isAutoShutdownEnabled = true
            created.stoppedHandler = { [weak self] _ in
                Task { @MainActor in
                    self?.engineRunning = false
                    self?.tickPlayer = nil
                    self?.snapPlayer = nil
                }
            }
            created.resetHandler = { [weak self] in
                Task { @MainActor in
                    self?.engineRunning = false
                    self?.tickPlayer = nil
                    self?.snapPlayer = nil
                }
            }
            try created.start()
            engine = created
            engineRunning = true
            return created
        } catch {
            supported = false
            return nil
        }
    }
}
