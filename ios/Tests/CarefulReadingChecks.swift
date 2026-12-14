import Foundation

/// Compile with Models, Reading, Library, CarefulReadingScorer, Client, ExamSourceClient and ModelClient.
@main
struct CarefulReadingChecks {
    static let id = "2025-12-3/part3-section-c"
    static let passage = "Students discover new techniques when teachers provide detailed feedback."
    static let options = [
        "A. Learners improve through helpful comments.",
        "B. Teachers discover new techniques without feedback.",
        "C. Schools require annual examinations.",
        "D. Classrooms need additional facilities."
    ]

    static func question(_ no: Int, choices: [String] = options, answer: String = "A",
                         located: Bool = true, excerpt: String = passage,
                         stem: String = "What does the author imply about learning?", type: String = "推断题") -> ExamQuestion {
        ExamQuestion(
            no: no, stem: stem, answer: answer, type: type, reason: "", trap: "", options: choices, notes: nil, optionMeanings: nil,
            location: ExamLocation(status: located ? "located" : "unverified",
                                   paragraphs: [.init(paragraph: 1, spans: [.init(start: 0, end: excerpt.utf16.count)])],
                                   source: nil)
        )
    }

    static func material(_ questions: [ExamQuestion], paragraphs: [String] = [passage]) -> ExamDetail {
        ExamDetail(title: "阅读", kind: "仔细阅读", articleUrl: "", answerUrl: "", cefr: "",
                   answersStatus: "ready", passageSourceUrl: nil, paragraphs: paragraphs, questions: questions,
                   wordBank: nil, vocabulary: nil, review: nil, expectedQuestionCount: 5)
    }

    static func checkReadingSignals() {
        let words = ExamLanguage.readingWords(in: "Teachers bought and sold books for NASA.", excludingNames: true)
        let lemmas = Set(words.map(\.lemma))
        precondition(lemmas.isSuperset(of: ["teacher", "buy", "sell", "book"]) && !lemmas.contains("nasa"))

        let direct = ["A. Teachers provide detailed feedback.", "B. Adults travel outside.",
                      "C. Parents attend meetings.", "D. Classrooms need equipment."]
        func rate(_ choices: [String], excerpt: String = passage, stem: String = "What do teachers do?") -> ExamRating {
            let questions = (46...50).map { question($0, choices: choices, excerpt: excerpt, stem: stem, type: "细节题") }
            return CarefulReadingScorer.rate(material(questions, paragraphs: [excerpt]))
        }
        let easy = rate(direct)
        let harder = CarefulReadingScorer.rate(material((46...50).map { question($0) }))
        precondition(ExamLanguage.levels.firstIndex(of: easy.level)! < ExamLanguage.levels.firstIndex(of: harder.level)!)
        precondition(easy.dimensions!.distractor! < harder.dimensions!.distractor!)
        var qualified = direct
        qualified[1] = "B. Teachers never provide detailed feedback."
        let trap = rate(qualified)
        precondition(trap.reason.contains("never") && trap.dimensions!.distractor! > easy.dimensions!.distractor!)
        let negative = rate(direct, stem: "Which statement is NOT supported?")
        precondition(negative.reason.contains("反向") && negative.dimensions!.question > easy.dimensions!.question)
        let linked = rate(direct, excerpt: passage + " This helps students learn.")
        precondition(linked.reason.contains("2 句") && linked.dimensions!.question > easy.dimensions!.question)
        let paired = rate(direct, excerpt: "Teachers provide feedback that is neither simple nor intuitive.")
        precondition(paired.reason.contains("neither simple nor intuitive"))
        let scope = rate(direct, excerpt: "Not all teachers provide detailed feedback.")
        precondition(scope.reason.contains("Not all") && scope.dimensions!.question > easy.dimensions!.question)
        let topic = rate(["A. Students learn.", "B. Students travel.", "C. Students cook.", "D. Students draw."],
                         stem: "What do students do?")
        precondition(topic.dimensions?.distractor == 1 && !topic.reason.contains("干扰项"))
    }

