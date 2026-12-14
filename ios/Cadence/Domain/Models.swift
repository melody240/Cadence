import Foundation

struct Token: Codable, Identifiable, Equatable {
    let id: Int
    let text: String
    let start: Int
    let end: Int
}

struct ClausePart: Codable, Identifiable, Equatable {
    var id: Int { start }
    let start, end: Int
    let label, subject, predicate, object, translation, note: String
}

struct Definition: Codable, Identifiable, Equatable {
    var id: String { word }
    let word, meaning: String
}

struct Analysis: Codable, Equatable {
    static let limit = 1_600
    let sentence, translation, grammarTip: String
    let tokens: [Token]
    let predicates, connectors, nonFinite: [Int]
    let clauses: [ClausePart]
    let vocabulary: [Definition]

    func text(for clause: ClausePart) -> String {
        (sentence as NSString).substring(with: NSRange(
            location: tokens[clause.start].start,
            length: tokens[clause.end - 1].end - tokens[clause.start].start
        ))
    }

    func validated(for input: String) throws -> Self {
        let original = Grammar.tokens(in: input)
        guard sentence == input, !tokens.isEmpty, original.count == tokens.count,
              zip(tokens, original).allSatisfy({ a, b in
                  a.id == b.id && a.start == b.start && a.end == b.end && a.text == b.text
              }), !clauses.isEmpty,
              [predicates, connectors, nonFinite].allSatisfy({
                  Set($0).count == $0.count && $0.allSatisfy(tokens.indices.contains)
              }), Set(predicates).isDisjoint(with: nonFinite) else { throw ClientError.invalidResponse }
        var cursor = 0
        for clause in clauses {
            guard clause.start == cursor, clause.end > cursor, clause.end <= tokens.count else {
                throw ClientError.invalidResponse
            }
            cursor = clause.end
        }
        guard cursor == tokens.count else { throw ClientError.invalidResponse }
        return self
    }
}

struct Book: Codable, Hashable, Identifiable {
    static let core = Book(id: "clause-cet6", title: "黄皮书英语六级高频词汇")
    let id, title: String
}

struct BookMembership: Decodable {
    let included: Bool
    let frequency, matchedWord: String?
    let candidates: [String]?
}

struct ArticleWord: Decodable, Identifiable {
    var id: String { word }
    let word: String
    let meaning, frequency: String?
    let count, rank: Int
    let forms: [String]
}

struct ArticleResult: Decodable {
    struct Ambiguous: Decodable, Identifiable {
        var id: String { form }
        let form: String
        let candidates: [String]
        let count: Int
    }
    let results: [ArticleWord]
    let recordedResults: [ArticleWord]?
    let matched: Int
    let excludedWords: [String]
    let planTotal: Int?
    let planError: String?
    let ambiguous: [Ambiguous]
}

struct ReadingContext: Encodable, Equatable, Hashable {
    let before, after: String
    let offset: Int?
}

struct WordSelection: Identifiable, Hashable {
    let id = UUID()
    let form: String
    let lemma, definition: String?
    let sentence, origin: String
    let translation: String?
    let reading: ReadingContext?
    var knownInPlan = false
    var fromArticle = false
}

struct WordTranslation: Decodable {
    let lemma, partOfSpeech, meaning, usage: String
    let examples: [Example]?
    let sentenceTranslation: String?
}

struct Example: Codable, Hashable {
    let id: String?
    let text, translation: String
    let origin: String?

    init(id: String? = nil, text: String, translation: String, origin: String? = nil) {
        self.id = id
        self.text = text
        self.translation = translation
        self.origin = origin
    }
}

struct ExampleDraft: Encodable {
    let text, translation, origin: String
}

struct MemoResult: Decodable {
    let status: String
    let example: Example?
    let exampleError: String?
}

enum ExamCategory: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case cet6
    case kaoyan1
    case kaoyan2

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cet6: "六级"
        case .kaoyan1: "考研英语一"
        case .kaoyan2: "考研英语二"
        }
    }

    var shortTitle: String {
        switch self {
        case .cet6: "六级"
        case .kaoyan1: "英一"
        case .kaoyan2: "英二"
        }
    }

    var fullTitle: String {
        switch self {
        case .cet6: "英语六级"
        case .kaoyan1: "考研英语一"
        case .kaoyan2: "考研英语二"
        }
    }

    static func infer(from id: String, raw: String? = nil) -> ExamCategory {
        if let raw, let direct = ExamCategory(rawValue: raw) { return direct }
        if id.hasPrefix("kaoyan1/") { return .kaoyan1 }
        if id.hasPrefix("kaoyan2/") { return .kaoyan2 }
        return .cet6
    }

    static func inferYear(from id: String, explicit: Int? = nil) -> Int {
        if let explicit, explicit >= 1990 && explicit <= 2100 { return explicit }
        let stripped: Substring
        if id.hasPrefix("kaoyan1/") {
            stripped = id.dropFirst("kaoyan1/".count)
        } else if id.hasPrefix("kaoyan2/") {
            stripped = id.dropFirst("kaoyan2/".count)
        } else {
            stripped = id[...]
        }
        if stripped.count >= 4, let year = Int(stripped.prefix(4)) {
            return year
        }
        return 0
    }
}

