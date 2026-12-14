import SwiftUI

enum StudyPaper {
    static let canvas = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.065, green: 0.078, blue: 0.078, alpha: 1)
            : UIColor(red: 0.977, green: 0.976, blue: 0.960, alpha: 1)
    })
    static let ink = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.44, green: 0.85, blue: 0.75, alpha: 1)
            : UIColor(red: 0.01, green: 0.38, blue: 0.32, alpha: 1)
    })
}

struct EnglishWorkspaceView: View {
    @Environment(Store.self) private var store
    let openModelSettings: () -> Void
    let openMemoSettings: () -> Void

    var body: some View {
        ExamSearchView(openSettings: openModelSettings)
            .navigationTitle("查题")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button { store.englishPath.append(.sentence) } label: {
                            Label("句子精读", systemImage: EnglishModule.sentence.systemImage)
                        }
                        Button { store.englishPath.append(.article) } label: {
                            Label("文章生词", systemImage: EnglishModule.article.systemImage)
                        }
                        Button { store.englishPath.append(.stubborn) } label: {
                            Label("顽固词复习", systemImage: "rectangle.stack")
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "books.vertical")
                            Text("学习工具")
                        }
                        .font(.subheadline.weight(.medium)).foregroundStyle(StudyPaper.ink)
                    }
                    .accessibilityIdentifier("english.tools")
                }
            }
            .navigationDestination(for: EnglishRoute.self) { route in
                switch route {
                case let .paper(hit):
                    ExamDetailView(hit: hit).environment(\.cadenceTheme, .exams)
                case .sentence:
                    SentenceView(openSettings: openModelSettings)
                        .navigationTitle("句子精读").navigationBarTitleDisplayMode(.inline)
                        .environment(\.cadenceTheme, .sentence)
                case .article:
                    ArticleView(openSettings: openMemoSettings)
                        .navigationTitle("文章生词").navigationBarTitleDisplayMode(.inline)
                        .environment(\.cadenceTheme, .article)
                case .stubborn:
                    StubbornWordsView(openSettings: openMemoSettings)
                }
            }
    }
}

private struct StubbornWordsView: View {
    @Environment(Store.self) private var store
    @State private var playing = false
    @State private var palette = 0
    let openSettings: () -> Void

    var body: some View {
        let words = store.stubbornItems
        Group {
            if words.isEmpty {
                ContentUnavailableView {
                    Label("暂无顽固词", systemImage: "rectangle.stack")
                } description: {
                    EmptyView()
                } actions: {
                    if store.memoToken.isEmpty {
                        Button("连接墨墨", action: openSettings)
                    } else {
                        Button("重新读取") { Task { await store.refreshStubbornShowcaseWords() } }
                    }
                }
            } else if playing {
                CadenceKineticStage(items: words, active: store.state.rootTab == .english && store.activeWord == nil,
                                    paletteIndex: $palette, onSelect: lookup)
                    .background(CadenceKineticBackdrop(paletteIndex: palette, inKineticMode: true))
            } else {
                List(words) { word in
                    Button { lookup(word) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(word.title).font(.system(.title3, design: .serif).weight(.medium))
                            if !word.subtitle.isEmpty { Text(StudyChinese.meaning(word.subtitle)).font(.subheadline).foregroundStyle(.secondary) }
                        }.padding(.vertical, 6)
                    }.buttonStyle(.plain)
                }
                .listStyle(.plain)
                .refreshable { await store.refreshStubbornShowcaseWords() }
            }
        }
        .background(StudyPaper.canvas)
        .navigationTitle("顽固词").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !words.isEmpty {
                Button(playing ? "列表" : "轮播") { playing.toggle() }
            }
        }
    }

    private func lookup(_ word: CadenceKineticItem) {
        store.openWord(WordSelection(form: word.title, lemma: word.title,
                                    definition: word.subtitle.isEmpty ? nil : word.subtitle,
                                    sentence: "", origin: "Cadence · 顽固词", translation: nil,
                                    reading: nil, knownInPlan: true))
    }
}
