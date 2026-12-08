import SwiftUI
import UIKit

// MARK: - Native UIActivityViewController Wrapper for Dual-Format Export

private struct SleepWhitepaperSharePayload: Identifiable {
    let id = UUID()
    let url: URL
}

private struct SleepWhitepaperActivitySheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - Sleep Module Bottom Entry Card ("算法实现与研究过程")

struct SleepAlgorithmResearchEntryCard: View, Equatable {
    var resetToken: Int = 0
    let onHaptic: () -> Void

    static func == (lhs: SleepAlgorithmResearchEntryCard, rhs: SleepAlgorithmResearchEntryCard) -> Bool {
        lhs.resetToken == rhs.resetToken
    }

    @Environment(\.colorScheme) private var colorScheme
    @State private var showReportSheet = false
    @State private var sharePayload: SleepWhitepaperSharePayload? = nil
    @State private var isExporting = false

    private var dark: Bool { colorScheme == .dark }

    private func triggerExport(_ format: SleepWhitepaperExportFormat) {
        guard !isExporting else { return }
        onHaptic()
        isExporting = true
        Task {
            let url = await Task.detached(priority: .userInitiated) { () -> URL? in
                switch format {
                case .pdf: return try? SleepWhitepaperExporter.exportPDF()
                case .markdown: return try? SleepWhitepaperExporter.exportMarkdown()
                }
            }.value
            await MainActor.run {
                isExporting = false
                if let url {
                    sharePayload = SleepWhitepaperSharePayload(url: url)
                }
            }
        }
    }

    var body: some View {
        let accent = CadenceStudioPalette.violetAdaptive

        VStack(alignment: .leading, spacing: 12) {
            Button {
                onHaptic()
                showReportSheet = true
            } label: {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 30, height: 30)
                        .background(accent.opacity(dark ? 0.18 : 0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    Text("睡眠研究报告")
                        .font(.system(size: 16.5, weight: .bold))
                        .foregroundStyle(CadenceStudioPalette.ink)

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.55))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 10) {
                Button {
                    onHaptic()
                    showReportSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "book.pages")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("阅读报告")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .foregroundStyle(CadenceStudioPalette.ctaInk)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 36)
                    .background(CadenceStudioPalette.ctaFill, in: Capsule())
                }
                .buttonStyle(CadencePressStyle(scale: 0.96))

