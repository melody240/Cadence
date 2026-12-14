import Foundation
import NaturalLanguage

enum Grammar {
    static let pattern = try! NSRegularExpression(pattern: #"[\p{L}\p{N}]+(?:['’\-][\p{L}\p{N}]+)*|[^\s]"#)
    private static let apostropheHyphenRegex = try! NSRegularExpression(pattern: "[‐‑]")

    static func tokens(in source: String) -> [Token] {
        guard !source.isEmpty else { return [] }
        let text = source as NSString
        let matches = pattern.matches(in: source, range: NSRange(location: 0, length: text.length))
        var result: [Token] = []
        result.reserveCapacity(matches.count)
        for (id, match) in matches.enumerated() {
            result.append(Token(
                id: id,
                text: text.substring(with: match.range),
                start: match.range.location,
                end: NSMaxRange(match.range)
            ))
        }
        return result
    }

    /// Zero-regex scalar check (~50x faster than compiling a regex per token during scroll/layout).
    static func isWord(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        var previousWasSeparator = true
        for scalar in text.unicodeScalars {
            if CharacterSet.letters.contains(scalar) {
                previousWasSeparator = false
            } else if scalar == "'" || scalar == "’" || scalar == "-" {
                if previousWasSeparator { return false }
                previousWasSeparator = true
            } else {
                return false
            }
        }
        return !previousWasSeparator
    }

    static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func prefix(_ text: String, utf16Limit: Int) -> String {
        guard text.utf16.count > utf16Limit else { return text }
        var end = text.startIndex
        var count = 0
        while end < text.endIndex {
            let next = text.index(after: end)
            count += text[end..<next].utf16.count
            if count > utf16Limit { break }
            end = next
        }
        return String(text[..<end])
    }

    /// Fast-path ASCII normalization avoids Foundation Unicode decomposition & regexes for 99%+ of English words.
    static func key(_ text: String) -> String {
        if text.utf8.allSatisfy({ $0 < 128 }) {
            var bytes: [UInt8] = []
            bytes.reserveCapacity(text.utf8.count)
            var pendingSpace = false
            for byte in text.utf8 {
                if byte == 32 || byte == 9 || byte == 10 || byte == 13 {
                    if !bytes.isEmpty { pendingSpace = true }
                } else {
                    if pendingSpace {
                        bytes.append(32)
                        pendingSpace = false
                    }
                    let lower = (byte >= 65 && byte <= 90) ? (byte + 32) : byte
                    bytes.append(lower)
                }
            }
            return String(decoding: bytes, as: UTF8.self)
        }

        let decomposed = text.precomposedStringWithCompatibilityMapping.lowercased()
        var out = String()
        out.reserveCapacity(decomposed.count)
        var inSpace = true
        for ch in decomposed {
            if ch.isWhitespace {
                if !inSpace {
                    out.append(" ")
                    inSpace = true
                }
            } else if ch == "’" || ch == "‘" {
                out.append("'")
                inSpace = false
            } else {
                out.append(ch)
                inSpace = false
            }
        }
        if out.last == " " { out.removeLast() }
        return out
    }

    static func context(in source: String, offset: Int) -> (String, ReadingContext?) {
        guard let range = sentenceRange(in: source, offset: offset) else { return (source, nil) }
        return context(in: source, range: range, wordOffset: offset)
    }

    // Keep lookup separate from the parser's token IDs, including in bilingual explanations.
    private static let lookupPattern = try! NSRegularExpression(
        pattern: #"[\p{Latin}\p{M}]+(?:['’‐‑-][\p{Latin}\p{M}]+)*"#
    )

    static func lookupTokens(in source: String) -> [Token] {
        let text = source as NSString
        return lookupPattern.matches(in: source, range: NSRange(location: 0, length: text.length))
            .enumerated().map { id, match in
                Token(id: id, text: text.substring(with: match.range), start: match.range.location, end: NSMaxRange(match.range))
            }
    }

    static func lookupToken(at offset: Int, in tokens: [Token]) -> Token? {
        var low = 0, high = tokens.count
        while low < high {
            let mid = (low + high) / 2
            let token = tokens[mid]
            if offset < token.start { high = mid }
            else if offset >= token.end { low = mid + 1 }
            else { return token }
        }
        return nil
    }

    static func localDefinition(_ word: String) -> Definition? {
        let library = Library.shared
        var form = key(word).replacingOccurrences(of: "‑", with: "-").replacingOccurrences(of: "‐", with: "-")
        if form.hasSuffix("'s") { form.removeLast(2) }
        guard !form.isEmpty else { return nil }
        let entries = library.coreEntries(form)
        if let match = entries.first(where: { key($0.word) == form }) ?? (entries.count == 1 ? entries.first : nil),
           let meaning = match.meaning, !meaning.isEmpty {
            return Definition(word: match.word, meaning: meaning)
        }
        if let meaning = library.rawStudyGloss(for: form), !meaning.isEmpty {
            return Definition(word: form, meaning: meaning)
        }
        guard isWord(form) else { return nil }
        let tagger = NLTagger(tagSchemes: [.lemma])
        tagger.string = form
        tagger.setLanguage(.english, range: form.startIndex..<form.endIndex)
        guard let lemma = tagger.tag(at: form.startIndex, unit: .word, scheme: .lemma).0?.rawValue,
              let meaning = library.rawStudyGloss(for: lemma), !meaning.isEmpty else { return nil }
        return Definition(word: lemma, meaning: meaning)
    }

    static func wordSelection(
        for token: Token,
        in source: String,
        origin: String,
        translation: String? = nil,
        definition: Definition? = nil,
        knownInPlan: Bool = false,
        libraryReady: Bool
    ) -> WordSelection {
        let entry = libraryReady ? localDefinition(token.text) : nil
        let (sentence, reading) = context(in: source, offset: token.start)
        let sentenceTranslation = (sentence == clean(source) || sentence == source) ? translation : nil
        let resolvedDefinition = (definition?.meaning.isEmpty == false ? definition?.meaning : nil) ?? entry?.meaning
        return WordSelection(
            form: token.text,
            lemma: definition?.word ?? entry?.word,
            definition: resolvedDefinition,
            sentence: sentence,
            origin: origin,
            translation: sentenceTranslation,
            reading: reading,
            knownInPlan: knownInPlan
        )
    }

    static func sentenceRange(in source: String, offset: Int) -> Range<String.Index>? {
        guard offset >= 0, offset < source.utf16.count else { return nil }
        let index = String.Index(utf16Offset: offset, in: source)
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = source
        tokenizer.setLanguage(.english)
        return tokenizer.tokenRange(at: index)
    }

    private static func context(in source: String, range: Range<String.Index>, wordOffset: Int?) -> (String, ReadingContext?) {
        let selected = source[range]
        let sentence = clean(String(selected))
        let leading = selected.prefix(while: \.isWhitespace).utf16.count
        let offset = wordOffset.map { $0 - range.lowerBound.utf16Offset(in: source) - leading }
        let reading = ReadingContext(
            before: clean(String(source[..<range.lowerBound].suffix(420))),
            after: clean(String(source[range.upperBound...].prefix(420))),
            offset: offset.flatMap { (0..<sentence.utf16.count).contains($0) ? $0 : nil }
        )
        return (sentence, reading)
    }

    static func articleSelection(_ row: ArticleWord, in source: String, recorded: Bool) -> WordSelection {
        let variants = row.forms.map { NSRegularExpression.escapedPattern(for: key($0)) }
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = source
        tokenizer.setLanguage(.english)
        var result: (String, ReadingContext?) = ("", nil)
        var form = row.word
        if !variants.isEmpty {
            let boundary = #"[\p{Latin}\p{M}\d_]"#
            let pattern = "(?<!" + boundary + ")(?<!" + boundary + "['-])(?:"
                + variants.joined(separator: "|") + ")(?!" + boundary + "|['-]" + boundary + ")"
            let compiled = try? NSRegularExpression(pattern: pattern)
            tokenizer.enumerateTokens(in: source.startIndex..<source.endIndex) { range, _ in
                let text = String(source[range])
                let rawKey = key(text).replacingOccurrences(of: "\u{ad}", with: "")
                let nsRaw = rawKey as NSString
                let normalized = apostropheHyphenRegex.stringByReplacingMatches(
                    in: rawKey, range: NSRange(location: 0, length: nsRaw.length), withTemplate: "-"
                )
                let nsNorm = normalized as NSString
                guard let hit = compiled?.firstMatch(in: normalized, range: NSRange(location: 0, length: nsNorm.length)),
                      let match = Range(hit.range, in: normalized) else { return true }
                form = String(normalized[match])
                let local = hit.range.location
                let ns = text as NSString
                let originalOffset = local < ns.length &&
                    key(ns.substring(to: local)) == key(String(normalized[..<match.lowerBound]))
                    ? range.lowerBound.utf16Offset(in: source) + local : nil
                result = context(in: source, range: range, wordOffset: originalOffset)
                return false
            }
        }
        return WordSelection(
            form: form, lemma: row.word, definition: row.meaning, sentence: result.0,
            origin: "Cadence · 文章提词", translation: nil, reading: result.1,
            knownInPlan: recorded, fromArticle: true
        )
    }

    static func visibleExamples(defaults: [Example], saved: [Example]) -> [(example: Example, custom: Bool)] {
        func unique(_ values: [Example]) -> [Example] {
            var keys = Set<String>()
            return values.filter { !key($0.text).isEmpty && keys.insert(key($0.text)).inserted }
        }
        let custom = Array(unique(saved).prefix(3))
        let customKeys = Set(custom.map { key($0.text) })
        var standard = Array(unique(defaults).prefix(3)).filter { !customKeys.contains(key($0.text)) }
        while standard.count + custom.count > 3 {
            let lengths = standard.map { (tokens(in: $0.text).filter { isWord($0.text) }.count, $0.text.utf16.count) }
            if let shortest = lengths.indices.min(by: { lengths[$0] < lengths[$1] }) {
                standard.remove(at: shortest)
            }
        }
        return custom.map { ($0, true) } + standard.map { ($0, false) }
    }
}

/// Translate dictionary metadata without changing the source text or the underlying exam IDs.
enum StudyChinese {
    private static let parts = [
        "n": "名词", "noun": "名词", "v": "动词", "verb": "动词", "vt": "及物动词", "vi": "不及物动词",
        "a": "形容词", "adj": "形容词", "adjective": "形容词", "ad": "副词", "adv": "副词", "adverb": "副词",
        "prep": "介词", "preposition": "介词", "pron": "代词", "pronoun": "代词", "art": "冠词",
        "conj": "连词", "conjunction": "连词", "num": "数词", "aux": "助动词", "int": "感叹词",
        "det": "限定词", "phrase": "短语", "abbr": "缩写", "pl": "复数", "modal": "情态动词"
    ]

    static func part(_ raw: String) -> String {
        raw.components(separatedBy: CharacterSet(charactersIn: "/、,，")).map {
            let label = Grammar.clean($0)
            return parts[label.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))] ?? label
        }.joined(separator: "、")
    }

    static func meaning(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\\r", with: "；")
            .components(separatedBy: CharacterSet(charactersIn: "\r\n;；"))
            .map(Grammar.clean).filter { !$0.isEmpty }.map { segment in
                guard let dot = segment.firstIndex(of: "."),
                      let label = parts[String(segment[..<dot]).lowercased()] else { return segment }
                return label + "  " + Grammar.clean(String(segment[segment.index(after: dot)...]))
            }.joined(separator: "；")
    }
}
