import Foundation
import OSLog

enum ClientError: LocalizedError {
    case invalidResponse, noModelConsent, noMemo, invalidConnection, timeout, unconfirmed
    case rejected(String, String?, String?)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "服务返回的数据无法读取，请稍后重试。"
        case .noModelConsent:
            return "在设置中允许使用在线 AI 后，即可运行此功能。"
        case .noMemo:
            return "请先在设置中连接墨墨。"
        case .invalidConnection:
            return "请填写有效的 HTTPS 服务地址、API Key 和模型名称。"
        case .timeout:
            return "等待服务响应超时，请检查网络后重试。"
        case .unconfirmed:
            return "上次添加的结果待确认，请先重新核对学习记录。"
        case let .rejected(message, code, requestId):
            let visibleCode = code?.hasPrefix("http_") == true ? nil : code
            if let visibleCode {
                return message + "（\(visibleCode)\(requestId.map { " · " + $0.prefix(8) } ?? "")）"
            }
            if let requestId, !requestId.isEmpty {
                return message + "（\(requestId.prefix(8))）"
            }
            return message
        case let .network(message):
            return message
        }
    }

    var isConfirmedMemoRejection: Bool {
        guard case let .rejected(_, code?, _) = self else { return false }
        return ["memo_lookup_unavailable", "memo_word_not_found", "memo_word_mismatch",
                "memo_http_401", "memo_http_403", "memo_http_404", "memo_http_429",
                "study_data_not_found", "http_400", "http_413", "http_422", "http_499"].contains(code)
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    private let log = Logger(subsystem: "cn.cadence.reader", category: "api-latency")

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        guard metrics.taskInterval.duration >= 3,
              let path = task.originalRequest?.url?.path,
              path.hasPrefix("/api/"),
              let endpoint = Client.Endpoint(rawValue: String(path.dropFirst(5))),
              let hop = metrics.transactionMetrics.last else { return }
        func ms(_ start: Date?, _ end: Date?) -> Int {
            guard let start, let end else { return -1 }
            return Int(end.timeIntervalSince(start) * 1_000)
        }
        let firstByte = ms(hop.requestEndDate, hop.responseStartDate)
        let tls = ms(hop.secureConnectionStartDate, hop.secureConnectionEndDate)
        let dns = ms(hop.domainLookupStartDate, hop.domainLookupEndDate)
        let total = Int(metrics.taskInterval.duration * 1_000)
        let requestID = (hop.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "X-Request-ID")
        let id = requestID.flatMap(UUID.init(uuidString:))?.uuidString ?? "-"
        log.info("endpoint=\(endpoint.rawValue, privacy: .public) totalMs=\(total) dnsMs=\(dns) tlsMs=\(tls) firstByteWaitMs=\(firstByte) reused=\(hop.isReusedConnection) id=\(id, privacy: .public)")
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct Client {
    struct Body: Encodable {
        var action, id, query, kind, category: String?
        var no, year: Int?
        var ratingOnly: Bool?
        var sentence, word: String?
        var reading: ReadingContext?
        var useServerDefault: Bool?
        var token, book, article, spelling, lemma: String?
        var example: ExampleDraft?
        var image, instruction: String?
    }

    struct Search: Decodable {
        let hits: [ExamHit]
        let assisted: Bool
        let keywords: [String]?

        init(hits: [ExamHit], assisted: Bool, keywords: [String]? = nil) {
            self.hits = hits
            self.assisted = assisted
            self.keywords = keywords
        }
    }
    struct Books: Decodable { let books: [Book] }
    struct Models: Decodable { let models: [String] }
    struct Match: Decodable { let matches: [ArticleWord] }
    struct Plan: Decodable { let status: String }
    struct SavedExamples: Decodable { let examples: [Example] }
    struct SavedExample: Decodable { let example: Example }
    struct ImageText: Decodable { let text: String }
    struct Summary: Decodable { let summary: String }
    struct Rating: Decodable { let rating: ExamRating }
    struct Translations: Decodable { let parts: [ExamTranslation] }

    static let shared = Client()
    static let fallback = URL(string: "https://esa-1npb.onrender.com")!

    let base: URL
    private let session: URLSession

    init(base: URL? = nil, configuration: URLSessionConfiguration = .ephemeral) {
        let rawOrigin = (Bundle.main.object(forInfoDictionaryKey: "CadenceAPIOrigin") as? String)
            ?? (Bundle.main.object(forInfoDictionaryKey: "ClauseAPIOrigin") as? String)
        let configured = rawOrigin.flatMap(URL.init(string:))
        self.base = base ?? configured.flatMap { Self.isSecure($0) ? $0 : nil } ?? Self.fallback
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 155
        configuration.timeoutIntervalForResource = 160
        session = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
    }

    static func isSecure(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host != nil && url.user == nil &&
            url.password == nil && url.query == nil && url.fragment == nil
    }

    func wakeService() async {
        guard Self.isSecure(base) else { return }
        var request = URLRequest(url: base.appendingPathComponent("api/ready"))
        request.httpMethod = "HEAD"
        _ = try? await session.data(for: request)
    }

    enum Endpoint: String {
        case analyze, exams, models
        case word = "translate-word"
        case image = "extract-image"
        case article = "maimemo/article"
        case phrases = "maimemo/phrases"
        case addWord = "maimemo/add-word"
    }

    static func timeout(for endpoint: Endpoint, action: String?) -> TimeInterval {
        switch endpoint {
        case .article:
            switch action {
            case "plan", "book-word": return 20
            case "books", "match": return 35
            default: return 95
            }
        case .phrases, .addWord:
            return 35
        case .models:
            return 30
        case .analyze, .exams, .word, .image:
            return 95
        }
    }

    func post<Value: Decodable>(_ endpoint: Endpoint, _ body: Body, as: Value.Type = Value.self) async throws -> Value {
        guard Self.isSecure(base) else { throw ClientError.invalidConnection }
        var request = URLRequest(url: base.appendingPathComponent("api").appendingPathComponent(endpoint.rawValue))
        request.httpMethod = "POST"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = Self.timeout(for: endpoint, action: body.action)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, http) = try await fetch(request, failureMessage: "无法连接Cadence服务，请检查网络后重试。")
        let decoder = JSONDecoder()
        guard (200..<300).contains(http.statusCode) else {
            if let failure = try? decoder.decode(ServiceFailure.self, from: data) {
                throw ClientError.rejected(failure.error, failure.code ?? "http_\(http.statusCode)", failure.requestId)
            }
            throw ClientError.rejected("Cadence服务暂时不可用，请稍后重试。", "HTTP \(http.statusCode)", nil)
        }
        guard let result = try? decoder.decode(Value.self, from: data) else { throw ClientError.invalidResponse }
        return result
    }

    func fetch(_ request: URLRequest, failureMessage: String) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            if error.code == .cancelled || Task.isCancelled { throw CancellationError() }
            if error.code == .timedOut { throw ClientError.timeout }
            throw ClientError.network(failureMessage)
        }
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw ClientError.invalidResponse }
        return (data, http)
    }

    private struct ServiceFailure: Decodable {
        let error: String
        let code, requestId: String?
    }

    // MARK: - Direct MaiMemo Open API (Planned Stubborn Words Only)

    struct StubbornRaw: Sendable {
        let word: String
        let meaning: String?
    }

    /// Queries MaiMemo `query_study_records` and returns ONLY words that are already in the user's
    /// study plan (`study_count > 0` when present) and tagged as `STICKING` (顽固单词).
    /// Returns `nil` only when the network/API request fails so callers can keep cached stubborn words offline.
    func fetchStubbornStudyWords(token: String) async -> [StubbornRaw]? {
        guard !token.isEmpty else { return [] }
        let memoBase = URL(string: "https://open.maimemo.com/open/api/v1/memo")!

        func requestMemo(_ path: String, body: [String: Any]) async -> [String: Any]? {
            guard let url = URL(string: memoBase.absoluteString + path) else { return nil }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 14
            req.cachePolicy = .reloadIgnoringLocalCacheData
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let (data, response) = try? await session.data(for: req),
                  let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return nil
            }
            if (json["success"] as? Bool) == false { return nil }
            if let errors = json["errors"] as? [[String: Any]], !errors.isEmpty { return nil }
            return (json["data"] as? [String: Any]) ?? json
        }

        func isStubbornRecord(_ record: [String: Any]) -> Bool {
            let tagsArray = record["tags"] as? [String]
            let singleTag = record["tags"] as? String
            let isSticking = (tagsArray?.contains("STICKING") == true && tagsArray?.contains("WELL_FAMILIAR") != true)
                || singleTag == "STICKING"
            guard isSticking else { return false }
            if let studyCount = (record["study_count"] as? NSNumber)?.intValue, studyCount <= 0 {
                return false
            }
            guard let rawSpelling = record["voc_spelling"] as? String else { return false }
            let clean = Grammar.clean(rawSpelling)
            return !clean.isEmpty && clean.count <= 40
        }

        func queryPages(includeTagsFilter: Bool, maxPages: Int) async -> [StubbornRaw]? {
            var collected: [StubbornRaw] = []
            var seen = Set<String>()
            var cursor: String? = nil

            for _ in 0..<maxPages {
                if Task.isCancelled { return nil }
                var body: [String: Any] = [
                    "as_count": false,
                    "limit": 1000,
                ]
                if includeTagsFilter {
                    body["tags"] = ["STICKING"]
                }
                if let cursor {
                    body["next_study_date"] = ["start": cursor]
                }
                guard let data = await requestMemo("/study/query_study_records", body: body),
                      let records = data["records"] as? [[String: Any]] else {
                    return collected.isEmpty ? nil : collected
                }

                for record in records where isStubbornRecord(record) {
                    guard let rawSpelling = record["voc_spelling"] as? String else { continue }
                    let clean = Grammar.clean(rawSpelling)
                    let key = clean.lowercased()
                    if seen.insert(key).inserted {
                        collected.append(StubbornRaw(word: clean, meaning: nil))
                    }
                }

                guard records.count >= 1000,
                      let lastDate = records.last?["next_study_date"] as? String,
                      !lastDate.isEmpty,
                      lastDate != cursor else {
                    break
                }
                cursor = lastDate
            }
            return collected
        }

        if let tagged = await queryPages(includeTagsFilter: true, maxPages: 6) {
            return tagged.shuffled()
        }
        if let scanned = await queryPages(includeTagsFilter: false, maxPages: 6) {
            return scanned.shuffled()
        }
        return nil
    }

    // MARK: - Direct MaiMemo Open API (Phrase List, Batch 3-Example Sync & Delete)

    struct PhraseBatchSyncResult: Sendable {
        let saved: [Example]
        let failedCount: Int
        let firstError: String?
    }

    private func memoOpenAPI(
        _ path: String,
        token: String,
        method: String = "GET",
        body: [String: Any]? = nil,
        timeout: TimeInterval = 14
    ) async throws -> [String: Any] {
        guard let url = URL(string: "https://open.maimemo.com/open/api/v1/memo" + path) else {
            throw ClientError.invalidConnection
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, http) = try await fetch(request, failureMessage: "连接墨墨失败，请检查网络后重试。")
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ClientError.rejected("墨墨返回的数据不完整。", "memo_invalid_response", nil)
        }

        func safeText(_ value: Any?) -> String {
            guard let raw = value as? String else { return "" }
            var cleaned = raw.replacingOccurrences(of: token, with: "[已隐藏]")
            cleaned = cleaned.replacingOccurrences(of: #"Bearer\s+[^\s,;]+"#, with: "[已隐藏]", options: .regularExpression)
            cleaned = cleaned.replacingOccurrences(of: #"[A-Fa-f0-9]{32,}"#, with: "[已隐藏]", options: .regularExpression)
            return Grammar.clean(cleaned.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression))
                .prefix(180).description
        }

        let errors = json["errors"] as? [[String: Any]]
        let firstError = errors?.first
        let success = json["success"] as? Bool
        if !(200..<300).contains(http.statusCode) || success == false || (errors?.isEmpty == false) {
            let upstreamCode = safeText(firstError?["code"])
            let code = upstreamCode.range(of: #"^[\w.-]{1,75}$"#, options: .regularExpression) != nil
                ? upstreamCode : "memo_http_\(http.statusCode)"
            if http.statusCode == 429 {
                let retryAfter = http.value(forHTTPHeaderField: "Retry-After") ?? ""
                let seconds = Int(retryAfter) ?? 0
                let when = seconds > 0 ? "\(seconds) 秒后" : "稍后"
                throw ClientError.rejected("墨墨请求过于频繁，请\(when)再试。", code, nil)
            }
            if http.statusCode == 401 {
                throw ClientError.rejected("墨墨凭证未通过验证，请在设置中检查。", code, nil)
            }
            var parts: [String] = []
            for item in [safeText(firstError?["msg"]), safeText(firstError?["info"])] where !item.isEmpty && !parts.contains(item) {
                parts.append(item)
            }
            let detail = parts.joined(separator: " · ")
            let message: String = if !detail.isEmpty {
                "墨墨返回「\(detail)」"
            } else if http.statusCode == 403 {
                "墨墨未授权本次操作，请检查开放 API 权限。"
            } else if (200..<300).contains(http.statusCode) || (400..<500).contains(http.statusCode) {
                "墨墨拒绝了请求（HTTP \(http.statusCode)）。"
            } else {
                "墨墨服务返回 HTTP \(http.statusCode)。"
            }
            throw ClientError.rejected(message, code, nil)
        }
        return (json["data"] as? [String: Any]) ?? json
    }

    func lookupMemoVocID(spelling: String, token: String) async throws -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+#")
        let encoded = spelling.addingPercentEncoding(withAllowedCharacters: allowed) ?? spelling
        let data: [String: Any]
        do {
            data = try await memoOpenAPI("/vocabulary?spelling=\(encoded)", token: token, timeout: 10)
        } catch let error as ClientError {
            if case let .rejected(_, code?, _) = error, code == "memo_http_404" {
                throw ClientError.rejected("墨墨词库未找到这个单词，请核对词形。", code, nil)
            }
            throw error
        }
        guard let voc = data["voc"] as? [String: Any],
              let id = voc["id"] as? String, !id.isEmpty else {
            throw ClientError.rejected("墨墨词库未找到这个单词，请核对词形。", "memo_word_not_found", nil)
        }
        guard let returnedSpelling = voc["spelling"] as? String,
              Grammar.key(returnedSpelling) == Grammar.key(spelling) else {
            throw ClientError.rejected("墨墨返回的词条与所选词不一致，尚未提交。", "memo_word_mismatch", nil)
        }
        return id
    }

    private func fetchMemoPhrases(vocID: String, token: String) async throws -> [Example] {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+#")
        let encodedID = vocID.addingPercentEncoding(withAllowedCharacters: allowed) ?? vocID
        let data = try await memoOpenAPI("/phrases?voc_id=\(encodedID)", token: token, timeout: 10)
        guard let rawPhrases = data["phrases"] as? [[String: Any]] else {
            throw ClientError.invalidResponse
        }
        let sorted = rawPhrases
            .filter { ($0["status"] as? String) != "DELETED" }
            .sorted { ($0["created_time"] as? String ?? "") > ($1["created_time"] as? String ?? "") }
        return sorted.compactMap { item in
            guard let id = item["id"] as? String, !id.isEmpty,
                  let text = item["phrase"] as? String, !text.isEmpty,
                  let translation = item["interpretation"] as? String else { return nil }
            let origin = (item["origin"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return Example(id: id, text: text, translation: translation, origin: origin)
        }
    }

    func listMemoPhrases(spelling: String, token: String) async throws -> [Example] {
        let vocID = try await lookupMemoVocID(spelling: spelling, token: token)
        return try await fetchMemoPhrases(vocID: vocID, token: token)
    }

    func saveMemoPhrases(spelling: String, drafts: [ExampleDraft], token: String) async throws -> PhraseBatchSyncResult {
        guard !drafts.isEmpty else { return PhraseBatchSyncResult(saved: [], failedCount: 0, firstError: nil) }
        let vocID = try await lookupMemoVocID(spelling: spelling, token: token)
        let existing: [Example]
        do {
            existing = try await fetchMemoPhrases(vocID: vocID, token: token)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as ClientError {
            if case let .rejected(_, code?, _) = error,
               ["memo_http_401", "memo_http_429", "common_rate_limit"].contains(code) {
                throw error
            }
            existing = []
        }

        var seenKeys = Set(existing.map { Grammar.key($0.text) })
        var saved: [Example] = []
        var failedCount = 0
        var firstError: String?

        for draft in drafts {
            try Task.checkCancellation()
            let draftKey = Grammar.key(draft.text)
            guard !draftKey.isEmpty else { continue }
            if let match = existing.first(where: { Grammar.key($0.text) == draftKey }) {
                if !saved.contains(where: { Grammar.key($0.text) == draftKey }) {
                    saved.append(match)
                }
                continue
            }
            guard seenKeys.insert(draftKey).inserted else { continue }
            do {
                let res = try await memoOpenAPI(
                    "/phrases",
                    token: token,
                    method: "POST",
                    body: [
                        "phrase": [
                            "voc_id": vocID,
                            "phrase": draft.text,
                            "interpretation": draft.translation,
                            "origin": draft.origin,
                            "tags": [],
                        ]
                    ],
                    timeout: 12
                )
                if let p = res["phrase"] as? [String: Any],
                   let id = p["id"] as? String, !id.isEmpty,
                   let text = p["phrase"] as? String, !text.isEmpty,
                   let translation = p["interpretation"] as? String,
                   (p["status"] as? String) != "DELETED" {
                    let origin = (p["origin"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                    saved.append(Example(id: id, text: text, translation: translation, origin: origin))
                } else {
                    failedCount += 1
                    firstError = firstError ?? ClientError.invalidResponse.localizedDescription
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as ClientError {
                if case let .rejected(_, code?, _) = error,
                   ["memo_http_401", "memo_http_429", "common_rate_limit"].contains(code) {
                    throw error
                }
                failedCount += 1
                firstError = firstError ?? error.localizedDescription
            } catch {
                failedCount += 1
                firstError = firstError ?? error.localizedDescription
            }
        }
        return PhraseBatchSyncResult(saved: saved, failedCount: failedCount, firstError: firstError)
    }

    func deleteMemoPhrase(id: String, token: String) async throws {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        let encoded = id.addingPercentEncoding(withAllowedCharacters: allowed) ?? id
        _ = try await memoOpenAPI("/phrases/\(encoded)", token: token, method: "DELETE", timeout: 10)
    }
}


@MainActor
final class WordLookupCache {
    private struct Key: Equatable {
        let word, sentence: String
        let reading: ReadingContext?
    }
    private var entries: [(Key, WordTranslation)] = []
    private var generation = 0

    func clear() {
        generation += 1
        entries.removeAll()
    }

    func lookup(_ selection: WordSelection, load: () async throws -> WordTranslation) async throws -> WordTranslation {
        let key = Key(word: selection.form, sentence: selection.sentence, reading: selection.reading)
        if let index = entries.firstIndex(where: { $0.0 == key }) {
            let hit = entries.remove(at: index)
            entries.append(hit)
            return hit.1
        }
        let generationAtStart = generation
        let value = try await load()
        try Task.checkCancellation()
        guard generation == generationAtStart else { throw CancellationError() }
        if value.examples?.count == 3, let translation = value.sentenceTranslation, !translation.isEmpty {
            entries.removeAll { $0.0 == key }
            entries.append((key, value))
            if entries.count > 32 { entries.removeFirst() }
        }
        return value
    }
}