                Menu {
                    Button {
                        triggerExport(.pdf)
                    } label: {
                        Label("导出 PDF", systemImage: "doc.richtext")
                    }
                    Button {
                        triggerExport(.markdown)
                    } label: {
                        Label("导出 Markdown", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                } label: {
                    HStack(spacing: 6) {
                        if isExporting {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(accent)
                        } else {
                            Image(systemName: "arrow.down.doc")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        Text(isExporting ? "生成中…" : "导出")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(accent)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(accent.opacity(dark ? 0.16 : 0.10), in: Capsule())
                    .overlay {
                        Capsule()
                            .strokeBorder(accent.opacity(dark ? 0.36 : 0.24), lineWidth: 0.75)
                    }
                }
                .disabled(isExporting)
                .accessibilityLabel("导出睡眠研究报告")

                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
        .padding(.top, 6)
        .onChange(of: resetToken) { _, _ in
            showReportSheet = false
        }
        .sheet(isPresented: $showReportSheet) {
            SleepAlgorithmReportSheet(onHaptic: onHaptic)
                .tint(CadenceStudioPalette.violetAdaptive)
        }
        .sheet(item: $sharePayload) { payload in
            SleepWhitepaperActivitySheet(url: payload.url)
                .presentationDetents([.medium, .large])
        }
    }
}

// MARK: - Full Native Technical Whitepaper Reader Sheet

private struct SleepReportSectionOffsetPreferenceKey: PreferenceKey {
    static var defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct SleepAlgorithmReportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let onHaptic: () -> Void

    @State private var activeAnchorID: String = "wp.sec.0"
    @State private var showAllCitations = false
    @State private var showOutlineExpanded = true
    @State private var isProgrammaticScrolling = false
    @State private var sharePayload: SleepWhitepaperSharePayload? = nil
    @State private var isExporting = false

    private var dark: Bool { colorScheme == .dark }
    private var doc: SleepWhitepaperDocument { SleepWhitepaperDocument.shared }
    private let citationsID = "wp.citations"

    private func railAnchorID(_ id: String) -> String { "wp.rail.\(id)" }
    private func bodyAnchorID(_ id: String) -> String { "wp.body.\(id)" }

    private var orderedSectionIDs: [String] {
        var ids = doc.sections.map(\.id)
        if !doc.citations.isEmpty {
            ids.append(citationsID)
        }
        return ids
    }

    private func jumpToSection(_ id: String, bodyProxy: ScrollViewProxy) {
        activeAnchorID = id
        isProgrammaticScrolling = true
        let target = bodyAnchorID(id)
        Task { @MainActor in
            if reduceMotion {
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    bodyProxy.scrollTo(target, anchor: .top)
                }
                try? await Task.sleep(for: .milliseconds(80))
            } else {
                withAnimation(.easeInOut(duration: 0.30)) {
                    bodyProxy.scrollTo(target, anchor: .top)
                }
                try? await Task.sleep(for: .milliseconds(360))
            }
            isProgrammaticScrolling = false
        }
    }

    private func triggerExport(_ format: SleepWhitepaperExportFormat) {
        guard !isExporting else { return }
        onHaptic()
        isExporting = true
        Task {
            let url = await Task.detached(priority: .userInitiated) { () -> URL? in
                switch format {
                case .pdf: return try? SleepWhitepaperExporter.exportPDF()
                case .markdown: return try? SleepWhitepaperExporter.exportMarkdown()
                }
            }.value
            await MainActor.run {
                isExporting = false
                if let url {
                    sharePayload = SleepWhitepaperSharePayload(url: url)
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            // Dedicated ScrollViewReader ONLY for the vertical body (prevents duplicate-ID collision with horizontal rail!)
            ScrollViewReader { bodyProxy in
                VStack(spacing: 0) {
                    chapterJumpRail(bodyProxy: bodyProxy)

                    ZStack(alignment: .bottomTrailing) {
                        ScrollView(showsIndicators: false) {
                            // Eager VStack (only 8 chapters) guarantees 100% exact layout heights for instant jump to any section
                            VStack(alignment: .leading, spacing: 26) {
                                Color.clear
                                    .frame(height: 1)
                                    .id("wp.body.top")

                                mastheadSection(bodyProxy: bodyProxy)

                                ForEach(Array(doc.sections.enumerated()), id: \.element.id) { idx, section in
                                    VStack(alignment: .leading, spacing: 0) {
                                        // Dedicated 1pt top anchor for pixel-accurate scrollTo(.top)
                                        Color.clear
                                            .frame(height: 1)
                                            .id(bodyAnchorID(section.id))
                                            .background(
                                                GeometryReader { geo in
                                                    Color.clear.preference(
                                                        key: SleepReportSectionOffsetPreferenceKey.self,
                                                        value: [section.id: geo.frame(in: .named("wp.report.scroll")).minY]
                                                    )
                                                }
                                            )

                                        sectionView(section, index: idx)
                                    }
                                }

                                if !doc.citations.isEmpty {
                                    VStack(alignment: .leading, spacing: 0) {
                                        Color.clear
                                            .frame(height: 1)
                                            .id(bodyAnchorID(citationsID))
                                            .background(
                                                GeometryReader { geo in
                                                    Color.clear.preference(
                                                        key: SleepReportSectionOffsetPreferenceKey.self,
                                                        value: [citationsID: geo.frame(in: .named("wp.report.scroll")).minY]
                                                    )
                                                }
                                            )

                                        citationsSection
                                    }
                                }

                                openSourceClosingCard

                                // Bottom breathing room so even the final chapters & references scroll cleanly to .top
                                Color.clear
                                    .frame(height: 260)
                            }
                            .padding(.horizontal, 18)
                            .padding(.top, 14)
                        }
                        .coordinateSpace(name: "wp.report.scroll")
                        .onPreferenceChange(SleepReportSectionOffsetPreferenceKey.self) { offsets in
                            guard !isProgrammaticScrolling, !offsets.isEmpty else { return }
                            let allIDs = orderedSectionIDs
                            let pairs = allIDs.compactMap { id -> (String, CGFloat)? in
                                guard let y = offsets[id] else { return nil }
                                return (id, y)
                            }
                            if let current = pairs.last(where: { $0.1 <= 96 }) ?? pairs.first {
                                if current.0 != activeAnchorID {
                                    activeAnchorID = current.0
                                }
                            }
                        }

                        // Floating Scroll-to-Top Button
                        Button {
                            onHaptic()
                            activeAnchorID = doc.sections.first?.id ?? "wp.sec.0"
                            isProgrammaticScrolling = true
                            Task { @MainActor in
                                if reduceMotion {
                                    bodyProxy.scrollTo("wp.body.top", anchor: .top)
                                } else {
                                    withAnimation(.easeInOut(duration: 0.28)) {
                                        bodyProxy.scrollTo("wp.body.top", anchor: .top)
                                    }
                                    try? await Task.sleep(for: .milliseconds(340))
                                }
                                isProgrammaticScrolling = false
                            }
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                                .frame(width: 42, height: 42)
                                .background(CadenceStudioPalette.stageWell, in: Circle())
                                .overlay {
                                    Circle().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.85)
                                }
                                .shadow(color: Color.black.opacity(dark ? 0.36 : 0.12), radius: 10, y: 4)
                        }
                        .buttonStyle(CadencePressStyle(scale: 0.92))
                        .padding(.trailing, 18)
                        .padding(.bottom, 18)
                        .accessibilityLabel("回到顶部")
                    }
                    .background(CadenceStudioPalette.canvas)
                }
                .background(CadenceStudioPalette.canvas.ignoresSafeArea())
            }
            .navigationTitle("睡眠研究报告")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button {
                            triggerExport(.pdf)
                        } label: {
                            Label("导出 PDF", systemImage: "doc.richtext")
                        }
                        Button {
                            triggerExport(.markdown)
                        } label: {
                            Label("导出 Markdown", systemImage: "chevron.left.forwardslash.chevron.right")
                        }
                    } label: {
                        HStack(spacing: 4) {
                            if isExporting {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(CadenceStudioPalette.violetAdaptive)
                            } else {
                                Image(systemName: "arrow.down.doc")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            Text(isExporting ? "生成中" : "导出")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                    }
                    .disabled(isExporting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        onHaptic()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .sheet(item: $sharePayload) { payload in
                SleepWhitepaperActivitySheet(url: payload.url)
                    .presentationDetents([.medium, .large])
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(CadenceStudioPalette.canvas)
    }

    // MARK: - Sticky Chapter Jump Rail (Isolated ScrollViewReader)

    private func chapterJumpRail(bodyProxy: ScrollViewProxy) -> some View {
        ScrollViewReader { railProxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(doc.sections) { section in
                        railPill(
                            id: section.id,
                            title: section.shortTitle,
                            railProxy: railProxy,
                            bodyProxy: bodyProxy
                        )
                    }

                    if !doc.citations.isEmpty {
                        railPill(
                            id: citationsID,
                            title: "文献(\(doc.citations.count))",
                            railProxy: railProxy,
                            bodyProxy: bodyProxy
                        )
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
            }
            .onChange(of: activeAnchorID) { _, newID in
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                    railProxy.scrollTo(railAnchorID(newID), anchor: .center)
                }
            }
        }
        .background(CadenceStudioPalette.canvas)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(CadenceStudioPalette.hairline)
                .frame(height: 0.6)
        }
    }

    private func railPill(
        id: String,
        title: String,
        railProxy: ScrollViewProxy,
        bodyProxy: ScrollViewProxy
    ) -> some View {
        let isSelected = activeAnchorID == id
        return Button {
            onHaptic()
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                railProxy.scrollTo(railAnchorID(id), anchor: .center)
            }
            jumpToSection(id, bodyProxy: bodyProxy)
        } label: {
            Text(title)
                .font(.system(size: 12, weight: isSelected ? .bold : .medium))
                .foregroundStyle(isSelected ? CadenceStudioPalette.ctaInk : CadenceStudioPalette.secondaryInk)
                .padding(.horizontal, 11)
                .frame(height: 28)
                .background(
                    isSelected ? CadenceStudioPalette.ctaFill : CadenceStudioPalette.stageWell,
                    in: Capsule()
                )
                .overlay {
                    if !isSelected {
                        Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.6)
                    }
                }
        }
        .buttonStyle(CadencePressStyle(scale: 0.95))
        .id(railAnchorID(id))
    }

    // MARK: - Editorial Masthead + Clickable Chapter Outline

    private func mastheadSection(bodyProxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(doc.title)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(CadenceStudioPalette.ink)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .top, spacing: 11) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(CadenceStudioPalette.violetAdaptive)
                    .frame(width: 3)

                Text(doc.manifestoBody)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(CadenceStudioPalette.ink.opacity(0.86))
                    .lineSpacing(4.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
            }

            // Clickable Chapter Outline Card — tapping any chapter title jumps straight to that chapter
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    onHaptic()
                    CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                        showOutlineExpanded.toggle()
                    }
                } label: {
                    HStack {
                        Label("章节目录", systemImage: "list.number")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(CadenceStudioPalette.ink)
                        Spacer()
                        Text(showOutlineExpanded ? "收起" : "展开 \(orderedSectionIDs.count) 节")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                        Image(systemName: showOutlineExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showOutlineExpanded {
                    Divider().overlay(CadenceStudioPalette.hairline)

                    ForEach(Array(doc.sections.enumerated()), id: \.element.id) { idx, section in
                        Button {
                            onHaptic()
                            jumpToSection(section.id, bodyProxy: bodyProxy)
                        } label: {
                            HStack(spacing: 10) {
                                Text(section.shortTitle)
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(
                                        CadenceStudioPalette.violetAdaptive.opacity(dark ? 0.16 : 0.10),
                                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    )

                                Text(section.fullTitle)
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(CadenceStudioPalette.ink)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Image(systemName: "arrow.down.right")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.55))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9.5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if idx < doc.sections.count - 1 || !doc.citations.isEmpty {
                            Divider()
                                .overlay(CadenceStudioPalette.hairline)
                                .padding(.leading, 14)
                        }
                    }

                    if !doc.citations.isEmpty {
                        Button {
                            onHaptic()
                            jumpToSection(citationsID, bodyProxy: bodyProxy)
                        } label: {
                            HStack(spacing: 10) {
                                Text("文献")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(
                                        CadenceStudioPalette.violetAdaptive.opacity(dark ? 0.16 : 0.10),
                                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    )

                                Text("七、参考来源（\(doc.citations.count) 组）")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(CadenceStudioPalette.ink)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Image(systemName: "arrow.down.right")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.55))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9.5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
            }
        }
    }

    // MARK: - Section Renderer

    private func sectionView(_ section: SleepWhitepaperSection, index: Int) -> some View {
        let isFocused = activeAnchorID == section.id
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Text(section.shortTitle)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(isFocused ? CadenceStudioPalette.ctaInk : CadenceStudioPalette.violetAdaptive)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(
                            isFocused
                                ? CadenceStudioPalette.violetAdaptive
                                : CadenceStudioPalette.violetAdaptive.opacity(dark ? 0.16 : 0.10),
                            in: Capsule()
                        )

                    if let badge = section.badge, !badge.isEmpty {
                        Text(badge)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    }
                }

                Text(section.fullTitle)
                    .font(.system(size: 18.5, weight: .bold))
                    .foregroundStyle(CadenceStudioPalette.ink)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 6)

            ForEach(section.blocks) { block in
                blockView(block)
            }

            Divider()
                .overlay(CadenceStudioPalette.hairline)
                .padding(.top, 8)
        }
    }

