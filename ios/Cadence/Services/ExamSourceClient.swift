import Foundation
import CryptoKit
import NaturalLanguage

// MARK: - Direct Exam Source Loader (english-exam.lazynote.cn)

private final class ExamSourceRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let originalHost = task.originalRequest?.url?.host?.lowercased(),
              let targetURL = request.url,
              targetURL.scheme?.lowercased() == "https",
              targetURL.host?.lowercased() == originalHost else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}

/// Only complete source material is cached. Scores are recomputed after launch.
struct CarefulReadingCache: Sendable {
    private let directory: URL

    init(root: URL = .cachesDirectory) {
        directory = root.appendingPathComponent("Cadence-CET6-Reading-v1", isDirectory: true)
    }

    private func file(for id: String) -> URL {
        let name = SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(name).appendingPathExtension("json")
    }

    func load(for id: String) -> ExamDetail? {
        guard let data = try? Data(contentsOf: file(for: id)),
              let detail = try? JSONDecoder().decode(ExamDetail.self, from: data),
              CarefulReadingScorer.canCache(detail) else { return nil }
        return detail
    }

    func save(_ detail: ExamDetail, for id: String) throws {
        guard CarefulReadingScorer.canCache(detail) else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(detail).write(to: file(for: id), options: [.atomic, .completeFileProtection])
    }

    func clear() throws {
        do { try FileManager.default.removeItem(at: directory) }
        catch let error as CocoaError where error.code == .fileNoSuchFile { return }
    }
}

extension Client {
    private static let examSourceSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 10
        config.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: config, delegate: ExamSourceRedirectDelegate(), delegateQueue: nil)
    }()

    /// Fetches a single HTML page from `english-exam.lazynote.cn` with an 8s per-attempt timeout,
    /// automatic silent retry, and an 18s total deadline.
    static func fetchExamSourceHTML(from url: URL, session: URLSession? = nil) async throws -> String {
        let activeSession = session ?? examSourceSession
        let deadline = ContinuousClock.now.advanced(by: .seconds(18))
        var lastError: Error = ClientError.network("无法直连真题出处，请检查网络或打开原文出处。")

        for attempt in 0..<3 {
            try Task.checkCancellation()
            let remainingComponents = ContinuousClock.now.duration(to: deadline).components
            let remaining = Double(remainingComponents.seconds) + Double(remainingComponents.attoseconds) / 1e18
            guard remaining > 0.25 else { throw ClientError.timeout }

            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
            request.httpMethod = "GET"
            request.timeoutInterval = min(8.0, remaining)
            request.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
            request.setValue("Cadence/1.0", forHTTPHeaderField: "User-Agent")

            do {
                let (data, response) = try await activeSession.data(for: request)
                try Task.checkCancellation()
                guard let http = response as? HTTPURLResponse else {
                    lastError = ClientError.invalidResponse
                    continue
                }
                if (200..<300).contains(http.statusCode) {
                    guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
                          !html.isEmpty else {
                        throw ClientError.invalidResponse
                    }
                    return html
                }
                if http.statusCode < 500 && http.statusCode != 408 && http.statusCode != 429 {
                    throw ClientError.rejected("真题出处页面暂时无法读取（HTTP \(http.statusCode)），可直接打开原文出处。", "source_http_\(http.statusCode)", nil)
                }
                lastError = ClientError.rejected("真题出处暂时繁忙（HTTP \(http.statusCode)），请稍后重试。", "source_http_\(http.statusCode)", nil)
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as URLError {
                if error.code == .cancelled || Task.isCancelled { throw CancellationError() }
                lastError = error.code == .timedOut
                    ? ClientError.timeout
                    : ClientError.network("无法直连真题出处（english-exam.lazynote.cn），请检查网络或打开原文出处。")
            } catch {
                if attempt == 2 { throw error }
                lastError = error
            }
        }
        throw lastError
    }

    /// Concurrently fetches `articles/` and `sections/` directly from `english-exam.lazynote.cn`.
    /// Delivers the first available passage immediately via `onUpdate`, then returns the full detail
    /// with answers, evidence highlights, and study vocabulary once both/section complete.
    func loadExamDirectly(
        hit: ExamHit,
        session: URLSession? = nil,
        onUpdate: @escaping @Sendable (ExamDetail) async -> Void
    ) async throws -> ExamDetail {
        let meta = await Task.detached(priority: .userInitiated) {
            Library.shared.examMeta(for: hit.id)
                ?? ExamCatalogEntry(
                    id: hit.id,
                    title: hit.title,
                    kind: hit.kind,
                    cefr: "",
                    terms: "",
                    category: hit.category,
                    year: hit.year,
                    sourceName: hit.sourceName,
                    articleUrl: hit.articleUrl ?? "",
                    answerUrl: hit.answerUrl ?? ""
                )
        }.value
        let links = ExamHTMLParser.sourceLinks(for: meta)
        guard let answerURL = URL(string: links.answerUrl) else {
            throw ClientError.invalidConnection
        }
        // Some Kaoyan sections (e.g. Section II Part B 新题型) have no separate article page;
        // load passage + questions directly from the verified section page.
        if links.articleUrl.isEmpty {
            let sectionHTML = try await Self.fetchExamSourceHTML(from: answerURL, session: session)
            return try await Task.detached(priority: .userInitiated) {
                try ExamHTMLParser.parsePaperFromSection(meta: meta, html: sectionHTML)
            }.value
        }
        guard let articleURL = URL(string: links.articleUrl) else {
            throw ClientError.invalidConnection
        }

        enum PageResult: Sendable {
            case article(Result<String, Error>)
            case section(Result<String, Error>)
        }

        return try await withThrowingTaskGroup(of: PageResult.self) { group in
            group.addTask {
                do {
                    return .article(.success(try await Self.fetchExamSourceHTML(from: articleURL, session: session)))
                } catch {
                    return .article(.failure(error))
                }
            }
            group.addTask {
                do {
                    return .section(.success(try await Self.fetchExamSourceHTML(from: answerURL, session: session)))
                } catch {
                    return .section(.failure(error))
                }
            }

            var parsedArticle: ExamHTMLParser.ParsedArticle?
            var sectionHTML: String?
            var articleError: Error?
            var sectionError: Error?

            while let next = try await group.next() {
                try Task.checkCancellation()
                switch next {
                case let .article(.success(html)):
                    do {
                        let parsed = try await Task.detached(priority: .userInitiated) {
                            try ExamHTMLParser.parseArticle(meta: meta, html: html)
                        }.value
                        parsedArticle = parsed
                        if let sectionHTML {
                            group.cancelAll()
                            return await Task.detached(priority: .userInitiated) {
                                ExamHTMLParser.attachAnswers(
                                    to: parsed.passage,
                                    sectionHTML: sectionHTML,
                                    articleGlosses: parsed.glosses
                                )
                            }.value
                        }
                        await onUpdate(parsed.passage)
                    } catch {
                        articleError = error
                        if let sectionHTML {
                            let recovered = try? await Task.detached(priority: .userInitiated) {
                                try ExamHTMLParser.parsePaperFromSection(meta: meta, html: sectionHTML)
                            }.value
                            if let recovered {
                                group.cancelAll()
                                return recovered
                            }
                        }
                    }

                case let .article(.failure(error)):
                    if error is CancellationError { throw CancellationError() }
                    articleError = error
                    if let sectionHTML {
                        let recovered = try? await Task.detached(priority: .userInitiated) {
                            try ExamHTMLParser.parsePaperFromSection(meta: meta, html: sectionHTML)
                        }.value
                        if let recovered {
                            group.cancelAll()
                            return recovered
                        }
                    }

                case let .section(.success(html)):
                    sectionHTML = html
                    if let parsedArticle {
                        group.cancelAll()
                        return await Task.detached(priority: .userInitiated) {
                            ExamHTMLParser.attachAnswers(
                                to: parsedArticle.passage,
                                sectionHTML: html,
                                articleGlosses: parsedArticle.glosses
                            )
                        }.value
                    }
                    // Section arrived before article: recover full paper immediately if verified.
                    let recovered = try? await Task.detached(priority: .userInitiated) {
                        try ExamHTMLParser.parsePaperFromSection(meta: meta, html: html)
                    }.value
                    if let recovered {
                        group.cancelAll()
                        return recovered
                    }

                case let .section(.failure(error)):
                    if error is CancellationError { throw CancellationError() }
                    sectionError = error
                }
            }

            if let parsedArticle {
                let p = parsedArticle.passage
                return ExamDetail(
                    title: p.title, kind: p.kind, articleUrl: p.articleUrl, answerUrl: p.answerUrl,
                    cefr: p.cefr, answersStatus: "unavailable", passageSourceUrl: p.passageSourceUrl,
                    paragraphs: p.paragraphs, questions: [], wordBank: p.wordBank,
                    vocabulary: p.vocabulary, review: p.review, expectedQuestionCount: p.expectedQuestionCount
                )
            }
            if let sectionHTML {
                return try await Task.detached(priority: .userInitiated) {
                    try ExamHTMLParser.parsePaperFromSection(meta: meta, html: sectionHTML)
                }.value
            }
            throw articleError ?? sectionError ?? ClientError.network("暂时无法读取真题原文，可直接打开原文出处。")
        }
    }

    /// Retries loading only the `sections/` answer sheet directly when the passage is already displayed.
    func loadExamAnswersDirectly(for passage: ExamDetail, session: URLSession? = nil) async throws -> ExamDetail {
        guard let answerURL = URL(string: passage.answerUrl) else {
            throw ClientError.invalidConnection
        }
        let html = try await Self.fetchExamSourceHTML(from: answerURL, session: session)
        return await Task.detached(priority: .userInitiated) {
            ExamHTMLParser.attachAnswers(to: passage, sectionHTML: html, articleGlosses: [])
        }.value
    }
}

// MARK: - Lightweight Zero-Dependency HTML DOM

final class HTMLNode {
    let tag: String
    let attrs: [String: String]
    let classes: Set<String>
    var children: [HTMLNode]
    var text: String?
    weak var parent: HTMLNode?

    init(tag: String, attrs: [String: String] = [:], text: String? = nil) {
        self.tag = tag
        self.attrs = attrs
        if let cls = attrs["class"], !cls.isEmpty {
            self.classes = Set(cls.split(whereSeparator: \.isWhitespace).map(String.init))
        } else {
            self.classes = []
        }
        self.children = []
        self.text = text
    }

