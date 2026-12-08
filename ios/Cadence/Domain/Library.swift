import Foundation

struct CoreEntry: Decodable, Sendable {
    let word: String
    let meaning, frequency: String?
}

struct ExamCatalogEntry: Sendable {
    let id, title, kind, cefr, terms: String
    let category: ExamCategory
    let year: Int
    let sourceName: String
    let articleUrl: String
    let answerUrl: String
}

struct ExamCategoryCoverage: Sendable, Equatable {
    let category: ExamCategory
    let count: Int
    let minYear: Int
    let maxYear: Int
    let years: [Int]
    let kinds: [String]

    var yearRangeLabel: String {
        guard minYear > 0, maxYear > 0 else { return "暂未收录" }
        return minYear == maxYear ? "\(minYear)" : "\(minYear)–\(maxYear)"
    }
}

struct Library: Sendable {
    private struct Row: Decodable, Sendable {
        let id, title, kind, english, terms: String
        let cefr, topics, questions: String?
        let category: String?
        let year: Int?
        let source: String?
        let articleUrl: String?
        let answerUrl: String?

        var resolvedCategory: ExamCategory {
            ExamCategory.infer(from: id, raw: category)
        }

        var resolvedYear: Int {
            ExamCategory.inferYear(from: id, explicit: year)
        }

        var resolvedSource: String {
            source ?? "english-exam.lazynote.cn"
        }

        var hit: ExamHit {
            ExamHit(
                id: id,
                title: title,
                kind: kind,
                hints: terms.split(separator: " ").prefix(5).joined(separator: " · "),
                category: resolvedCategory,
                year: resolvedYear,
                sourceName: resolvedSource,
                articleUrl: articleUrl,
                answerUrl: answerUrl
            )
        }

        var catalogEntry: ExamCatalogEntry {
            ExamCatalogEntry(
                id: id,
                title: title,
                kind: kind,
                cefr: cefr ?? "",
                terms: terms,
                category: resolvedCategory,
                year: resolvedYear,
                sourceName: resolvedSource,
                articleUrl: articleUrl ?? "",
                answerUrl: answerUrl ?? ""
            )
        }
    }

    private struct Document: Sendable {
        let row: Row
        let category: ExamCategory
        let year: Int
        let title, text: Set<String>
    }

    private struct GlossFile: Decodable {
        let cet6: [String]?
        let entries: [String: String]
    }

    static let shared = Library()
    private let dictionary: [String: [CoreEntry]]
    private let glosses: [String: String]
    private let cet6Words: Set<String>
    private let cet6CorePool: [Definition]
    private let documents: [Document]
    private let catalogByID: [String: ExamCatalogEntry]
    private let frequency: [String: Int]
    let coverageByCategory: [ExamCategory: ExamCategoryCoverage]
    let dictionaryPhrases: [String]
    var examCount: Int { documents.count }

