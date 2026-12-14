import Foundation

/// Run with the app's CoreDictionary.json and study-glosses.json next to the executable.
@main
struct WordInteractionChecks {
    static func main() {
        let source = "📚 解析help。 Teachers teach, and teachers help."
        let words = Grammar.lookupTokens(in: source)
        precondition(words.map(\.text) == ["help", "Teachers", "teach", "and", "teachers", "help"])
        for word in words {
            precondition(Grammar.lookupToken(at: word.start, in: words) == word)
            precondition(Grammar.lookupToken(at: word.end - 1, in: words) == word)
            precondition(Grammar.lookupToken(at: word.end, in: words) == nil)
        }
        precondition(Grammar.lookupToken(at: 0, in: words) == nil)
        precondition(Grammar.lookupTokens(in: "don't teacher’s long‑term").count == 3)
        precondition(Grammar.lookupTokens(in: "第 46 题，答案。").isEmpty)
        let sentence = "Teachers teach, and teachers help."
        let tokens = Grammar.lookupTokens(in: sentence)
        let chosen = Grammar.wordSelection(for: tokens[3], in: sentence, origin: "题干",
                                           translation: "译文", libraryReady: true)
        precondition(chosen.reading?.offset == tokens[3].start && chosen.translation == "译文")
        precondition(chosen.lemma == "teacher" && chosen.definition?.isEmpty == false)
        let other = Grammar.wordSelection(for: words.last!, in: source, origin: "原文",
                                         translation: "段落译文", libraryReady: true)
        precondition(other.translation == nil && other.definition?.contains("帮助") == true)
        precondition(StudyChinese.meaning("n. 帮助；vt. 帮忙") == "名词  帮助；及物动词  帮忙")
        precondition(StudyChinese.part("adj./adv.") == "形容词、副词")
        print("PASS: UTF-16 hit testing, bilingual text, repeated words, inflections, local gloss, translation scope and Chinese labels")
    }
}