    var isText: Bool { tag == "#text" }
    var id: String? { attrs["id"] }

    func append(_ child: HTMLNode) {
        child.parent = self
        children.append(child)
    }

    func hasClass(_ name: String) -> Bool {
        classes.contains(name)
    }

    func hasAncestor(where predicate: (HTMLNode) -> Bool) -> Bool {
        var cur = parent
        while let node = cur {
            if predicate(node) { return true }
            cur = node.parent
        }
        return false
    }

    func closest(where predicate: (HTMLNode) -> Bool) -> HTMLNode? {
        var cur: HTMLNode? = self
        while let node = cur {
            if predicate(node) { return node }
            cur = node.parent
        }
        return nil
    }

    func descendants(where predicate: (HTMLNode) -> Bool) -> [HTMLNode] {
        var result: [HTMLNode] = []
        var stack: [HTMLNode] = children.reversed()
        while let node = stack.popLast() {
            if !node.isText && predicate(node) {
                result.append(node)
            }
            if !node.children.isEmpty {
                for child in node.children.reversed() {
                    stack.append(child)
                }
            }
        }
        return result
    }

    func firstDescendant(where predicate: (HTMLNode) -> Bool) -> HTMLNode? {
        var stack: [HTMLNode] = children.reversed()
        while let node = stack.popLast() {
            if !node.isText && predicate(node) {
                return node
            }
            if !node.children.isEmpty {
                for child in node.children.reversed() {
                    stack.append(child)
                }
            }
        }
        return nil
    }

    func byClass(_ name: String) -> [HTMLNode] {
        descendants { $0.classes.contains(name) }
    }

    func firstByClass(_ name: String) -> HTMLNode? {
        firstDescendant { $0.classes.contains(name) }
    }

    func byID(_ idValue: String) -> HTMLNode? {
        firstDescendant { $0.attrs["id"] == idValue }
    }

    func textContent(
        excludingClasses: Set<String> = [],
        replaceNode: ((HTMLNode) -> String?)? = nil
    ) -> String {
        var out = String()
        func walk(_ node: HTMLNode) {
            if node.isText {
                if let t = node.text { out.append(t) }
                return
            }
            if !excludingClasses.isEmpty && !node.classes.isDisjoint(with: excludingClasses) {
                return
            }
            if let replaced = replaceNode?(node) {
                out.append(replaced)
                return
            }
            if node.tag == "br" {
                out.append(" ")
                return
            }
            for child in node.children {
                walk(child)
            }
        }
        walk(self)
        return out
    }
}

enum HTMLParser {
    private static let voidTags: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input",
        "link", "meta", "param", "source", "track", "wbr"
    ]
    private static let rawTextTags: Set<String> = ["script", "style", "noscript"]

    static func parse(_ html: String) -> HTMLNode {
        let root = HTMLNode(tag: "#document")
        var stack: [HTMLNode] = [root]
        let scalars = Array(html.unicodeScalars)
        let n = scalars.count
        var i = 0

        func slice(_ start: Int, _ end: Int) -> String {
            var view = String.UnicodeScalarView()
            view.reserveCapacity(max(0, end - start))
            for k in start..<end { view.append(scalars[k]) }
            return String(view)
        }

        func isSpace(_ s: UnicodeScalar) -> Bool {
            s == " " || s == "\n" || s == "\r" || s == "\t" || s == "\u{000C}"
        }

        func isNameChar(_ s: UnicodeScalar) -> Bool {
            let v = s.value
            return (v >= 97 && v <= 122) || (v >= 65 && v <= 90) || (v >= 48 && v <= 57) || s == "-" || s == "_" || s == ":"
        }

        func matchesASCII(_ pos: Int, _ lowerTarget: [UInt32]) -> Bool {
            guard pos + lowerTarget.count <= n else { return false }
            for k in 0..<lowerTarget.count {
                var v = scalars[pos + k].value
                if v >= 65 && v <= 90 { v += 32 }
                if v != lowerTarget[k] { return false }
            }
            return true
        }

        while i < n {
            if scalars[i] != "<" {
                let start = i
                while i < n && scalars[i] != "<" { i += 1 }
                let raw = slice(start, i)
                if !raw.isEmpty {
                    stack[stack.count - 1].append(HTMLNode(tag: "#text", text: decodeEntities(raw)))
                }
                continue
            }

            // Comment <!-- ... -->
            if i + 3 < n && scalars[i + 1] == "!" && scalars[i + 2] == "-" && scalars[i + 3] == "-" {
                i += 4
                while i + 2 < n && !(scalars[i] == "-" && scalars[i + 1] == "-" && scalars[i + 2] == ">") {
                    i += 1
                }
                i = min(n, i + 3)
                continue
            }

            // Declaration / Doctype <!...> or <?...>
            if i + 1 < n && (scalars[i + 1] == "!" || scalars[i + 1] == "?") {
                i += 2
                while i < n && scalars[i] != ">" { i += 1 }
                if i < n { i += 1 }
                continue
            }

            // Closing tag </tag>
            if i + 1 < n && scalars[i + 1] == "/" {
                i += 2
                while i < n && isSpace(scalars[i]) { i += 1 }
                let nameStart = i
                while i < n && isNameChar(scalars[i]) { i += 1 }
                let closeTag = slice(nameStart, i).lowercased()
                while i < n && scalars[i] != ">" { i += 1 }
                if i < n { i += 1 }
                if !closeTag.isEmpty {
                    // Pop up to matching tag if present in stack (keep root at index 0)
                    if let matchIdx = stack.lastIndex(where: { $0.tag == closeTag }), matchIdx > 0 {
                        stack.removeSubrange(matchIdx..<stack.count)
                    }
                }
                continue
            }

            // Opening tag <tag ...>
            let tagLt = i
            i += 1
            let nameStart = i
            while i < n && isNameChar(scalars[i]) { i += 1 }
            if i == nameStart {
                // Stray '<' as text
                stack[stack.count - 1].append(HTMLNode(tag: "#text", text: "<"))
                i = tagLt + 1
                continue
            }
            let tagName = slice(nameStart, i).lowercased()
            var attrs: [String: String] = [:]
            var selfClosing = false

            while i < n {
                while i < n && isSpace(scalars[i]) { i += 1 }
                if i >= n { break }
                if scalars[i] == ">" {
                    i += 1
                    break
                }
                if scalars[i] == "/" {
                    i += 1
                    if i < n && scalars[i] == ">" {
                        selfClosing = true
                        i += 1
                        break
                    }
                    continue
                }
                let attrStart = i
                while i < n && !isSpace(scalars[i]) && scalars[i] != "=" && scalars[i] != ">" && scalars[i] != "/" {
                    i += 1
                }
                let attrName = slice(attrStart, i).lowercased()
                while i < n && isSpace(scalars[i]) { i += 1 }
                var attrValue = ""
                if i < n && scalars[i] == "=" {
                    i += 1
                    while i < n && isSpace(scalars[i]) { i += 1 }
                    if i < n && (scalars[i] == "\"" || scalars[i] == "'") {
                        let quote = scalars[i]
                        i += 1
                        let valStart = i
                        while i < n && scalars[i] != quote { i += 1 }
                        attrValue = decodeEntities(slice(valStart, i))
                        if i < n { i += 1 }
                    } else {
                        let valStart = i
                        while i < n && !isSpace(scalars[i]) && scalars[i] != ">" { i += 1 }
                        attrValue = decodeEntities(slice(valStart, i))
                    }
                }
                if !attrName.isEmpty {
                    attrs[attrName] = attrValue
                }
            }

            // Raw text tags: skip inner content until </tag>
            if rawTextTags.contains(tagName) {
                if !selfClosing {
                    let closeSeq: [UInt32] = [60, 47] + tagName.unicodeScalars.map(\.value) // "</tag"
                    while i < n {
                        if scalars[i] == "<" && matchesASCII(i, closeSeq) {
                            i += closeSeq.count
                            while i < n && scalars[i] != ">" { i += 1 }
                            if i < n { i += 1 }
                            break
                        }
                        i += 1
                    }
                }
                continue
            }

            // Auto-close implicit sibling <p> or <li>
            if tagName == "p", stack.last?.tag == "p" {
                stack.removeLast()
            } else if tagName == "li", stack.last?.tag == "li" {
                stack.removeLast()
            }

            let element = HTMLNode(tag: tagName, attrs: attrs)
            stack[stack.count - 1].append(element)
            if !selfClosing && !voidTags.contains(tagName) {
                stack.append(element)
            }
        }
        return root
    }

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = String()
        out.reserveCapacity(text.count)
        var idx = text.startIndex
        while idx < text.endIndex {
            if text[idx] == "&", let semi = text[idx...].firstIndex(of: ";"),
               text.distance(from: idx, to: semi) <= 12 {
                let entity = String(text[text.index(after: idx)..<semi])
                if let decoded = resolveEntity(entity) {
                    out.append(decoded)
                    idx = text.index(after: semi)
                    continue
                }
            }
            out.append(text[idx])
            idx = text.index(after: idx)
        }
        return out
    }

    private static func resolveEntity(_ entity: String) -> String? {
        if entity.hasPrefix("#") {
            let body = entity.dropFirst()
            let codePoint: UInt32?
            if body.hasPrefix("x") || body.hasPrefix("X") {
                codePoint = UInt32(body.dropFirst(), radix: 16)
            } else {
                codePoint = UInt32(body, radix: 10)
            }
            if let cp = codePoint, let scalar = UnicodeScalar(cp) {
                return String(scalar)
            }
            return nil
        }
        switch entity {
        case "amp": return "&"
        case "lt": return "<"
        case "gt": return ">"
        case "quot": return "\""
        case "apos": return "'"
        case "nbsp": return " "
        case "ndash": return "–"
        case "mdash": return "—"
        case "lsquo": return "‘"
        case "rsquo": return "’"
        case "ldquo": return "“"
        case "rdquo": return "”"
        case "hellip": return "…"
        case "middot": return "·"
        case "times": return "×"
        case "laquo": return "«"
        case "raquo": return "»"
        default: return nil
        }
    }
}

// MARK: - Exam HTML Parser, Evidence Locator & Study Vocabulary Builder

