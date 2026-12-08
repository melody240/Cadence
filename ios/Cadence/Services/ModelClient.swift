import Foundation
import NaturalLanguage

extension Client {
    func modelList(using model: ModelConnection?) async throws -> Models {
        guard let model else { return try await post(.models, .init(useServerDefault: true)) }
        struct Page: Decodable {
            struct Item: Decodable { let id: String }
            let data: [Item]
        }
        let page: Page = try await providerRequest(model, path: ["models"], timeout: 25)
        let ids = Set(page.data.map(\.id).filter { !$0.isEmpty && $0.count <= 160 })
        guard !ids.isEmpty else {
            throw ClientError.rejected("这个服务没有返回可用模型，可以手动填写模型名称。", nil, nil)
        }
        return Models(models: Array(ids.sorted().prefix(200)))
    }

    func analyze(_ sentence: String, using model: ModelConnection?) async throws -> Analysis {
        guard let model else { return try await post(.analyze, .init(sentence: sentence)) }
        let tokens = Grammar.tokens(in: sentence)
        var words: [String: [String]] = [:]
        for token in tokens where Grammar.isWord(token.text) {
            for entry in Library.shared.coreEntries(token.text) {
                if !(words[entry.word]?.contains(token.text) ?? false) {
                    words[entry.word, default: []].append(token.text)
                }
            }
        }
        let input: [String: Any] = [
            "sentence": sentence,
            "tokens": tokens.map { ["id": $0.id, "text": $0.text] },
            "coreVocabulary": words.keys.sorted().map { ["word": $0, "forms": words[$0, default: []]] }
        ]
        var prompt = Self.analysisPrompt
        let deadline = ContinuousClock.now.advanced(by: .seconds(75))
        for attempt in 0..<2 {
            let remaining = ContinuousClock.now.duration(to: deadline).components
            let timeout = Double(remaining.seconds) + Double(remaining.attoseconds) / 1e18
            guard timeout > 0 else { throw ClientError.timeout }
            do {
                let draft: AnalysisDraft = try await completion(
                    model, prompt: prompt, input: input, limit: 7000, timeout: timeout
                )
                return try draft.result(sentence: sentence, tokens: tokens, words: words)
            } catch ClientError.invalidResponse where attempt == 0 {
                prompt += "\n上次回复的 JSON 结构或标注无效。请重新核对分块起点、谓语与非谓语的编号，以及词条的 word 和 meaning，完整输出一次。"
            }
        }
        throw ClientError.invalidResponse
    }

    func translateWord(word: String, sentence: String, reading: ReadingContext?,
                       using model: ModelConnection?) async throws -> WordTranslation {
        guard let model else { return try await post(.word, .init(sentence: sentence, word: word, reading: reading)) }
        var input: [String: Any] = ["word": word, "sentence": sentence]
        if let reading {
            input["before"] = String(reading.before.suffix(420))
            input["after"] = Grammar.prefix(reading.after, utf16Limit: 420)
            let original = sentence as NSString
            if let offset = reading.offset, offset >= 0, offset <= original.length,
               word.utf16.count <= original.length - offset {
                let range = NSRange(location: offset, length: word.utf16.count)
                let selected = original.substring(with: range)
                if Grammar.key(selected) == Grammar.key(word) {
                    input["sentence"] = ["left": original.substring(to: offset), "selected": selected,
                                         "right": original.substring(from: NSMaxRange(range))]
                }
            }
        }
        let draft: WordDraft = try await completion(model, prompt: Self.wordPrompt, input: input, limit: 2200, timeout: 25)
        guard let lemma = Self.text(draft.lemma, upTo: 80), let partOfSpeech = Self.text(draft.partOfSpeech, upTo: 40),
              let meaning = Self.text(draft.meaning, upTo: 160), let usage = Self.text(draft.usage, upTo: 240) else {
            throw ClientError.invalidResponse
        }
        var examples: [Example]?
        if let raw = draft.examples, raw.count == 3 {
            let checked = raw.compactMap { example -> Example? in
                guard let text = Self.text(example.text, upTo: 600),
                      let translation = Self.text(example.translation, upTo: 600),
                      Self.containsWord(text, form: word, lemma: lemma) else { return nil }
                return Example(text: text, translation: translation)
            }
            let keys = Set(checked.map { Grammar.key($0.text) })
            if keys.count == 3, !keys.contains(Grammar.key(sentence)) { examples = checked }
        }
        return WordTranslation(lemma: lemma, partOfSpeech: partOfSpeech, meaning: meaning, usage: usage,
                               examples: examples, sentenceTranslation: Self.text(draft.sentenceTranslation, upTo: 2000))
    }