    @ViewBuilder
    private func blockView(_ block: SleepWhitepaperBlock) -> some View {
        switch block.kind {
        case .subheading(let title):
            HStack(alignment: .center, spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(CadenceStudioPalette.violetAdaptive.opacity(0.85))
                    .frame(width: 3, height: 15)
                Text(title)
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(CadenceStudioPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 6)

        case .paragraph(let text):
            inlineMarkdownText(text)
                .font(.system(size: 14.5, weight: .regular))
                .foregroundStyle(CadenceStudioPalette.ink.opacity(0.88))
                .lineSpacing(5.5)
                .fixedSize(horizontal: false, vertical: true)

        case .callout(_, let body):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(CadenceStudioPalette.secondaryInk.opacity(0.42))
                    .frame(width: 2.5)
                inlineMarkdownText(body)
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    .lineSpacing(4.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CadenceStudioPalette.secondaryPill.opacity(dark ? 0.55 : 0.72), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

        case .list(let ordered, let items):
            VStack(alignment: .leading, spacing: 10) {
                ForEach(items) { item in
                    HStack(alignment: .top, spacing: 9) {
                        if ordered, let marker = item.marker {
                            Text("\(marker).")
                                .font(.system(size: 13.5, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                                .frame(minWidth: 20, alignment: .trailing)
                        } else {
                            Circle()
                                .fill(CadenceStudioPalette.violetAdaptive.opacity(0.75))
                                .frame(width: 5, height: 5)
                                .padding(.top, 7)
                        }

                        inlineMarkdownText(item.text)
                            .font(.system(size: 14, weight: .regular))
                            .foregroundStyle(CadenceStudioPalette.ink.opacity(0.88))
                            .lineSpacing(5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.vertical, 2)

        case .formula(let label, let lines, let rawLatex):
            SleepWhitepaperFormulaCard(
                label: label,
                lines: lines,
                rawLatex: rawLatex,
                dark: dark,
                onHaptic: onHaptic
            )

        case .table(let headers, let rows):
            SleepWhitepaperTableCard(headers: headers, rows: rows, dark: dark)

        case .code(let language, let title, let source):
            SleepWhitepaperCodeCard(
                language: language,
                title: title,
                source: source,
                dark: dark,
                onHaptic: onHaptic
            )

        case .figure(let figureID):
            SleepWhitepaperFigureCard(figureID: figureID, dark: dark)
        }
    }

    private func inlineMarkdownText(_ raw: String) -> Text {
        if let attr = try? AttributedString(
            markdown: raw,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        ) {
            return Text(attr)
        }
        return Text(raw)
    }

    // MARK: - References Bibliography Section

    private var citationsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("七、参考来源（\(doc.citations.count) 组）")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(CadenceStudioPalette.ink)

            let visibleGroups = showAllCitations ? doc.citations : Array(doc.citations.prefix(6))
            VStack(alignment: .leading, spacing: 10) {
                ForEach(visibleGroups) { group in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(String(format: "%02d", group.index))
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                            Text(group.topic)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(CadenceStudioPalette.ink)
                        }

                        ForEach(group.entries) { entry in
                            if let urlStr = entry.urlString, let url = URL(string: urlStr) {
                                Link(destination: url) {
                                    HStack(alignment: .top, spacing: 6) {
                                        Image(systemName: "arrow.up.right.square")
                                            .font(.system(size: 10.5, weight: .medium))
                                            .foregroundStyle(CadenceStudioPalette.skyBalance)
                                            .padding(.top, 2.5)
                                        Text(entry.title)
                                            .font(.system(size: 12, weight: .regular))
                                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                            .multilineTextAlignment(.leading)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            } else {
                                Text("• \(entry.title)")
                                    .font(.system(size: 12, weight: .regular))
                                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                            }
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.65)
                    }
                }
            }

            if doc.citations.count > 6 {
                Button {
                    onHaptic()
                    withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.85)) {
                        showAllCitations.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(showAllCitations ? "收起参考文献列表" : "展开全部 \(doc.citations.count) 组参考来源")
                            .font(.system(size: 13, weight: .semibold))
                        Image(systemName: showAllCitations ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .background(
                        CadenceStudioPalette.violetAdaptive.opacity(dark ? 0.14 : 0.08),
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                    )
                }
                .buttonStyle(CadencePressStyle(scale: 0.98))
            }
        }
    }

    // MARK: - Open-Source Closing Action Card

    private var openSourceClosingCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("我们将 Cadence 的算法开源，以帮助共同研究完善。")
                .font(.system(size: 15.5, weight: .semibold))
                .foregroundStyle(CadenceStudioPalette.ink)
                .lineSpacing(3.5)

            HStack(spacing: 10) {
                Button {
                    triggerExport(.pdf)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.richtext")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("下载 PDF")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundStyle(CadenceStudioPalette.ctaInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(CadenceStudioPalette.ctaFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(CadencePressStyle(scale: 0.98))
                .disabled(isExporting)

                Button {
                    triggerExport(.markdown)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left.forwardslash.chevron.right")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("下载 Markdown")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(CadenceStudioPalette.violetAdaptive.opacity(dark ? 0.16 : 0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(CadenceStudioPalette.violetAdaptive.opacity(0.32), lineWidth: 0.75)
                    }
                }
                .buttonStyle(CadencePressStyle(scale: 0.98))
                .disabled(isExporting)
            }
        }
        .padding(16)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.8)
        }
    }
}

// MARK: - Native Formula Block Card

private struct SleepWhitepaperFormulaCard: View {
    let label: String?
    let lines: [String]
    let rawLatex: String
    let dark: Bool
    let onHaptic: () -> Void

    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let label {
                    Text(label)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                } else {
                    Text("数学模型")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                }
                Spacer()
                Button {
                    onHaptic()
                    UIPasteboard.general.string = "$$\(rawLatex)$$"
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        copied = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10, weight: .semibold))
                        Text(copied ? "已复制 LaTeX" : "LaTeX")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(copied ? CadenceStudioPalette.mintCalm : CadenceStudioPalette.secondaryInk)
                }
                .buttonStyle(.plain)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 13, weight: .medium, design: .monospaced))
                            .foregroundStyle(CadenceStudioPalette.ink)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(CadenceStudioPalette.violetAdaptive.opacity(0.75))
                .frame(width: 3)
                .padding(.vertical, 10)
                .padding(.leading, 4)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.7)
        }
    }
}