enum EnglishRoute: Hashable {
    case paper(ExamHit)
    case sentence
    case article
    case stubborn
}

/// Keep catalog identifiers only. No duplicate material, search text or credentials.
struct ExamShelf: Codable, Equatable {
    private(set) var recent: [String] = []
    private(set) var bookmarks: [String] = []

    mutating func visit(_ id: String) {
        recent.removeAll { $0 == id }
        recent.insert(id, at: 0)
        if recent.count > 12 { recent.removeLast() }
    }

    mutating func toggleBookmark(_ id: String) {
        if let index = bookmarks.firstIndex(of: id) { bookmarks.remove(at: index) }
        else { bookmarks.insert(id, at: 0) }
    }

    mutating func clearRecent() { recent.removeAll() }
}

struct ExamHit: Decodable, Hashable, Identifiable, Sendable {
    let id, title, kind, hints: String
    let category: ExamCategory
    let year: Int
    let sourceName: String
    let articleUrl: String?
    let answerUrl: String?

    init(
        id: String,
        title: String,
        kind: String,
        hints: String,
        category: ExamCategory? = nil,
        year: Int? = nil,
        sourceName: String? = nil,
        articleUrl: String? = nil,
        answerUrl: String? = nil
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.hints = hints
        self.category = category ?? ExamCategory.infer(from: id)
        self.year = ExamCategory.inferYear(from: id, explicit: year)
        self.sourceName = sourceName ?? "english-exam.lazynote.cn"
        self.articleUrl = articleUrl
        self.answerUrl = answerUrl
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, kind, hints, category, year, source, sourceName, articleUrl, answerUrl
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        kind = try c.decode(String.self, forKey: .kind)
        hints = try c.decode(String.self, forKey: .hints)
        let rawCat = try c.decodeIfPresent(String.self, forKey: .category)
        category = ExamCategory.infer(from: id, raw: rawCat)
        let rawYear = try c.decodeIfPresent(Int.self, forKey: .year)
        year = ExamCategory.inferYear(from: id, explicit: rawYear)
        sourceName = try c.decodeIfPresent(String.self, forKey: .source)
            ?? (try c.decodeIfPresent(String.self, forKey: .sourceName))
            ?? "english-exam.lazynote.cn"
        articleUrl = try c.decodeIfPresent(String.self, forKey: .articleUrl)
        answerUrl = try c.decodeIfPresent(String.self, forKey: .answerUrl)
    }

    var reference: String {
        switch category {
        case .cet6:
            let parts = id.split(separator: "/").first?.split(separator: "-") ?? []
            guard parts.count == 3, let month = Int(parts[1]) else { return year > 0 ? "\(year) 年" : id }
            return "\(parts[0]) 年 \(month) 月 · 第 \(parts[2]) 套"
        case .kaoyan1, .kaoyan2:
            return year > 0 ? "\(year) 年" : ""
        }
    }

    var readingIndex: Int? {
        guard kind == "仔细阅读" || kind == "阅读理解" else { return nil }
        return id.split(separator: "/").last?.split(separator: "-").last.flatMap { Int($0) } ?? 1
    }

    var sectionLabel: String {
        if let readingIndex { return "\(kind) · 第 \(readingIndex) 篇" }
        if kind == "听力" {
            let code = id.split(separator: "/").last?.split(separator: "-") ?? []
            if code.count >= 3 {
                let part = code[2].uppercased()
                let index = code.count > 3 ? Int(code[3]) ?? 1 : 1
                return "听力 · \(part) 节 · 第 \(index) 篇"
            }
        }
        return kind
    }

    var displayHeadline: String {
        if title.isEmpty || (title.hasPrefix(String(year)) && title.contains("真题")) { return sectionLabel }
        return title
    }