enum ExamHTMLParser {
    struct Gloss: Sendable {
        let term: String
        let meaning: String
    }

    struct ParsedArticle: Sendable {
        let passage: ExamDetail
        let glosses: [Gloss]
    }

    struct RawQuestion {
        let no: Int
        let notes: ExamQuestion.Notes
        let language: String
        let evidenceParagraph: Int?
        let evidenceClues: [String]
        let answer: String
        let type: String
        let stem: String
        let options: [String]
        let optionMeanings: [String: String]
        let reason: String
        let trap: String
    }

    static func sourceLinks(
        id: String,
        kind: String,
        category: ExamCategory? = nil,
        explicitArticleUrl: String? = nil,
        explicitAnswerUrl: String? = nil
    ) -> (articleUrl: String, answerUrl: String) {
        let resolvedCat = category ?? ExamCategory.infer(from: id)
        if let ans = explicitAnswerUrl, !ans.isEmpty {
            return (articleUrl: explicitArticleUrl ?? "", answerUrl: ans)
        }
        switch resolvedCat {
        case .cet6:
            let root = "https://english-exam.lazynote.cn/cet6"
            let firstPart = id.split(separator: "/").first.map(String.init) ?? id
            let section = kind == "听力" ? "listening/" + firstPart : id
            return (
                articleUrl: "\(root)/articles/\(id)/",
                answerUrl: "\(root)/sections/\(section)/"
            )
        case .kaoyan1, .kaoyan2:
            let prefix = "\(resolvedCat.rawValue)/"
            let slug = id.hasPrefix(prefix) ? String(id.dropFirst(prefix.count)) : id
            let root = "https://english-exam.lazynote.cn/kaoyan"
            let articleUrl = kind == "新题型" ? "" : "\(root)/articles/\(slug)/"
            return (
                articleUrl: articleUrl,
                answerUrl: "\(root)/sections/\(slug)/"
            )
        }
    }

    static func sourceLinks(for meta: ExamCatalogEntry) -> (articleUrl: String, answerUrl: String) {
        sourceLinks(
            id: meta.id,
            kind: meta.kind,
            category: meta.category,
            explicitArticleUrl: meta.articleUrl,
            explicitAnswerUrl: meta.answerUrl
        )
    }

    static func fixedQuestionCount(kind: String) -> Int? {
        switch kind {
        case "仔细阅读", "阅读理解", "新题型": return 5
        case "长篇阅读", "选词填空": return 10
        case "完形填空": return 20
        default: return nil
        }
    }

    static func tidy(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func asciiWords(_ s: String) -> [String] {
        var result: [String] = []
        var cur: [UInt8] = []
        for byte in s.lowercased().utf8 {
            if byte >= 97 && byte <= 122 {
                cur.append(byte)
            } else if !cur.isEmpty {
                result.append(String(decoding: cur, as: UTF8.self))
                cur.removeAll(keepingCapacity: true)
            }
        }
        if !cur.isEmpty {
            result.append(String(decoding: cur, as: UTF8.self))
        }
        return result
    }

    private static func shingles(_ s: String) -> Set<String> {
        let w = asciiWords(s)
        guard w.count >= 4 else { return [] }
        var set = Set<String>()
        set.reserveCapacity(w.count - 3)
        for i in 0...(w.count - 4) {
            set.insert("\(w[i]) \(w[i + 1]) \(w[i + 2]) \(w[i + 3])")
        }
        return set
    }

    private static func clozeWord(_ answer: String) -> String? {
        let patterns = [
            #"^[A-O][).．]\s*([a-z][a-z'-]*)$"#,
            #"^\[\s*[A-O]\s*\]\s*([a-z][a-z'-]*)$"#,
        ]
        let ns = answer as NSString
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                  let m = regex.firstMatch(in: answer, range: NSRange(location: 0, length: ns.length)),
                  m.range(at: 1).location != NSNotFound else { continue }
            return ns.substring(with: m.range(at: 1))
        }
        return nil
    }

