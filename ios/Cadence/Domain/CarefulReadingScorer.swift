import Foundation
import NaturalLanguage

extension ExamQuestion {
    func evidence(in paragraphs: [String]) -> [[String]] {
        (location?.paragraphs ?? []).compactMap { entry in
            guard entry.paragraph > 0, paragraphs.indices.contains(entry.paragraph - 1) else { return nil }
            let paragraph = paragraphs[entry.paragraph - 1] as NSString
            if entry.spans.isEmpty { return [paragraph as String] }
            let excerpts = entry.spans.compactMap { span -> String? in
                guard span.start >= 0, span.end > span.start, span.end <= paragraph.length else { return nil }
                return paragraph.substring(with: NSRange(location: span.start, length: span.end - span.start))
            }
            return excerpts.isEmpty ? nil : excerpts
        }
    }
}

/// Text measurements shared by the offline reader and the existing exam types.
enum ExamLanguage {
    struct Profile {
        let paragraphs: [String]
        let vocabulary: Set<String>
        let wordCount: Int
        let sentenceCount: Int
        let averageLength: Double
        let longSentenceRatio: Double
        let vocabularyLoad: Double
        let score: Int
        let metrics: [ExamRating.Metric]
    }

    static let levels = ["容易", "较易", "中等", "偏难", "很难"]

    static func scoreToDifficultyLevel(_ score: Int) -> String {
        switch score {
        case ..<30: "容易"
        case ..<45: "较易"
        case ..<62: "中等"
        case ..<78: "偏难"
        default: "很难"
        }
    }

    private static let stopWords: Set<String> = Set(
        ("the a an is are was were be been being am do does did have has had will would shall should can could may might must ought " +
         "of in on at to for with by from as into about like through after over between out against during without before under around among " +
         "that this these those it its they their them we our us you your he his she her him which who whom whose what when where why how " +
         "not no nor but and or so if than then also more most much many some any all both each every few such very too only just even well " +
         "here there up down off away back while because since although though whether however therefore thus still yet already ever never " +
         "often always usually sometimes again once other another same new one two three four five first last say said says make made makes " +
         "take took taken go went gone get got see saw come came know knew think thought give gave find found tell told ask asked work works " +
         "seem seems feel feels try tries leave left call called people way ways day days year years time times man men woman women child children " +
         "world life part number case point group fact problem thing things").split(separator: " ").map(String.init)
    )

    private static func cleanExamEnglish(_ text: String) -> String {
        text.replacingOccurrences(of: #"[（(][^a-zA-Z]*[\u3400-\u9fff][^）)]*[）)]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "‐", with: "-")
            .replacingOccurrences(of: "‑", with: "-")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func contentTokens(in text: String) -> [String] {
        let cleaned = cleanExamEnglish(text)
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = cleaned
        tokenizer.setLanguage(.english)
        var out: [String] = []
        tokenizer.enumerateTokens(in: cleaned.startIndex..<cleaned.endIndex) { range, _ in
            let token = cleaned[range].lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "'"))
            guard token.count > 2,
                  token.unicodeScalars.allSatisfy({ ($0.value >= 97 && $0.value <= 122) || $0 == "-" || $0 == "'" }),
                  !stopWords.contains(token) else { return true }
            out.append(token)
            return true
        }
        return out
    }

    // The system lemma and name taggers are optional on iOS. Keep the same rules on every device.
    private static let irregular: [String: String] = [
        "bought": "buy", "sold": "sell", "spent": "spend", "paid": "pay", "sent": "send",
        "built": "build", "brought": "bring", "taught": "teach", "caught": "catch",
        "kept": "keep", "held": "hold", "led": "lead", "meant": "mean", "lost": "lose",
        "chose": "choose", "chosen": "choose", "wrote": "write", "written": "write",
        "became": "become", "grew": "grow", "grown": "grow", "began": "begin", "begun": "begin",
        "ran": "run", "fell": "fall", "fallen": "fall", "rose": "rise", "risen": "rise",
        "drove": "drive", "driven": "drive", "broke": "break", "broken": "break",
        "spoke": "speak", "spoken": "speak", "understood": "understand", "shown": "show",
        "seen": "see", "known": "know", "given": "give", "done": "do", "gone": "go"
    ]