    var source: URL? {
        if let raw = articleUrl, !raw.isEmpty, let url = URL(string: raw) { return url }
        if let raw = answerUrl, !raw.isEmpty, let url = URL(string: raw) { return url }
        let links = ExamHTMLParser.sourceLinks(id: id, kind: kind, category: category)
        if !links.articleUrl.isEmpty, let url = URL(string: links.articleUrl) { return url }
        return URL(string: links.answerUrl)
    }
}

struct ExamDetail: Codable {
    struct BankItem: Codable, Identifiable {
        var id: String { letter }
        let letter, word: String
        let partsOfSpeech: [String]
    }

    struct Review: Codable {
        let label, text, url: String
    }

    let title, kind, articleUrl, answerUrl, cefr, answersStatus: String
    let passageSourceUrl: String?
    let paragraphs: [String]
    let questions: [ExamQuestion]
    let wordBank: [BankItem]?
    let vocabulary: StudyVocabulary?
    let review: Review?
    let expectedQuestionCount: Int?
}

struct ExamQuestion: Codable, Identifiable {
    struct Notes: Codable {
        let meaning, focus, quote, translation: String
    }

    var id: Int { no }
    let no: Int
    let stem, answer, type, reason, trap: String
    let options: [String]
    let notes: Notes?
    let optionMeanings: [String: String]?
    let location: ExamLocation?
}

struct ExamLocation: Codable, Equatable {
    struct Evidence: Codable, Identifiable, Equatable {
        struct Span: Codable, Equatable, Hashable {
            let start, end: Int
        }

        var id: Int { paragraph }
        let paragraph: Int
        let spans: [Span]

        init(paragraph: Int, spans: [Span]) {
            self.paragraph = paragraph
            self.spans = spans
        }

        init(from decoder: Decoder) throws {
            var pair = try decoder.unkeyedContainer()
            paragraph = try pair.decode(Int.self)
            spans = try pair.decode([Span].self)
        }

        func encode(to encoder: Encoder) throws {
            var pair = encoder.unkeyedContainer()
            try pair.encode(paragraph)
            try pair.encode(spans)
        }
    }

    struct Source: Codable, Equatable {
        let label, url: String
    }

    let status: String
    let paragraphs: [Evidence]
    let source: Source?
}

struct StudyVocabulary: Codable {
    struct Item: Codable {
        let term, meaning, reason, example: String
        let paragraph: Int
        let rewrite: String?
    }

    let words, phrases: [Item]
}

struct ExamTranslation: Decodable {
    let label, source, zh: String
}

struct ExamLesson: Decodable {
    let meaning, quote, reason, trap: String
    let optionMeanings: [String: String]?
}

struct ExamRating: Decodable {
    struct Dimensions: Decodable {
        let language, question: Double
        let distractor: Double?
    }

    struct Metric: Decodable {
        let label, detail: String
    }

    let level, reason: String
    let numbers: [Int]
    let dimensions: Dimensions?
    let metrics: [Metric]?
    let source: String?
}

enum ModelProvider: String, Codable, CaseIterable, Identifiable {
    case deepseek, openai, qwen, openrouter, siliconflow, custom
    var id: String { rawValue }

    var title: String {
        switch self {
        case .deepseek: "DeepSeek"
        case .openai: "OpenAI"
        case .qwen: "通义千问"
        case .openrouter: "OpenRouter"
        case .siliconflow: "硅基流动"
        case .custom: "其他兼容服务"
        }
    }

    var defaults: (url: String, model: String) {
        switch self {
        case .deepseek: ("https://api.deepseek.com", "deepseek-flash")
        case .openai: ("https://api.openai.com/v1", "gpt-4.1-mini")
        case .qwen: ("https://dashscope.aliyuncs.com/compatible-mode/v1", "qwen-plus")
        case .openrouter: ("https://openrouter.ai/api/v1", "openai/gpt-4.1-mini")
        case .siliconflow: ("https://api.siliconflow.cn/v1", "Qwen/Qwen3-8B")
        case .custom: ("", "")
        }
    }
}

struct ModelPreference: Codable, Equatable {
    var provider: ModelProvider = .deepseek
    var baseUrl = ModelProvider.deepseek.defaults.url
    var model = ModelProvider.deepseek.defaults.model
    var remember = true

    func connection(key: String) -> ModelConnection? {
        key.isEmpty ? nil : ModelConnection(provider: provider, apiKey: key, baseUrl: baseUrl, model: model)
    }
}

struct ModelConnection: Encodable {
    let provider: ModelProvider
    let apiKey, baseUrl, model: String
}