    private static func firstRegexGroup(_ pattern: String, in text: String, options: NSRegularExpression.Options = []) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges > 1, m.range(at: 1).location != NSNotFound else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    private static func matchesRegex(_ pattern: String, in text: String, options: NSRegularExpression.Options = []) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return false }
        let ns = text as NSString
        return regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) != nil
    }

    private static func readWordBank(_ doc: HTMLNode) -> [ExamDetail.BankItem] {
        doc.byClass("wb__item").map { entry in
            let letterRaw = tidy(entry.firstByClass("wb__letter")?.textContent() ?? "")
            let letter = firstRegexGroup(#"^([A-O])[).．]"#, in: letterRaw, options: .caseInsensitive)?.uppercased() ?? ""
            let word = tidy(entry.firstByClass("wb__word")?.textContent() ?? "").lowercased()
            let pos = entry.byClass("wb__pos").map { tidy($0.textContent()) }.filter { !$0.isEmpty }
            return ExamDetail.BankItem(letter: letter, word: word, partsOfSpeech: pos)
        }
    }

    private static func sourceGlosses(_ doc: HTMLNode) -> [Gloss] {
        let groups: [(String, String, String)] = [
            ("wi__item", "wi__word", "wi__def"),
            ("hfw__item", "hfw__en", "hfw__gloss"),
            ("wb__item", "wb__word", "wb__gloss"),
        ]
        var out: [Gloss] = []
        for (rowClass, termClass, meaningClass) in groups {
            for row in doc.byClass(rowClass) {
                let term = tidy(row.firstByClass(termClass)?.textContent() ?? "")
                let meaning = tidy(row.firstByClass(meaningClass)?.textContent() ?? "")
                if !term.isEmpty && !meaning.isEmpty {
                    out.append(Gloss(term: term, meaning: meaning))
                }
            }
        }
        return out
    }

    private static func printedParagraph(
        _ element: HTMLNode,
        doc: HTMLNode,
        wordBank: [ExamDetail.BankItem],
        cloze: Bool,
        keepBlank: String? = nil,
        allowUnfilledBlank: Bool = false
    ) -> String? {
        var missingClozeWord = false
        let excluded: Set<String> = ["lt-zh", "select-none", "exam-pno"]
        let raw = element.textContent(excludingClasses: excluded) { node in
            guard cloze, node.tag == "u" else { return nil }
            let no = tidy(node.textContent())
            guard matchesRegex(#"^\d+$"#, in: no) else { return nil }
            if no == keepBlank {
                return "__(\(no))__"
            }
            let answer = tidy(doc.byID("q-\(no)")?.firstByClass("rp-ans")?.textContent() ?? "")
            let resolved: String? = clozeWord(answer) ?? {
                let upper = answer.uppercased()
                guard matchesRegex(#"^[A-O]$"#, in: upper) else { return nil }
                return wordBank.first(where: { $0.letter == upper })?.word
            }()
            guard let resolved, !resolved.isEmpty else {
                if allowUnfilledBlank { return "__(\(no))__" }
                missingClozeWord = true
                return ""
            }
            return resolved
        }
        if missingClozeWord { return nil }
        return tidy(raw)
    }

    private static func reviewFor(id: String) -> ExamDetail.Review? {
        let map: [String: String] = [
            "2017-12-1/part3-section-c-1": "新东方指出，这篇可乐果文章既考同义替换，也考短语在上下文中的含义。",
            "2017-12-1/part3-section-c-2": "新东方指出，“18 小时城市”这篇的难点是理解新概念，并理清完整因果链。",
        ]
        guard let text = map[id] else { return nil }
        return ExamDetail.Review(
            label: "新东方 · 本篇点评",
            text: text,
            url: "https://cet4-6.xdf.cn/202611/15500974.html"
        )
    }

    static func parseArticle(meta: ExamCatalogEntry, html: String) throws -> ParsedArticle {
        let doc = HTMLParser.parse(html)
        var paragraphs: [String] = []
        for container in doc.byClass("art-passage__para") {
            for child in container.children where child.tag == "p" {
                let text = tidy(child.textContent())
                if !text.isEmpty { paragraphs.append(text) }
            }
        }
        guard !paragraphs.isEmpty else {
            throw ClientError.rejected("来源页没有可核对的原文，可直接打开原文出处。", "exam_empty_passage", nil)
        }
        let summaryText = doc.byClass("paper-summary").map { $0.textContent() }.joined(separator: " ")
        let cefr = firstRegexGroup(#"CEFR\s*难度\s*([ABC][12])"#, in: summaryText) ?? meta.cefr
        let links = sourceLinks(for: meta)
        let wordBank = meta.kind == "选词填空" ? readWordBank(doc) : nil
        let glosses = sourceGlosses(doc)
        let vocab = buildStudyVocabulary(paragraphs: paragraphs, questions: [], sourceGlosses: glosses)
        let passage = ExamDetail(
            title: meta.title,
            kind: meta.kind,
            articleUrl: links.articleUrl,
            answerUrl: links.answerUrl,
            cefr: cefr,
            answersStatus: "pending",
            passageSourceUrl: nil,
            paragraphs: paragraphs,
            questions: [],
            wordBank: wordBank?.isEmpty == false ? wordBank : nil,
            vocabulary: vocab,
            review: reviewFor(id: meta.id),
            expectedQuestionCount: nil
        )
        return ParsedArticle(passage: passage, glosses: glosses)
    }

    static func parsePaperFromSection(meta: ExamCatalogEntry, html: String) throws -> ExamDetail {
        let doc = HTMLParser.parse(html)
        let bank = meta.kind == "选词填空" ? readWordBank(doc) : []
        var rows: [HTMLNode] = []
        if meta.kind == "听力" {
            let terms = meta.terms.split(separator: " ").map(String.init)
            let pieces = doc.byClass("lt-piece").filter { piece in
                let transcriptText = piece.byClass("lt-en").map { $0.textContent() }.joined(separator: " ")
                let tokens = Set(asciiWords(transcriptText))
                return terms.count >= 8 && terms.allSatisfy { tokens.contains($0) }
            }
            guard pieces.count == 1 else {
                throw ClientError.rejected("无法从答案页单独核对这段听力原文。", "exam_listening_unmatched", nil)
            }
            rows = pieces[0].byClass("lt-en")
        } else {
            for surface in doc.byClass("exam-paper-surface") {
                rows.append(contentsOf: surface.descendants { node in
                    guard let id = node.id else { return false }
                    return matchesRegex(#"^p-\d+$"#, in: id)
                })
            }
        }
        var paragraphs: [String] = []
        let isCloze = meta.kind == "选词填空" || meta.kind == "完形填空"
        for row in rows {
            guard let text = printedParagraph(
                row,
                doc: doc,
                wordBank: bank,
                cloze: isCloze,
                allowUnfilledBlank: meta.kind == "完形填空"
            ) else {
                throw ClientError.rejected("无法从答案页核对完整填空原文。", "exam_cloze_unmatched", nil)
            }
            if !text.isEmpty { paragraphs.append(text) }
        }
        guard !paragraphs.isEmpty else {
            throw ClientError.rejected("答案页没有可核对的原文。", "exam_empty_section_passage", nil)
        }
        let summaryText = doc.byClass("paper-summary").map { $0.textContent() }.joined(separator: " ")
        let cefr = firstRegexGroup(#"CEFR\s*难度\s*([ABC][12])"#, in: summaryText) ?? meta.cefr
        let links = sourceLinks(for: meta)
        let base = ExamDetail(
            title: meta.title,
            kind: meta.kind,
            articleUrl: links.articleUrl.isEmpty ? links.answerUrl : links.articleUrl,
            answerUrl: links.answerUrl,
            cefr: cefr,
            answersStatus: "pending",
            passageSourceUrl: links.answerUrl,
            paragraphs: paragraphs,
            questions: [],
            wordBank: bank.isEmpty ? nil : bank,
            vocabulary: nil,
            review: reviewFor(id: meta.id),
            expectedQuestionCount: nil
        )
        return attachAnswers(to: base, sectionHTML: html, articleGlosses: [], parsedDoc: doc)
    }

    static func attachAnswers(
        to passage: ExamDetail,
        sectionHTML: String,
        articleGlosses: [Gloss],
        parsedDoc: HTMLNode? = nil
    ) -> ExamDetail {
        let doc = parsedDoc ?? HTMLParser.parse(sectionHTML)
        let surfaces = doc.byClass("exam-paper-surface")
        var units = doc.descendants { node in
            guard let id = node.id else { return false }
            return matchesRegex(#"^q-\d+$"#, in: id)
        }
        let translationUnits = units.isEmpty ? doc.byClass("tqp-unit") : []
        if units.isEmpty && translationUnits.isEmpty && surfaces.isEmpty {
            return ExamDetail(
                title: passage.title, kind: passage.kind, articleUrl: passage.articleUrl, answerUrl: passage.answerUrl,
                cefr: passage.cefr, answersStatus: "unavailable", passageSourceUrl: passage.passageSourceUrl,
                paragraphs: passage.paragraphs, questions: [], wordBank: passage.wordBank,
                vocabulary: passage.vocabulary, review: passage.review, expectedQuestionCount: passage.expectedQuestionCount
            )
        }

        var printedSlots = Set<String>()
        var blankNumbers = Set<String>()
        for surface in surfaces {
            for node in surface.descendants(where: { $0.id != nil }) {
                if let id = node.id, matchesRegex(#"^qp-\d+$"#, in: id) {
                    printedSlots.insert(id)
                }
            }
            for pNode in surface.descendants(where: { $0.id?.hasPrefix("p-") == true }) {
                for uNode in pNode.descendants(where: { $0.tag == "u" }) {
                    let no = tidy(uNode.textContent())
                    if matchesRegex(#"^\d+$"#, in: no) { blankNumbers.insert(no) }
                }
            }
        }

        var expectedQuestionCount = max(
            (passage.kind == "选词填空" || passage.kind == "完形填空") ? blankNumbers.count : printedSlots.count,
            translationUnits.count,
            fixedQuestionCount(kind: passage.kind) ?? 0
        )

        if passage.kind == "听力" {
            let original = shingles(passage.paragraphs.joined(separator: " "))
            let scored: [(piece: HTMLNode, overlap: Double)] = doc.byClass("lt-piece").map { piece in
                let transcript = shingles(piece.byClass("lt-en").map { $0.textContent() }.joined(separator: " "))
                let hits = original.reduce(0) { $0 + (transcript.contains($1) ? 1 : 0) }
                let overlap = Double(hits) / Double(max(1, original.count))
                return (piece, overlap)
            }.sorted { $0.overlap > $1.overlap }

            let chosenPiece: HTMLNode?
            if let first = scored.first, first.overlap > 0.32,
               !(scored.count > 1 && scored[1].overlap > first.overlap - 0.1) {
                chosenPiece = first.piece
            } else {
                chosenPiece = nil
            }
            if let piece = chosenPiece {
                units = piece.descendants { node in
                    guard let id = node.id else { return false }
                    return matchesRegex(#"^q-\d+$"#, in: id)
                }
                let headText = piece.byClass("lt-piece-head").map { $0.textContent() }.joined(separator: " ")
                var rangeCount = 0
                if let regex = try? NSRegularExpression(pattern: #"(?:questions?\s*)?(\d+)\s*(?:to|through|[-–—~至])\s*(\d+)"#, options: .caseInsensitive) {
                    let ns = headText as NSString
                    if let m = regex.firstMatch(in: headText, range: NSRange(location: 0, length: ns.length)),
                       let a = Int(ns.substring(with: m.range(at: 1))),
                       let b = Int(ns.substring(with: m.range(at: 2))),
                       b >= a {
                        rangeCount = b - a + 1
                    }
                }
                let printed = piece.descendants { $0.id?.hasPrefix("qp-") == true }.count
                expectedQuestionCount = max(rangeCount, printed > 1 ? printed : 0)
            } else {
                units = []
                expectedQuestionCount = 0
            }
        }

        let sectionBank = passage.kind == "选词填空" ? readWordBank(doc) : []
        let wordBank = !sectionBank.isEmpty ? sectionBank : (passage.wordBank ?? [])
        let allWBItems = doc.byClass("wb__item")

        var rawQuestions: [RawQuestion] = []
        rawQuestions.reserveCapacity(units.count)

        for q in units {
            let answer = tidy(q.firstByClass("rp-ans")?.textContent() ?? "")
            guard !answer.isEmpty, let qid = q.id, let qNo = Int(qid.dropFirst(2)) else { continue }
            let noStr = String(qid.dropFirst(2))

            func firstText(_ className: String) -> String {
                tidy(q.firstByClass(className)?.textContent() ?? "")
            }

            func rowMatching(_ tagSub: String) -> HTMLNode? {
                q.byClass("rp-row").first { row in
                    row.byClass("rp-tag").map { $0.textContent() }.joined().contains(tagSub)
                }
            }

            func taggedText(_ tagSub: String) -> String {
                tidy(rowMatching(tagSub)?.firstByClass("rp-text")?.textContent() ?? "")
            }

            let locationNode = q.firstByClass("rp-locate")
            let pairs: [String] = q.byClass("rp-pair")
                .filter { pair in
                    !pair.hasAncestor { $0.hasClass("rp-verdict") && $0.hasClass("is-bad") }
                }
                .prefix(2)
                .compactMap { pair -> String? in
                    let from = tidy(pair.firstByClass("rp-pair-orig")?.textContent() ?? "")
                    let to = tidy(pair.firstByClass("rp-pair-opt")?.textContent() ?? "")
                    return (!from.isEmpty && !to.isEmpty) ? "\(from) ↔ \(to)" : nil
                }

            let mappedWord = wordBank.first(where: { $0.letter == answer.trimmingCharacters(in: .whitespaces).uppercased() })?.word
            let word = clozeWord(answer) ?? mappedWord
            let gloss: String? = word.flatMap { w in
                allWBItems.first { tidy($0.firstByClass("wb__word")?.textContent() ?? "") == w }
                    .map { tidy($0.firstByClass("wb__gloss")?.textContent() ?? "") }
            }

            let blankParagraph: HTMLNode? = word == nil ? nil : {
                for surface in surfaces {
                    for pNode in surface.descendants(where: { $0.id?.hasPrefix("p-") == true }) {
                        if pNode.descendants(where: { $0.tag == "u" }).contains(where: { tidy($0.textContent()) == noStr }) {
                            return pNode
                        }
                    }
                }
                return nil
            }()

            let clozeContext = blankParagraph.flatMap {
                printedParagraph($0, doc: doc, wordBank: wordBank, cloze: true)
            } ?? ""

            let locator = tidy(locationNode?.firstByClass("rp-locate-p")?.textContent() ?? "")
            var evidenceParagraph: Int?
            if let numStr = firstRegexGroup(#"^(?:P\s*|第\s*)(\d+)\s*段?$"#, in: locator, options: .caseInsensitive),
               let num = Int(numStr) {
                evidenceParagraph = num
            } else if let letterStr = firstRegexGroup(#"^([A-Z])\s*段$"#, in: locator),
                      let scalar = letterStr.unicodeScalars.first {
                evidenceParagraph = Int(scalar.value) - 64
            }

            let meaningNode = q.firstDescendant { $0.hasClass("lqp-trans-stem") || $0.hasClass("lqp-stem") }
            let noteMeaning = nonEmpty(tidy(meaningNode?.textContent() ?? ""), firstText("rp-reason-core"))
            let noteFocus = nonEmpty(taggedText("判型"), taggedText("词性槽"), taggedText("锚点"))
            let noteQuote = nonEmpty(
                tidy(locationNode?.firstByClass("rp-locate-en")?.textContent() ?? ""),
                tidy(q.firstByClass("rp-seam-text")?.textContent(excludingClasses: ["rp-seam-side"]) ?? ""),
                clozeContext
            )
            let clozeZh = !clozeContext.isEmpty ? tidy(blankParagraph?.byClass("lt-zh").map { $0.textContent() }.joined(separator: " ") ?? "") : ""
            let noteTranslation = nonEmpty(tidy(locationNode?.firstByClass("rp-locate-zh")?.textContent() ?? ""), clozeZh)
            let glossLine: String = {
                if let w = word, let g = gloss, !g.isEmpty { return "\(w) \(g)" }
                return ""
            }()
            let noteLanguage = [taggedText("拆句"), pairs.joined(separator: "；"), glossLine]
                .filter { !$0.isEmpty }
                .joined(separator: "\n")

            let notes = ExamQuestion.Notes(
                meaning: noteMeaning,
                focus: noteFocus,
                quote: noteQuote,
                translation: noteTranslation
            )

            let okVerdictNote = tidy(
                q.firstDescendant { $0.hasClass("rp-verdict") && $0.hasClass("is-ok") }?
                    .firstByClass("rp-verdict-note")?.textContent() ?? ""
            )
            let signalText = tidy(rowMatching("信号")?.byClass("rp-text").map { $0.textContent() }.joined(separator: " ") ?? "")
            let reason = nonEmpty(
                firstText("rp-reason-detail"),
                firstText("rp-seam-explain"),
                okVerdictNote,
                signalText,
                firstText("rp-pair-why"),
                firstText("rp-text")
            )

            let badVerdict = q.firstDescendant { $0.hasClass("rp-verdict") && $0.hasClass("is-bad") }
            let badVerdictNote = tidy(badVerdict?.firstByClass("rp-verdict-note")?.textContent() ?? "")
            let badVerdictReason = tidy(badVerdict?.firstByClass("rp-verdict-reason")?.textContent() ?? "")
            let badVerdictAll = tidy(badVerdict?.textContent() ?? "")
            let rivalNode = q.firstByClass("rp-rival")
            let rivalCombined = [
                tidy(rivalNode?.firstByClass("rp-rival-letter")?.textContent() ?? ""),
                tidy(rivalNode?.firstByClass("rp-rival-word")?.textContent() ?? ""),
                tidy(rivalNode?.firstByClass("rp-rival-detail")?.textContent() ?? ""),
                tidy(rivalNode?.firstByClass("rp-rival-why")?.textContent() ?? ""),
            ].filter { !$0.isEmpty }.joined(separator: " ")
            let trap = nonEmpty(
                badVerdictNote,
                badVerdictReason,
                badVerdictAll,
                rivalCombined,
                firstText("rp-disc-reason"),
                tidy(rivalNode?.textContent() ?? ""),
                firstText("rp-disc-item")
            )

            var options: [String] = []
            var seenOptions = Set<String>()
            for optNode in q.descendants(where: { $0.attrs["data-pdh-letter"] != nil }) {
                guard let letter = optNode.attrs["data-pdh-letter"], !letter.isEmpty else { continue }
                let formatted = "\(letter). \(tidy(optNode.textContent()))"
                if seenOptions.insert(formatted).inserted {
                    options.append(formatted)
                    if options.count == 4 { break }
                }
            }

            var optionMeanings: [String: String] = [:]
            for choices in q.byClass("lqp-trans-choices") {
                for li in choices.descendants(where: { $0.tag == "li" }) {
                    let labelText = tidy(li.firstByClass("lqp-trans-letter")?.textContent() ?? "")
                    guard let key = firstRegexGroup(#"^([A-D])[).．、]?$"#, in: labelText) else { continue }
                    let meaning = tidy(li.textContent(excludingClasses: ["lqp-trans-letter"]))
                    if !meaning.isEmpty && options.contains(where: { $0.hasPrefix("\(key). ") }) {
                        optionMeanings[key] = meaning
                    }
                }
            }

            let evidenceClues: [String] = q.descendants { $0.hasClass("rp-verdict") && $0.hasClass("is-ok") }
                .flatMap { $0.byClass("rp-pair-orig") }
                .map { tidy($0.textContent()) }
                .filter { !$0.isEmpty }

            let pdhStem = tidy(q.firstDescendant { $0.attrs["data-pdh-stem"] != nil }?.textContent() ?? "")
            let blankStem = blankParagraph.flatMap {
                printedParagraph($0, doc: doc, wordBank: wordBank, cloze: true, keepBlank: noStr)
            } ?? ""
            let rowTopicP = tidy(rowMatching("题目")?.firstDescendant { $0.tag == "p" }?.textContent() ?? "")
            let stem = nonEmpty(
                pdhStem,
                firstText("rp-cloze-stem"),
                blankStem,
                firstText("rp-stem-en"),
                rowTopicP,
                firstText("lqp-paper"),
                firstText("lqp-stem")
            )

            let qType = firstText("rp-qtype").replacingOccurrences(of: "（", with: "").replacingOccurrences(of: "）", with: "")

            rawQuestions.append(RawQuestion(
                no: qNo,
                notes: notes,
                language: noteLanguage,
                evidenceParagraph: evidenceParagraph,
                evidenceClues: evidenceClues,
                answer: answer,
                type: qType,
                stem: stem,
                options: options,
                optionMeanings: optionMeanings,
                reason: reason,
                trap: trap
            ))
        }

        // Kaoyan translation sections (`section2-part-c` / `section3`) encode sentence units in `.tqp-unit` (`id="s-N"`).
        for (idx, tUnit) in translationUnits.enumerated() {
            let num: Int = {
                if let uid = tUnit.id, let parsed = firstRegexGroup(#"(\d+)$"#, in: uid), let n = Int(parsed) {
                    return n
                }
                return idx + 1
            }()
            let rawStem = tidy(tUnit.firstByClass("tqp-stem")?.textContent() ?? "")
            let cleanQuote = rawStem
                .replacingOccurrences(of: #"^(?:\(\d+\)|\d+[.．、])\s*"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)

            func transRowText(_ tagSub: String) -> String {
                guard let row = tUnit.byClass("rp-row").first(where: { r in
                    r.byClass("rp-tag").map { $0.textContent() }.joined().contains(tagSub)
                }) else { return "" }
                return tidy(row.textContent(excludingClasses: ["rp-tag"]))
            }

            let refTranslation = transRowText("译文")
            let reorderNote = transRowText("调序")
            let chunkFocus = transRowText("意群")
            guard !rawStem.isEmpty || !refTranslation.isEmpty else { continue }
            rawQuestions.append(RawQuestion(
                no: num,
                notes: ExamQuestion.Notes(
                    meaning: refTranslation,
                    focus: chunkFocus,
                    quote: cleanQuote,
                    translation: refTranslation
                ),
                language: chunkFocus,
                evidenceParagraph: nil,
                evidenceClues: cleanQuote.isEmpty ? [] : [cleanQuote],
                answer: refTranslation.isEmpty ? "见解析" : "参考译文",
                type: passage.kind == "英译汉" ? "英译汉" : "翻译",
                stem: rawStem,
                options: [],
                optionMeanings: [:],
                reason: reorderNote,
                trap: ""
            ))
        }

        let examID: String = {
            if passage.articleUrl.contains("/cet6/articles/") {
                return passage.articleUrl
                    .replacingOccurrences(of: "https://english-exam.lazynote.cn/cet6/articles/", with: "")
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            }
            if passage.answerUrl.contains("/kaoyan/sections/") {
                return passage.answerUrl
                    .replacingOccurrences(of: "https://english-exam.lazynote.cn/kaoyan/sections/", with: "")
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            }
            return passage.articleUrl
                .replacingOccurrences(of: "https://english-exam.lazynote.cn/kaoyan/articles/", with: "")
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }()

        let resolved = resolveQuestionLocations(
            examID: examID,
            kind: passage.kind,
            answerUrl: passage.answerUrl,
            paragraphs: passage.paragraphs,
            rawQuestions: rawQuestions
        )
        let combinedGlosses = articleGlosses + sourceGlosses(doc)
        let vocab = buildStudyVocabulary(
            paragraphs: passage.paragraphs,
            questions: resolved.questions,
            sourceGlosses: combinedGlosses,
            questionLanguages: resolved.languages,
            questionClues: resolved.clues
        )

        return ExamDetail(
            title: passage.title,
            kind: passage.kind,
            articleUrl: passage.articleUrl,
            answerUrl: passage.answerUrl,
            cefr: passage.cefr,
            answersStatus: "ready",
            passageSourceUrl: passage.passageSourceUrl,
            paragraphs: passage.paragraphs,
            questions: resolved.questions,
            wordBank: wordBank.isEmpty ? nil : wordBank,
            vocabulary: vocab,
            review: passage.review,
            expectedQuestionCount: expectedQuestionCount > 0 ? expectedQuestionCount : nil
        )
    }

    private static func nonEmpty(_ candidates: String...) -> String {
        candidates.first(where: { !$0.isEmpty }) ?? ""
    }

    // MARK: - Evidence Resolution (Port of lib/exams/evidence.ts + reading-references.ts)

    private struct QuestionRef {
        let stem: String
        let answer: String
        let anchors: [(Int, String)]
        let page: Int?
        let reason: String?
    }

    private struct ReadingRef {
        let label: String
        let url: String
        let questions: [Int: QuestionRef]
    }

    private static func december2025(_ set: Int, _ questions: [Int: QuestionRef]) -> ReadingRef {
        ReadingRef(
            label: "CET通收录的逐题详解",
            url: "https://www.cettong.cn/library/cet6/2025_12_\(set)/answer.pdf",
            questions: questions
        )
    }

    private static let readingReferences: [String: ReadingRef] = [
        "2025-12-1/part3-section-c": december2025(1, [
            46: QuestionRef(stem: "pursue individual success", answer: "D", anchors: [(1, "we lose friends along the way")], page: 15, reason: nil),
            47: QuestionRef(stem: "radical individualism", answer: "A", anchors: [(3, "reevaluate the harm")], page: 15, reason: nil),
            48: QuestionRef(stem: "assumption of personal achievement", answer: "D", anchors: [(5, "working harder than the next person")], page: 15, reason: nil),
            49: QuestionRef(stem: "preached in many success stories", answer: "B", anchors: [(6, "Invest time in your relationships"), (6, "Invest time in your work instead")], page: 15, reason: nil),
            50: QuestionRef(stem: "regarding the pursuit of success", answer: "B", anchors: [(8, "they are our anchors"), (9, "having people to support and love you")], page: 16, reason: nil),
        ]),
        "2025-12-1/part3-section-c-2": december2025(1, [
            51: QuestionRef(stem: "today's America", answer: "C", anchors: [(2, "still struggling to separate"), (2, "at a crossroads"), (2, "the battle for equity")], page: 17, reason: "作者把今天的美国形容为站在十字路口，并指出公平仍是争论的核心。这支持 C 项：美国要实现真正的公平，还有很长的路要走。"),
            52: QuestionRef(stem: "black students in the past 20 years", answer: "A", anchors: [(3, "report by Citi")], page: 17, reason: nil),
            53: QuestionRef(stem: "bridge the differences", answer: "C", anchors: [(4, "by honoring King's legacy"), (5, "commitment to truthful dialogue")], page: 17, reason: nil),
            54: QuestionRef(stem: "according to a recent survey", answer: "D", anchors: [(7, "77 percent of Americans")], page: 17, reason: nil),
            55: QuestionRef(stem: "suggest Americans do", answer: "B", anchors: [(8, "heads buried in the sand"), (9, "working together to disrupt")], page: 17, reason: nil),
        ]),
        "2025-12-2/part3-section-c": december2025(2, [
            46: QuestionRef(stem: "about human beings", answer: "A", anchors: [(1, "cannot thrive independent")], page: 15, reason: nil),
            47: QuestionRef(stem: "solidarity in an increasingly diverse society", answer: "B", anchors: [(4, "complex and multifaceted character")], page: 15, reason: nil),
            48: QuestionRef(stem: "setting of communitarianism", answer: "C", anchors: [(5, "serve the common good")], page: 16, reason: nil),
            49: QuestionRef(stem: "what does solidarity entail", answer: "B", anchors: [(6, "extreme emphasis on individualism")], page: 16, reason: nil),
            50: QuestionRef(stem: "social theorists think of solidarity", answer: "C", anchors: [(7, "order and progress in society")], page: 16, reason: nil),
        ]),
        "2025-12-2/part3-section-c-2": december2025(2, [
            51: QuestionRef(stem: "finding of one study", answer: "D", anchors: [(1, "tendency to seek power")], page: 17, reason: nil),
            52: QuestionRef(stem: "problem with people", answer: "B", anchors: [(3, "degree of emotional vulnerability")], page: 17, reason: nil),
            53: QuestionRef(stem: "underlying anxiety", answer: "D", anchors: [(4, "react harshly")], page: 18, reason: nil),
            54: QuestionRef(stem: "rejection of their advice", answer: "A", anchors: [(5, "perceived as a threat")], page: 18, reason: nil),
            55: QuestionRef(stem: "avoid unnecessary conflict", answer: "C", anchors: [(9, "individual's underlying reasons")], page: 18, reason: nil),
        ]),
        "2025-12-3/part3-section-c": december2025(3, [
            46: QuestionRef(stem: "about practicing mindfulness", answer: "B", anchors: [(3, "more fully present"), (3, "judgments of good and bad")], page: 7, reason: nil),
            47: QuestionRef(stem: "according to Jenny Odell", answer: "B", anchors: [(4, "transformed into a commodity")], page: 7, reason: nil),
            48: QuestionRef(stem: "prevalent use of mobile phones", answer: "A", anchors: [(5, "perpetual diversion")], page: 7, reason: nil),
            49: QuestionRef(stem: "according to some scholars", answer: "C", anchors: [(6, "stronger, healthier relationships")], page: 8, reason: nil),
            50: QuestionRef(stem: "in another person's presence", answer: "C", anchors: [(8, "complete attention without judgment")], page: 8, reason: nil),
        ]),
        "2025-12-3/part3-section-c-2": december2025(3, [
            51: QuestionRef(stem: "respond to the Captcha test", answer: "D", anchors: [(2, "Like a lamb, I complied")], page: 9, reason: nil),
            52: QuestionRef(stem: "ironic about the Captcha test", answer: "C", anchors: [(4, "The Turing test was conceived"), (4, "machines make us do tricks")], page: 9, reason: nil),
            53: QuestionRef(stem: "metaphor of the boiling frog", answer: "B", anchors: [(5, "so subtly conditioned")], page: 9, reason: nil),
            54: QuestionRef(stem: "Brett Frischmann and Evan Selinger", answer: "A", anchors: [(7, "means to ends that are not ours")], page: 10, reason: nil),
            55: QuestionRef(stem: "smart enough to jump out", answer: "D", anchors: [(7, "smart enough to jump out"), (7, "have to Google it")], page: 10, reason: nil),
        ]),
        "2017-12-1/part3-section-c-1": ReadingRef(
            label: "云南新东方逐题解析",
            url: "https://cet4-6.xdf.cn/201712/10745770_3.html",
            questions: [
                47: QuestionRef(stem: "about kola nuts", answer: "C", anchors: [(5, "By the late 19th century"), (5, "into medicines")], page: nil, reason: nil),
                48: QuestionRef(stem: "kola-extract colas", answer: "A", anchors: [(5, "fell from grace")], page: nil, reason: nil),
                50: QuestionRef(stem: "passage mainly about", answer: "A", anchors: [], page: nil, reason: nil),
            ]
        ),
        "2017-12-1/part3-section-c-2": ReadingRef(
            label: "云南新东方逐题解析",
            url: "https://cet4-6.xdf.cn/201712/10745770_4.html",
            questions: [
                51: QuestionRef(stem: "American cities twenty years ago", answer: "C", anchors: [(1, "the two types of cities")], page: nil, reason: nil),
                52: QuestionRef(stem: "from the passage about 18-hour cities", answer: "B", anchors: [(2, "attract more real estate investment")], page: nil, reason: nil),
                53: QuestionRef(stem: "many downtown cores", answer: "D", anchors: [(3, "abandoned after work hours")], page: nil, reason: nil),
                54: QuestionRef(stem: "new downtown areas", answer: "C", anchors: [(4, "improved walkability")], page: nil, reason: nil),
                55: QuestionRef(stem: "brought to the local residents", answer: "D", anchors: [(5, "stable employment for residents")], page: nil, reason: nil),
            ]
        ),
    ]

    private static func typography(_ s: String) -> String {
        s.replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "“", with: "\"")
            .replacingOccurrences(of: "”", with: "\"")
            .replacingOccurrences(of: "‐", with: "-")
            .replacingOccurrences(of: "‑", with: "-")
    }

    private struct EvidenceHit {
        let paragraph: String
        let number: Int
        let start: Int
        let end: Int
    }

    private static func locateEvidence(paragraphs: [String], quote: String, hint: Int?) -> EvidenceHit? {
        let trimmed = quote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = typography(trimmed).split(whereSeparator: \.isWhitespace)
            .map { NSRegularExpression.escapedPattern(for: String($0)) }
        guard !parts.isEmpty else { return nil }
        let pattern = "(?<![a-zA-Z0-9])" + parts.joined(separator: "\\s+") + "(?![a-zA-Z0-9])"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }

        var matches: [EvidenceHit] = []
        for (i, paragraph) in paragraphs.enumerated() {
            if let hint, hint != i + 1 { continue }
            let norm = typography(paragraph) as NSString
            let hits = regex.matches(in: norm as String, range: NSRange(location: 0, length: norm.length))
            for m in hits {
                matches.append(EvidenceHit(paragraph: paragraph, number: i + 1, start: m.range.location, end: NSMaxRange(m.range)))
                if matches.count > 1 { return nil }
            }
        }
        guard matches.count == 1 else { return nil }
        let hit = matches[0]

        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = hit.paragraph
        tokenizer.setLanguage(.english)
        var sentences: [(start: Int, end: Int, text: String)] = []
        tokenizer.enumerateTokens(in: hit.paragraph.startIndex..<hit.paragraph.endIndex) { range, _ in
            let sStart = range.lowerBound.utf16Offset(in: hit.paragraph)
            let sEnd = range.upperBound.utf16Offset(in: hit.paragraph)
            if sStart < hit.end && sEnd > hit.start {
                sentences.append((sStart, sEnd, String(hit.paragraph[range])))
            }
            return true
        }
        guard let first = sentences.first, let last = sentences.last else { return nil }
        let leadTrim = first.text.prefix(while: \.isWhitespace).utf16.count
        let trailTrim = first.text == last.text
            ? (last.text.reversed().prefix(while: \.isWhitespace).reduce(0) { $0 + String($1).utf16.count })
            : (last.text.reversed().prefix(while: \.isWhitespace).reduce(0) { $0 + String($1).utf16.count })
        let start = first.start + leadTrim
        let end = max(start, last.end - trailTrim)
        return EvidenceHit(paragraph: hit.paragraph, number: hit.number, start: start, end: end)
    }

    private static func groupSentences(_ hits: [EvidenceHit]) -> [Int: [ExamLocation.Evidence.Span]] {
        let sorted = hits.sorted { a, b in a.number != b.number ? a.number < b.number : a.start < b.start }
        var grouped: [Int: [ExamLocation.Evidence.Span]] = [:]
        for hit in sorted {
            var spans = grouped[hit.number] ?? []
            if let last = spans.last, last.end >= hit.start {
                spans[spans.count - 1] = ExamLocation.Evidence.Span(start: last.start, end: max(last.end, hit.end))
            } else {
                spans.append(ExamLocation.Evidence.Span(start: hit.start, end: hit.end))
            }
            grouped[hit.number] = spans
        }
        return grouped
    }

    private static func questionEvidence(paragraphs: [String], question: RawQuestion) -> [Int: [ExamLocation.Evidence.Span]] {
        let hint = question.evidenceParagraph
        let sourceQuote = question.notes.quote
        let match = locateEvidence(paragraphs: paragraphs, quote: sourceQuote, hint: hint)
        if match == nil, hint != nil, !sourceQuote.isEmpty,
           locateEvidence(paragraphs: paragraphs, quote: sourceQuote, hint: nil) != nil {
            return [:]
        }
        if let word = clozeWord(question.answer), let match {
            let ns = match.paragraph as NSString
            if match.start >= 0, match.end <= ns.length,
               match.paragraph.trimmingCharacters(in: .whitespacesAndNewlines) == ns.substring(with: NSRange(location: match.start, length: match.end - match.start)) {
                let stem = question.stem
                    .replacingOccurrences(of: #"^\s*\d+\s*[.．]\s*"#, with: "", options: .regularExpression)
                    .replacingOccurrences(of: #"_*\(\d+\)_*"#, with: word, options: .regularExpression)
                if let narrow = locateEvidence(paragraphs: paragraphs, quote: stem, hint: match.number)
                    ?? locateEvidence(paragraphs: paragraphs, quote: word, hint: match.number) {
                    return groupSentences([narrow])
                }
                return [match.number: []]
            }
        }
        if let match { return groupSentences([match]) }

        var clues: [String] = []
        if matchesRegex(#"\.{3,}|…"#, in: sourceQuote) {
            clues.append(sourceQuote)
        }
        clues.append(contentsOf: question.evidenceClues)
        var hits: [EvidenceHit] = []
        for clue in clues {
            let fragments = clue.replacingOccurrences(of: #"\.{3,}|…+"#, with: "\u{001F}", options: .regularExpression)
                .split(separator: "\u{001F}")
            for frag in fragments {
                let part = frag.trimmingCharacters(in: .whitespacesAndNewlines)
                if part.split(whereSeparator: \.isWhitespace).count >= 3,
                   let hit = locateEvidence(paragraphs: paragraphs, quote: part, hint: hint) {
                    hits.append(hit)
                }
            }
        }
        var cited = groupSentences(hits)
        if cited.isEmpty, sourceQuote.isEmpty, let hint, hint >= 1, hint <= paragraphs.count {
            cited[hint] = []
        }
        return cited
    }

    private struct ResolvedQuestions {
        let questions: [ExamQuestion]
        let languages: [Int: String]
        let clues: [Int: [String]]
    }

    private static func resolveQuestionLocations(
        examID: String,
        kind: String,
        answerUrl: String,
        paragraphs: [String],
        rawQuestions: [RawQuestion]
    ) -> ResolvedQuestions {
        struct Finding {
            let question: RawQuestion
            var location: ExamLocation
            let reviewed: Bool
            let printed: [Int: [ExamLocation.Evidence.Span]]
            let refReason: String?
        }

        let unverified = ExamLocation(status: "unverified", paragraphs: [], source: nil)
        let wholePassagePattern = #"\b(?:what (?:is (?:the|this) passage mainly about|(?:is|was) the (?:main (?:idea|purpose|point)|central (?:idea|theme)) of (?:the|this) (?:passage|article))|(?:best|most (?:appropriate|suitable)) title for (?:the|this) (?:passage|article)|(?:passage|article) (?:is mainly (?:about|concerned with)|mainly (?:discusses|deals with)))\b"#
        let book = readingReferences[examID]

        func mapToEvidence(_ dict: [Int: [ExamLocation.Evidence.Span]]) -> [ExamLocation.Evidence] {
            dict.keys.sorted().map { ExamLocation.Evidence(paragraph: $0, spans: dict[$0] ?? []) }
        }

        var findings: [Finding] = rawQuestions.map { q in
            let printed = questionEvidence(paragraphs: paragraphs, question: q)
            if let book, let ref = book.questions[q.no],
               typography(q.stem).lowercased().contains(ref.stem.lowercased()) {
                if q.answer.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() != ref.answer {
                    return Finding(question: q, location: unverified, reviewed: false, printed: printed, refReason: nil)
                }
                let src = ExamLocation.Source(
                    label: book.label,
                    url: book.url + (ref.page.map { "#page=\($0)" } ?? "")
                )
                if ref.anchors.isEmpty {
                    return Finding(
                        question: q,
                        location: ExamLocation(status: "overview", paragraphs: [], source: src),
                        reviewed: true, printed: printed, refReason: ref.reason
                    )
                }
                let hits = ref.anchors.compactMap { locateEvidence(paragraphs: paragraphs, quote: $0.1, hint: $0.0) }
                if hits.count == ref.anchors.count {
                    return Finding(
                        question: q,
                        location: ExamLocation(status: "located", paragraphs: mapToEvidence(groupSentences(hits)), source: src),
                        reviewed: true, printed: printed, refReason: ref.reason
                    )
                }
                return Finding(question: q, location: unverified, reviewed: false, printed: printed, refReason: nil)
            }

            let src = ExamLocation.Source(label: "懒笔记题解", url: "\(answerUrl)#q-\(q.no)")
            let overviewType = matchesRegex(#"^(?:全文)?(?:主旨(?:大意)?题|标题题)$"#, in: q.type)
            if kind == "仔细阅读" || kind == "阅读理解",
               (matchesRegex(wholePassagePattern, in: q.stem, options: .caseInsensitive)
                || (overviewType && !matchesRegex(#"\bparagraphs?\b"#, in: q.stem, options: .caseInsensitive))) {
                return Finding(
                    question: q,
                    location: ExamLocation(status: "overview", paragraphs: [], source: src),
                    reviewed: false, printed: printed, refReason: nil
                )
            }
            if kind == "长篇阅读",
               let letter = firstRegexGroup(#"^(?:段落\s*)?([A-Z])(?:\s*段)?$"#, in: q.answer),
               let scalar = letter.unicodeScalars.first {
                let targetPara = Int(scalar.value) - 64
                if printed.keys.contains(where: { $0 != targetPara }) {
                    return Finding(question: q, location: unverified, reviewed: false, printed: printed, refReason: nil)
                }
            }
            let loc = !printed.isEmpty
                ? ExamLocation(status: "located", paragraphs: mapToEvidence(printed), source: src)
                : unverified
            return Finding(question: q, location: loc, reviewed: false, printed: printed, refReason: nil)
        }

        // Reading-order check for Careful Reading / Kaoyan Reading (exact port of checkReadingOrder)
        if kind == "仔细阅读" || kind == "阅读理解" {
            let locatedIndices = findings.indices
                .filter { findings[$0].location.status == "located" && !findings[$0].location.paragraphs.isEmpty }
                .sorted { findings[$0].question.no < findings[$1].question.no }
            if locatedIndices.count > 1 {
                let base = locatedIndices.count + 1
                struct Step {
                    let findingIdx: Int
                    let paragraph: Int
                    let lastParagraph: Int
                    let offset: Int?
                    let weight: Int
                }
                let steps: [Step] = locatedIndices.map { idx in
                    let f = findings[idx]
                    let first = f.location.paragraphs[0]
                    let last = f.location.paragraphs[f.location.paragraphs.count - 1]
                    let weight = (f.reviewed ? base * base : 0) + base + (first.spans.isEmpty ? 0 : 1)
                    return Step(findingIdx: idx, paragraph: first.paragraph, lastParagraph: last.paragraph, offset: first.spans.first?.start, weight: weight)
                }
                let coarse = Set(steps.filter { $0.offset == nil }.map(\.paragraph))
                func inOrder(_ prev: Step, _ next: Step) -> Bool {
                    if prev.lastParagraph > next.lastParagraph { return false }
                    if prev.paragraph != next.paragraph { return prev.paragraph < next.paragraph }
                    return coarse.contains(next.paragraph) || (prev.offset ?? 0) <= (next.offset ?? 0)
                }
                func bestWithout(_ exclude: Int = -1) -> Int {
                    var scores = Array(repeating: 0, count: steps.count)
                    var best = 0
                    for i in steps.indices {
                        if i == exclude { continue }
                        var prefix = 0
                        for j in 0..<i where j != exclude && inOrder(steps[j], steps[i]) {
                            prefix = max(prefix, scores[j])
                        }
                        scores[i] = prefix + steps[i].weight
                        best = max(best, scores[i])
                    }
                    return best
                }
                let best = bestWithout()
                for i in steps.indices where bestWithout(i) == best {
                    findings[steps[i].findingIdx].location = unverified
                }
            }
        }

        var outQuestions: [ExamQuestion] = []
        var outLanguages: [Int: String] = [:]
        var outClues: [Int: [String]] = [:]
        outQuestions.reserveCapacity(findings.count)

        for f in findings {
            let q = f.question
            let agrees = f.location.paragraphs.contains { entry in
                guard let original = f.printed[entry.paragraph] else { return false }
                if original.isEmpty || entry.spans.isEmpty { return true }
                return entry.spans.contains { a in
                    original.contains { b in a.start < b.end && b.start < a.end }
                }
            }
            let attempted = q.evidenceParagraph != nil || !q.notes.quote.isEmpty || !q.evidenceClues.isEmpty
            if (f.reviewed || attempted) && !agrees && f.location.status != "overview" {
                let clearedNotes = ExamQuestion.Notes(meaning: q.notes.meaning, focus: "", quote: "", translation: "")
                outQuestions.append(ExamQuestion(
                    no: q.no,
                    stem: q.stem,
                    answer: q.answer,
                    type: q.type,
                    reason: f.refReason ?? "",
                    trap: "",
                    options: q.options,
                    notes: clearedNotes,
                    optionMeanings: q.optionMeanings.isEmpty ? nil : q.optionMeanings,
                    location: f.location
                ))
                outLanguages[q.no] = ""
                outClues[q.no] = []
            } else {
                outQuestions.append(ExamQuestion(
                    no: q.no,
                    stem: q.stem,
                    answer: q.answer,
                    type: q.type,
                    reason: q.reason,
                    trap: q.trap,
                    options: q.options,
                    notes: q.notes,
                    optionMeanings: q.optionMeanings.isEmpty ? nil : q.optionMeanings,
                    location: f.location
                ))
                outLanguages[q.no] = q.language
                outClues[q.no] = q.evidenceClues
            }
        }
        return ResolvedQuestions(questions: outQuestions, languages: outLanguages, clues: outClues)
    }

    // MARK: - Study Vocabulary Extraction (Port of lib/exams/study-vocabulary.ts)

    private static let collocations: [String: String] = [
        "be exposed to": "接触到，暴露于", "be worried about": "对……感到担忧", "be concerned about": "关心，担忧",
        "according to": "根据", "in terms of": "就……而言", "as a result of": "由于", "as a result": "因此",
        "contribute to": "促成，有助于", "lead to": "导致", "result in": "造成", "result from": "由……引起",
        "give rise to": "引起", "account for": "解释，占……比例", "depend on": "取决于，依赖", "rely on": "依靠",
        "focus on": "聚焦于", "concentrate on": "专注于", "cope with": "应对", "deal with": "处理",
        "be likely to": "很可能", "be prone to": "易于", "be associated with": "与……有关", "be related to": "与……相关",
        "in response to": "作为对……的回应", "in contrast to": "与……形成对比", "in addition to": "除……以外",
        "instead of": "代替", "regardless of": "不论", "despite the fact that": "尽管", "in spite of": "尽管",
        "play a role in": "在……中起作用", "take advantage of": "利用", "make use of": "利用", "keep track of": "跟踪记录",
        "pay attention to": "留意", "have an impact on": "对……有影响", "have access to": "有机会使用或接触",
        "take into account": "考虑到", "come up with": "想出", "point out": "指出", "carry out": "开展，执行",
        "bring about": "导致", "give up": "放弃", "pull out": "退出", "double down": "加大投入",
        "in the long run": "从长远看", "at the expense of": "以……为代价", "in the context of": "在……背景下",
        "be responsible for": "对……负责", "be aware of": "意识到", "be involved in": "参与", "amount to": "合计，相当于",
        "stem from": "源于", "in turn": "进而，依次", "in particular": "尤其", "in common": "共有",
        "screen time": "使用屏幕的时间", "media": "媒体，传播媒介", "social media": "社交媒体",
        "explicit content": "露骨内容", "take place": "发生", "get ahead": "取得进展", "keep up with": "跟上",
        "in favor of": "支持", "take part in": "参加", "give way to": "让位于", "more likely to": "更有可能",
        "range from": "范围从……起", "make a difference": "产生影响", "sort out": "理清，解决",
        "figure out": "弄明白", "end up": "最终落得",
    ]

    private static func freqRank(_ frequency: String?) -> Int {
        switch frequency {
        case "30+": return 30
        case "11–30", "11-30": return 20
        case "6–10", "6-10": return 10
        case "3–5", "3-5": return 5
        case "2": return 2
        case "1": return 1
        default: return 0
        }
    }

    static func buildStudyVocabulary(
        paragraphs: [String],
        questions: [ExamQuestion],
        sourceGlosses: [Gloss],
        questionLanguages: [Int: String] = [:],
        questionClues: [Int: [String]] = [:]
    ) -> StudyVocabulary {
        var definitions = collocations
        var paraphrases: [String: String] = [:]
        var pairs: [(original: String, option: String)] = []

        for q in questions {
            let lang = questionLanguages[q.no] ?? ""
            for rawPair in lang.split(whereSeparator: { $0 == "；" || $0 == "\n" }) {
                let sides = rawPair.split(separator: "↔", maxSplits: 1)
                    .map { Grammar.key(String($0)).trimmingCharacters(in: CharacterSet(charactersIn: ".!?")) }
                guard sides.count == 2, !sides[0].isEmpty, !sides[1].isEmpty else { continue }
                if sides.allSatisfy({ $0.split(separator: " ").count <= 12 }) {
                    pairs.append((sides[0], sides[1]))
                }
                for i in 0..<2 {
                    let term = sides[i]
                    if matchesRegex(#"^[a-z]+(?:[-' ][a-z]+){0,4}$"#, in: term) {
                        paraphrases[term] = sides[1 - i]
                    }
                }
            }
        }

        for gloss in sourceGlosses where !gloss.meaning.isEmpty {
            let key = Grammar.key(gloss.term)
            if !key.isEmpty { definitions[key] = gloss.meaning }
        }

        let library = Library.shared
        let fullPassage = paragraphs.joined(separator: "\n\n")
        let normalizedPassage = Grammar.key(fullPassage)

        // Collect word-level hits in passage via CoreDictionary + CET-6 + glosses
        var wordCounts: [String: Int] = [:]
        var wordForms: [String: Set<String>] = [:]
        var wordFreq: [String: String] = [:]

        for token in Grammar.tokens(in: fullPassage) where Grammar.isWord(token.text) {
            let key = Grammar.key(token.text)
            guard key.count >= 3 else { continue }
            let entries = library.coreEntries(token.text)
            if !entries.isEmpty {
                for entry in entries {
                    let lemma = Grammar.key(entry.word)
                    wordCounts[lemma, default: 0] += 1
                    wordForms[lemma, default: []].insert(key)
                    if let freq = entry.frequency, !freq.isEmpty { wordFreq[lemma] = freq }
                }
            } else if library.isCET6Word(key) || definitions[key] != nil || paraphrases[key] != nil {
                wordCounts[key, default: 0] += 1
                wordForms[key, default: []].insert(key)
            }
        }

        // Collect phrase-level hits from collocations, glosses, paraphrases, and dictionary phrases
        var candidatePhrases = Set<String>()
        for key in definitions.keys where key.contains(" ") { candidatePhrases.insert(key) }
        for key in paraphrases.keys where key.contains(" ") { candidatePhrases.insert(key) }
        for key in library.dictionaryPhrases where normalizedPassage.contains(key) { candidatePhrases.insert(key) }

        for phrase in candidatePhrases where normalizedPassage.contains(phrase) {
            let pattern = "(?<![a-z'-])" + NSRegularExpression.escapedPattern(for: phrase).replacingOccurrences(of: " ", with: "\\s+") + "(?![a-z'-])"
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                let ns = normalizedPassage as NSString
                let count = regex.numberOfMatches(in: normalizedPassage, range: NSRange(location: 0, length: ns.length))
                if count > 0 {
                    wordCounts[phrase] = count
                    wordForms[phrase] = [phrase]
                }
            }
        }

        // Identify terms appearing in tested stems/correct options and evidence quotes/clues
        let targetText = Grammar.key(questions.map { q in
            let letter = firstRegexGroup(#"^([A-O])(?=$|[).\s])"#, in: q.answer)
            let correctOpt = letter.flatMap { l in q.options.first { $0.hasPrefix("\(l). ") } }
            return [q.stem, correctOpt ?? "", q.answer].filter { !$0.isEmpty }.joined(separator: "\n")
        }.joined(separator: "\n"))

        let evidenceText = Grammar.key(questions.flatMap { q -> [String] in
            let isClozeAns = clozeWord(q.answer) != nil
            var items: [String] = isClozeAns ? [] : [q.notes?.quote ?? ""]
            items.append(contentsOf: questionClues[q.no] ?? [])
            return items
        }.joined(separator: "\n"))

        func tokenSet(of text: String) -> Set<String> {
            var set = Set<String>()
            for tok in Grammar.tokens(in: text) where Grammar.isWord(tok.text) {
                let k = Grammar.key(tok.text)
                set.insert(k)
                for entry in library.coreEntries(tok.text) { set.insert(Grammar.key(entry.word)) }
            }
            return set
        }
        let testedTokens = tokenSet(of: targetText)
        let evidenceTokens = tokenSet(of: evidenceText)

        func matchesTerm(_ term: String, forms: Set<String>, inText text: String, tokens: Set<String>) -> Bool {
            if term.contains(" ") { return text.contains(term) }
            return tokens.contains(term) || forms.contains(where: { tokens.contains($0) })
        }

        struct Candidate {
            let term: String
            let forms: [String]
            let count: Int
            let pair: (original: String, option: String)?
            let score: Double
            let reason: String
        }

        var ranked: [Candidate] = []
        ranked.reserveCapacity(wordCounts.count)

        for (term, count) in wordCounts {
            let formsSet = wordForms[term] ?? [term]
            let forms = Array(formsSet)
            let pair = pairs.first(where: { $0.original == term })
                ?? pairs.first(where: { p in forms.contains { p.original.contains($0) } })
            let paired = paraphrases[term] != nil || pair != nil
            let isTested = matchesTerm(term, forms: formsSet, inText: targetText, tokens: testedTokens)
            let isEvidence = matchesTerm(term, forms: formsSet, inText: evidenceText, tokens: evidenceTokens)
            let keyHit = paired || isTested
            let freq = wordFreq[term]
            let rankVal = freqRank(freq)
            let isColloc = collocations[term] != nil
            let isCet6 = library.isCET6Word(term)

            let score = (paired ? 95.0 : keyHit ? 70.0 : isEvidence ? 48.0 : 0.0)
                + (keyHit && isEvidence ? 25.0 : 0.0)
                + Double(min(rankVal, 30)) * 0.6
                + Double(min(count, 6)) * 2.0
                + (isColloc ? 6.0 : 0.0)
                + (isCet6 ? 8.0 : 0.0)

            let reason: String = if paired {
                "题中同义改写"
            } else if keyHit {
                "题干或答案用词"
            } else if isEvidence {
                "解题依据用词"
            } else if let freq {
                "黄皮书词频 \(freq)"
            } else if isCet6 {
                "六级词汇"
            } else if count > 1 {
                "本文出现 \(count) 次"
            } else if term.contains(" ") {
                "本文搭配"
            } else {
                "本文用词"
            }

            ranked.append(Candidate(term: term, forms: forms, count: count, pair: pair, score: score, reason: reason))
        }

        ranked.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            return a.term < b.term
        }

        // Segment paragraphs into sentences once for example lookup
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.setLanguage(.english)
        var examples: [(text: String, norm: String, paragraph: Int)] = []
        for (i, para) in paragraphs.enumerated() {
            tokenizer.string = para
            tokenizer.enumerateTokens(in: para.startIndex..<para.endIndex) { range, _ in
                let text = String(para[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    examples.append((text, Grammar.key(text), i + 1))
                }
                return true
            }
        }

        var wordsOut: [StudyVocabulary.Item] = []
        var phrasesOut: [StudyVocabulary.Item] = []

        for item in ranked {
            let isPhrase = item.term.contains(" ")
            if isPhrase && phrasesOut.count >= 8 { continue }
            if !isPhrase && wordsOut.count >= 8 { continue }
            if wordsOut.count >= 8 && phrasesOut.count >= 8 { break }

            let escapedForms = item.forms.map {
                NSRegularExpression.escapedPattern(for: $0).replacingOccurrences(of: " ", with: "\\s+")
            }
            let pattern = "(?<![a-z'-])(?:" + escapedForms.joined(separator: "|") + ")(?![a-z'-])"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { continue }
            guard let example = examples.first(where: { ex in
                let ns = ex.norm as NSString
                return regex.firstMatch(in: ex.norm, range: NSRange(location: 0, length: ns.length)) != nil
            }) else { continue }

            let alternative = paraphrases[item.term]
            let meaning = definitions[item.term]
                ?? library.rawStudyGloss(for: item.term)
                ?? (alternative.map { "题中改写为 \($0)" } ?? "")
            let studyItem = StudyVocabulary.Item(
                term: item.term,
                meaning: meaning,
                reason: item.reason,
                example: example.text,
                paragraph: example.paragraph,
                rewrite: item.pair.map { "\($0.original) ↔ \($0.option)" }
            )
            if isPhrase {
                phrasesOut.append(studyItem)
            } else {
                wordsOut.append(studyItem)
            }
        }

        return StudyVocabulary(words: wordsOut, phrases: phrasesOut)
    }
}