// MARK: - Native Scrollable Structured Data Table

private struct SleepWhitepaperTableCard: View {
    let headers: [String]
    let rows: [[String]]
    let dark: Bool

    private func columnWidth(at index: Int) -> CGFloat {
        let count = max(1, headers.count)
        if index == 0 {
            return count >= 5 ? 112 : 124
        }
        if count == 4 && index == 3 {
            return 88
        }
        if count >= 5 {
            return 178
        }
        return 192
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    // Header row
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(Array(headers.enumerated()), id: \.offset) { cIdx, title in
                            Text(title)
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(CadenceStudioPalette.ink)
                                .frame(width: columnWidth(at: cIdx), alignment: .leading)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 10)
                        }
                    }
                    .background(CadenceStudioPalette.secondaryPill.opacity(dark ? 0.85 : 0.92))

                    ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, row in
                        Divider().overlay(CadenceStudioPalette.hairline)

                        HStack(alignment: .top, spacing: 0) {
                            ForEach(0..<headers.count, id: \.self) { cIdx in
                                let cell = cIdx < row.count ? row[cIdx] : ""
                                tableCell(cell, isFirstCol: cIdx == 0)
                                    .frame(width: columnWidth(at: cIdx), alignment: .leading)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 9)
                            }
                        }
                        .background(
                            rIdx.isMultiple(of: 2)
                                ? CadenceStudioPalette.stageWell
                                : CadenceStudioPalette.secondaryPill.opacity(dark ? 0.25 : 0.32)
                        )
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
    }

    @ViewBuilder
    private func tableCell(_ text: String, isFirstCol: Bool) -> some View {
        if text == "已实装" {
            Text(text)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(CadenceStudioPalette.mintCalm)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(CadenceStudioPalette.mintCalm.opacity(dark ? 0.18 : 0.12), in: Capsule())
        } else if text == "研究路线" {
            Text(text)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(CadenceStudioPalette.skyBalance)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(CadenceStudioPalette.skyBalance.opacity(dark ? 0.18 : 0.12), in: Capsule())
        } else {
            cellMarkdown(text)
                .font(.system(size: 12, weight: isFirstCol ? .semibold : .regular))
                .foregroundStyle(isFirstCol ? CadenceStudioPalette.ink : CadenceStudioPalette.ink.opacity(0.84))
                .lineSpacing(3.5)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func cellMarkdown(_ raw: String) -> Text {
        if let attr = try? AttributedString(
            markdown: raw,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return Text(attr)
        }
        return Text(raw)
    }
}

// MARK: - Collapsible Reference Code Drawer

private struct SleepWhitepaperCodeCard: View {
    let language: String
    let title: String
    let source: String
    let dark: Bool
    let onHaptic: () -> Void

    @State private var expanded = false
    @State private var copied = false

    private var lineCount: Int {
        source.components(separatedBy: .newlines).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                onHaptic()
                withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(CadenceStudioPalette.violetAdaptive)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(CadenceStudioPalette.ink)
                            .lineLimit(1)
                        Text("\(language.uppercased()) · \(lineCount) 行")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    }

                    Spacer(minLength: 6)

                    Text(expanded ? "收起" : "展开")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(CadenceStudioPalette.violetAdaptive)

                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                Divider().overlay(CadenceStudioPalette.hairline)

                HStack {
                    Spacer()
                    Button {
                        onHaptic()
                        UIPasteboard.general.string = source
                        copied = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.6))
                            copied = false
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(copied ? "已复制代码" : "复制代码")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(copied ? CadenceStudioPalette.mintCalm : CadenceStudioPalette.secondaryInk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
                .padding(.trailing, 4)

                ScrollView(.horizontal, showsIndicators: true) {
                    Text(source)
                        .font(.system(size: 11.5, weight: .regular, design: .monospaced))
                        .foregroundStyle(dark ? Color(white: 0.90) : Color(white: 0.14))
                        .lineSpacing(3.5)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 14)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .transition(.opacity)
            }
        }
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
    }
}