    private static func readingLemma(_ word: String) -> String {
        if let base = irregular[word] { return base }
        if let base = Library.shared.coreEntries(word).first?.word { return base.lowercased() }
        var candidates: [String] = []
        if word.hasSuffix("ies") || word.hasSuffix("ied") {
            candidates.append(String(word.dropLast(3)) + "y")
        }
        if word.hasSuffix("ing") || word.hasSuffix("ed") {
            let stem = String(word.dropLast(word.hasSuffix("ing") ? 3 : 2))
            candidates += [stem, stem + "e"]
            if let last = stem.last, stem.dropLast().last == last { candidates.append(String(stem.dropLast())) }
        } else if word.hasSuffix("s") && !word.hasSuffix("ss") && !word.hasSuffix("us") && !word.hasSuffix("is") {
            let singular = String(word.dropLast())
            candidates.append(singular)
            if word.hasSuffix("es") { candidates.append(String(word.dropLast(2))) }
            if word.count > 3, !["news", "series", "species", "physics", "economics"].contains(word),
               Library.shared.rawStudyGloss(for: word) == nil {
                // Unlisted plurals can still match the source, e.g. judgments / judgment.
                return candidates.first { Library.shared.rawStudyGloss(for: $0) != nil } ?? singular
            }
        }
        return candidates.first { $0.count >= 3 && Library.shared.rawStudyGloss(for: $0) != nil } ?? word
    }

    /// Compare lemmas but quote the exact form in the evidence. Names remain useful for locating an answer.
    static func readingWords(in text: String, excludingNames: Bool = false) -> [(form: String, lemma: String)] {
        var words: [(String, String)] = []
        var sentenceStart = true
        for token in Grammar.tokens(in: cleanExamEnglish(text)) {
            let form = token.text
            if [".", "!", "?"].contains(form) { sentenceStart = true; continue }
            guard form.first?.isLetter == true else { continue }
            let initial = sentenceStart
            sentenceStart = false
            let key = (form.hasSuffix("'s") ? String(form.dropLast(2)) : form).lowercased()
            guard key.count > 2, !stopWords.contains(key),
                  key.utf8.allSatisfy({ (97...122).contains($0) || $0 == 45 }) else { continue }
            let lemma = readingLemma(key)
            guard lemma.count > 2, !stopWords.contains(lemma) else { continue }
            if excludingNames, form.first?.isUppercase == true,
               form == form.uppercased() || (!initial && Library.shared.rawStudyGloss(for: lemma) == nil) {
                continue
            }
            words.append((form, lemma))
        }
        return words
    }

    static func tokenOverlapRatio(_ source: [String], in target: Set<String>) -> Double {
        let unique = Set(source)
        guard !unique.isEmpty else { return 0 }
        let hits = unique.reduce(0) { $0 + (target.contains($1) ? 1 : 0) }
        return Double(hits) / Double(unique.count)
    }