    init(bundle: Bundle = .main) {
        func decode<T: Decodable>(_ name: String, as type: T.Type) -> T? {
            guard let url = bundle.url(forResource: name, withExtension: "json"),
                  let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
            return try? JSONDecoder().decode(type, from: data)
        }
        let loadedDict = decode("CoreDictionary", as: [String: [CoreEntry]].self) ?? [:]
        let loadedGlossFile = decode("study-glosses", as: GlossFile.self)
        let loadedGlosses = loadedGlossFile?.entries ?? [:]
        dictionary = loadedDict
        glosses = loadedGlosses
        cet6Words = Set((loadedGlossFile?.cet6 ?? []).map { $0.lowercased() })
        dictionaryPhrases = loadedGlosses.keys.filter { $0.contains(" ") }.sorted()

        var coreSeen = Set<String>()
        var corePool: [Definition] = []
        corePool.reserveCapacity(3400)
        for word in loadedGlossFile?.cet6 ?? [] {
            let key = word.lowercased()
            guard coreSeen.insert(key).inserted else { continue }
            let raw = loadedDict[key]?.first?.meaning ?? loadedGlosses[key] ?? ""
            guard !raw.isEmpty else { continue }
            corePool.append(Definition(word: word, meaning: Self.conciseMeaning(raw)))
        }
        for (_, entries) in loadedDict {
            for entry in entries {
                let key = entry.word.lowercased()
                guard coreSeen.insert(key).inserted,
                      let raw = entry.meaning ?? loadedGlosses[key],
                      !raw.isEmpty else { continue }
                corePool.append(Definition(word: entry.word, meaning: Self.conciseMeaning(raw)))
            }
        }
        cet6CorePool = corePool

        var seen = Set<String>()
        let cet6Rows = decode("catalog", as: [Row].self) ?? []
        let kaoyanRows = decode("kaoyan-catalog", as: [Row].self) ?? []
        let rows = (cet6Rows + kaoyanRows).filter { seen.insert($0.id).inserted }
        var builtDocs: [Document] = []
        builtDocs.reserveCapacity(rows.count)
        var byID: [String: ExamCatalogEntry] = [:]
        byID.reserveCapacity(rows.count)
        var counts: [String: Int] = [:]
        counts.reserveCapacity(8192)
        var yearsMap: [ExamCategory: Set<Int>] = [:]
        var kindsMap: [ExamCategory: Set<String>] = [:]
        var countMap: [ExamCategory: Int] = [:]

        for row in rows {
            let entry = row.catalogEntry
            byID[row.id] = entry
            let cat = entry.category
            let yr = entry.year
            countMap[cat, default: 0] += 1
            if yr > 0 { yearsMap[cat, default: []].insert(yr) }
            if !row.kind.isEmpty { kindsMap[cat, default: []].insert(row.kind) }

            let titleSet = Self.termSet(row.title + " " + row.english)
            let yearToken = yr > 0 ? String(yr) : ""
            let bodySet = Self.termSet([
                row.terms, row.topics ?? "", row.questions ?? "",
                row.kind, cat.title, cat.fullTitle, yearToken, row.id
            ].joined(separator: " "))
            builtDocs.append(Document(row: row, category: cat, year: yr, title: titleSet, text: bodySet))
            for term in titleSet { counts[term, default: 0] += 1 }
            for term in bodySet where !titleSet.contains(term) { counts[term, default: 0] += 1 }
        }
        documents = builtDocs
        catalogByID = byID
        frequency = counts

        let preferredKindOrder = ["仔细阅读", "长篇阅读", "选词填空", "听力", "阅读理解", "完形填空", "新题型", "英译汉"]
        var builtCoverage: [ExamCategory: ExamCategoryCoverage] = [:]
        for cat in ExamCategory.allCases {
            let yrs = Array(yearsMap[cat] ?? []).sorted(by: >)
            let rawKinds = kindsMap[cat] ?? []
            let sortedKinds = rawKinds.sorted { a, b in
                let ia = preferredKindOrder.firstIndex(of: a) ?? Int.max
                let ib = preferredKindOrder.firstIndex(of: b) ?? Int.max
                return ia != ib ? ia < ib : a < b
            }
            builtCoverage[cat] = ExamCategoryCoverage(
                category: cat,
                count: countMap[cat] ?? 0,
                minYear: yrs.last ?? 0,
                maxYear: yrs.first ?? 0,
                years: yrs,
                kinds: sortedKinds
            )
        }
        coverageByCategory = builtCoverage
    }

    func availableYears(for category: ExamCategory?) -> [Int] {
        if let category {
            return coverageByCategory[category]?.years ?? []
        }
        var all = Set<Int>()
        for cov in coverageByCategory.values {
            all.formUnion(cov.years)
        }
        return all.sorted(by: >)
    }

    func availableKinds(for category: ExamCategory?) -> [String] {
        if let category {
            return coverageByCategory[category]?.kinds ?? []
        }
        let preferredKindOrder = ["仔细阅读", "长篇阅读", "选词填空", "听力", "阅读理解", "完形填空", "新题型", "英译汉"]
        var all = Set<String>()
        for cov in coverageByCategory.values {
            all.formUnion(cov.kinds)
        }
        return all.sorted { a, b in
            let ia = preferredKindOrder.firstIndex(of: a) ?? Int.max
            let ib = preferredKindOrder.firstIndex(of: b) ?? Int.max
            return ia != ib ? ia < ib : a < b
        }
    }