// MARK: - 6 Native Geometric Data Figures (Pure SwiftUI Canvas, Zero External WebView)

private struct SleepWhitepaperFigureCard: View {
    let figureID: SleepWhitepaperFigureID
    let dark: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch figureID {
            case .cadenceArchitecture:
                architecturePipelineFigure
            case .sleepDurationGate:
                durationSoftGateFigure
            case .sleepBank14d:
                sleepBank14DayFigure
            case .readinessAttribution:
                readinessWeightsFigure
            case .snoreDistanceAnchor:
                snoreDistanceAnchorFigure
            case .bayesColdStart:
                bayesColdStartFigure
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
    }

    // Figure 1: On-Device Multi-Modal Signal Pipeline
    private var architecturePipelineFigure: some View {
        VStack(alignment: .leading, spacing: 10) {
            figureHeader("架构示意", "Apple Watch + iPhone 端侧多模态解耦管线")

            VStack(spacing: 8) {
                pipelineRow(
                    step: "01",
                    title: "传感器与 HealthKit 输入",
                    tags: ["四阶段分期", "夜间心率 PPG", "RMSSD / SDNN", "腕温 · 呼吸 · 血氧"],
                    accent: CadenceStudioPalette.skyBalance
                )
                pipelineConnector
                pipelineRow(
                    step: "02",
                    title: "防御式清洗与时间轴对齐",
                    tags: ["7点 Hampel 去毛刺", "扫描线多源去重", "统计量严格隔离", "跨日切分"],
                    accent: CadenceStudioPalette.violetAdaptive
                )
                pipelineConnector
                pipelineRow(
                    step: "03",
                    title: "端侧数学状态机输出",
                    tags: ["睡眠质量 0–100", "睡眠银行", "今日电量与归因", "SnoreIndex（演进）"],
                    accent: CadenceStudioPalette.mintCalm
                )
            }
        }
    }

    private func pipelineRow(step: String, title: String, tags: [String], accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Text(step)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(accent.opacity(dark ? 0.18 : 0.11), in: Capsule())
                Text(title)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(CadenceStudioPalette.ink)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(tags, id: \.self) { tag in
                    Text(tag)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(CadenceStudioPalette.secondaryPill.opacity(dark ? 0.65 : 0.8), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
            }
        }
        .padding(10)
        .background(CadenceStudioPalette.canvas.opacity(dark ? 0.55 : 0.65), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private var pipelineConnector: some View {
        Image(systemName: "arrow.down")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.6))
            .frame(maxWidth: .infinity)
    }