    static func sentenceLengths(in excerpts: [String]) -> [Int] {
        let sentenceTokenizer = NLTokenizer(unit: .sentence)
        sentenceTokenizer.setLanguage(.english)
        var sentenceLengths: [Int] = []
        for para in excerpts {
            sentenceTokenizer.string = para
            sentenceTokenizer.enumerateTokens(in: para.startIndex..<para.endIndex) { range, _ in
                let segment = String(para[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                let words = segment.split { !($0.isLetter || $0.isNumber || $0 == "'" || $0 == "-") }
                if words.count >= 3 {
                    sentenceLengths.append(words.count)
                }
                return true
            }
        }
        return sentenceLengths
    }

    static func profile(_ source: ExamDetail, carefulReading: Bool = false) -> Profile {
        let cleanedParagraphs = source.paragraphs.map(cleanExamEnglish).filter { !$0.isEmpty }
        let fullText = cleanedParagraphs.joined(separator: " ")

        let wordTokenizer = NLTokenizer(unit: .word)
        wordTokenizer.string = fullText
        wordTokenizer.setLanguage(.english)
        var allWordCount = 0
        wordTokenizer.enumerateTokens(in: fullText.startIndex..<fullText.endIndex) { range, _ in
            if fullText[range].range(of: "[A-Za-z]", options: .regularExpression) != nil {
                allWordCount += 1
            }
            return true
        }

        let sentenceLengths = sentenceLengths(in: cleanedParagraphs)
        let sentenceCount = sentenceLengths.count
        let avgSentenceWords = sentenceCount > 0 ? Double(sentenceLengths.reduce(0, +)) / Double(sentenceCount) : 0
        let longSentenceRatio = sentenceCount > 0 ? Double(sentenceLengths.filter { $0 >= 25 }.count) / Double(sentenceCount) : 0

        let clauseCueRegex = try? NSRegularExpression(
            pattern: #"[,;:]|\b(?:which|although|though|whereas|while|despite|unless|whether|because|since|whose|whom|provided|notwithstanding)\b"#,
            options: .caseInsensitive
        )
        let clauseCueCount = clauseCueRegex?.numberOfMatches(in: fullText, range: NSRange(location: 0, length: (fullText as NSString).length)) ?? 0
        let clauseDensity = sentenceCount > 0 ? Double(clauseCueCount) / Double(sentenceCount) : 0

        let uniqueContent = carefulReading
            ? Set(readingWords(in: fullText, excludingNames: true).map(\.lemma))
            : Set(contentTokens(in: fullText))
        let weightedHard = uniqueContent.sorted().reduce(0.0) { sum, word in
            let weight = Library.shared.wordHardnessWeight(word)
            // Missing from the bundled dictionary is weaker evidence than a known rare word.
            return sum + (carefulReading && weight == 1 ? 0.5 : weight)
        }
        let hardLexRatio = uniqueContent.isEmpty ? 0 : weightedHard / Double(uniqueContent.count)

        let sentScore = clamp((avgSentenceWords - 13.5) / 14.5, min: 0, max: 1)
        let longScore = clamp((longSentenceRatio - 0.08) / 0.46, min: 0, max: 1)
        let clauseScore = clamp((clauseDensity - 0.75) / 1.15, min: 0, max: 1)
        // Section C uses a smooth curve so a 25% load no longer saturates this dimension.
        let squared = hardLexRatio * hardLexRatio
        let lexScore = carefulReading ? squared / (squared + 0.10 * 0.10)
            : clamp((hardLexRatio - 0.09) / 0.16, min: 0, max: 1)
        let languageScore = Int((100.0 * (0.30 * sentScore + 0.25 * longScore + 0.15 * clauseScore + 0.30 * lexScore)).rounded())

        let metrics: [ExamRating.Metric] = [
            ExamRating.Metric(
                label: "句子长度",
                detail: "均句长 \(String(format: "%.1f", avgSentenceWords)) 词，25 词以上长句占 \(Int((longSentenceRatio * 100).rounded()))%"
            ),
            ExamRating.Metric(
                label: "词汇负荷",
                detail: "实词加权负荷 \(Int((hardLexRatio * 100).rounded()))%"
            )
        ]

        return Profile(paragraphs: cleanedParagraphs, vocabulary: uniqueContent, wordCount: allWordCount,
                       sentenceCount: sentenceCount, averageLength: avgSentenceWords, longSentenceRatio: longSentenceRatio,
                       vocabularyLoad: hardLexRatio, score: languageScore, metrics: metrics)
    }

    private static func clamp(_ value: Double, min lower: Double, max upper: Double) -> Double {
        Swift.max(lower, Swift.min(upper, value))
    }
}

/// CET-6 Section C. Only the supplied material and bundled word lists affect the result.
enum CarefulReadingScorer {
    static func supports(category: ExamCategory, kind: String) -> Bool {
        category == .cet6 && kind == "仔细阅读"
    }

    private struct Item {
        let number: Int
        let question: Double
        let distractor: Double?
        let sentenceLoad: Double?
        let detail: String

        var taskLoad: Double {
            guard let distractor else { return question }
            return 0.56 * question + 0.44 * distractor
        }

        // Language matters most when the task also requires inference or resisting a close alternative.
        // The curve is a heuristic, not an estimated error probability.
        func difficulty(language: Double) -> Double {
            let text = sentenceLoad.map { 0.70 * language + 0.30 * $0 } ?? language
            let task = taskLoad
            func gate(_ x: Double) -> Double { 0.35 + 0.65 / (1 + exp(-6 * (x - 0.45))) }
            let raw = 0.40 * gate(task) * text + 0.42 * task + 0.28 * text * task
            let maximum = 0.40 * gate(1) + 0.42 + 0.28
            return pow(raw / maximum, 0.75)
        }
    }

    static func rate(_ source: ExamDetail) -> ExamRating {
        let profile = ExamLanguage.profile(source, carefulReading: true)
        guard source.kind == "仔细阅读", profile.wordCount > 0, profile.sentenceCount > 0 else {
            return insufficient("缺少可读的仔细阅读原文。")
        }
        let expected = source.expectedQuestionCount ?? 5
        let groups = Dictionary(grouping: source.questions, by: \.no)
        let items = groups.values.compactMap { group -> Item? in
            guard group.count == 1, let question = group.first else { return nil }
            return score(question, paragraphs: source.paragraphs)
        }.sorted { $0.number < $1.number }
        guard source.answersStatus == "ready", expected > 0,
              items.count > expected / 2, items.count <= expected else {
            return insufficient("有完整题干、四个选项和答案的题目不足，请重新读取答案。")
        }

        let language = Double(profile.score) / 100
        let question = mean(items.map(\.question))
        let distractors = items.compactMap(\.distractor)
        let distractor = distractors.isEmpty ? nil : mean(distractors)
        let scored: [(item: Item, score: Double)] = items.map { ($0, $0.difficulty(language: language)) }
        let total = mean(scored.map { $0.score })
        let ranked = scored.sorted { lhs, rhs in
            if lhs.score == rhs.score { return lhs.item.number < rhs.item.number }
            return lhs.score > rhs.score
        }
        let focus = ranked.prefix(2).map { $0.item }
        let reason = focus.map { "第 \($0.number) 题，\($0.detail)" }.joined(separator: "\n")
        var metrics = profile.metrics
        metrics.append(.init(label: "题目覆盖", detail: "可评 \(items.count)/\(expected) 题，其中 \(distractors.count) 题可对照定位原文比较选项"))
        func dimension(_ load: Double) -> Double { ((1 + 4 * load) * 10).rounded() / 10 }
        return ExamRating(
            level: ExamLanguage.scoreToDifficultyLevel(Int((100 * total).rounded())),
            reason: reason, numbers: focus.map(\.number),
            dimensions: .init(language: dimension(language), question: dimension(question), distractor: distractor.map(dimension)),
            metrics: metrics, source: "rules"
        )
    }

    private static func insufficient(_ reason: String) -> ExamRating {
        ExamRating(level: "证据不足", reason: reason, numbers: [], dimensions: nil, metrics: nil, source: "rules")
    }

    private static func choices(for question: ExamQuestion) -> (letter: Character, options: [Character: String])? {
        let stem = Grammar.clean(question.stem)
        let answer = Grammar.clean(question.answer).uppercased()
        guard question.no > 0, stem.contains(where: \.isLetter), question.options.count == 4,
              let letter = answer.first, "ABCD".contains(letter),
              answer.count == 1 || ".、)） ".contains(answer.dropFirst().first ?? " ") else { return nil }
        var options: [Character: String] = [:]
        for raw in question.options {
            let option = Grammar.clean(raw)
            guard let key = option.uppercased().first, "ABCD".contains(key), options[key] == nil,
                  let separator = option.dropFirst().first, ".、)）".contains(separator) else { return nil }
            let text = Grammar.clean(String(option.dropFirst(2)))
            guard text.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
            options[key] = text
        }
        return (letter, options)
    }

    static func canCache(_ source: ExamDetail) -> Bool {
        let expected = source.expectedQuestionCount ?? 5
        return source.kind == "仔细阅读" && source.answersStatus == "ready" && expected > 0
            && source.questions.count == expected && Set(source.questions.map(\.no)).count == expected
            && source.questions.allSatisfy { choices(for: $0) != nil }
            && source.paragraphs.contains { $0.contains(where: \.isLetter) }
    }

    private struct Match {
        let count: Int
        let hits: [String]
        let qualifier: String?
        var ratio: Double { Double(hits.count) / Double(count) }
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]).map { String(text[$0]) }
    }

