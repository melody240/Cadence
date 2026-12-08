import SwiftUI

struct EnglishWorkspaceView: View {
    @Environment(Store.self) private var store
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @State private var visitedModules: Set<EnglishModule> = [.sentence]
    @State private var sentenceResetToken = 0
    @State private var articleResetToken = 0
    @State private var examsResetToken = 0

    let openModelSettings: () -> Void
    let openMemoSettings: () -> Void

    private var activeTheme: CadenceModuleTheme {
        .forEnglishModule(store.state.englishModule)
    }

    private var activeIndex: Int {
        EnglishModule.allCases.firstIndex(of: store.state.englishModule) ?? 0
    }

    var body: some View {
        @Bindable var store = store
        ZStack {
            if visitedModules.contains(.sentence) {
                SentenceView(openSettings: openModelSettings, resetToken: sentenceResetToken)
                    .environment(\.cadenceTheme, .sentence)
                    .tint(CadenceModuleTheme.sentence.tint)
                    .studioWarmLayer(
                        isActive: store.state.englishModule == .sentence,
                        index: 0,
                        activeIndex: activeIndex,
                        reduced: reduceMotion
                    )
            }

            if visitedModules.contains(.article) {
                ArticleView(openSettings: openMemoSettings, resetToken: articleResetToken)
                    .environment(\.cadenceTheme, .article)
                    .tint(CadenceModuleTheme.article.tint)
                    .studioWarmLayer(
                        isActive: store.state.englishModule == .article,
                        index: 1,
                        activeIndex: activeIndex,
                        reduced: reduceMotion
                    )
            }

            if visitedModules.contains(.exams) {
                ExamSearchView(openSettings: openModelSettings, resetToken: examsResetToken)
                    .environment(\.cadenceTheme, .exams)
                    .tint(CadenceModuleTheme.exams.tint)
                    .studioWarmLayer(
                        isActive: store.state.englishModule == .exams,
                        index: 2,
                        activeIndex: activeIndex,
                        reduced: reduceMotion
                    )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(CadenceStudioPalette.canvas.ignoresSafeArea())
        .navigationTitle(store.state.englishModule.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top, spacing: 0) {
            CadenceStudioTopSwitcher(
                options: EnglishModule.allCases,
                selection: $store.state.englishModule,
                title: \.title,
                systemImage: \.systemImage,
                identifierPrefix: "english.module"
            )
            .cadenceLaunchChrome()
        }
        .onAppear {
            visitedModules.insert(store.state.englishModule)
        }
        .onChange(of: store.state.englishModule) { _, next in
            visitedModules.insert(next)
            bumpResetToken(for: next)
        }
        .onChange(of: store.englishTabResetToken) { _, _ in
            // Gentle reset: preserve exam detail reading progress; otherwise land on Sentence Study at top.
            guard store.englishExamPath.isEmpty else { return }
            if store.state.englishModule != .sentence {
                store.state.englishModule = .sentence
            } else {
                visitedModules.insert(.sentence)
                bumpResetToken(for: .sentence)
            }
        }
        .environment(\.cadenceTheme, activeTheme)
        .tint(activeTheme.tint)
    }

    private func bumpResetToken(for module: EnglishModule) {
        switch module {
        case .sentence: sentenceResetToken &+= 1
        case .article: articleResetToken &+= 1
        case .exams: examsResetToken &+= 1
        }
    }
}