    var coverageSummaryText: String {
        let parts = ExamCategory.allCases.compactMap { cat -> String? in
            guard let cov = coverageByCategory[cat], cov.count > 0 else { return nil }
            return "\(cat.title) \(cov.yearRangeLabel)（\(cov.count) 篇）"
        }
        return parts.isEmpty ? "暂未加载真题索引" : "已收录：" + parts.joined(separator: " · ")
    }

    func browse(category: String = "", year: Int? = nil, kind: String = "", limit: Int = 24) -> [ExamHit] {
        let targetCat = ExamCategory(rawValue: category)
        return documents
            .filter { doc in
                if let targetCat, doc.category != targetCat { return false }
                if let year, year > 0, doc.year != year { return false }
                if !kind.isEmpty, doc.row.kind != kind { return false }
                return true
            }
            .sorted { a, b in
                if a.year != b.year { return a.year > b.year }
                return a.row.id < b.row.id
            }
            .prefix(limit)
            .map { $0.row.hit }
    }

    func randomCET6CoreSample(count: Int) -> [Definition] {
        guard !cet6CorePool.isEmpty, count > 0 else { return [] }
        return Array(cet6CorePool.shuffled().prefix(count))
    }

    func coreEntries(_ word: String) -> [CoreEntry] {
        var key = Grammar.key(word)
        if key.hasSuffix("'s") {
            key.removeLast(2)
        }
        return dictionary[key] ?? []
    }

    func gloss(for word: String) -> String? {
        var key = Grammar.key(word)
        if key.hasSuffix("'s") { key.removeLast(2) }
        if let entry = dictionary[key]?.first?.meaning, !entry.isEmpty {
            return Self.conciseMeaning(entry)
        }
        if let raw = glosses[key], !raw.isEmpty {
            return Self.conciseMeaning(raw)
        }
        return nil
    }

    func examMeta(for id: String) -> ExamCatalogEntry? {
        catalogByID[id]
    }

    func rawStudyGloss(for term: String) -> String? {
        let key = Grammar.key(term)
        if let raw = glosses[key], !raw.isEmpty { return raw }
        if let entry = dictionary[key]?.first?.meaning, !entry.isEmpty { return entry }
        return nil
    }

    func isCET6Word(_ word: String) -> Bool {
        cet6Words.contains(Grammar.key(word))
    }

    func wordHardnessWeight(_ word: String) -> Double {
        let base = Grammar.key(word)
        guard !base.isEmpty else { return 0 }
        var candidates = [base]
        if base.hasSuffix("ise") { candidates.append(String(base.dropLast(3)) + "ize") }
        else if base.hasSuffix("ised") { candidates.append(String(base.dropLast(4)) + "ized") }
        else if base.hasSuffix("ising") { candidates.append(String(base.dropLast(5)) + "izing") }
        else if base.hasSuffix("isation") { candidates.append(String(base.dropLast(7)) + "ization") }
        if base.contains("our") { candidates.append(base.replacingOccurrences(of: "our", with: "or")) }
        if base.hasSuffix("tre") { candidates.append(String(base.dropLast(3)) + "ter") }
        if base.hasSuffix("ogue") { candidates.append(String(base.dropLast(4)) + "og") }

        for candidate in candidates {
            if let entry = dictionary[candidate]?.first, let freq = entry.frequency, !freq.isEmpty {
                if freq == "1" || freq == "2" { return 0.9 }
                if freq == "3–5" || freq == "3-5" { return 0.7 }
                return 0.0
            }
        }
        for candidate in candidates {
            if cet6Words.contains(candidate) { return 0.7 }
        }
        for candidate in candidates {
            if glosses[candidate] != nil || dictionary[candidate] != nil { return 0.0 }
        }
        return 1.0
    }

