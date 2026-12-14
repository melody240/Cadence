import Foundation

/// Targeted checks. Put catalog.json and kaoyan-catalog.json next to this executable.
@main
struct ExamFinderChecks {
    static func main() throws {
        let library = Library.shared
        func find(_ text: String, _ category: String = "", _ year: Int? = nil, _ kind: String = "") -> [ExamHit] {
            library.lookup(ExamLookup(text, category: category, year: year, kind: kind))
        }
        let pair = find("2025年12月六级第三套 仔细阅读")
        precondition(pair.count == 2 && pair.allSatisfy { $0.id.hasPrefix("2025-12-3/part3-section-c") })
        precondition(pair[0].displayHeadline != pair[1].displayHeadline)
        let id = "2025-12-3/part3-section-c"
        let second = id + "-2"
        precondition(find("2025年12月六级第三套第二篇").map(\.id) == [second])
        precondition(find("2025-12-3 第 46 题").map(\.id) == [id])
        precondition(find("2025-12-3 第 55 题").map(\.id) == [second])
        precondition(find("2025-12-3 第二篇第 46 题").isEmpty)
        precondition(find("2026 年英语一第 33 题").map(\.id) == ["kaoyan1/2026-english-one/section2-part-a-3"])
        let stem = "What do we learn from the passage about practicing mindfulness?"
        func question(_ no: Int, _ text: String) -> ExamQuestion {
            ExamQuestion(no: no, stem: text, answer: "", type: "", reason: "", trap: "", options: [],
                         notes: nil, optionMeanings: nil, location: nil)
        }
        let items = [question(46, stem), question(47, "What is mindfulness?")]
        precondition(Library.matchedQuestion(stem, in: items) == 46)
        precondition(Library.matchedQuestion("第47题", in: items) == 47)
        precondition(Library.matchedQuestion("第49题", in: items) == nil)
        precondition(Library.matchedQuestion("mindfulness", in: items) == nil)
        precondition(Library.matchedQuestion(stem, in: items + [question(48, stem)]) == nil)
        precondition(find("2025-12-3 mindfulness").first?.id == id)
        precondition(find("What do we learn from the passage about practicing mindfulness?").first?.id == id)
        precondition(find("六级 2025 12月 第三套 mindfulness").first?.id == id)
        precondition(find("2025年六级", "kaoyan1").isEmpty)
        precondition(find("2026年", "cet6", 2025).isEmpty)
        let kaoyan = find("英一 2026 阅读理解")
        precondition(kaoyan.count == 4 && kaoyan.allSatisfy { $0.category == .kaoyan1 && $0.year == 2026 })
        precondition(find("wireless", "kaoyan1", 2026, "阅读理解").first?.id == "kaoyan1/2026-english-one/section2-part-a-3")
        precondition(!find("考研英语二 2025 完形填空").isEmpty)
        precondition(find("", "cet6", 2025, "仔细阅读").first?.id.hasPrefix("2025-12") == true)
        precondition(find("zzzzxxxxxunknown").isEmpty)
        precondition(ExamLookup("According to a survey in 2019, teenagers...", category: "", year: nil, kind: "").year == nil)
        var shelf = ExamShelf()
        for i in 1...14 { shelf.visit(String(i)) }
        shelf.visit("5")
        precondition(shelf.recent.count == 12 && shelf.recent.first == "5" && Set(shelf.recent).count == 12)
        shelf.toggleBookmark(id)
        shelf.clearRecent()
        let saved = try JSONEncoder().encode(shelf)
        let loaded = try JSONDecoder().decode(ExamShelf.self, from: saved)
        precondition(loaded == shelf && loaded.recent.isEmpty && loaded.bookmarks == [id])
        shelf.toggleBookmark(id)
        precondition(shelf.bookmarks.isEmpty)
        print("PASS: paper number, month, category, year, topic, OCR stem, conflicting filters, order, bookmarks and recents")
    }
}