    /// Only use cues visible in the located passage, never in a remote explanation.
    private static func logicHint(in excerpts: [String]) -> String? {
        for text in excerpts {
            if let pair = firstMatch(#"\bneither\b[^.!?;]{1,36}\bnor\s+[a-z-]+\b"#, in: text) {
                return "“\(pair)”同时否定两项，别漏掉后一项"
            }
            if let scope = firstMatch(#"\bnot (?:all|every|always|necessarily|entirely|everyone)\b"#, in: text) {
                return "核对“\(scope)”的否定范围，留意过于绝对的选项"
            }
            if firstMatch(#"\bnot only\b[^.!?;]{1,90}\bbut\b"#, in: text) != nil {
                return "“not only … but …”表示递进，前后两点都要保留"
            }
        }
        for text in excerpts {
            if let contrast = firstMatch(#"\b(?:instead of|rather than|however|although|even though|though|whereas|despite|but)\b"#, in: text) {
                return "留意“\(contrast)”前后两层意思的区别"
            }
        }
        return nil
    }

    /// All options use the same evidence and boilerplate filter. Keep surface forms for exact quotes.
    private static func compare(_ options: [Character: String], answer: Character, stem: String,
                                excerpts: [String]) -> [Character: Match] {
        let evidence = ExamLanguage.readingWords(in: excerpts.joined(separator: " "))
        guard !evidence.isEmpty else { return [:] }
        let tokens = options.mapValues { Set(ExamLanguage.readingWords(in: $0).map(\.lemma)) }
        let prompt = Set(ExamLanguage.readingWords(in: stem).map(\.lemma))
        var counts: [String: Int] = [:]
        for words in tokens.values {
            for word in words { counts[word, default: 0] += 1 }
        }
        let shared = Set(counts.compactMap { word, count in
            count == options.count || (count >= 2 && prompt.contains(word)) ? word : nil
        })
        let qualifiers = options.compactMapValues {
            firstMatch(#"\b(?:only|never|not|no|all|every|always|none|cannot|without|sometimes|some)\b"#, in: $0)
        }
        let answerWords = tokens[answer] ?? []
        let scopeVaries = Set(options.keys.map { qualifiers[$0]?.lowercased() ?? "" }).count > 1
        var matches: [Character: Match] = [:]
        for (key, words) in tokens {
            var remaining = words.subtracting(shared)
            // If the options differ only in scope, discarding all their common words loses the trap.
            if remaining.isEmpty && scopeVaries { remaining = words }
            guard !remaining.isEmpty else { continue }
            let count = remaining.count
            let hits = evidence.compactMap { remaining.remove($0.lemma) != nil ? $0.form : nil }
            let common = words.intersection(answerWords).count
            let similar = common >= 2 && 2 * common >= words.union(answerWords).count
            let changesScope = similar && !hits.isEmpty && qualifiers[answer]?.lowercased() != qualifiers[key]?.lowercased()
            let qualifier = changesScope ? (qualifiers[key] ?? qualifiers[answer]) : nil
            matches[key] = Match(count: count, hits: hits, qualifier: qualifier)
        }
        return matches
    }

    private static func score(_ question: ExamQuestion, paragraphs: [String]) -> Item? {
        guard let (letter, options) = choices(for: question) else { return nil }
        let stem = question.stem
        let overview = question.location?.status == "overview"
        let infer = overview || (question.type + " " + stem).range(
            of: #"推断|推理|隐含|态度|目的|主旨|标题|推论|\b(infer(?:red)?|imply|implies|suggests? that|attitude|tone|purpose|mainly|conclude|most likely|author's view)\b"#,
            options: [.regularExpression, .caseInsensitive]
        ) != nil
        let lexical = (question.type + " " + stem).range(
            of: #"词义|指代|\b(closest in meaning|refer[s]? to|mean[s]? in|mean by)\b"#,
            options: [.regularExpression, .caseInsensitive]
        ) != nil
        let exclusion = stem.range(of: #"\bNOT\b"#, options: .regularExpression) != nil ||
            stem.range(of: #"\b(except|least likely|not (?:true|mentioned|correct|stated|supported|a reason)|cannot be inferred)\b"#,
                                   options: [.regularExpression, .caseInsensitive]) != nil
        let typeLoad = infer ? 0.85 : lexical ? 0.65 : 0.35
        let passages = question.location?.status == "located" ? question.evidence(in: paragraphs) : []
        let excerpts = passages.flatMap { $0 }
        let lengths = ExamLanguage.sentenceLengths(in: excerpts)
        let longest = lengths.max() ?? 0
        let sentenceLoad = lengths.isEmpty ? nil : unit((Double(longest) - 14) / 26)
        let optionLength = mean(options.values.map { Double(Grammar.tokens(in: $0).filter { Grammar.isWord($0.text) }.count) })
        let lengthLoad = unit((optionLength - 5) / 12)
        let span = passages.count > 1 ? 0.15 : lengths.count > 1 ? 0.09 : 0.0
        let logic = logicHint(in: excerpts)
        let extra = span + (exclusion ? 0.12 : 0) + (logic == nil ? 0 : 0.06)
        let matches = lengths.isEmpty ? [:] : compare(options, answer: letter, stem: stem, excerpts: excerpts)
        let correct = matches[letter]
        let rivals = matches.keys.sorted().filter { $0 != letter }.compactMap { matches[$0] }
        let rival = rivals.max { $0.ratio < $1.ratio }
        let qualifier = rivals.compactMap(\.qualifier).first
        let load: Double
        let interference: Double?
        if let correct {
            let rewrite = unit((0.65 - correct.ratio) / 0.60)
            load = unit(0.40 * typeLoad + 0.48 * rewrite + 0.12 * lengthLoad + extra)
            interference = rivals.map { rival in
                // A lone shared word is weaker evidence than several matches. No overlap gives no lexical bait.
                let support = min(1, Double(rival.hits.count) / 2)
                let advantage = unit((rival.ratio - correct.ratio + 0.10) / 0.45)
                let bait = 0.50 * rival.ratio + support * (0.38 * advantage + 0.12 * lengthLoad)
                return rival.qualifier == nil ? bait : max(bait, 0.85)
            }.max()
        } else {
            load = unit(0.75 * typeLoad + 0.25 * lengthLoad + extra)
            interference = nil
        }

        let detail: String
        if exclusion {
            detail = "题干要求反向选择，先排除原文支持的说法。"
        } else if let qualifier, correct != nil {
            detail = "两个选项用词接近，核对“\(qualifier)”限定的范围。"
        } else if let correct, let rival, rival.ratio > correct.ratio,
                  let keyword = rival.hits.max(by: { $0.count < $1.count }) {
            let hint = logic ?? (lengths.count > 1 ? "合看前后 \(lengths.count) 句再判断" : "核对原句中的主语和动作")
            detail = "干扰项也用到了“\(keyword)”。\(hint)。"
        } else if let logic {
            detail = logic + "。"
        } else if overview {
            detail = "需要综合全文，注意区分主旨和局部细节。"
        } else if passages.count > 1 {
            detail = "依据分布在 \(passages.count) 个段落，需要合并判断。"
        } else if lengths.count > 1 {
            detail = "要合看 \(lengths.count) 句原文，留意前后句的逻辑关系。"
        } else if longest >= 35 {
            detail = "定位句有 \(longest) 个词，先找主干，再核对修饰成分。"
        } else if lexical {
            detail = "需要结合上下文判断词义或指代。"
        } else if infer {
            detail = "涉及推断或态度判断，留意选项是否扩大了原意。"
        } else if let correct, correct.ratio < 0.30 {
            detail = correct.hits.isEmpty ? "正确项与定位句没有相同的关键词，留意同义改写。"
                : "正确项的 \(correct.count) 个关键词中只有 \(correct.hits.count) 个与定位句重合，留意改写。"
        } else if let keyword = correct?.hits.first {
            detail = "可从原文中的“\(keyword)”入手，核对选项的限定条件。"
        } else {
            detail = "每个选项平均约 \(Int(optionLength.rounded())) 词，注意比较限定条件。"
        }
        return Item(number: question.no, question: load, distractor: interference, sentenceLoad: sentenceLoad, detail: detail)
    }

    private static func unit(_ value: Double) -> Double { min(1, max(0, value)) }

    private static func mean(_ values: [Double]) -> Double {
        values.reduce(0, +) / Double(values.count)
    }
}