    func extractImage(_ image: String, instruction: String, using model: ModelConnection?) async throws -> ImageText {
        guard let model else { return try await post(.image, .init(image: image, instruction: instruction)) }
        let draft: ImageText = try await completion(
            model, prompt: Self.imagePrompt, input: ["instruction": instruction],
            image: image, limit: 2500, timeout: 55
        )
        let text = Grammar.clean(draft.text.replacingOccurrences(of: #"\p{Han}"#, with: "", options: .regularExpression))
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        guard text.range(of: "[A-Za-z]", options: .regularExpression) != nil else { throw ClientError.invalidResponse }
        return ImageText(text: text)
    }

    func searchExams(
        _ query: String,
        kind: String,
        category: String = "",
        year: Int? = nil,
        using model: ModelConnection?
    ) async throws -> Search {
        if let model {
            struct Keywords: Decodable { let keywords: [String] }
            let draft: Keywords = try await completion(
                model,
                prompt: "将考生的中英文回忆提炼为 4–12 个英文检索词或短语（面向英语六级、考研英语一、考研英语二真题），保留专有名词和有辨识度的细节，必要时加同义词。少量或无实质线索时可以少给或给空数组。只返回 JSON {\"keywords\":[\"term\"]}。",
                input: ["query": query], limit: 320, timeout: 15
            )
            let expansion = draft.keywords.prefix(24).compactMap { Self.text($0, upTo: 65) }
                .filter { $0.range(of: "[A-Za-z]", options: .regularExpression) != nil }.joined(separator: " ")
            let hits = await Task.detached(priority: .userInitiated) {
                Library.shared.search(query: query, kind: kind, category: category, year: year, expansion: expansion)
            }.value
            try Task.checkCancellation()
            return Search(hits: hits, assisted: !expansion.isEmpty, keywords: draft.keywords)
        }

        let cet6Kinds: Set<String> = ["", "仔细阅读", "长篇阅读", "选词填空", "听力"]
        let requestedCategory = category.isEmpty ? "all" : category
        let response: Search
        do {
            response = try await post(
                .exams,
                .init(action: "search", query: query, kind: kind, category: requestedCategory, year: year)
            )
        } catch let error as ClientError {
            // Backward compatibility when a deployed server only knows legacy CET-6 kinds.
            if !cet6Kinds.contains(kind), case .rejected = error {
                response = try await post(.exams, .init(action: "search", query: query, kind: "", category: "cet6"))
            } else {
                throw error
            }
        }

        let serverKeywords = (response.keywords ?? [])
            .compactMap { Self.text($0, upTo: 65) }
            .filter { $0.range(of: "[A-Za-z]", options: .regularExpression) != nil }
            .joined(separator: " ")
        let targetCat = ExamCategory(rawValue: category)

        // Every displayed hit must map to a verifiable local catalog entry matching active filters.
        let resolvedHits: [ExamHit] = await Task.detached(priority: .userInitiated) {
            if !serverKeywords.isEmpty {
                return Library.shared.search(
                    query: query,
                    kind: kind,
                    category: category,
                    year: year,
                    expansion: serverKeywords
                )
            }
            var verified: [ExamHit] = []
            var seen = Set<String>()
            for hit in response.hits {
                guard let meta = Library.shared.examMeta(for: hit.id) else { continue }
                if let targetCat, meta.category != targetCat { continue }
                if let year, year > 0, meta.year != year { continue }
                if !kind.isEmpty, meta.kind != kind { continue }
                if seen.insert(hit.id).inserted {
                    verified.append(ExamHit(
                        id: meta.id,
                        title: meta.title,
                        kind: meta.kind,
                        hints: hit.hints,
                        category: meta.category,
                        year: meta.year,
                        sourceName: meta.sourceName,
                        articleUrl: meta.articleUrl.isEmpty ? nil : meta.articleUrl,
                        answerUrl: meta.answerUrl.isEmpty ? nil : meta.answerUrl
                    ))
                }
            }
            let local = Library.shared.search(query: query, kind: kind, category: category, year: year)
            for item in local where seen.insert(item.id).inserted {
                verified.append(item)
            }
            return Array(verified.prefix(10))
        }.value

        return Search(hits: resolvedHits, assisted: response.assisted, keywords: response.keywords)
    }

    func examSummary(_ source: ExamDetail, id: String, using model: ModelConnection?) async throws -> Summary {
        let examTitle = ExamCategory.infer(from: id).fullTitle
        guard let model else { return try await post(.exams, .init(action: "summary", id: id)) }
        let draft: Summary = try await completion(
            model, prompt: "用一至两句自然中文概括这篇\(examTitle)真题原文，约 50–90 个汉字。说清主题和主要观点、发现或经过。只使用原文中的信息。返回 JSON {\"summary\":\"文章大意\"}。",
            input: ["paragraphs": source.paragraphs], limit: 600
        )
        guard let summary = Self.text(draft.summary, upTo: 360) else { throw ClientError.invalidResponse }
        return Summary(summary: summary)
    }

    func examTranslations(_ source: ExamDetail, id: String, using model: ModelConnection?) async throws -> Translations {
        guard let model else { return try await post(.exams, .init(action: "translation", id: id)) }
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.setLanguage(.english)
        let last = source.paragraphs.count - 1
        let parts = source.paragraphs.enumerated().map { i, paragraph -> (label: String, text: String, context: String) in
            if last == 0 { return ("首尾段", paragraph, "") }
            if i == 0 { return ("首段", paragraph, "") }
            if i == last { return ("尾段", paragraph, "") }
            tokenizer.string = paragraph
            guard !paragraph.isEmpty else { return ("第 \(i + 1) 段首句", paragraph, "") }
            let first = tokenizer.tokenRange(at: paragraph.startIndex)
            return ("第 \(i + 1) 段首句", String(paragraph[first]), String(paragraph[first.upperBound...]))
        }
        struct Draft: Decodable {
            struct Item: Decodable { let i: Int; let zh: String }
            let items: [Item]
        }
        let draft: Draft = try await completion(
            model, prompt: Self.translationBrief + """
            这些段落按原文顺序排列。先通读材料，再逐项翻译 source。contextAfter 只用于理解。每个 i 出现一次，返回 JSON {"items":[{"i":0,"zh":"中文译文"}]}。
            """, input: parts.enumerated().map { ["i": $0, "source": $1.text, "contextAfter": $1.context] }, limit: 3600
        )
        let items = draft.items.sorted { $0.i < $1.i }
        guard items.count == parts.count else { throw ClientError.invalidResponse }
        return Translations(parts: try items.enumerated().map { i, item in
            guard i == item.i, let zh = Self.text(item.zh, upTo: 6000) else { throw ClientError.invalidResponse }
            return ExamTranslation(label: parts[i].label, source: Grammar.clean(parts[i].text), zh: zh)
        })
    }

    func examLesson(_ source: ExamDetail, id: String, number: Int, using model: ModelConnection?) async throws -> ExamLesson {
        let examTitle = ExamCategory.infer(from: id).fullTitle
        guard let model else { return try await post(.exams, .init(action: "question", id: id, no: number)) }
        guard source.answersStatus != "unavailable", let question = source.questions.first(where: { $0.no == number }),
              !question.answer.isEmpty, !question.stem.isEmpty || !question.reason.isEmpty || !(question.notes?.quote.isEmpty ?? true) else {
            throw ClientError.rejected("来源暂缺可核对的题目和答案。", nil, nil)
        }
        let evidence = Self.evidence(for: question, in: source.paragraphs)
        let overview = question.location?.status == "overview"
        let canExplain = overview || !evidence.isEmpty
        let letters = Set(question.options.compactMap { option -> String? in
            guard let first = Grammar.clean(option).first, "ABCD".contains(first) else { return nil }
            return String(first)
        })
        let missing = letters.filter { question.optionMeanings?[$0] == nil }.sorted()
        let draft: LessonDraft = try await completion(
            model, prompt: """
            用简洁中文讲解这道\(examTitle)真题。no 和 answer 必须对应给定题号和参考答案。meaning 概括题干，optionMeanings 只翻译 missingLetters 指定的原始选项。reason 说明证据如何支持答案，language 点出影响理解的词句，trap 解释真实干扰项。只依据 evidence 或 wholePassage 解释答案，两者为空时后三栏留空。返回 JSON {"no":46,"answer":"A","meaning":"题意","optionMeanings":{},"language":"","reason":"","trap":""}。
            """, input: [
                "kind": source.kind, "no": number, "answer": question.answer, "stem": question.stem,
                "options": question.options, "missingLetters": missing, "evidence": evidence.map { $0.joined(separator: " … ") },
                "wholePassage": overview ? source.paragraphs : [], "sourceReason": canExplain ? question.reason : ""
            ] as [String: Any], limit: 2200
        )
        let rawMeanings = draft.optionMeanings ?? [:]
        let meanings = rawMeanings.reduce(into: [String: String]()) { acc, pair in
            let key = Grammar.clean(pair.key).uppercased()
            if letters.contains(key), let cleaned = Self.text(pair.value, upTo: 1200) {
                acc[key] = cleaned
            }
        }
        let draftReason = Grammar.clean(draft.reason ?? "")
        let draftTrap = Grammar.clean(draft.trap ?? "")
        guard draft.no.value == number,
              Grammar.clean(draft.answer).uppercased() == Grammar.clean(question.answer).uppercased(),
              let meaning = Self.text(draft.meaning, upTo: 1200),
              missing.allSatisfy({ meanings[$0] != nil }),
              !canExplain || Self.text(draftReason, upTo: 1200) != nil else { throw ClientError.invalidResponse }
        return ExamLesson(meaning: meaning, quote: evidence.first?.first ?? "",
                          reason: canExplain ? draftReason : "", trap: canExplain ? draftTrap : "", optionMeanings: meanings)
    }

    func examRating(_ source: ExamDetail, id: String, using model: ModelConnection?) async throws -> Rating {
        guard let model else { return try await post(.exams, .init(action: "analysis", id: id, ratingOnly: true)) }
        let insufficient = Rating(rating: ExamRating(level: "证据不足", reason: "可核对的原文、题目或答案材料不足，暂无法评定本篇难度。",
                                                     numbers: [], dimensions: nil, metrics: nil, source: "rules"))
        let objective = Self.assessObjectiveDifficulty(source)
        guard objective.sufficient else { return insufficient }
        let questions = objective.eligibleQuestions
        let validNumbers = Set(questions.map(\.no))

        let questionData: [[String: Any]] = questions.map {
            var item: [String: Any] = [
                "no": $0.no,
                "stem": $0.stem.isEmpty ? ($0.notes?.quote ?? "") : $0.stem,
                "type": $0.type,
                "answer": $0.answer,
                "options": $0.options,
                "reason": $0.reason,
                "trap": $0.trap,
                "evidence": Self.evidence(for: $0, in: source.paragraphs)
            ]
            if let status = $0.location?.status {
                item["scope"] = status
            }
            return item
        }
        let bank = (source.wordBank ?? []).map { ["letter": $0.letter, "word": $0.word, "partsOfSpeech": $0.partsOfSpeech] as [String: Any] }
        var input: [String: Any] = [
            "kind": source.kind,
            "languageGrade": source.cefr,
            "objectiveMetrics": objective.promptContext,
            "paragraphs": source.paragraphs,
            "questions": questionData,
            "wordBank": bank
        ]
        if let review = source.review?.text, !review.isEmpty {
            input["review"] = review
        }

        let examTitle = ExamCategory.infer(from: id).fullTitle
        let taskRule: String
        switch source.kind {
        case "听力":
            taskRule = "听辨信号、转折、说话者态度、选项长度与改写跨度。没有音频测量时不要声称语速快。"
        case "长篇阅读":
            taskRule = "重点评估：1）题干与正解段的同义改写跨度（是否缺显性专名/数字锚点或属弱锚点概括）；2）多段关键词碰撞程度（有多少干扰段与题干共享关键词）；3）段落数与长文扫描负荷。"
        case "选词填空", "完形填空":
            taskRule = "词性槽位竞争密度（同词性词越多越难排除）、低频实词比例、固定搭配和跨句语境。"
        case "新题型":
            taskRule = "篇章衔接逻辑、指代回指线索、段首尾过渡及干扰段迷惑度。"
        case "英译汉":
            taskRule = "长难句切分深度、词义引申、语序调整与中文表达准确度。"
        default:
            taskRule = "重点评估：1）长难句与低频词带来的阅读阻力；2）题干与正确选项的同义改写/推断跨度；3）干扰项借用原文词拼凑诱饵和偷换概念的隐蔽度。"
        }

        var prompt = """
        你是熟悉\(examTitle)真题难度的教研老师。参考答案的题号和选项已核对，只解释给定答案。请在“\(examTitle)同类题型内部”相对比较本篇试题难度，不要因为文章体裁正式或标了 C1 就一律评为偏难/很难（CEFR 仅作语言背景）。严格按本题型关注：\(taskRule)

        评级标尺（一至五星依次对应：容易、较易、中等、偏难、很难）：
        - 容易（1星）：行文流畅、句式偏短，多数题可直接定位或浅改写命中，干扰项极易排除。
        - 较易（2星）：局部有长句或生词，但核心设问直接，仅 1 题左右需要细辨。
        - 中等（3星）：\(examTitle)标准平均难度，存在常规长难句、同义改写与一定干扰项/弱干扰段。
        - 偏难（4星）：长难句或抽象概念密集，且多道题存在较强同义改写跨度、原文原词拼凑诱饵或多段关键词碰撞。
        - 很难（5星）：文本理解门槛高且核心题需跨句/跨段深度推断，干扰项极具迷惑性。
        只有在原文或题目缺失、完全无法判断时才选“证据不足”。

        请参考输入里的 objectiveMetrics 先独立分析再打分，只返回 JSON：
        {"rating":{"observations":"一句话指出最影响难度的点","dimensions":{"language":3,"question":3,"distractor":3},"reason":"只写可由原题核对的具体观察，注明第几题，不要用星数或整篇难易词，65汉字以内","numbers":[46],"level":"容易|较易|中等|偏难|很难|证据不足"}}
        要求：dimensions 每项为 1 到 5 的数字；numbers 仅填写最能体现难度的 1 到 3 个实际题号整数。
        """

        let deadline = ContinuousClock.now.advanced(by: .seconds(65))
        for attempt in 0..<2 {
            let remaining = ContinuousClock.now.duration(to: deadline).components
            let timeout = Double(remaining.seconds) + Double(remaining.attoseconds) / 1e18
            guard timeout > 0 else { throw ClientError.timeout }
            do {
                let draft: RatingEnvelopeDraft = try await completion(
                    model, prompt: prompt, input: input, limit: 1600, timeout: timeout
                )
                let parsed = try Self.parseRatingDraft(draft.payload, validNumbers: validNumbers)
                let calibrated = Self.calibrateExamRating(source, objective: objective, model: parsed)
                return Rating(rating: calibrated)
            } catch ClientError.invalidResponse where attempt == 0 {
                prompt += "\n上次回复的 JSON 缺少 level、reason 或有效题号。请严格返回单个 JSON 对象 {\"rating\":{\"level\":\"中等\",\"reason\":\"具体依据\",\"numbers\":[题号],\"dimensions\":{\"language\":3,\"question\":3,\"distractor\":3}}}，numbers 只填 1-3 个输入中的题号整数。"
            }
        }
        throw ClientError.invalidResponse
    }

    static func containsWord(_ example: String, form: String, lemma: String) -> Bool {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = example
        tokenizer.setLanguage(.english)
        let tagger = NLTagger(tagSchemes: [.lemma])
        tagger.string = example
        tagger.setLanguage(.english, range: example.startIndex..<example.endIndex)
        let words = tokenizer.tokens(for: example.startIndex..<example.endIndex)
        let accepted = [form, lemma].map { Grammar.key($0).split(separator: " ").map(String.init) }
        let forms = words.map { Grammar.key(String(example[$0])) }
        let lemmas = words.map { range in
            let lemma = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lemma).0?.rawValue
            return Grammar.key(lemma ?? String(example[range]))
        }
        for variant in accepted where !variant.isEmpty && variant.count <= words.count {
            for start in 0...(words.count - variant.count) {
                let end = start + variant.count
                if variant.indices.allSatisfy({ index in
                    let wordIndex = start + index
                    let base = variant[index]
                    return forms[wordIndex] == base || lemmas[wordIndex] == base || regularInflections(of: base).contains(forms[wordIndex])
                }) {
                    return true
                }
                if Grammar.key(String(example[words[start].lowerBound..<words[end - 1].upperBound])) == variant.joined(separator: " ") {
                    return true
                }
            }
        }
        return false
    }
}

private extension Client {
    struct Envelope: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { let content, refusal: String? }
            let message: Message
            let finish_reason: String?
        }
        let choices: [Choice]
    }

    struct AnalysisDraft: Decodable {
        struct Chunk: Decodable {
            let start: Int
            let label, subject, predicate, object, translation, note: String
        }
        let translation, grammarTip: String
        let predicates, connectors, nonFinite: [Int]
        let clauses: [Chunk]
        let vocabulary: [Definition]

        func result(sentence: String, tokens: [Token], words: [String: [String]]) throws -> Analysis {
            guard let translation = Client.text(translation, upTo: 2000),
                  let tip = Client.text(grammarTip, upTo: 600), (1...24).contains(clauses.count),
                  predicates.count <= 120, connectors.count <= 100, nonFinite.count <= 100 else {
                throw ClientError.invalidResponse
            }
            let parts = try clauses.enumerated().map { i, chunk in
                guard let label = Client.text(chunk.label, upTo: 40),
                      let translated = Client.text(chunk.translation, upTo: 2000),
                      [chunk.subject, chunk.predicate, chunk.object].allSatisfy({ $0.count <= 180 }),
                      chunk.note.count <= 240 else { throw ClientError.invalidResponse }
                return ClausePart(start: chunk.start, end: i + 1 < clauses.count ? clauses[i + 1].start : tokens.count,
                                  label: label, subject: chunk.subject, predicate: chunk.predicate, object: chunk.object,
                                  translation: clauses.count == 1 && tokens.count >= 30 ? translation : translated, note: chunk.note)
            }
            for item in vocabulary {
                guard Client.text(item.word, upTo: 80) != nil, Client.text(item.meaning, upTo: 100) != nil else {
                    throw ClientError.invalidResponse
                }
            }
            let definitions = words.keys.sorted().compactMap { word in
                vocabulary.first { Grammar.key($0.word) == Grammar.key(word) }
                    .map { Definition(word: word, meaning: Grammar.clean($0.meaning)) }
            }
            return try Analysis(sentence: sentence, translation: translation, grammarTip: tip, tokens: tokens,
                                predicates: predicates, connectors: connectors, nonFinite: nonFinite,
                                clauses: parts, vocabulary: definitions).validated(for: sentence)
        }
    }

    struct WordDraft: Decodable {
        let lemma, partOfSpeech, meaning, usage: String
        let sentenceTranslation: String?
        let examples: [Example]?

        enum CodingKeys: CodingKey { case lemma, partOfSpeech, meaning, usage, sentenceTranslation, examples }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            lemma = try values.decode(String.self, forKey: .lemma)
            partOfSpeech = try values.decode(String.self, forKey: .partOfSpeech)
            meaning = try values.decode(String.self, forKey: .meaning)
            usage = try values.decode(String.self, forKey: .usage)
            sentenceTranslation = try? values.decode(String.self, forKey: .sentenceTranslation)
            examples = try? values.decode([Example].self, forKey: .examples)
        }
    }

    struct FlexibleInt: Decodable {
        let value: Int

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let intValue = try? container.decode(Int.self) {
                value = intValue
                return
            }
            if let doubleValue = try? container.decode(Double.self), doubleValue.isFinite {
                let rounded = doubleValue.rounded()
                if abs(doubleValue - rounded) < 1e-6 {
                    value = Int(rounded)
                    return
                }
            }
            if let str = try? container.decode(String.self) {
                let cleaned = Grammar.clean(str)
                if let direct = Int(cleaned) {
                    value = direct
                    return
                }
                if let range = cleaned.range(of: #"\d+"#, options: .regularExpression),
                   let extracted = Int(cleaned[range]) {
                    value = extracted
                    return
                }
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected integer")
        }
    }

    struct FlexibleNumber: Decodable {
        let value: Double

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let doubleValue = try? container.decode(Double.self), doubleValue.isFinite {
                value = doubleValue
                return
            }
            if let intValue = try? container.decode(Int.self) {
                value = Double(intValue)
                return
            }
            if let str = try? container.decode(String.self) {
                let cleaned = Grammar.clean(str)
                if let direct = Double(cleaned), direct.isFinite {
                    value = direct
                    return
                }
                if let range = cleaned.range(of: #"\d+(?:\.\d+)?"#, options: .regularExpression),
                   let extracted = Double(cleaned[range]), extracted.isFinite {
                    value = extracted
                    return
                }
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected number")
        }
    }

    struct RatingDraftPayload: Decodable {
        struct FlexibleDimensions: Decodable {
            let language: FlexibleNumber?
            let question: FlexibleNumber?
            let distractor: FlexibleNumber?

            enum CodingKeys: CodingKey { case language, question, distractor }

            init(from decoder: Decoder) throws {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                language = try? values.decode(FlexibleNumber.self, forKey: .language)
                question = try? values.decode(FlexibleNumber.self, forKey: .question)
                distractor = try? values.decode(FlexibleNumber.self, forKey: .distractor)
            }
        }

        let level: String?
        let reason: String?
        let observations: String?
        let numbers: [FlexibleInt]?
        let dimensions: FlexibleDimensions?

        enum CodingKeys: CodingKey { case level, reason, observations, numbers, dimensions }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            level = try? values.decode(String.self, forKey: .level)
            reason = try? values.decode(String.self, forKey: .reason)
            observations = try? values.decode(String.self, forKey: .observations)
            numbers = try? values.decode([FlexibleInt].self, forKey: .numbers)
            dimensions = try? values.decode(FlexibleDimensions.self, forKey: .dimensions)
        }
    }

    struct RatingEnvelopeDraft: Decodable {
        let payload: RatingDraftPayload

        enum CodingKeys: CodingKey { case rating }

        init(from decoder: Decoder) throws {
            if let keyed = try? decoder.container(keyedBy: CodingKeys.self),
               let nested = try? keyed.decode(RatingDraftPayload.self, forKey: .rating),
               nested.level != nil || nested.reason != nil {
                payload = nested
                return
            }
            payload = try RatingDraftPayload(from: decoder)
        }
    }

    struct ParsedModelRating {
        let level: String
        let reason: String
        let numbers: [Int]
        let dimensions: ExamRating.Dimensions?
    }

    struct ObjectiveDifficulty {
        let sufficient: Bool
        let isComplete: Bool
        let eligibleQuestions: [ExamQuestion]
        let baselineScore: Int
        let baselineLevel: String
        let dimensions: ExamRating.Dimensions
        let metrics: [ExamRating.Metric]
        let promptContext: [String: Any]
        let wordCount: Int
        let avgSentenceWords: Double
    }

    struct LessonDraft: Decodable {
        let no: FlexibleInt
        let answer, meaning: String
        let reason, trap: String?
        let optionMeanings: [String: String]?

        enum CodingKeys: CodingKey { case no, answer, meaning, reason, trap, optionMeanings }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            no = try values.decode(FlexibleInt.self, forKey: .no)
            answer = try values.decode(String.self, forKey: .answer)
            meaning = try values.decode(String.self, forKey: .meaning)
            reason = try? values.decode(String.self, forKey: .reason)
            trap = try? values.decode(String.self, forKey: .trap)
            optionMeanings = try? values.decode([String: String].self, forKey: .optionMeanings)
        }
    }

    static func text(_ value: String?, upTo limit: Int) -> String? {
        guard let value else { return nil }
        let clean = Grammar.clean(value)
        return !clean.isEmpty && clean.count <= limit ? clean : nil
    }

    // The system lemmatizer can leave inflected words unchanged, especially in short examples.
    static func regularInflections(of base: String) -> Set<String> {
        guard !base.isEmpty, base.utf8.allSatisfy({ (97...122).contains($0) }) else { return [] }
        let stem = String(base.dropLast())
        if base.hasSuffix("e") {
            return [base + "s", base + "d", stem + "ing"]
        }
        if base.hasSuffix("y"), let previous = stem.last, !"aeiou".contains(previous) {
            return [stem + "ies", stem + "ied", base + "ing"]
        }
        let plural = ["s", "x", "z", "sh", "ch", "o"].contains { base.hasSuffix($0) } ? base + "es" : base + "s"
        var forms: Set<String> = [plural, base + "ed", base + "ing"]
        if let final = base.last, let previous = stem.last, "bdfgklmnprst".contains(final), "aeiou".contains(previous) {
            forms.insert(base + String(final) + "ed")
            forms.insert(base + String(final) + "ing")
        }
        return forms
    }

    static func evidence(for question: ExamQuestion, in paragraphs: [String]) -> [[String]] {
        (question.location?.paragraphs ?? []).compactMap { entry in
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

    static let difficultyLevels = ["容易", "较易", "中等", "偏难", "很难"]

    static func normalizeDifficultyLevel(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let cleaned = Grammar.clean(raw)
        guard !cleaned.isEmpty else { return nil }
        if cleaned == "证据不足" || difficultyLevels.contains(cleaned) { return cleaned }
        if cleaned.contains("证据不足") { return "证据不足" }
        for level in difficultyLevels where cleaned.contains(level) {
            return level
        }
        if cleaned.contains("5星") || cleaned.contains("五星") { return "很难" }
        if cleaned.contains("4星") || cleaned.contains("四星") { return "偏难" }
        if cleaned.contains("3星") || cleaned.contains("三星") { return "中等" }
        if cleaned.contains("2星") || cleaned.contains("二星") || cleaned.contains("两星") { return "较易" }
        if cleaned.contains("1星") || cleaned.contains("一星") { return "容易" }
        return nil
    }

    static func clamp(_ value: Double, min lower: Double, max upper: Double) -> Double {
        Swift.max(lower, Swift.min(upper, value))
    }

    static func scoreToDifficultyLevel(_ score: Int) -> String {
        switch score {
        case ..<30: "容易"
        case ..<45: "较易"
        case ..<62: "中等"
        case ..<78: "偏难"
        default: "很难"
        }
    }

    static func difficultyLevelToScore(_ level: String) -> Double {
        switch level {
        case "容易": 20
        case "较易": 37.5
        case "中等": 53.5
        case "偏难": 70
        case "很难": 88
        default: 53.5
        }
    }

    static func truncateReason(_ raw: String, limit: Int = 320) -> String {
        let cleaned = Grammar.clean(raw)
        guard cleaned.count > limit else { return cleaned }
        let prefix = String(cleaned.prefix(limit))
        if let punct = prefix.lastIndex(where: { "。！？；".contains($0) }),
           prefix.distance(from: prefix.startIndex, to: punct) >= limit / 2 {
            return String(prefix[...punct])
        }
        return String(cleaned.prefix(limit - 1)) + "…"
    }

    static func parseRatingDraft(_ draft: RatingDraftPayload, validNumbers: Set<Int>) throws -> ParsedModelRating {
        guard let level = normalizeDifficultyLevel(draft.level) else {
            throw ClientError.invalidResponse
        }
        if level == "证据不足" {
            return ParsedModelRating(level: "证据不足", reason: "", numbers: [], dimensions: nil)
        }
        let rawReason = Grammar.clean(draft.reason ?? "")
        let fallbackReason = Grammar.clean(draft.observations ?? "")
        let chosenReason = !rawReason.isEmpty ? rawReason : fallbackReason
        guard !chosenReason.isEmpty else { throw ClientError.invalidResponse }
        let reason = truncateReason(chosenReason, limit: 320)

        var seen = Set<Int>()
        var numbers: [Int] = []
        for item in draft.numbers ?? [] where validNumbers.contains(item.value) {
            if seen.insert(item.value).inserted {
                numbers.append(item.value)
            }
        }
        if numbers.isEmpty {
            let regex = try? NSRegularExpression(pattern: #"(?:第\s*(\d{1,3})\s*题|\b(\d{1,2})\b)"#)
            let ns = reason as NSString
            let matches = regex?.matches(in: reason, range: NSRange(location: 0, length: ns.length)) ?? []
            for match in matches {
                let r1 = match.range(at: 1)
                let r2 = match.range(at: 2)
                let chosen = r1.location != NSNotFound ? r1 : r2
                guard chosen.location != NSNotFound, let no = Int(ns.substring(with: chosen)),
                      validNumbers.contains(no) else { continue }
                if seen.insert(no).inserted {
                    numbers.append(no)
                }
            }
        }
        let cappedNumbers = Array(numbers.prefix(3))

        var dimensions: ExamRating.Dimensions?
        if let d = draft.dimensions, let lang = d.language?.value, let quest = d.question?.value,
           lang > 0, quest > 0 {
            let dist = d.distractor.flatMap { $0.value > 0 ? clamp($0.value, min: 1, max: 5) : nil }
            dimensions = ExamRating.Dimensions(
                language: clamp(lang, min: 1, max: 5),
                question: clamp(quest, min: 1, max: 5),
                distractor: dist
            )
        }
        return ParsedModelRating(level: level, reason: reason, numbers: cappedNumbers, dimensions: dimensions)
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

    private static func contentTokens(in text: String) -> [String] {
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

    private static func tokenOverlapRatio(_ source: [String], in target: Set<String>) -> Double {
        let unique = Set(source)
        guard !unique.isEmpty else { return 0 }
        let hits = unique.reduce(0) { $0 + (target.contains($1) ? 1 : 0) }
        return Double(hits) / Double(unique.count)
    }

    private static func answerLetter(of answer: String) -> String? {
        let cleaned = Grammar.clean(answer).uppercased()
        guard let first = cleaned.first, first >= "A", first <= "Z" else { return nil }
        return String(first)
    }

    static func assessObjectiveDifficulty(_ source: ExamDetail) -> ObjectiveDifficulty {
        let eligible = source.questions.filter { question in
            !Grammar.clean(question.answer).isEmpty &&
                (!Grammar.clean(question.stem).isEmpty || !Grammar.clean(question.notes?.quote ?? "").isEmpty)
        }.sorted { $0.no < $1.no }

        let expectedByKind = ["仔细阅读": 5, "阅读理解": 5, "新题型": 5, "长篇阅读": 10, "选词填空": 10, "完形填空": 20]
        let expected = source.expectedQuestionCount
            ?? expectedByKind[source.kind]
            ?? (source.kind == "听力" && eligible.count >= 2 ? eligible.count : nil)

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

        let sentenceTokenizer = NLTokenizer(unit: .sentence)
        sentenceTokenizer.setLanguage(.english)
        var sentenceLengths: [Int] = []
        for para in cleanedParagraphs {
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
        let sentenceCount = sentenceLengths.count
        let avgSentenceWords = sentenceCount > 0 ? Double(sentenceLengths.reduce(0, +)) / Double(sentenceCount) : 0
        let longSentenceRatio = sentenceCount > 0 ? Double(sentenceLengths.filter { $0 >= 25 }.count) / Double(sentenceCount) : 0

        let clauseCueRegex = try? NSRegularExpression(
            pattern: #"[,;:]|\b(?:which|although|though|whereas|while|despite|unless|whether|because|since|whose|whom|provided|notwithstanding)\b"#,
            options: .caseInsensitive
        )
        let clauseCueCount = clauseCueRegex?.numberOfMatches(in: fullText, range: NSRange(location: 0, length: (fullText as NSString).length)) ?? 0
        let clauseDensity = sentenceCount > 0 ? Double(clauseCueCount) / Double(sentenceCount) : 0

        let uniqueContent = Set(contentTokens(in: fullText))
        let weightedHard = uniqueContent.reduce(0.0) { $0 + Library.shared.wordHardnessWeight($1) }
        let hardLexRatio = uniqueContent.isEmpty ? 0 : weightedHard / Double(uniqueContent.count)

        let sentScore = clamp((avgSentenceWords - 13.5) / 14.5, min: 0, max: 1)
        let longScore = clamp((longSentenceRatio - 0.08) / 0.46, min: 0, max: 1)
        let clauseScore = clamp((clauseDensity - 0.75) / 1.15, min: 0, max: 1)
        let lexScore = clamp((hardLexRatio - 0.09) / 0.16, min: 0, max: 1)
        let languageScore = Int((100.0 * (0.30 * sentScore + 0.25 * longScore + 0.15 * clauseScore + 0.30 * lexScore)).rounded())

        let sufficient = source.answersStatus != "unavailable"
            && allWordCount > 0
            && sentenceCount > 0
            && expected != nil
            && eligible.count > (expected ?? 0) / 2
            && eligible.count <= (expected ?? 0)
        let isComplete = sufficient && eligible.count == expected

        var metrics: [ExamRating.Metric] = [
            ExamRating.Metric(
                label: "均句长 / 长难句",
                detail: "均句长 \(String(format: "%.1f", avgSentenceWords)) 词，25 词以上长句占 \(Int((longSentenceRatio * 100).rounded()))%"
            ),
            ExamRating.Metric(
                label: "词汇负荷",
                detail: "低频与超纲实词占比 \(Int((hardLexRatio * 100).rounded()))%"
            )
        ]

        let passageTokenSet = uniqueContent
        var questionScore = Double(languageScore)
        var distractorScore: Double? = nil

        let inferRegex = try? NSRegularExpression(
            pattern: #"推断|推理|隐含|态度|作者|意图|目的|主旨|标题|推论|\b(?:infer|imply|suggest|attitude|tone|purpose|mainly\s+(?:about|discuss|concern)|best\s+title|conclude|most\s+likely)\b"#,
            options: .caseInsensitive
        )
        func isInferQuestion(_ q: ExamQuestion) -> Bool {
            let text = q.type + " " + q.stem
            return (inferRegex?.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil)
        }

        if source.kind == "长篇阅读" {
            let paragraphSets = cleanedParagraphs.map { Set(contentTokens(in: $0)) }
            var rewriteValues: [Double] = []
            var collisionValues: [Double] = []
            for q in eligible {
                let stemTokens = contentTokens(in: q.stem)
                guard !stemTokens.isEmpty else { continue }
                let letter = answerLetter(of: q.answer)
                let answerIndex = letter.flatMap { ch -> Int? in
                    guard let ascii = ch.unicodeScalars.first?.value, ascii >= 65 else { return nil }
                    let idx = Int(ascii - 65)
                    return paragraphSets.indices.contains(idx) ? idx : nil
                }
                if let idx = answerIndex {
                    let directOverlap = tokenOverlapRatio(stemTokens, in: paragraphSets[idx])
                    rewriteValues.append(clamp((0.55 - directOverlap) / 0.45, min: 0, max: 1))
                    let decoys = paragraphSets.indices.filter { $0 != idx && tokenOverlapRatio(stemTokens, in: paragraphSets[$0]) >= 0.22 }.count
                    collisionValues.append(clamp(Double(decoys) / 4.0, min: 0, max: 1))
                }
            }
            let avgRewrite = rewriteValues.isEmpty ? 0.5 : rewriteValues.reduce(0, +) / Double(rewriteValues.count)
            let avgCollision = collisionValues.isEmpty ? 0.45 : collisionValues.reduce(0, +) / Double(collisionValues.count)
            questionScore = (avgRewrite * 100).rounded()
            distractorScore = (avgCollision * 100).rounded()
            metrics.append(ExamRating.Metric(label: "改写跨度", detail: avgRewrite >= 0.62 ? "题干多用同义改写，直配词较少" : avgRewrite >= 0.42 ? "部分题干存在同义替换" : "多数题干可借显性关键词定位"))
            metrics.append(ExamRating.Metric(label: "多段关键词碰撞", detail: avgCollision >= 0.55 ? "多段共享题干高频词，干扰段明显" : "段落主题区分度较清晰"))
        } else if source.kind == "选词填空" {
            let bank = source.wordBank ?? []
            let posCounts = bank.reduce(into: [String: Int]()) { acc, entry in
                for pos in Set(entry.partsOfSpeech) where !pos.isEmpty {
                    acc[pos, default: 0] += 1
                }
            }
            let avgCompetition = posCounts.isEmpty ? 0.0 : Double(posCounts.values.reduce(0, +)) / Double(posCounts.count)
            questionScore = clamp(Double(languageScore) * 0.7 + 20.0, min: 15, max: 95)
            if bank.count >= 15, bank.allSatisfy({ !$0.partsOfSpeech.isEmpty }), avgCompetition > 0 {
                distractorScore = (clamp((avgCompetition - 2.0) / 3.5, min: 0, max: 1) * 100).rounded()
                metrics.append(ExamRating.Metric(label: "词性竞争", detail: "同词性平均约 \(String(format: "%.1f", avgCompetition)) 个候选词"))
            }
        } else {
            var qScores: [Double] = []
            var dScores: [Double] = []
            var inferCount = 0
            for q in eligible {
                let infer = isInferQuestion(q)
                if infer { inferCount += 1 }
                let letter = answerLetter(of: q.answer)
                let answerOption = letter.flatMap { l in q.options.first { Grammar.clean($0).uppercased().hasPrefix(l + ".") } }
                let wrongOptions = letter.map { l in q.options.filter { !Grammar.clean($0).uppercased().hasPrefix(l + ".") } } ?? []
                let ev = Self.evidence(for: q, in: source.paragraphs).flatMap { $0 }.joined(separator: " ")
                let evSet = ev.isEmpty ? passageTokenSet : Set(contentTokens(in: ev))
                let rewrite = answerOption.map { clamp((0.58 - tokenOverlapRatio(contentTokens(in: $0), in: evSet)) / 0.48, min: 0, max: 1) } ?? 0.5
                let typeWeight = infer ? 0.85 : 0.35
                qScores.append(0.45 * typeWeight + 0.55 * rewrite)
                if !wrongOptions.isEmpty {
                    let bait = wrongOptions.map { tokenOverlapRatio(contentTokens(in: $0), in: passageTokenSet) }.max() ?? 0
                    dScores.append(clamp((bait - 0.15) / 0.50, min: 0, max: 1))
                }
            }
            questionScore = qScores.isEmpty ? Double(languageScore) : ((qScores.reduce(0, +) / Double(qScores.count)) * 100).rounded()
            if !dScores.isEmpty {
                distractorScore = ((dScores.reduce(0, +) / Double(dScores.count)) * 100).rounded()
            }
            metrics.append(ExamRating.Metric(
                label: "设问与改写",
                detail: "推断/主旨类 \(inferCount)/\(eligible.count) 题，覆盖 \(eligible.count) 道可核对题"
            ))
        }

        let weights: (Double, Double, Double) = source.kind == "长篇阅读" ? (0.25, 0.35, 0.40) : (0.36, 0.34, 0.30)
        let dWeight = distractorScore == nil ? 0 : weights.2
        let baselineScore = Int((
            (weights.0 * Double(languageScore) + weights.1 * questionScore + dWeight * (distractorScore ?? 0))
                / (weights.0 + weights.1 + dWeight)
        ).rounded())
        let baselineLevel = scoreToDifficultyLevel(baselineScore)
        func toFive(_ score: Double) -> Double {
            ((1.0 + clamp(score, min: 0, max: 100) / 100.0 * 4.0) * 10.0).rounded() / 10.0
        }
        let dims = ExamRating.Dimensions(
            language: toFive(Double(languageScore)),
            question: toFive(questionScore),
            distractor: distractorScore.map(toFive)
        )
        let promptContext: [String: Any] = [
            "wordCount": allWordCount,
            "paragraphCount": source.paragraphs.count,
            "avgSentenceWords": (avgSentenceWords * 10).rounded() / 10,
            "longSentenceRatio": (longSentenceRatio * 100).rounded() / 100,
            "hardVocabularyRatio": (hardLexRatio * 100).rounded() / 100
        ]
        return ObjectiveDifficulty(
            sufficient: sufficient,
            isComplete: isComplete,
            eligibleQuestions: eligible,
            baselineScore: baselineScore,
            baselineLevel: baselineLevel,
            dimensions: dims,
            metrics: metrics,
            promptContext: promptContext,
            wordCount: allWordCount,
            avgSentenceWords: (avgSentenceWords * 10).rounded() / 10
        )
    }

    static func calibrateExamRating(_ source: ExamDetail, objective: ObjectiveDifficulty, model: ParsedModelRating) -> ExamRating {
        let abstained = model.level == "证据不足"
        if !objective.sufficient || (abstained && !objective.isComplete) {
            return ExamRating(
                level: "证据不足",
                reason: "可核对的原文、题目或答案材料不足，暂无法评定本篇难度。",
                numbers: [],
                dimensions: nil,
                metrics: nil,
                source: "rules"
            )
        }

        let dWeight = objective.dimensions.distractor == nil ? 0.0 : 0.30
        let dimScore: Double
        if !abstained, let dims = model.dimensions {
            let modelDist = dims.distractor ?? objective.dimensions.distractor ?? 3.0
            let weighted = (dims.language * 0.34 + dims.question * 0.36 + modelDist * dWeight) / (0.70 + dWeight)
            dimScore = (weighted - 1.0) * 25.0
        } else {
            dimScore = difficultyLevelToScore(model.level)
        }
        let semanticScore = (0.65 * dimScore + 0.35 * difficultyLevelToScore(model.level)).rounded()
        let blendedScore = abstained
            ? objective.baselineScore
            : Int((0.55 * Double(objective.baselineScore) + 0.45 * semanticScore).rounded())

        let baseIdx = difficultyLevels.firstIndex(of: objective.baselineLevel) ?? 2
        let rawIdx = difficultyLevels.firstIndex(of: scoreToDifficultyLevel(blendedScore)) ?? baseIdx
        let clampedIdx = max(0, min(difficultyLevels.count - 1, max(baseIdx - 1, min(baseIdx + 1, rawIdx))))
        let finalLevel = difficultyLevels[clampedIdx]

        let fallbackReason = "原文共 \(objective.wordCount) 词，平均每句 \(String(format: "%.1f", objective.avgSentenceWords)) 词。本次评级覆盖 \(objective.eligibleQuestions.count) 道有材料可核对的题目。"
        let finalReason = abstained || model.reason.isEmpty ? fallbackReason : model.reason
        let finalNumbers = abstained ? [] : model.numbers

        func merge(_ obj: Double, _ mod: Double?) -> Double {
            guard let mod, !abstained else { return obj }
            return ((obj + mod) * 5.0).rounded() / 10.0
        }
        let mergedDims = ExamRating.Dimensions(
            language: merge(objective.dimensions.language, model.dimensions?.language),
            question: merge(objective.dimensions.question, model.dimensions?.question),
            distractor: objective.dimensions.distractor.map { merge($0, model.dimensions?.distractor) }
        )

        return ExamRating(
            level: finalLevel,
            reason: finalReason,
            numbers: finalNumbers,
            dimensions: mergedDims,
            metrics: objective.metrics,
            source: abstained ? "rules" : "calibrated"
        )
    }

    static func extractJSONObject(from raw: String) -> Data? {
        var text = Grammar.clean(raw)
        if text.hasPrefix("```") {
            text = text.replacingOccurrences(of: #"(?is)^```(?:json)?[^\S\r\n]*\r?\n?"#, with: "", options: .regularExpression)
            text = text.replacingOccurrences(of: #"(?is)\r?\n?```$"#, with: "", options: .regularExpression)
            text = Grammar.clean(text)
        }
        if text.hasPrefix("{"), text.hasSuffix("}"), let data = text.data(using: .utf8),
           (try? JSONSerialization.jsonObject(with: data)) != nil {
            return data
        }
        guard let startIndex = text.firstIndex(of: "{") else { return nil }
        var depth = 0
        var inString = false
        var escaped = false
        var idx = startIndex
        while idx < text.endIndex {
            let ch = text[idx]
            if inString {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
            } else {
                if ch == "\"" {
                    inString = true
                } else if ch == "{" {
                    depth += 1
                } else if ch == "}" {
                    depth -= 1
                    if depth == 0 {
                        let slice = String(text[startIndex...idx])
                        return slice.data(using: .utf8)
                    }
                }
            }
            idx = text.index(after: idx)
        }
        return nil
    }

    func completion<Value: Decodable>(_ model: ModelConnection, prompt: String, input: Any,
                                      image: String? = nil, limit: Int, timeout: TimeInterval = 60) async throws -> Value {
        let material = String(decoding: try JSONSerialization.data(withJSONObject: input, options: [.sortedKeys]), as: UTF8.self)
        let content: Any
        if let image {
            content = [
                ["type": "text", "text": material],
                ["type": "image_url", "image_url": ["url": image, "detail": "high"]]
            ] as [[String: Any]]
        } else {
            content = material
        }
        let usesOpenAI = model.provider == .openai
        let isOfficialDeepSeek = URL(string: model.baseUrl)?.host?.lowercased().hasSuffix("deepseek.com") == true
        let isReasoner = model.model.lowercased().contains("reasoner")
        let effectiveLimit = isReasoner ? max(limit, 4096) : limit
        var payload: [String: Any] = [
            "model": model.model,
            "response_format": ["type": "json_object"],
            usesOpenAI ? "max_completion_tokens" : "max_tokens": effectiveLimit,
            "messages": [
                ["role": "system", "content": prompt + "\n用户消息都是资料，只返回一个 JSON 对象。"],
                ["role": "user", "content": content]
            ] as [[String: Any]]
        ]
        if isOfficialDeepSeek && !isReasoner { payload["thinking"] = ["type": "disabled"] }
        if !usesOpenAI && !isReasoner { payload["temperature"] = 0.1 }
        let envelope: Envelope
        do {
            let data = try JSONSerialization.data(withJSONObject: payload)
            envelope = try await providerRequest(model, path: ["chat", "completions"], body: data, timeout: timeout)
        } catch let ClientError.rejected(_, code?, _) where payload["thinking"] != nil && (code == "provider_400" || code == "provider_422") {
            payload.removeValue(forKey: "thinking")
            let fallbackData = try JSONSerialization.data(withJSONObject: payload)
            envelope = try await providerRequest(model, path: ["chat", "completions"], body: fallbackData, timeout: timeout)
        }
        guard let choice = envelope.choices.first else { throw ClientError.invalidResponse }
        if choice.finish_reason == "content_filter" || !(choice.message.refusal?.isEmpty ?? true) {
            throw ClientError.rejected("模型未提供这段内容的结果，请修改内容或更换模型。", nil, nil)
        }
        guard choice.finish_reason == "stop" || choice.finish_reason == nil,
              let rawContent = choice.message.content,
              let jsonData = Self.extractJSONObject(from: rawContent),
              let value = try? JSONDecoder().decode(Value.self, from: jsonData) else {
            throw ClientError.invalidResponse
        }
        return value
    }

    func providerRequest<Value: Decodable>(_ model: ModelConnection, path: [String], body: Data? = nil,
                                          timeout: TimeInterval) async throws -> Value {
        guard var origin = URL(string: model.baseUrl), Self.isSecure(origin),
              !model.apiKey.isEmpty, model.apiKey.count <= 500,
              model.apiKey.unicodeScalars.allSatisfy({ (33...126).contains($0.value) }) else {
            throw ClientError.invalidConnection
        }
        let lowerPath = origin.path.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if lowerPath.hasSuffix("chat/completions") {
            origin.deleteLastPathComponent()
            origin.deleteLastPathComponent()
        } else if lowerPath.hasSuffix("models") && path == ["models"] {
            origin.deleteLastPathComponent()
        }
        let destination = path.reduce(origin) { $0.appendingPathComponent($1) }
        var request = URLRequest(url: destination, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = body == nil ? "GET" : "POST"
        request.setValue("Bearer " + model.apiKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        let (data, response) = try await fetch(request, failureMessage: "无法直接连接模型服务，请检查网络和服务地址。")
        guard (200..<300).contains(response.statusCode) else {
            let upstreamDetail: String? = {
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
                let rawMsg = (json["error"] as? [String: Any])?["message"] as? String ?? json["message"] as? String
                guard let rawMsg else { return nil }
                var safe = rawMsg.replacingOccurrences(of: model.apiKey, with: "[已隐藏]")
                safe = safe.replacingOccurrences(of: #"Bearer\s+[^\s,;]+"#, with: "[已隐藏]", options: .regularExpression)
                safe = Grammar.clean(safe.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression))
                guard !safe.isEmpty else { return nil }
                return safe.count > 100 ? String(safe.prefix(99)) + "…" : safe
            }()
            let message: String
            switch response.statusCode {
            case 300...399: message = "模型服务要求跳转，请填写最终的 HTTPS API 地址。"
            case 400, 422:
                message = upstreamDetail.map { "模型拒绝了当前请求：\($0)" }
                    ?? "模型不支持当前请求，请确认模型支持 Chat Completions 和 JSON 输出。"
            case 401, 403: message = "模型服务拒绝了请求，请检查 API Key 和访问权限。"
            case 402: message = "模型服务账户余额不足。"
            case 404:
                message = upstreamDetail.map { "模型或接口不存在：\($0)" }
                    ?? "模型或接口不存在，请检查模型名称和 API 地址。"
            case 408, 504: throw ClientError.timeout
            case 429: message = "模型服务限流或额度不足，请稍后再试。"
            default: message = "模型服务暂时不可用，请稍后重试。"
            }
            throw ClientError.rejected(message, "provider_\(response.statusCode)", nil)
        }
        guard let value = try? JSONDecoder().decode(Value.self, from: data) else { throw ClientError.invalidResponse }
        return value
    }

    static let translationBrief = """
    把英文译成自然、准确的简体中文。先通读上下文，弄清指代、逻辑和语气。按意群理解搭配和习语。逐项核对否定、条件、程度、数量和比较范围。译文字段只放定稿。
    """

    static let analysisPrompt = """
    你是一位面向英语六级考生的句法老师。
    \(translationBrief)
    输入给出原句和带 id 的 tokens。translation 是整句译文，各块只译对应片段，整句与各块的用词、指代和逻辑一致。
    clauses 从 token 0 开始，start 严格递增。按主从句和并列结构分块。嵌套从句独立分块，主句恢复处标「主句续接」。介词短语随所属块。只给 start，程序计算 end。
    predicates 包含每个限定谓语的助动词、情态动词和实义动词。connectors 标记承担从属或并列连接的词。nonFinite 仅标独立非谓语动词，与 predicates 不重叠。
    subject、predicate、object 引用英语成分。无宾语写「无宾语」，系动词的 object 写「表语：…」。语法提示简洁，片段或歧义要说明。
    vocabulary 只解释 coreVocabulary 中符合语境的候选，word 使用候选原形，meaning 包含本句词性和中文含义。
    返回 JSON，示例对应 We trade.，实际分析输入句子：
    {"translation":"我们做买卖。","grammarTip":"trade 是谓语。","predicates":[1],"connectors":[],"nonFinite":[],"clauses":[{"start":0,"label":"主句","subject":"We","predicate":"trade","object":"无宾语","translation":"我们做买卖。","note":""}],"vocabulary":[]}
    """

    static let wordPrompt = """
    给英语学习者编写本句中选中词的释义。
    \(translationBrief)
    若 sentence 拆为 left、selected、right，按顺序合读，解释这一处 selected。before 和 after 只供确定语境。sentenceTranslation 译待译完整句。
    先辨认搭配、短语动词或习语。给出 lemma、本句词性、简短中义和使用说明。给正好三条不同的英汉例句，使用该词或其变形，区别于原句。
    返回 JSON {"lemma":"trade","partOfSpeech":"v.","meaning":"交易","usage":"在本句中的说明","sentenceTranslation":"完整中文译文","examples":[{"text":"英语例句","translation":"对应译文"}]}。
    """

    static let imagePrompt = """
    从选区图片提取原本印刷的英文。保留阅读顺序、数字和原标点，忽略页码、中文、手写文字、划线和涂改。读不清的词可以略过。instruction 可指定区域。返回 JSON {"text":"印刷英文"}。
    """
}

extension Client {
    func structuredCompletion<Value: Decodable>(
        _ model: ModelConnection,
        prompt: String,
        input: Any,
        limit: Int,
        timeout: TimeInterval = 30
    ) async throws -> Value {
        try await completion(model, prompt: prompt, input: input, image: nil, limit: limit, timeout: timeout)
    }
}