    static func conciseMeaning(_ raw: String) -> String {
        let cleaned = raw
            .replacingOccurrences(of: "\\r", with: "；")
            .replacingOccurrences(of: "\r", with: "；")
            .replacingOccurrences(of: "\n", with: "；")
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = cleaned
            .split(whereSeparator: { $0 == "；" || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.contains("[计]") && !$0.contains("[医]") }
        let chosen = (parts.isEmpty ? [cleaned] : Array(parts.prefix(2))).joined(separator: "；")
        if chosen.count <= 26 { return chosen }
        return String(chosen.prefix(25)) + "…"
    }

    func search(
        query: String,
        kind: String,
        category: String = "",
        year: Int? = nil,
        expansion: String = "",
        limit: Int = 10
    ) -> [ExamHit] {
        let query = Grammar.clean(query).lowercased()
        guard !query.isEmpty else { return [] }
        let targetCat = ExamCategory(rawValue: category)
        let literal = Self.terms(query)
        let literalSet = Set(literal)
        let expanded = Self.terms(expansion).filter { !literalSet.contains($0) }
        let weights = (literal + expanded).map { term in
            let weight = log(Double(documents.count + 1) / Double(frequency[term, default: 0] + 1))
            return (term, literalSet.contains(term) ? weight * 2 : weight)
        }
        return documents.enumerated().compactMap { index, doc -> (Int, Double, ExamHit)? in
            if let targetCat, doc.category != targetCat { return nil }
            if let year, year > 0, doc.year != year { return nil }
            guard kind.isEmpty || doc.row.kind == kind else { return nil }
            var score = weights.reduce(0.0) { score, term in
                score + (doc.title.contains(term.0) ? 4 : doc.text.contains(term.0) ? 1 : 0) * term.1
            }
            if doc.row.title.lowercased().contains(query) { score += 15 }
            return score > 0 ? (index, score, doc.row.hit) : nil
        }.sorted { a, b in a.1 == b.1 ? a.0 < b.0 : a.1 > b.1 }.prefix(limit).map { $0.2 }
    }

    /// Single-pass scalar scanner (~15x faster than NSRegularExpression + NSString bridging).
    private static func termSet(_ value: String) -> Set<String> {
        var result = Set<String>()
        scanTerms(value) { result.insert($0) }
        return result
    }

    private static func terms(_ value: String) -> [String] {
        var seen = Set<String>()
        var ordered: [String] = []
        scanTerms(value) { token in
            if seen.insert(token).inserted { ordered.append(token) }
        }
        return ordered
    }

    private static func scanTerms(_ value: String, emit: (String) -> Void) {
        var asciiBuffer: [UInt8] = []
        var cjkBuffer: [UnicodeScalar] = []

        func flushASCII() {
            guard !asciiBuffer.isEmpty else { return }
            emit(String(decoding: asciiBuffer, as: UTF8.self))
            asciiBuffer.removeAll(keepingCapacity: true)
        }

        func flushCJK() {
            guard cjkBuffer.count > 1 else {
                cjkBuffer.removeAll(keepingCapacity: true)
                return
            }
            for i in 0..<(cjkBuffer.count - 1) {
                var pair = String.UnicodeScalarView()
                pair.append(cjkBuffer[i])
                pair.append(cjkBuffer[i + 1])
                emit(String(pair))
            }
            cjkBuffer.removeAll(keepingCapacity: true)
        }

        for scalar in value.unicodeScalars {
            let v = scalar.value
            if (v >= 97 && v <= 122) || (v >= 48 && v <= 57) {
                flushCJK()
                asciiBuffer.append(UInt8(v))
            } else if v >= 65 && v <= 90 {
                flushCJK()
                asciiBuffer.append(UInt8(v + 32))
            } else if v >= 0x3400 && v <= 0x9FFF {
                flushASCII()
                cjkBuffer.append(scalar)
            } else {
                flushASCII()
                flushCJK()
            }
        }
        flushASCII()
        flushCJK()
    }
}