    static func main() async throws {
        checkReadingSignals()
        let questions = (46...50).map { question($0) }
        let source = material(questions)
        let rating = CarefulReadingScorer.rate(source)
        precondition(rating.numbers == [46, 47] && rating.reason.contains("techniques"))
        precondition(rating.source == "rules" && ExamLanguage.levels.contains(rating.level))
        let reversed = CarefulReadingScorer.rate(material((46...50).reversed().map {
            question($0, choices: options.reversed())
        }))
        precondition(rating.level == reversed.level && rating.reason == reversed.reason)
        precondition(rating.dimensions?.distractor == reversed.dimensions?.distractor)
        let unrelated = CarefulReadingScorer.rate(material(questions, paragraphs: [passage, options[0]]))
        precondition(unrelated.dimensions?.question == rating.dimensions?.question)
        precondition(unrelated.dimensions?.distractor == rating.dimensions?.distractor)
        let unverified = CarefulReadingScorer.rate(material((46...50).map { question($0, located: false) }))
        precondition(unverified.dimensions?.distractor == nil && !unverified.reason.contains("techniques"))
        let badOffsets = CarefulReadingScorer.rate(material(questions, paragraphs: ["Short but valid text."]))
        precondition(badOffsets.dimensions?.distractor == nil && !badOffsets.reason.contains("techniques"))
        let partial = material(Array(questions.prefix(3)))
        precondition(CarefulReadingScorer.rate(partial).metrics?.last?.detail.contains("3/5") == true)
        precondition(!CarefulReadingScorer.canCache(partial))
        let invalid = [
            material(questions, paragraphs: []), material(Array(questions.prefix(2))),
            material(Array(repeating: question(46), count: 5)),
            material((46...50).map { question($0, choices: []) }),
            material((46...50).map { question($0, answer: "Z") })
        ]
        for input in invalid {
            let result = CarefulReadingScorer.rate(input)
            precondition(result.level == "证据不足" && result.numbers.isEmpty && result.dimensions == nil)
        }
        precondition(!CarefulReadingScorer.supports(category: .kaoyan1, kind: "仔细阅读"))
        precondition(!CarefulReadingScorer.supports(category: .cet6, kind: "长篇阅读"))

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = CarefulReadingCache(root: root)
        try cache.save(source, for: id)
        try cache.save(invalid[0], for: id)
        let reopened = CarefulReadingCache(root: root).load(for: id)
        precondition(reopened?.questions.first?.location == source.questions.first?.location)
        precondition(reopened.map(CarefulReadingScorer.rate)?.reason == rating.reason)
        try cache.clear()
        try cache.clear()
        precondition(cache.load(for: id) == nil)

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ModelStub.self]
        let client = Client(base: URL(string: "https://backend.invalid"), configuration: config)
        func model(_ mode: String) -> ModelConnection {
            ModelConnection(provider: .custom, apiKey: "test-only", baseUrl: "https://model.invalid/\(mode)", model: "test")
        }
        for connection in [nil, model("forbidden")] {
            let local = try await client.examRating(source, id: id, using: connection)
            precondition(local.rating.level == rating.level && local.rating.reason == rating.reason)
        }
        let explanation = try await client.explainReadingDifficulty(source, numbers: rating.numbers, using: model("ok"))
        precondition(explanation.contains("第 46 题") && explanation.contains("第 47 题"))
        for mode in ["timeout", "badQuote", "wrongNumber", "stars"] {
            do {
                _ = try await client.explainReadingDifficulty(source, numbers: rating.numbers, using: model(mode))
                preconditionFailure("Unexpected explanation for \(mode)")
            } catch ClientError.timeout where mode == "timeout" {
            } catch ClientError.invalidResponse where mode != "timeout" {}
        }
        let after = CarefulReadingScorer.rate(source)
        precondition(after.level == rating.level && after.reason == rating.reason)
        print("PASS: local rating, lemmas, scope, negation, linked sentences, distractors, ordering, missing material, cache, personal-model routing and failure isolation")
    }
}

private final class ModelStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, url.host == "model.invalid", url.path.hasSuffix("/chat/completions"),
              request.value(forHTTPHeaderField: "Authorization") == "Bearer test-only",
              !url.path.contains("forbidden") else { preconditionFailure("Unexpected network request") }
        let mode = url.pathComponents[1]
        if mode == "timeout" {
            client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
            return
        }
        let items: [[String: Any]] = [46, 47].map { number in
            ["no": mode == "wrongNumber" ? 99 : number,
             "quote": mode == "badQuote" ? "not in this passage" : "provide detailed feedback",
             "explanation": mode == "stars" ? "应评为五星" : "留意反馈的作用。"]
        }
        let body = try! JSONSerialization.data(withJSONObject: ["level": "很难", "items": items])
        let message = ["content": String(decoding: body, as: UTF8.self)]
        let data = try! JSONSerialization.data(withJSONObject: ["choices": [["message": message]]])
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}