    // Figure 2: Nonlinear Duration Curve + Short-Sleep Soft Gate G(r)
    private var durationSoftGateFigure: some View {
        VStack(alignment: .leading, spacing: 8) {
            figureHeader("数学仿真", "睡眠时长子分 S_dur 与 r < 0.82 短睡软门控（T_need = 7.75h）")

            Canvas { ctx, sz in
                let padL: CGFloat = 28
                let padR: CGFloat = 10
                let padT: CGFloat = 12
                let padB: CGFloat = 20
                let plotW = max(10, sz.width - padL - padR)
                let plotH = max(10, sz.height - padT - padB)
                let minH = 4.0
                let maxH = 11.0
                let tNeed = 7.75
                let gateH = tNeed * 0.82 // 6.355h

                func pt(hours: Double, score: Double) -> CGPoint {
                    let xf = (hours - minH) / (maxH - minH)
                    let yf = 1.0 - max(0, min(100, score)) / 100.0
                    return CGPoint(x: padL + CGFloat(xf) * plotW, y: padT + CGFloat(yf) * plotH)
                }

                // Grid lines
                let gridColor = dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07)
                for yVal in [0.0, 50.0, 100.0] {
                    let y = pt(hours: minH, score: yVal).y
                    var g = Path()
                    g.move(to: CGPoint(x: padL, y: y))
                    g.addLine(to: CGPoint(x: sz.width - padR, y: y))
                    ctx.stroke(g, with: .color(gridColor), lineWidth: 0.7)
                    ctx.draw(
                        Text("\(Int(yVal))")
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk),
                        at: CGPoint(x: padL - 14, y: y),
                        anchor: .center
                    )
                }

                // Soft-gate shaded region (< 6.35h)
                let gateX = pt(hours: gateH, score: 100).x
                let gateRect = CGRect(x: padL, y: padT, width: max(0, gateX - padL), height: plotH)
                ctx.fill(Path(gateRect), with: .color(CadenceStudioPalette.coralOverload.opacity(dark ? 0.10 : 0.06)))

                var gateLine = Path()
                gateLine.move(to: CGPoint(x: gateX, y: padT))
                gateLine.addLine(to: CGPoint(x: gateX, y: padT + plotH))
                ctx.stroke(
                    gateLine,
                    with: .color(CadenceStudioPalette.coralOverload.opacity(0.55)),
                    style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                )

                // Curves: raw S_dur vs gated (assuming other 5 dims = 95)
                var durPath = Path()
                var gatedPath = Path()
                let steps = 80
                for i in 0...steps {
                    let h = minH + (maxH - minH) * Double(i) / Double(steps)
                    let sDur: Double = {
                        if h < tNeed - 0.25 {
                            return 100.0 * exp(-0.22 * pow((tNeed - 0.25) - h, 1.55))
                        } else if h <= tNeed + 0.75 {
                            return 100.0
                        } else {
                            return max(45.0, 100.0 * exp(-0.09 * pow(h - (tNeed + 0.75), 1.45)))
                        }
                    }()
                    let rawTotal = 0.32 * sDur + 0.68 * 95.0
                    let r = h / tNeed
                    let gate = r >= 0.82 ? 1.0 : (0.55 + 0.45 * pow(r / 0.82, 1.5))
                    let gatedTotal = rawTotal * gate

                    let p1 = pt(hours: h, score: sDur)
                    let p2 = pt(hours: h, score: gatedTotal)
                    if i == 0 {
                        durPath.move(to: p1)
                        gatedPath.move(to: p2)
                    } else {
                        durPath.addLine(to: p1)
                        gatedPath.addLine(to: p2)
                    }
                }

                ctx.stroke(durPath, with: .color(CadenceStudioPalette.violetAdaptive), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                ctx.stroke(gatedPath, with: .color(CadenceStudioPalette.mintCalm), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [4, 3]))

                // X-axis ticks
                for hr in [4, 6, 8, 10] {
                    let p = pt(hours: Double(hr), score: 0)
                    ctx.draw(
                        Text("\(hr)h")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk),
                        at: CGPoint(x: p.x, y: sz.height - 8),
                        anchor: .center
                    )
                }
            }
            .frame(height: 138)

            HStack(spacing: 14) {
                legendDot(color: CadenceStudioPalette.violetAdaptive, label: "时长子分 S_dur")
                legendDot(color: CadenceStudioPalette.mintCalm, label: "软门控综合分上限")
                legendDot(color: CadenceStudioPalette.coralOverload, label: "r < 0.82 门控区")
            }
        }
    }

    // Figure 3: 14-Day Asymmetric Sleep Bank Simulation (6h weekday + 9.5h weekend -> -3.99h)
    private var sleepBank14DayFigure: some View {
        let banks: [Double] = {
            let pattern = [6.0, 6.0, 6.0, 6.0, 6.0, 9.5, 9.5, 6.0, 6.0, 6.0, 6.0, 6.0, 9.5, 9.5]
            let decay = exp(-1.0 / 7.0)
            var b = 0.0
            var res: [Double] = []
            for tst in pattern {
                let delta = tst - 7.75
                if delta < 0 {
                    b = b * decay + delta
                } else if b < 0 {
                    b = b * decay + 0.65 * delta
                } else {
                    b = b * pow(decay, 1.5) + 0.50 * delta
                }
                b = max(-12.0, min(2.0, b))
                res.append(b)
            }
            return res
        }()

        return VStack(alignment: .leading, spacing: 8) {
            figureHeader("14 天欠债仿真", "工作日 6h + 周末 9.5h 补觉（第 14 天末残留 \(String(format: "%.2fh", banks.last ?? -3.99))）")

            Canvas { ctx, sz in
                let padL: CGFloat = 32
                let padR: CGFloat = 10
                let padT: CGFloat = 12
                let padB: CGFloat = 20
                let plotW = max(10, sz.width - padL - padR)
                let plotH = max(10, sz.height - padT - padB)
                let minB = -8.0
                let maxB = 1.0

                func pt(dayIdx: Int, val: Double) -> CGPoint {
                    let xf = Double(dayIdx) / Double(max(1, banks.count - 1))
                    let yf = 1.0 - (val - minB) / (maxB - minB)
                    return CGPoint(x: padL + CGFloat(xf) * plotW, y: padT + CGFloat(yf) * plotH)
                }

                // Zero line
                let zeroY = pt(dayIdx: 0, val: 0).y
                var zeroLine = Path()
                zeroLine.move(to: CGPoint(x: padL, y: zeroY))
                zeroLine.addLine(to: CGPoint(x: sz.width - padR, y: zeroY))
                ctx.stroke(zeroLine, with: .color(CadenceStudioPalette.secondaryInk.opacity(0.35)), lineWidth: 0.9)

                for v in [0.0, -4.0, -8.0] {
                    let y = pt(dayIdx: 0, val: v).y
                    ctx.draw(
                        Text("\(Int(v))h")
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk),
                        at: CGPoint(x: padL - 16, y: y),
                        anchor: .center
                    )
                }

                // Weekend highlight bands (days 6-7 & 13-14 -> indices 5-6, 12-13)
                for (s, e) in [(5, 6), (12, 13)] {
                    let x0 = pt(dayIdx: s, val: 0).x - 6
                    let x1 = pt(dayIdx: e, val: 0).x + 6
                    ctx.fill(
                        Path(CGRect(x: x0, y: padT, width: x1 - x0, height: plotH)),
                        with: .color(CadenceStudioPalette.mintCalm.opacity(dark ? 0.11 : 0.08))
                    )
                }

                // Curve + fill
                var line = Path()
                var area = Path()
                for (i, val) in banks.enumerated() {
                    let p = pt(dayIdx: i, val: val)
                    if i == 0 {
                        line.move(to: p)
                        area.move(to: CGPoint(x: p.x, y: zeroY))
                        area.addLine(to: p)
                    } else {
                        line.addLine(to: p)
                        area.addLine(to: p)
                    }
                }
                if let lastX = banks.indices.last.map({ pt(dayIdx: $0, val: 0).x }) {
                    area.addLine(to: CGPoint(x: lastX, y: zeroY))
                    area.closeSubpath()
                }
                ctx.fill(area, with: .color(CadenceStudioPalette.tangerine.opacity(dark ? 0.16 : 0.12)))
                ctx.stroke(line, with: .color(CadenceStudioPalette.tangerine), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

                // Final point marker
                if let lastVal = banks.last {
                    let lp = pt(dayIdx: banks.count - 1, val: lastVal)
                    ctx.fill(Path(ellipseIn: CGRect(x: lp.x - 3.5, y: lp.y - 3.5, width: 7, height: 7)), with: .color(CadenceStudioPalette.coralOverload))
                }

                for d in [1, 5, 7, 12, 14] {
                    let p = pt(dayIdx: d - 1, val: minB)
                    ctx.draw(
                        Text("D\(d)")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk),
                        at: CGPoint(x: p.x, y: sz.height - 8),
                        anchor: .center
                    )
                }
            }
            .frame(height: 132)

            HStack(spacing: 14) {
                legendDot(color: CadenceStudioPalette.tangerine, label: "累计睡眠债 B_t")
                legendDot(color: CadenceStudioPalette.mintCalm, label: "周末 9.5h 补觉日")
            }
        }
    }

    // Figure 4: Readiness Weights & Confounder Attribution Guardrails
    private var readinessWeightsFigure: some View {
        let items: [(String, Double, Color)] = [
            ("HRV 双窗偏离", 0.30, CadenceStudioPalette.mintCalm),
            ("昨晚睡眠质量", 0.22, CadenceStudioPalette.violetAdaptive),
            ("夜间第10百分位 RHR", 0.20, CadenceStudioPalette.coralOverload),
            ("EWMA-ACWR 负荷", 0.12, CadenceStudioPalette.skyBalance),
            ("夜间腕温偏差", 0.10, CadenceStudioPalette.tangerine),
            ("睡眠呼吸率", 0.06, CadenceStudioPalette.acidLime),
        ]

        return VStack(alignment: .leading, spacing: 10) {
            figureHeader("权重与归因", "今日电量六维融合权重与三类混淆护栏")

            VStack(spacing: 7) {
                ForEach(items, id: \.0) { label, weight, color in
                    HStack(spacing: 8) {
                        Text(label)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(CadenceStudioPalette.ink.opacity(0.86))
                            .frame(width: 116, alignment: .leading)

                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(CadenceStudioPalette.secondaryPill)
                                Capsule()
                                    .fill(color)
                                    .frame(width: max(8, g.size.width * CGFloat(weight / 0.34)))
                            }
                        }
                        .frame(height: 7)

                        Text("\(Int((weight * 100).rounded()))%")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                            .frame(width: 32, alignment: .trailing)
                    }
                }
            }

            HStack(spacing: 6) {
                guardrailTag("黄体期相位校正", color: CadenceStudioPalette.violetAdaptive)
                guardrailTag("单夜饮酒不封顶", color: CadenceStudioPalette.tangerine)
                guardrailTag("发烧 ≥2 项 0.65×", color: CadenceStudioPalette.coralOverload)
            }
            .padding(.top, 2)
        }
    }

    private func guardrailTag(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(color)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .background(color.opacity(dark ? 0.15 : 0.09), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // Figure 5: Distance-Invariant Snore-to-Breathing Acoustic Anchor
    private var snoreDistanceAnchorFigure: some View {
        VStack(alignment: .leading, spacing: 8) {
            figureHeader("声学物理校准", "30 cm vs 1.2 m 反平方衰减（−12 dB）与同源呼吸锚定")

            Canvas { ctx, sz in
                let padL: CGFloat = 34
                let padR: CGFloat = 14
                let padT: CGFloat = 14
                let padB: CGFloat = 22
                let plotW = max(10, sz.width - padL - padR)
                let plotH = max(10, sz.height - padT - padB)

                func yForDB(_ db: Double) -> CGFloat {
                    // -65 dBFS (bottom) to -15 dBFS (top)
                    let f = 1.0 - (db - (-65.0)) / 50.0
                    return padT + CGFloat(max(0, min(1, f))) * plotH
                }

                // Ambient noise floor (constant diffused room field = -56 dBFS)
                let floorY = yForDB(-56)
                var floorLine = Path()
                floorLine.move(to: CGPoint(x: padL, y: floorY))
                floorLine.addLine(to: CGPoint(x: sz.width - padR, y: floorY))
                ctx.stroke(floorLine, with: .color(CadenceStudioPalette.secondaryInk.opacity(0.55)), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                ctx.draw(
                    Text("空调底噪（扩散场恒定）")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk),
                    at: CGPoint(x: sz.width - padR - 56, y: floorY - 8),
                    anchor: .center
                )

                // Two distance columns: 30 cm (x = 0.28) and 1.2 m (x = 0.72)
                let cols: [(xFrac: CGFloat, label: String, snoreDB: Double, breathDB: Double)] = [
                    (0.28, "30 cm", -24, -40),
                    (0.72, "1.2 m（−12 dB）", -36, -52),
                ]
                for col in cols {
                    let cx = padL + col.xFrac * plotW
                    let sy = yForDB(col.snoreDB)
                    let by = yForDB(col.breathDB)

                    // Vertical invariant delta bar (both 16 dB!)
                    var span = Path()
                    span.move(to: CGPoint(x: cx, y: sy))
                    span.addLine(to: CGPoint(x: cx, y: by))
                    ctx.stroke(span, with: .color(CadenceStudioPalette.mintCalm), style: StrokeStyle(lineWidth: 3, lineCap: .round))

                    ctx.fill(Path(ellipseIn: CGRect(x: cx - 4.5, y: sy - 4.5, width: 9, height: 9)), with: .color(CadenceStudioPalette.coralOverload))
                    ctx.fill(Path(ellipseIn: CGRect(x: cx - 4.5, y: by - 4.5, width: 9, height: 9)), with: .color(CadenceStudioPalette.skyBalance))

                    ctx.draw(
                        Text("ΔL = 16 dB")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(CadenceStudioPalette.mintCalm),
                        at: CGPoint(x: cx + 38, y: (sy + by) * 0.5),
                        anchor: .center
                    )
                    ctx.draw(
                        Text(col.label)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(CadenceStudioPalette.ink),
                        at: CGPoint(x: cx, y: sz.height - 9),
                        anchor: .center
                    )
                }

                // Connecting slope lines (-12 dB drop)
                let x1 = padL + 0.28 * plotW
                let x2 = padL + 0.72 * plotW
                var sDrop = Path()
                sDrop.move(to: CGPoint(x: x1, y: yForDB(-24)))
                sDrop.addLine(to: CGPoint(x: x2, y: yForDB(-36)))
                ctx.stroke(sDrop, with: .color(CadenceStudioPalette.coralOverload.opacity(0.45)), style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))

                var bDrop = Path()
                bDrop.move(to: CGPoint(x: x1, y: yForDB(-40)))
                bDrop.addLine(to: CGPoint(x: x2, y: yForDB(-52)))
                ctx.stroke(bDrop, with: .color(CadenceStudioPalette.skyBalance.opacity(0.45)), style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))

                for db in [-20, -40, -60] {
                    ctx.draw(
                        Text("\(db)")
                            .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk),
                        at: CGPoint(x: padL - 16, y: yForDB(Double(db))),
                        anchor: .center
                    )
                }
            }
            .frame(height: 132)

            HStack(spacing: 14) {
                legendDot(color: CadenceStudioPalette.coralOverload, label: "鼾声 L_snore")
                legendDot(color: CadenceStudioPalette.skyBalance, label: "安静呼吸 L_breath")
                legendDot(color: CadenceStudioPalette.mintCalm, label: "距离不变差值 ΔL")
            }
        }
    }

    // Figure 6: Empirical Bayes Shrinkage Convergence w_pers(n) = n / (n + 5)
    private var bayesColdStartFigure: some View {
        VStack(alignment: .leading, spacing: 8) {
            figureHeader("冷启动收敛", "正态-正态共轭贝叶斯个人权重 w_pers(n) = n / (n + 5)")

            Canvas { ctx, sz in
                let padL: CGFloat = 32
                let padR: CGFloat = 10
                let padT: CGFloat = 14
                let padB: CGFloat = 20
                let plotW = max(10, sz.width - padL - padR)
                let plotH = max(10, sz.height - padT - padB)

                func pt(day: Double, w: Double) -> CGPoint {
                    let xf = day / 60.0
                    let yf = 1.0 - w
                    return CGPoint(x: padL + CGFloat(xf) * plotW, y: padT + CGFloat(yf) * plotH)
                }

                // 3 phase shaded bands: 1-6, 7-20, 21-60
                let x6 = pt(day: 6, w: 0).x
                let x20 = pt(day: 20, w: 0).x
                ctx.fill(Path(CGRect(x: padL, y: padT, width: x6 - padL, height: plotH)), with: .color(CadenceStudioPalette.tangerine.opacity(dark ? 0.11 : 0.08)))
                ctx.fill(Path(CGRect(x: x6, y: padT, width: x20 - x6, height: plotH)), with: .color(CadenceStudioPalette.skyBalance.opacity(dark ? 0.10 : 0.07)))
                ctx.fill(Path(CGRect(x: x20, y: padT, width: (sz.width - padR) - x20, height: plotH)), with: .color(CadenceStudioPalette.mintCalm.opacity(dark ? 0.09 : 0.06)))

                for pct in [0.0, 0.5, 1.0] {
                    let y = pt(day: 0, w: pct).y
                    var g = Path()
                    g.move(to: CGPoint(x: padL, y: y))
                    g.addLine(to: CGPoint(x: sz.width - padR, y: y))
                    ctx.stroke(g, with: .color(CadenceStudioPalette.hairline), lineWidth: 0.7)
                    ctx.draw(
                        Text("\(Int(pct * 100))%")
                            .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk),
                        at: CGPoint(x: padL - 16, y: y),
                        anchor: .center
                    )
                }

                var curve = Path()
                for d in 0...60 {
                    let w = Double(d) / (Double(d) + 5.0)
                    let p = pt(day: Double(d), w: w)
                    if d == 0 { curve.move(to: p) } else { curve.addLine(to: p) }
                }
                ctx.stroke(curve, with: .color(CadenceStudioPalette.violetAdaptive), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))

                for d in [1, 7, 30, 60] {
                    let w = Double(d) / (Double(d) + 5.0)
                    let p = pt(day: Double(d), w: w)
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - 3.2, y: p.y - 3.2, width: 6.4, height: 6.4)), with: .color(CadenceStudioPalette.violetAdaptive))
                    ctx.stroke(Path(ellipseIn: CGRect(x: p.x - 3.2, y: p.y - 3.2, width: 6.4, height: 6.4)), with: .color(Color.white.opacity(0.9)), lineWidth: 1.2)
                    ctx.draw(
                        Text("D\(d)")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk),
                        at: CGPoint(x: p.x, y: sz.height - 8),
                        anchor: .center
                    )
                }
            }
            .frame(height: 128)

            HStack(spacing: 12) {
                legendDot(color: CadenceStudioPalette.tangerine, label: "1–6 晚先验护航")
                legendDot(color: CadenceStudioPalette.skyBalance, label: "7–20 晚个人主导")
                legendDot(color: CadenceStudioPalette.mintCalm, label: "30 晚+ 稳态基线")
            }
        }
    }

    private func figureHeader(_ tag: String, _ title: String) -> some View {
        Text(title)
            .font(.system(size: 12.5, weight: .bold))
            .foregroundStyle(CadenceStudioPalette.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(CadenceStudioPalette.secondaryInk)
        }
    }
}
