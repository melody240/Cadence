import SwiftUI
import UIKit

// MARK: - Open-Source Research Data Model & Offline Parser

enum CadenceResearchFigureKind: String, Equatable, Sendable {
    case v5Mapping = "v5_mapping"
    case ansHpa = "ans_hpa"
    case ustArtifact = "ust_artifact"
    case paradigmMatrix = "paradigm_matrix"
    case bayesianPpv = "bayesian_ppv"
    case v5Pipeline = "v5_pipeline"
}

enum CadenceResearchBlock: Identifiable, Equatable, Sendable {
    case subheading(id: String, text: String)
    case paragraph(id: String, text: String)
    case blockquote(id: String, text: String)
    case formula(id: String, raw: String, display: String)
    case listItem(id: String, marker: String, text: String)
    case table(id: String, headers: [String], rows: [[String]])
    case figure(id: String, kind: CadenceResearchFigureKind)

    var id: String {
        switch self {
        case let .subheading(id, _),
             let .paragraph(id, _),
             let .blockquote(id, _),
             let .formula(id, _, _),
             let .listItem(id, _, _),
             let .table(id, _, _),
             let .figure(id, _):
            return id
        }
    }
}

struct CadenceResearchSection: Identifiable, Equatable, Sendable {
    let id: String
    let shortLabel: String
    let title: String
    let blocks: [CadenceResearchBlock]
}

struct CadenceResearchReference: Identifiable, Equatable, Sendable {
    let id: Int
    let title: String
    let urlString: String
}

struct CadenceResearchDocument: Equatable, Sendable {
    let title: String
    let manifesto: String
    let sections: [CadenceResearchSection]
    let references: [CadenceResearchReference]
}

enum CadenceResearchRepository {
    private static let lock = NSLock()
    private static var cachedRaw: String?
    private static var cachedDocument: CadenceResearchDocument?

    static func rawMarkdown() -> String {
        lock.lock()
        if let cached = cachedRaw {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let loaded: String
        if let url = Bundle.main.url(forResource: "CadenceStressAlgorithmReport", withExtension: "md"),
           let text = try? String(contentsOf: url, encoding: .utf8),
           !text.isEmpty {
            loaded = text
        } else {
            loaded = "# Cadence 实时生理压力评估：算法实现与研究过程\n\n未能从应用包读取内置报告资源，请重新安装应用。"
        }

        lock.lock()
        cachedRaw = loaded
        lock.unlock()
        return loaded
    }

    static func document() -> CadenceResearchDocument {
        lock.lock()
        if let cached = cachedDocument {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let parsed = parse(markdown: rawMarkdown())
        lock.lock()
        cachedDocument = parsed
        lock.unlock()
        return parsed
    }

    static func prettifyMath(_ input: String) -> String {
        var s = input
            .replacingOccurrences(of: "$$", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Convert common LaTeX fractions cleanly: \frac{A}{B} -> (A) / (B)
        while let range = s.range(of: "\\frac{") {
            let startNum = range.upperBound
            guard let (num, afterNum) = extractBraced(in: s, from: startNum),
                  afterNum < s.endIndex, s[afterNum] == "{",
                  let (den, afterDen) = extractBraced(in: s, from: s.index(after: afterNum)) else {
                break
            }
            let cleanNum = num.contains(" ") || num.contains("+") || num.contains("-") ? "(\(num))" : num
            let cleanDen = den.contains(" ") || den.contains("+") || den.contains("-") ? "(\(den))" : den
            s.replaceSubrange(range.lowerBound..<afterDen, with: "\(cleanNum) / \(cleanDen)")
        }

        // Convert \sqrt{...} -> √(...)
        while let range = s.range(of: "\\sqrt{") {
            guard let (inner, after) = extractBraced(in: s, from: range.upperBound) else { break }
            s.replaceSubrange(range.lowerBound..<after, with: "√(\(inner))")
        }

        // Convert \text{...} -> ...
        while let range = s.range(of: "\\text{") {
            guard let (inner, after) = extractBraced(in: s, from: range.upperBound) else { break }
            s.replaceSubrange(range.lowerBound..<after, with: inner)
        }

        let replacements: [(String, String)] = [
            ("\\left(", "("), ("\\right)", ")"),
            ("\\Big(", "("), ("\\Big)", ")"),
            ("\\!", ""), ("\\;", " "), ("\\,", " "),
            ("\\cdot", "·"), ("\\times", "×"), ("\\approx", "≈"),
            ("\\leq", "≤"), ("\\geq", "≥"), ("\\pm", "±"),
            ("\\sum_{i=1}^{N-1}", "Σ(i=1…N−1)"),
            ("\\sum_{i=1}^{N}", "Σ(i=1…N)"),
            ("\\sum", "Σ"), ("\\dots", "…"), ("\\eta", "η"),
            ("\\alpha", "α"), ("\\beta", "β"),
            ("\\overline{NN}", "NN̄"),
            ("\\ln", "ln"), ("\\max", "max"), ("\\min", "min"),
            ("\\{", "{"), ("\\}", "}"), ("\\%", "%"),
            ("_{i+1}", "ᵢ₊₁"), ("_{i}", "ᵢ"),
            ("^2", "²"), ("^{2}", "²"), ("^{-6}", "⁻⁶"), ("^{-1}", "⁻¹"),
            ("_{HR}", "_HR"), ("_{lnHRV}", "_lnHRV"),
            ("_{single}", "_single"),
        ]
        for (k, v) in replacements {
            s = s.replacingOccurrences(of: k, with: v)
        }

        // Clean any remaining simple _{...}
        while let range = s.range(of: "_{") {
            guard let (inner, after) = extractBraced(in: s, from: range.upperBound) else { break }
            s.replaceSubrange(range.lowerBound..<after, with: "_\(inner)")
        }

        return s
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func prettifyInlineMath(in text: String) -> String {
        guard text.contains("$") else { return text }
        var output = ""
        var i = text.startIndex
        while i < text.endIndex {
            if text[i] == "$" {
                let next = text.index(after: i)
                if next < text.endIndex, text[next] != "$",
                   let end = text[next...].firstIndex(of: "$") {
                    let mathSlice = String(text[next..<end])
                    output += prettifyMath(mathSlice)
                    i = text.index(after: end)
                    continue
                }
            }
            output.append(text[i])
            i = text.index(after: i)
        }
        return output
    }

    private static func extractBraced(in str: String, from start: String.Index) -> (String, String.Index)? {
        var depth = 1
        var idx = start
        while idx < str.endIndex {
            let ch = str[idx]
            if ch == "{" { depth += 1 }
            else if ch == "}" {
                depth -= 1
                if depth == 0 {
                    return (String(str[start..<idx]), str.index(after: idx))
                }
            }
            idx = str.index(after: idx)
        }
        return nil
    }

    private static func shortLabel(for heading: String, index: Int) -> String {
        if heading.hasPrefix("导言") { return "导言" }
        if heading.hasPrefix("Cadence v5") { return "v5 实现" }
        if heading.hasPrefix("一、") { return "一·生理" }
        if heading.hasPrefix("二、") { return "二·标杆" }
        if heading.hasPrefix("三、") { return "三·信号" }
        if heading.hasPrefix("四、") { return "四·范式" }
        if heading.hasPrefix("五、") { return "五·模型" }
        if heading.hasPrefix("六、") { return "六·部署" }
        if heading.hasPrefix("七、") { return "文献" }
        return "第\(index)节"
    }

    private static func parse(markdown: String) -> CadenceResearchDocument {
        let lines = markdown.components(separatedBy: .newlines)
        var docTitle = "Cadence 实时生理压力评估：算法实现与研究过程"
        var manifestoLines: [String] = []
        var sections: [CadenceResearchSection] = []
        var references: [CadenceResearchReference] = []

        var currentTitle: String? = nil
        var currentBlocks: [CadenceResearchBlock] = []
        var inReferences = false
        var blockSeq = 0
        var seenFirstSection = false

        func nextID(_ prefix: String) -> String {
            blockSeq += 1
            return "\(prefix)-\(blockSeq)"
        }

        func flushSection() {
            guard let title = currentTitle else { return }
            if !inReferences {
                let secIdx = sections.count
                sections.append(CadenceResearchSection(
                    id: "sec-\(secIdx)",
                    shortLabel: shortLabel(for: title, index: secIdx),
                    title: title,
                    blocks: currentBlocks
                ))
            }
            currentBlocks = []
        }

        var idx = 0
        while idx < lines.count {
            let rawLine = lines[idx]
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty || trimmed == "---" {
                idx += 1
                continue
            }

            // Document Title (# )
            if trimmed.hasPrefix("# ") && !seenFirstSection {
                docTitle = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                idx += 1
                continue
            }

            // Section Heading (## )
            if trimmed.hasPrefix("## ") {
                flushSection()
                seenFirstSection = true
                let heading = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                currentTitle = heading
                inReferences = heading.hasPrefix("七、") || heading.contains("参考文献")
                idx += 1
                continue
            }

            // Opening manifesto blockquote before first section
            if !seenFirstSection && trimmed.hasPrefix(">") {
                let quoteText = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                if !quoteText.isEmpty { manifestoLines.append(quoteText) }
                idx += 1
                continue
            }

            // References section parsing: `1. Title — https://...`
            if inReferences {
                if let dotIdx = trimmed.firstIndex(of: "."),
                   let num = Int(trimmed[..<dotIdx]) {
                    let afterNum = String(trimmed[trimmed.index(after: dotIdx)...]).trimmingCharacters(in: .whitespaces)
                    if let dashRange = afterNum.range(of: " — ") {
                        let refTitle = String(afterNum[..<dashRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                        let refURL = String(afterNum[dashRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                        references.append(CadenceResearchReference(id: num, title: refTitle, urlString: refURL))
                    } else {
                        references.append(CadenceResearchReference(id: num, title: afterNum, urlString: ""))
                    }
                }
                idx += 1
                continue
            }

            // Native figure marker: <!-- FIGURE:xxx -->
            if trimmed.hasPrefix("<!-- FIGURE:"), trimmed.hasSuffix("-->") {
                let key = trimmed
                    .replacingOccurrences(of: "<!-- FIGURE:", with: "")
                    .replacingOccurrences(of: "-->", with: "")
                    .trimmingCharacters(in: .whitespaces)
                if let kind = CadenceResearchFigureKind(rawValue: key) {
                    currentBlocks.append(.figure(id: nextID("fig"), kind: kind))
                }
                idx += 1
                continue
            }

            // Subheading (### )
            if trimmed.hasPrefix("### ") {
                let text = String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespaces)
                currentBlocks.append(.subheading(id: nextID("h3"), text: text))
                idx += 1
                continue
            }

            // Block math formula ($$ ... $$)
            if trimmed.hasPrefix("$$") {
                var formulaRaw = trimmed
                if !trimmed.hasSuffix("$$") || trimmed == "$$" {
                    idx += 1
                    while idx < lines.count {
                        let nextL = lines[idx].trimmingCharacters(in: .whitespaces)
                        formulaRaw += " " + nextL
                        if nextL.hasSuffix("$$") { break }
                        idx += 1
                    }
                }
                currentBlocks.append(.formula(
                    id: nextID("eq"),
                    raw: formulaRaw,
                    display: prettifyMath(formulaRaw)
                ))
                idx += 1
                continue
            }

            // Blockquote (> ...)
            if trimmed.hasPrefix(">") {
                var quoteParts: [String] = []
                while idx < lines.count {
                    let qLine = lines[idx].trimmingCharacters(in: .whitespaces)
                    guard qLine.hasPrefix(">") else { break }
                    let cleaned = String(qLine.dropFirst()).trimmingCharacters(in: .whitespaces)
                    if !cleaned.isEmpty { quoteParts.append(cleaned) }
                    idx += 1
                }
                if !quoteParts.isEmpty {
                    currentBlocks.append(.blockquote(id: nextID("bq"), text: quoteParts.joined(separator: "\n")))
                }
                continue
            }

            // Markdown Table (| ... |)
            if trimmed.hasPrefix("|") {
                var tableLines: [String] = []
                while idx < lines.count {
                    let tLine = lines[idx].trimmingCharacters(in: .whitespaces)
                    guard tLine.hasPrefix("|") else { break }
                    tableLines.append(tLine)
                    idx += 1
                }
                if tableLines.count >= 2 {
                    let parsedRows = tableLines.map { line -> [String] in
                        var s = line
                        if s.hasPrefix("|") { s.removeFirst() }
                        if s.hasSuffix("|") { s.removeLast() }
                        return s.split(separator: "|", omittingEmptySubsequences: false)
                            .map { prettifyInlineMath(in: String($0).trimmingCharacters(in: .whitespaces)) }
                    }
                    let headers = parsedRows[0]
                    var dataRows: [[String]] = []
                    for r in parsedRows.dropFirst() {
                        let isSeparator = r.allSatisfy { cell in
                            let c = cell.replacingOccurrences(of: "-", with: "").replacingOccurrences(of: ":", with: "").trimmingCharacters(in: .whitespaces)
                            return c.isEmpty
                        }
                        if !isSeparator {
                            dataRows.append(r)
                        }
                    }
                    currentBlocks.append(.table(id: nextID("tbl"), headers: headers, rows: dataRows))
                }
                continue
            }

            // Numbered or bulleted list item
            if let dotIdx = trimmed.firstIndex(of: "."),
               dotIdx > trimmed.startIndex,
               trimmed.distance(from: trimmed.startIndex, to: dotIdx) <= 2,
               Int(trimmed[..<dotIdx]) != nil {
                let marker = String(trimmed[...dotIdx])
                let rest = String(trimmed[trimmed.index(after: dotIdx)...]).trimmingCharacters(in: .whitespaces)
                currentBlocks.append(.listItem(id: nextID("li"), marker: marker, text: prettifyInlineMath(in: rest)))
                idx += 1
                continue
            }
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                let rest = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                currentBlocks.append(.listItem(id: nextID("li"), marker: "•", text: prettifyInlineMath(in: rest)))
                idx += 1
                continue
            }

            // Normal paragraph
            currentBlocks.append(.paragraph(id: nextID("p"), text: prettifyInlineMath(in: trimmed)))
            idx += 1
        }

        flushSection()

        let manifesto = manifestoLines.isEmpty
            ? "我们将 Cadence 的压力评估算法与完整研究过程开源，供专业人士审阅、复现与共同完善。"
            : manifestoLines.joined(separator: "\n")

        return CadenceResearchDocument(
            title: docTitle,
            manifesto: manifesto,
            sections: sections,
            references: references
        )
    }
}

// MARK: - Offline PDF & Markdown Report Exporter

enum CadenceResearchExportFormat: String, Sendable {
    case pdf
    case markdown
}

enum CadenceResearchExporter {
    private static func exportDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("CadenceOpenResearchExport", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func exportMarkdown() throws -> URL {
        let dir = try exportDirectory()
        let url = dir.appendingPathComponent("Cadence-压力算法实现与研究报告-v5.md")
        let md = CadenceResearchRepository.rawMarkdown()
        try md.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func exportPDF() throws -> URL {
        let dir = try exportDirectory()
        let url = dir.appendingPathComponent("Cadence-压力算法实现与研究报告-v5.pdf")
        let doc = CadenceResearchRepository.document()
        let data = renderPDFData(for: doc)
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func stripMarkdownDecorators(_ text: String) -> String {
        text.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
    }

    private static func renderPDFData(for doc: CadenceResearchDocument) -> Data {
        let pageWidth: CGFloat = 595.2
        let pageHeight: CGFloat = 841.8
        let marginX: CGFloat = 44
        let marginTop: CGFloat = 46
        let marginBottom: CGFloat = 50
        let contentW = pageWidth - marginX * 2
        let pageRect = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)

        let ink = UIColor(red: 0.11, green: 0.13, blue: 0.17, alpha: 1.0)
        let secondaryInk = UIColor(red: 0.34, green: 0.38, blue: 0.45, alpha: 1.0)
        let accentMint = UIColor(red: 0.08, green: 0.62, blue: 0.45, alpha: 1.0)
        let cardFill = UIColor(red: 0.95, green: 0.97, blue: 0.96, alpha: 1.0)
        let headerFill = UIColor(red: 0.92, green: 0.95, blue: 0.94, alpha: 1.0)
        let hairline = UIColor(red: 0.84, green: 0.87, blue: 0.90, alpha: 1.0)

        let bodyParagraphStyle = NSMutableParagraphStyle()
        bodyParagraphStyle.lineSpacing = 4.2
        bodyParagraphStyle.lineBreakMode = .byWordWrapping

        let tightParagraphStyle = NSMutableParagraphStyle()
        tightParagraphStyle.lineSpacing = 2.6
        tightParagraphStyle.lineBreakMode = .byWordWrapping

        let titleFont = UIFont.systemFont(ofSize: 20, weight: .bold)
        let h2Font = UIFont.systemFont(ofSize: 14.5, weight: .bold)
        let h3Font = UIFont.systemFont(ofSize: 12, weight: .bold)
        let bodyFont = UIFont.systemFont(ofSize: 10.2, weight: .regular)
        let quoteFont = UIFont.systemFont(ofSize: 9.8, weight: .medium)
        let monoFont = UIFont.monospacedSystemFont(ofSize: 9.6, weight: .semibold)
        let tableHeaderFont = UIFont.systemFont(ofSize: 8.4, weight: .bold)
        let tableCellFont = UIFont.systemFont(ofSize: 8.1, weight: .regular)
        let footerFont = UIFont.systemFont(ofSize: 8.5, weight: .regular)
        let refFont = UIFont.systemFont(ofSize: 8.4, weight: .regular)

        let meta: [String: Any] = [
            kCGPDFContextCreator as String: "Cadence iOS",
            kCGPDFContextTitle as String: doc.title,
            kCGPDFContextAuthor as String: "Cadence"
        ]
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = meta
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect, format: format)

        return renderer.pdfData { ctx in
            var pageNumber = 0
            var cursorY: CGFloat = marginTop

            func drawFooter() {
                let y = pageHeight - 32
                hairline.setStroke()
                let line = UIBezierPath()
                line.move(to: CGPoint(x: marginX, y: y - 6))
                line.addLine(to: CGPoint(x: pageWidth - marginX, y: y - 6))
                line.lineWidth = 0.5
                line.stroke()

                let leftAttrs: [NSAttributedString.Key: Any] = [.font: footerFont, .foregroundColor: secondaryInk]
                ("Cadence 压力算法实现与研究过程（v5）" as NSString)
                    .draw(at: CGPoint(x: marginX, y: y), withAttributes: leftAttrs)

                let rightText = "第 \(pageNumber) 页" as NSString
                let rightSize = rightText.size(withAttributes: leftAttrs)
                rightText.draw(at: CGPoint(x: pageWidth - marginX - rightSize.width, y: y), withAttributes: leftAttrs)
            }

            func beginNewPage() {
                if pageNumber > 0 { drawFooter() }
                ctx.beginPage()
                pageNumber += 1
                cursorY = marginTop
            }

            func ensureSpace(_ height: CGFloat) {
                if cursorY + height > pageHeight - marginBottom {
                    beginNewPage()
                }
            }

            func measure(_ text: String, width: CGFloat, attrs: [NSAttributedString.Key: Any]) -> CGFloat {
                let rect = (text as NSString).boundingRect(
                    with: CGSize(width: width, height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: attrs,
                    context: nil
                )
                return ceil(rect.height)
            }

            func drawWrapped(_ text: String, x: CGFloat, width: CGFloat, attrs: [NSAttributedString.Key: Any], spacingAfter: CGFloat = 7) {
                let h = measure(text, width: width, attrs: attrs)
                ensureSpace(h + 4)
                (text as NSString).draw(
                    with: CGRect(x: x, y: cursorY, width: width, height: h + 2),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: attrs,
                    context: nil
                )
                cursorY += h + spacingAfter
            }

            // Cover Page Header
            beginNewPage()

            let eyebrowAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 9.5, weight: .semibold),
                .foregroundColor: accentMint
            ]
            ("Cadence 开源算法文档 · v5" as NSString)
                .draw(at: CGPoint(x: marginX, y: cursorY), withAttributes: eyebrowAttrs)
            cursorY += 16

            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: titleFont,
                .foregroundColor: ink,
                .paragraphStyle: bodyParagraphStyle
            ]
            drawWrapped(doc.title, x: marginX, width: contentW, attrs: titleAttrs, spacingAfter: 10)

            // Open-source manifesto callout box
            let manifestoClean = stripMarkdownDecorators(doc.manifesto)
            let manifestoAttrs: [NSAttributedString.Key: Any] = [
                .font: quoteFont,
                .foregroundColor: ink,
                .paragraphStyle: bodyParagraphStyle
            ]
            let mH = measure(manifestoClean, width: contentW - 24, attrs: manifestoAttrs)
            let boxRect = CGRect(x: marginX, y: cursorY, width: contentW, height: mH + 20)
            cardFill.setFill()
            UIBezierPath(roundedRect: boxRect, cornerRadius: 8).fill()
            accentMint.setFill()
            UIBezierPath(roundedRect: CGRect(x: marginX, y: cursorY, width: 3.5, height: boxRect.height), cornerRadius: 1.5).fill()
            (manifestoClean as NSString).draw(
                with: CGRect(x: marginX + 14, y: cursorY + 10, width: contentW - 24, height: mH + 2),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: manifestoAttrs,
                context: nil
            )
            cursorY += boxRect.height + 16

            let h2Attrs: [NSAttributedString.Key: Any] = [.font: h2Font, .foregroundColor: ink, .paragraphStyle: tightParagraphStyle]
            let h3Attrs: [NSAttributedString.Key: Any] = [.font: h3Font, .foregroundColor: accentMint, .paragraphStyle: tightParagraphStyle]
            let bodyAttrs: [NSAttributedString.Key: Any] = [.font: bodyFont, .foregroundColor: ink, .paragraphStyle: bodyParagraphStyle]
            let quoteAttrs: [NSAttributedString.Key: Any] = [.font: quoteFont, .foregroundColor: secondaryInk, .paragraphStyle: bodyParagraphStyle]
            let eqAttrs: [NSAttributedString.Key: Any] = [.font: monoFont, .foregroundColor: ink, .paragraphStyle: tightParagraphStyle]

            // Sections
            for section in doc.sections {
                ensureSpace(44)
                cursorY += 6
                drawWrapped(section.title, x: marginX, width: contentW, attrs: h2Attrs, spacingAfter: 4)
                accentMint.withAlphaComponent(0.35).setFill()
                UIBezierPath(rect: CGRect(x: marginX, y: cursorY - 2, width: contentW, height: 0.9)).fill()
                cursorY += 7

                for block in section.blocks {
                    switch block {
                    case let .subheading(_, text):
                        ensureSpace(28)
                        cursorY += 4
                        drawWrapped(stripMarkdownDecorators(text), x: marginX, width: contentW, attrs: h3Attrs, spacingAfter: 5)

                    case let .paragraph(_, text):
                        drawWrapped(stripMarkdownDecorators(text), x: marginX, width: contentW, attrs: bodyAttrs, spacingAfter: 7)

                    case let .blockquote(_, text):
                        let clean = stripMarkdownDecorators(text)
                        let qH = measure(clean, width: contentW - 22, attrs: quoteAttrs)
                        ensureSpace(qH + 18)
                        let rect = CGRect(x: marginX, y: cursorY, width: contentW, height: qH + 14)
                        cardFill.setFill()
                        UIBezierPath(roundedRect: rect, cornerRadius: 6).fill()
                        accentMint.withAlphaComponent(0.65).setFill()
                        UIBezierPath(rect: CGRect(x: marginX, y: cursorY, width: 2.5, height: rect.height)).fill()
                        (clean as NSString).draw(
                            with: CGRect(x: marginX + 12, y: cursorY + 7, width: contentW - 22, height: qH + 2),
                            options: [.usesLineFragmentOrigin, .usesFontLeading],
                            attributes: quoteAttrs,
                            context: nil
                        )
                        cursorY += rect.height + 8

                    case let .formula(_, _, display):
                        let fH = measure(display, width: contentW - 24, attrs: eqAttrs)
                        ensureSpace(fH + 20)
                        let rect = CGRect(x: marginX, y: cursorY, width: contentW, height: fH + 16)
                        cardFill.setFill()
                        UIBezierPath(roundedRect: rect, cornerRadius: 6).fill()
                        hairline.setStroke()
                        let border = UIBezierPath(roundedRect: rect, cornerRadius: 6)
                        border.lineWidth = 0.6
                        border.stroke()
                        (display as NSString).draw(
                            with: CGRect(x: marginX + 12, y: cursorY + 8, width: contentW - 24, height: fH + 2),
                            options: [.usesLineFragmentOrigin, .usesFontLeading],
                            attributes: eqAttrs,
                            context: nil
                        )
                        cursorY += rect.height + 8

                    case let .listItem(_, marker, text):
                        let clean = "\(marker) \(stripMarkdownDecorators(text))"
                        drawWrapped(clean, x: marginX + 10, width: contentW - 10, attrs: bodyAttrs, spacingAfter: 5)

                    case let .table(_, headers, rows):
                        let colCount = max(1, headers.count)
                        let colW = contentW / CGFloat(colCount)
                        let cellPadX: CGFloat = 5
                        let cellPadY: CGFloat = 5
                        let thAttrs: [NSAttributedString.Key: Any] = [.font: tableHeaderFont, .foregroundColor: ink, .paragraphStyle: tightParagraphStyle]
                        let tdAttrs: [NSAttributedString.Key: Any] = [.font: tableCellFont, .foregroundColor: ink, .paragraphStyle: tightParagraphStyle]

                        func drawRow(_ cells: [String], isHeader: Bool) {
                            let rowH: CGFloat = cells.prefix(colCount).reduce(18.0) { acc, cell in
                                let h = measure(stripMarkdownDecorators(cell), width: max(20, colW - cellPadX * 2), attrs: isHeader ? thAttrs : tdAttrs)
                                return max(acc, h + cellPadY * 2)
                            }
                            ensureSpace(rowH + 4)
                            let rowRect = CGRect(x: marginX, y: cursorY, width: contentW, height: rowH)
                            if isHeader {
                                headerFill.setFill()
                                UIBezierPath(rect: rowRect).fill()
                            }
                            hairline.setStroke()
                            let outline = UIBezierPath(rect: rowRect)
                            outline.lineWidth = 0.5
                            outline.stroke()
                            for c in 0..<colCount {
                                let cellX = marginX + CGFloat(c) * colW
                                if c > 0 {
                                    let sep = UIBezierPath()
                                    sep.move(to: CGPoint(x: cellX, y: cursorY))
                                    sep.addLine(to: CGPoint(x: cellX, y: cursorY + rowH))
                                    sep.lineWidth = 0.45
                                    sep.stroke()
                                }
                                let val = c < cells.count ? stripMarkdownDecorators(cells[c]) : ""
                                (val as NSString).draw(
                                    with: CGRect(x: cellX + cellPadX, y: cursorY + cellPadY, width: max(18, colW - cellPadX * 2), height: rowH - cellPadY * 2 + 2),
                                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                                    attributes: isHeader ? thAttrs : tdAttrs,
                                    context: nil
                                )
                            }
                            cursorY += rowH
                        }

                        cursorY += 3
                        drawRow(headers, isHeader: true)
                        for row in rows {
                            drawRow(row, isHeader: false)
                        }
                        cursorY += 10

                    case .figure:
                        break
                    }
                }
            }

            // Full 91-item Bibliography
            if !doc.references.isEmpty {
                ensureSpace(44)
                cursorY += 8
                drawWrapped("七、参考文献（共 \(doc.references.count) 篇）", x: marginX, width: contentW, attrs: h2Attrs, spacingAfter: 4)
                accentMint.withAlphaComponent(0.35).setFill()
                UIBezierPath(rect: CGRect(x: marginX, y: cursorY - 2, width: contentW, height: 0.9)).fill()
                cursorY += 7

                let refAttrs: [NSAttributedString.Key: Any] = [.font: refFont, .foregroundColor: secondaryInk, .paragraphStyle: tightParagraphStyle]
                for ref in doc.references {
                    let line = ref.urlString.isEmpty ? "[\(ref.id)] \(ref.title)" : "[\(ref.id)] \(ref.title) — \(ref.urlString)"
                    drawWrapped(line, x: marginX, width: contentW, attrs: refAttrs, spacingAfter: 3.5)
                }
            }

            drawFooter()
        }
    }
}

// MARK: - Native iOS Share / Save-to-Files Sheet

private struct CadenceShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

private struct CadenceActivityShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - Stress Module Bottom Open-Source Research Entry (Equatable, Zero Scrub Overhead)

struct CadenceStressOpenResearchEntry: View, Equatable {
    @Environment(\.colorScheme) private var colorScheme

    var resetToken: Int = 0
    let onTapHaptic: () -> Void

    @State private var showResearchSheet = false
    @State private var exportItem: CadenceShareItem? = nil
    @State private var isExporting = false

    static func == (lhs: CadenceStressOpenResearchEntry, rhs: CadenceStressOpenResearchEntry) -> Bool {
        lhs.resetToken == rhs.resetToken
    }

    private var dark: Bool { colorScheme == .dark }

    private func triggerExport(_ format: CadenceResearchExportFormat) {
        guard !isExporting else { return }
        onTapHaptic()
        isExporting = true
        Task {
            let url = await Task.detached(priority: .userInitiated) { () -> URL? in
                switch format {
                case .pdf: return try? CadenceResearchExporter.exportPDF()
                case .markdown: return try? CadenceResearchExporter.exportMarkdown()
                }
            }.value
            await MainActor.run {
                isExporting = false
                if let url {
                    exportItem = CadenceShareItem(url: url)
                }
            }
        }
    }

    var body: some View {
        let accent = CadenceStudioPalette.mintCalm

        VStack(alignment: .leading, spacing: 12) {
            Button {
                onTapHaptic()
                showResearchSheet = true
            } label: {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 30, height: 30)
                        .background(accent.opacity(dark ? 0.18 : 0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    Text("压力研究报告")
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
                    onTapHaptic()
                    showResearchSheet = true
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
                    .background(accent.opacity(dark ? 0.14 : 0.10), in: Capsule())
                    .overlay {
                        Capsule()
                            .strokeBorder(accent.opacity(dark ? 0.34 : 0.24), lineWidth: 0.75)
                    }
                }
                .disabled(isExporting)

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
            showResearchSheet = false
        }
        .sheet(isPresented: $showResearchSheet) {
            CadenceAlgorithmResearchSheet(onHaptic: onTapHaptic)
        }
        .sheet(item: $exportItem) { item in
            CadenceActivityShareSheet(url: item.url)
                .ignoresSafeArea()
        }
    }
}

// MARK: - Built-in Professional Technical Report Reader

private struct StressReportSectionOffsetPreferenceKey: PreferenceKey {
    static var defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct CadenceAlgorithmResearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion

    let onHaptic: () -> Void

    @State private var document: CadenceResearchDocument = CadenceResearchRepository.document()
    @State private var activeSectionID: String = "sec-0"
    @State private var expandAllReferences = false
    @State private var showOutlineExpanded = true
    @State private var isProgrammaticScrolling = false
    @State private var exportItem: CadenceShareItem? = nil
    @State private var isExporting = false
    @State private var copiedBanner = false

    private var dark: Bool { colorScheme == .dark }
    private let refsID = "sec-refs"

    private func railAnchorID(_ id: String) -> String { "res.rail.\(id)" }
    private func bodyAnchorID(_ id: String) -> String { "res.body.\(id)" }

    private var orderedSectionIDs: [String] {
        var ids = document.sections.map(\.id)
        if !document.references.isEmpty {
            ids.append(refsID)
        }
        return ids
    }

    private func jumpToSection(_ id: String, bodyProxy: ScrollViewProxy) {
        activeSectionID = id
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

    private func triggerExport(_ format: CadenceResearchExportFormat) {
        guard !isExporting else { return }
        onHaptic()
        isExporting = true
        Task {
            let url = await Task.detached(priority: .userInitiated) { () -> URL? in
                switch format {
                case .pdf: return try? CadenceResearchExporter.exportPDF()
                case .markdown: return try? CadenceResearchExporter.exportMarkdown()
                }
            }.value
            await MainActor.run {
                isExporting = false
                if let url {
                    exportItem = CadenceShareItem(url: url)
                }
            }
        }
    }

    private func copyFullMarkdown() {
        onHaptic()
        UIPasteboard.general.string = CadenceResearchRepository.rawMarkdown()
        withAnimation(.easeOut(duration: 0.2)) { copiedBanner = true }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.2))
            withAnimation(.easeIn(duration: 0.2)) { copiedBanner = false }
        }
    }

    private func inlineMarkdownText(_ text: String) -> Text {
        if let attr = try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return Text(attr)
        }
        return Text(text)
    }

    var body: some View {
        let doc = document

        NavigationStack {
            // Dedicated ScrollViewReader ONLY for the vertical body (eliminates duplicate-ID collision with horizontal rail!)
            ScrollViewReader { bodyProxy in
                ZStack(alignment: .bottomTrailing) {
                    VStack(spacing: 0) {
                        chapterJumpRail(doc: doc, bodyProxy: bodyProxy)

                        ScrollView(showsIndicators: false) {
                            // Eager VStack (8 chapters) guarantees 100% accurate layout frames for instant jump to any section
                            VStack(alignment: .leading, spacing: 22) {
                                Color.clear
                                    .frame(height: 1)
                                    .id("res.body.top")

                                mastheadSection(doc: doc, bodyProxy: bodyProxy)

                                // Rendered Technical Chapters
                                ForEach(doc.sections) { section in
                                    let isFocused = activeSectionID == section.id
                                    VStack(alignment: .leading, spacing: 0) {
                                        Color.clear
                                            .frame(height: 1)
                                            .id(bodyAnchorID(section.id))
                                            .background(
                                                GeometryReader { geo in
                                                    Color.clear.preference(
                                                        key: StressReportSectionOffsetPreferenceKey.self,
                                                        value: [section.id: geo.frame(in: .named("res.report.scroll")).minY]
                                                    )
                                                }
                                            )

                                        VStack(alignment: .leading, spacing: 13) {
                                            Rectangle()
                                                .fill(CadenceStudioPalette.hairline)
                                                .frame(height: 0.75)
                                                .padding(.bottom, 4)

                                            VStack(alignment: .leading, spacing: 6) {
                                                Text(section.shortLabel)
                                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                                    .foregroundStyle(isFocused ? CadenceStudioPalette.ctaInk : CadenceStudioPalette.mintCalm)
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 2.5)
                                                    .background(
                                                        isFocused
                                                            ? CadenceStudioPalette.mintCalm
                                                            : CadenceStudioPalette.mintCalm.opacity(dark ? 0.16 : 0.10),
                                                        in: Capsule()
                                                    )

                                                Text(section.title)
                                                    .font(.system(size: 18.5, weight: .bold))
                                                    .foregroundStyle(CadenceStudioPalette.ink)
                                                    .lineSpacing(3)
                                                    .fixedSize(horizontal: false, vertical: true)
                                            }

                                            ForEach(section.blocks) { block in
                                                renderBlock(block)
                                            }
                                        }
                                    }
                                }

                                // Full 91-Item References Index (Clickable Links!)
                                if !doc.references.isEmpty {
                                    VStack(alignment: .leading, spacing: 0) {
                                        Color.clear
                                            .frame(height: 1)
                                            .id(bodyAnchorID(refsID))
                                            .background(
                                                GeometryReader { geo in
                                                    Color.clear.preference(
                                                        key: StressReportSectionOffsetPreferenceKey.self,
                                                        value: [refsID: geo.frame(in: .named("res.report.scroll")).minY]
                                                    )
                                                }
                                            )

                                        referencesSection(doc: doc)
                                    }
                                }

                                // Bottom breathing room so even Chapter 6 & References scroll cleanly to .top
                                Color.clear
                                    .frame(height: 260)
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, 14)
                        }
                        .coordinateSpace(name: "res.report.scroll")
                        .onPreferenceChange(StressReportSectionOffsetPreferenceKey.self) { offsets in
                            guard !isProgrammaticScrolling, !offsets.isEmpty else { return }
                            let allIDs = orderedSectionIDs
                            let pairs = allIDs.compactMap { id -> (String, CGFloat)? in
                                guard let y = offsets[id] else { return nil }
                                return (id, y)
                            }
                            if let current = pairs.last(where: { $0.1 <= 96 }) ?? pairs.first {
                                if current.0 != activeSectionID {
                                    activeSectionID = current.0
                                }
                            }
                        }
                    }

                    // Floating Scroll-to-Top Button
                    Button {
                        onHaptic()
                        activeSectionID = doc.sections.first?.id ?? "sec-0"
                        isProgrammaticScrolling = true
                        Task { @MainActor in
                            if reduceMotion {
                                bodyProxy.scrollTo("res.body.top", anchor: .top)
                            } else {
                                withAnimation(.easeInOut(duration: 0.28)) {
                                    bodyProxy.scrollTo("res.body.top", anchor: .top)
                                }
                                try? await Task.sleep(for: .milliseconds(340))
                            }
                            isProgrammaticScrolling = false
                        }
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(CadenceStudioPalette.mintCalm)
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

                    if copiedBanner {
                        Text("已复制全文")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(CadenceStudioPalette.ctaInk)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(CadenceStudioPalette.ctaFill, in: Capsule())
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                            .padding(.top, 54)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .background(CadenceStudioPalette.canvas.ignoresSafeArea())
                .navigationTitle("压力研究报告")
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
                            Divider()
                            Button {
                                copyFullMarkdown()
                            } label: {
                                Label("复制全文", systemImage: "doc.on.doc")
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.down.doc")
                                    .font(.system(size: 13, weight: .semibold))
                                Text("导出")
                                    .font(.system(size: 13.5, weight: .semibold))
                            }
                            .foregroundStyle(CadenceStudioPalette.mintCalm)
                        }
                    }

                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { dismiss() }
                            .fontWeight(.semibold)
                    }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(CadenceStudioPalette.canvas)
        .sheet(item: $exportItem) { item in
            CadenceActivityShareSheet(url: item.url)
                .ignoresSafeArea()
        }
    }

    // MARK: - Sticky Horizontal Chapter Rail (Isolated ScrollViewReader)

    private func chapterJumpRail(doc: CadenceResearchDocument, bodyProxy: ScrollViewProxy) -> some View {
        ScrollViewReader { railProxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(doc.sections) { sec in
                        chapterPill(
                            id: sec.id,
                            label: sec.shortLabel,
                            railProxy: railProxy,
                            bodyProxy: bodyProxy
                        )
                    }
                    if !doc.references.isEmpty {
                        chapterPill(
                            id: refsID,
                            label: "文献(\(doc.references.count))",
                            railProxy: railProxy,
                            bodyProxy: bodyProxy
                        )
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
            }
            .onChange(of: activeSectionID) { _, newID in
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

    private func chapterPill(
        id: String,
        label: String,
        railProxy: ScrollViewProxy,
        bodyProxy: ScrollViewProxy
    ) -> some View {
        let selected = activeSectionID == id
        return Button {
            onHaptic()
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                railProxy.scrollTo(railAnchorID(id), anchor: .center)
            }
            jumpToSection(id, bodyProxy: bodyProxy)
        } label: {
            Text(label)
                .font(.system(size: 12, weight: selected ? .bold : .medium))
                .foregroundStyle(selected ? CadenceStudioPalette.ctaInk : CadenceStudioPalette.secondaryInk)
                .padding(.horizontal, 11)
                .frame(height: 28)
                .background(
                    selected ? CadenceStudioPalette.ctaFill : CadenceStudioPalette.stageWell,
                    in: Capsule()
                )
                .overlay {
                    if !selected {
                        Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.6)
                    }
                }
        }
        .buttonStyle(CadencePressStyle(scale: 0.95))
        .id(railAnchorID(id))
    }

    // MARK: - Editorial Masthead + Clickable Chapter Outline

    private func mastheadSection(doc: CadenceResearchDocument, bodyProxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(doc.title)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(CadenceStudioPalette.ink)
                .lineSpacing(3.5)

            HStack(alignment: .top, spacing: 10) {
                Capsule()
                    .fill(CadenceStudioPalette.mintCalm)
                    .frame(width: 3)
                Text(doc.manifesto)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(CadenceStudioPalette.ink.opacity(0.88))
                    .lineSpacing(4.8)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
            }

            HStack(spacing: 10) {
                Button {
                    triggerExport(.pdf)
                } label: {
                    HStack(spacing: 6) {
                        if isExporting {
                            ProgressView().controlSize(.mini).tint(CadenceStudioPalette.ctaInk)
                        } else {
                            Image(systemName: "arrow.down.doc.fill")
                                .font(.system(size: 13, weight: .bold))
                        }
                        Text("导出 PDF")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .foregroundStyle(CadenceStudioPalette.ctaInk)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(CadenceStudioPalette.ctaFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(CadencePressStyle(scale: 0.97))
                .disabled(isExporting)

                Button {
                    triggerExport(.markdown)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "doc.plaintext")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("Markdown")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(CadenceStudioPalette.ink)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 40)
                    .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                    }
                }
                .buttonStyle(CadencePressStyle(scale: 0.97))
                .disabled(isExporting)
            }

            // Clickable Chapter Outline Card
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
                            .foregroundStyle(CadenceStudioPalette.mintCalm)
                        Image(systemName: showOutlineExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(CadenceStudioPalette.mintCalm)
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
                                Text(section.shortLabel)
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundStyle(CadenceStudioPalette.mintCalm)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(
                                        CadenceStudioPalette.mintCalm.opacity(dark ? 0.16 : 0.10),
                                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    )

                                Text(section.title)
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

                        if idx < doc.sections.count - 1 || !doc.references.isEmpty {
                            Divider()
                                .overlay(CadenceStudioPalette.hairline)
                                .padding(.leading, 14)
                        }
                    }

                    if !doc.references.isEmpty {
                        Button {
                            onHaptic()
                            jumpToSection(refsID, bodyProxy: bodyProxy)
                        } label: {
                            HStack(spacing: 10) {
                                Text("文献")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundStyle(CadenceStudioPalette.mintCalm)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(
                                        CadenceStudioPalette.mintCalm.opacity(dark ? 0.16 : 0.10),
                                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    )

                                Text("七、参考文献（\(doc.references.count) 篇）")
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

    // MARK: - Clickable References Section

    private func referencesSection(doc: CadenceResearchDocument) -> some View {
        let isFocused = activeSectionID == refsID
        let visibleRefs = expandAllReferences ? doc.references : Array(doc.references.prefix(12))

        return VStack(alignment: .leading, spacing: 12) {
            Rectangle()
                .fill(CadenceStudioPalette.hairline)
                .frame(height: 0.75)
                .padding(.bottom, 4)

            VStack(alignment: .leading, spacing: 6) {
                Text("文献")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(isFocused ? CadenceStudioPalette.ctaInk : CadenceStudioPalette.mintCalm)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(
                        isFocused
                            ? CadenceStudioPalette.mintCalm
                            : CadenceStudioPalette.mintCalm.opacity(dark ? 0.16 : 0.10),
                        in: Capsule()
                    )

                Text("七、参考文献（\(doc.references.count) 篇）")
                    .font(.system(size: 18.5, weight: .bold))
                    .foregroundStyle(CadenceStudioPalette.ink)
            }

            VStack(spacing: 8) {
                ForEach(visibleRefs) { ref in
                    if !ref.urlString.isEmpty, let url = URL(string: ref.urlString) {
                        Link(destination: url) {
                            HStack(alignment: .top, spacing: 10) {
                                Text(String(format: "%02d", ref.id))
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(CadenceStudioPalette.mintCalm)
                                    .frame(width: 24, alignment: .leading)
                                    .padding(.top, 1)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(ref.title)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(CadenceStudioPalette.ink.opacity(0.92))
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)

                                    HStack(spacing: 4) {
                                        Image(systemName: "arrow.up.right.square")
                                            .font(.system(size: 10, weight: .semibold))
                                        Text(url.host ?? ref.urlString)
                                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(CadenceStudioPalette.mintCalm)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(11)
                            .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.65)
                            }
                        }
                    } else {
                        HStack(alignment: .top, spacing: 10) {
                            Text(String(format: "%02d", ref.id))
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(CadenceStudioPalette.mintCalm)
                                .frame(width: 24, alignment: .leading)
                                .padding(.top, 1)

                            Text(ref.title)
                                .font(.system(size: 12.5, weight: .regular))
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(11)
                        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.65)
                        }
                    }
                }
            }

            if doc.references.count > 12 {
                Button {
                    onHaptic()
                    withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.85)) {
                        expandAllReferences.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(expandAllReferences ? "收起参考文献" : "展开全部 \(doc.references.count) 篇参考文献")
                            .font(.system(size: 13, weight: .semibold))
                        Image(systemName: expandAllReferences ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(CadenceStudioPalette.mintCalm)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(CadenceStudioPalette.mintCalm.opacity(dark ? 0.14 : 0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(CadencePressStyle(scale: 0.98))
                .padding(.top, 2)
            }
        }
    }

    @ViewBuilder
    private func renderBlock(_ block: CadenceResearchBlock) -> some View {
        switch block {
        case let .subheading(_, text):
            Text(text)
                .font(.system(size: 15.5, weight: .bold))
                .foregroundStyle(CadenceStudioPalette.ink.opacity(0.95))
                .padding(.top, 4)

        case let .paragraph(_, text):
            inlineMarkdownText(text)
                .font(.system(size: 14.5, weight: .regular))
                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                .lineSpacing(5.5)
                .fixedSize(horizontal: false, vertical: true)

        case let .blockquote(_, text):
            HStack(alignment: .top, spacing: 10) {
                Capsule()
                    .fill(CadenceStudioPalette.mintCalm.opacity(0.75))
                    .frame(width: 2.5)
                inlineMarkdownText(text)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(CadenceStudioPalette.ink.opacity(0.86))
                    .lineSpacing(4.8)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

        case let .formula(_, _, display):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(display)
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(CadenceStudioPalette.ink)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(CadenceStudioPalette.mintCalm.opacity(dark ? 0.28 : 0.20), lineWidth: 0.75)
            }

        case let .listItem(_, marker, text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(marker)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(CadenceStudioPalette.mintCalm)
                    .frame(minWidth: 16, alignment: .leading)
                inlineMarkdownText(text)
                    .font(.system(size: 14.2, weight: .regular))
                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    .lineSpacing(5.2)
                    .fixedSize(horizontal: false, vertical: true)
            }

        case let .table(_, headers, rows):
            CadenceResearchTableView(headers: headers, rows: rows, dark: dark)

        case let .figure(_, kind):
            CadenceResearchFigureCard(kind: kind, dark: dark)
        }
    }
}

// MARK: - Horizontal-Scrollable Journal Comparison Table

private struct CadenceResearchTableView: View {
    let headers: [String]
    let rows: [[String]]
    let dark: Bool

    private func columnWidth(for colIndex: Int, totalCols: Int) -> CGFloat {
        if totalCols <= 3 {
            return colIndex == 0 ? 112 : (totalCols == 2 ? 210 : 156)
        }
        return colIndex == 0 ? 128 : 168
    }

    private func cleanCell(_ text: String) -> Text {
        if let attr = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return Text(attr)
        }
        return Text(text)
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(headers.enumerated()), id: \.offset) { colIdx, head in
                        cleanCell(head)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(CadenceStudioPalette.ink)
                            .frame(width: columnWidth(for: colIdx, totalCols: headers.count), alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 9)
                    }
                }
                .background(CadenceStudioPalette.mintCalm.opacity(dark ? 0.14 : 0.10))

                ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                    Rectangle()
                        .fill(CadenceStudioPalette.hairline)
                        .frame(height: 0.6)

                    HStack(alignment: .top, spacing: 0) {
                        ForEach(0..<headers.count, id: \.self) { colIdx in
                            let val = colIdx < row.count ? row[colIdx] : ""
                            cleanCell(val)
                                .font(.system(size: 11.5, weight: colIdx == 0 ? .semibold : .regular))
                                .foregroundStyle(colIdx == 0 ? CadenceStudioPalette.ink : CadenceStudioPalette.secondaryInk)
                                .lineSpacing(3)
                                .frame(width: columnWidth(for: colIdx, totalCols: headers.count), alignment: .leading)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                        }
                    }
                    .background(rowIdx.isMultiple(of: 2) ? Color.clear : CadenceStudioPalette.canvas.opacity(dark ? 0.25 : 0.45))
                }
            }
            .background(CadenceStudioPalette.stageWell)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
            }
        }
    }
}

// MARK: - Native Precision-Studio Technical Figures (Replaces Broken Cross-Origin Iframes)

private struct CadenceResearchFigureCard: View {
    let kind: CadenceResearchFigureKind
    let dark: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(CadenceStudioPalette.mintCalm)
                    .frame(width: 5.5, height: 5.5)
                Text(headerTitle)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(CadenceStudioPalette.ink)
                Spacer()
            }

            switch kind {
            case .v5Mapping:
                v5MappingCanvas
                    .frame(height: 158)
            case .ansHpa:
                ansHpaCanvas
                    .frame(height: 146)
            case .ustArtifact:
                ustArtifactCanvas
                    .frame(height: 150)
            case .paradigmMatrix:
                paradigmDiagram
            case .bayesianPpv:
                bayesianPpvCanvas
                    .frame(height: 146)
            case .v5Pipeline:
                pipelineDiagram
            }
        }
        .padding(14)
        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
        }
    }

    private var headerTitle: String {
        switch kind {
        case .v5Mapping: "Cadence v5 综合偏离度 u 与压力分值映射曲线"
        case .ansHpa: "SAM/ANS 快通路与 HPA 轴皮质醇慢通路时间响应"
        case .ustArtifact: "超短时窗口截断偏差与单拍漏检畸变仿真"
        case .paradigmMatrix: "主流实时生理压力评估算法范式"
        case .bayesianPpv: "单窗口触发与双重确认滞后门控的 PPV 对比"
        case .v5Pipeline: "Cadence v5 五层实时生理压力评估架构"
        }
    }

    // Figure 0: Exact Cadence v5 piecewise-linear score curve
    private var v5MappingCanvas: some View {
        let anchors: [(Double, Double)] = [
            (-3.0, 1.0), (-2.0, 6.0), (-1.2, 12.0), (-0.5, 20.0), (0.0, 26.0),
            (0.6, 37.0), (1.15, 50.0), (1.85, 75.0), (2.55, 90.0), (3.0, 100.0)
        ]
        return Canvas { ctx, sz in
            let left: CGFloat = 28, right: CGFloat = 10, top: CGFloat = 10, bot: CGFloat = 20
            let w = max(1, sz.width - left - right)
            let h = max(1, sz.height - top - bot)
            func xPos(_ u: Double) -> CGFloat { left + CGFloat((u + 3.0) / 6.0) * w }
            func yPos(_ s: Double) -> CGFloat { top + (1.0 - CGFloat(s / 100.0)) * h }

            // 4 subtle zone bands
            let bands: [(Double, Double, Color)] = [
                (0, 25, CadenceStudioPalette.mintCalm),
                (25, 50, CadenceStudioPalette.skyBalance),
                (50, 75, CadenceStudioPalette.tangerine),
                (75, 100, CadenceStudioPalette.coralOverload),
            ]
            for (lo, hi, c) in bands {
                let r = CGRect(x: left, y: yPos(hi), width: w, height: yPos(lo) - yPos(hi))
                ctx.fill(Path(r), with: .color(c.opacity(dark ? 0.08 : 0.06)))
            }

            // Threshold lines 25 / 50 / 75
            for t in [25.0, 50.0, 75.0] {
                let y = yPos(t)
                var p = Path()
                p.move(to: CGPoint(x: left, y: y))
                p.addLine(to: CGPoint(x: left + w, y: y))
                ctx.stroke(p, with: .color(CadenceStudioPalette.secondaryInk.opacity(0.24)), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
                ctx.draw(
                    Text("\(Int(t))").font(.system(size: 9, weight: .semibold, design: .rounded)).foregroundStyle(CadenceStudioPalette.secondaryInk),
                    at: CGPoint(x: left - 5, y: y),
                    anchor: .trailing
                )
            }

            // Curve path
            var curve = Path()
            for (idx, pt) in anchors.enumerated() {
                let p = CGPoint(x: xPos(pt.0), y: yPos(pt.1))
                if idx == 0 { curve.move(to: p) } else { curve.addLine(to: p) }
            }
            ctx.stroke(
                curve,
                with: .linearGradient(
                    Gradient(colors: [CadenceStudioPalette.mintCalm, CadenceStudioPalette.skyBalance, CadenceStudioPalette.tangerine, CadenceStudioPalette.coralOverload]),
                    startPoint: CGPoint(x: left, y: yPos(0)),
                    endPoint: CGPoint(x: left + w, y: yPos(100))
                ),
                style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
            )

            // Key physiological anchor callouts
            let highlights: [(Double, Double, String, Color)] = [
                (-2.0, 6.0, "深睡 6%", CadenceStudioPalette.mintCalm),
                (0.0, 26.0, "静息 26%", CadenceStudioPalette.skyBalance),
                (1.15, 50.0, "偏高 50%", CadenceStudioPalette.tangerine),
                (1.85, 75.0, "高压 75%", CadenceStudioPalette.coralOverload),
            ]
            for (u, s, label, c) in highlights {
                let pt = CGPoint(x: xPos(u), y: yPos(s))
                ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 3.5, y: pt.y - 3.5, width: 7, height: 7)), with: .color(c))
                ctx.draw(
                    Text(label).font(.system(size: 8.5, weight: .bold)).foregroundStyle(c),
                    at: CGPoint(x: pt.x, y: pt.y - 10)
                )
            }

            for uTick in [-3.0, -2.0, -1.0, 0.0, 1.0, 2.0, 3.0] {
                ctx.draw(
                    Text(uTick == 0 ? "u=0" : String(format: "%+.0f", uTick))
                        .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(CadenceStudioPalette.secondaryInk.opacity(0.78)),
                    at: CGPoint(x: xPos(uTick), y: top + h + 11)
                )
            }
        }
    }

    // Figure 1: SAM/ANS fast pathway vs HPA cortisol slow pathway
    private var ansHpaCanvas: some View {
        Canvas { ctx, sz in
            let left: CGFloat = 10, right: CGFloat = 10, top: CGFloat = 18, bot: CGFloat = 22
            let w = max(1, sz.width - left - right)
            let h = max(1, sz.height - top - bot)
            let baseY = top + h

            // X-axis 0 to 60 min
            var axis = Path()
            axis.move(to: CGPoint(x: left, y: baseY))
            axis.addLine(to: CGPoint(x: left + w, y: baseY))
            ctx.stroke(axis, with: .color(CadenceStudioPalette.hairline), lineWidth: 1)

            // Fast ANS curve (peaks at ~2 min, decays by ~18 min)
            var ans = Path()
            var hpa = Path()
            let steps = 60
            for i in 0...steps {
                let minVal = Double(i)
                let x = left + CGFloat(minVal / 60.0) * w
                let ansYNorm = minVal < 1.5
                    ? minVal / 1.5
                    : exp(-(minVal - 1.5) / 11.0)
                let hpaYNorm = minVal < 4.0
                    ? 0.02
                    : min(1.0, pow((minVal - 4.0) / 21.0, 1.8) * exp(1.8 * (1.0 - (minVal - 4.0) / 21.0)))
                let p1 = CGPoint(x: x, y: baseY - CGFloat(ansYNorm) * h * 0.88)
                let p2 = CGPoint(x: x, y: baseY - CGFloat(hpaYNorm) * h * 0.76)
                if i == 0 { ans.move(to: p1); hpa.move(to: p2) }
                else { ans.addLine(to: p1); hpa.addLine(to: p2) }
            }
            ctx.stroke(ans, with: .color(CadenceStudioPalette.mintCalm), style: StrokeStyle(lineWidth: 2.3, lineCap: .round))
            ctx.stroke(hpa, with: .color(CadenceStudioPalette.violetAdaptive), style: StrokeStyle(lineWidth: 2.3, lineCap: .round, dash: [5, 3]))

            ctx.draw(
                Text("SAM/ANS 迷走撤退 (秒级)").font(.system(size: 9.5, weight: .bold)).foregroundStyle(CadenceStudioPalette.mintCalm),
                at: CGPoint(x: left + w * 0.24, y: top + 2)
            )
            ctx.draw(
                Text("HPA 唾液皮质醇 (20–30m 达峰)").font(.system(size: 9.5, weight: .bold)).foregroundStyle(CadenceStudioPalette.violetAdaptive),
                at: CGPoint(x: left + w * 0.68, y: top + 14)
            )

            for (m, txt) in [(0.0, "0m 应激"), (15.0, "15m"), (30.0, "30m"), (45.0, "45m"), (60.0, "60m")] {
                ctx.draw(
                    Text(txt).font(.system(size: 8.5, weight: .medium, design: .rounded)).foregroundStyle(CadenceStudioPalette.secondaryInk),
                    at: CGPoint(x: left + CGFloat(m / 60.0) * w, y: baseY + 11)
                )
            }
        }
    }

    // Figure 2: Ultra-short window truncation bias & single missed beat distortion
    private var ustArtifactCanvas: some View {
        Canvas { ctx, sz in
            let midX = sz.width * 0.52
            let top: CGFloat = 20, bot: CGFloat = 20
            let h = max(1, sz.height - top - bot)
            let baseY = top + h

            // Left panel: Window truncation bias (RMSSD vs SDNN)
            let lLeft: CGFloat = 8, lW = max(1, midX - 20)
            let zeroY = top + h * 0.26
            var zLine = Path()
            zLine.move(to: CGPoint(x: lLeft, y: zeroY))
            zLine.addLine(to: CGPoint(x: lLeft + lW, y: zeroY))
            ctx.stroke(zLine, with: .color(CadenceStudioPalette.secondaryInk.opacity(0.28)), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))

            let rmssdBias: [Double] = [-2.0, -0.9, -0.4, -0.1, 0.0]
            let sdnnBias: [Double] = [-16.02, -9.45, -5.2, -1.8, 0.0]
            let labels = ["10s", "30s", "60s", "120s", "300s"]

            var pR = Path(), pS = Path()
            for i in 0..<5 {
                let x = lLeft + CGFloat(i) / 4.0 * lW
                let yr = zeroY - CGFloat(rmssdBias[i] / 20.0) * (h * 0.68)
                let ys = zeroY - CGFloat(sdnnBias[i] / 20.0) * (h * 0.68)
                if i == 0 { pR.move(to: CGPoint(x: x, y: yr)); pS.move(to: CGPoint(x: x, y: ys)) }
                else { pR.addLine(to: CGPoint(x: x, y: yr)); pS.addLine(to: CGPoint(x: x, y: ys)) }
                ctx.draw(Text(labels[i]).font(.system(size: 8, design: .monospaced)).foregroundStyle(CadenceStudioPalette.secondaryInk), at: CGPoint(x: x, y: baseY + 10))
            }
            ctx.stroke(pR, with: .color(CadenceStudioPalette.mintCalm), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            ctx.stroke(pS, with: .color(CadenceStudioPalette.tangerine), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            ctx.draw(Text("RMSSD 稳态").font(.system(size: 8.5, weight: .bold)).foregroundStyle(CadenceStudioPalette.mintCalm), at: CGPoint(x: lLeft + lW * 0.35, y: top + 2))
            ctx.draw(Text("SDNN -16%").font(.system(size: 8.5, weight: .bold)).foregroundStyle(CadenceStudioPalette.tangerine), at: CGPoint(x: lLeft + lW * 0.35, y: baseY - 12))

            // Divider
            var div = Path()
            div.move(to: CGPoint(x: midX, y: top))
            div.addLine(to: CGPoint(x: midX, y: baseY))
            ctx.stroke(div, with: .color(CadenceStudioPalette.hairline), lineWidth: 0.75)

            // Right panel: Single missed beat distortion
            let rLeft = midX + 12, rW = max(1, sz.width - rLeft - 6)
            ctx.draw(Text("漏检 1 拍畸变").font(.system(size: 9, weight: .bold)).foregroundStyle(CadenceStudioPalette.ink), at: CGPoint(x: rLeft + rW * 0.5, y: top + 2))
            let bars: [(String, Double, String, Color)] = [
                ("RMSSD", 0.92, "+280%", CadenceStudioPalette.coralOverload),
                ("SDNN", 0.85, "+280%", CadenceStudioPalette.tangerine),
                ("BSI", 0.16, "-88%", CadenceStudioPalette.violetAdaptive),
            ]
            let slot = rW / 3.0
            for (idx, b) in bars.enumerated() {
                let cx = rLeft + (CGFloat(idx) + 0.5) * slot
                let bh = CGFloat(b.1) * (h * 0.64)
                let rect = CGRect(x: cx - 10, y: baseY - bh, width: 20, height: bh)
                ctx.fill(Path(roundedRect: rect, cornerRadius: 5), with: .color(b.3.opacity(0.82)))
                ctx.draw(Text(b.2).font(.system(size: 8, weight: .bold, design: .rounded)).foregroundStyle(b.3), at: CGPoint(x: cx, y: baseY - bh - 7))
                ctx.draw(Text(b.0).font(.system(size: 8, weight: .semibold)).foregroundStyle(CadenceStudioPalette.secondaryInk), at: CGPoint(x: cx, y: baseY + 10))
            }
        }
    }

    // Figure 3: 4 algorithmic paradigms compact matrix
    private var paradigmDiagram: some View {
        let items: [(String, String, Color)] = [
            ("1. 昼夜分桶对数鲁棒标准化", "对数变换 + 28 日分时段中位数基线 + 离散度下限", CadenceStudioPalette.mintCalm),
            ("2. 非代谢性附加 HRV 下降（AddHRVr）", "加速度逆回归剥离代谢影响，持续 ≥7.5 min 判定", CadenceStudioPalette.skyBalance),
            ("3. 多模态生理传感融合", "联合呼吸/VO₂ 反演、外周皮温或连续皮肤电（cEDA）", CadenceStudioPalette.violetAdaptive),
            ("4. 连续时间点过程状态空间滤波", "HDIG 连续贝叶斯状态更新并输出后验不确定度", CadenceStudioPalette.tangerine),
        ]
        return VStack(spacing: 7) {
            ForEach(items, id: \.0) { item in
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(item.2)
                        .frame(width: 4, height: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.0)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(CadenceStudioPalette.ink)
                        Text(item.1)
                            .font(.system(size: 11))
                            .foregroundStyle(CadenceStudioPalette.secondaryInk)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(CadenceStudioPalette.canvas.opacity(dark ? 0.45 : 0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    // Figure 4: Bayesian PPV single-window vs dual-confirmation hysteresis
    private var bayesianPpvCanvas: some View {
        let bars: [(String, Double, String, Color)] = [
            ("单窗触发\n(14.4误报/天)", 48.6, "48.6%", CadenceStudioPalette.coralOverload),
            ("双重确认\n(1.44误报/天)", 88.9, "88.9%", CadenceStudioPalette.skyBalance),
            ("校准双确认\n(0.36误报/天)", 97.3, "97.3%", CadenceStudioPalette.mintCalm),
        ]
        return Canvas { ctx, sz in
            let left: CGFloat = 14, right: CGFloat = 14, top: CGFloat = 18, bot: CGFloat = 32
            let w = max(1, sz.width - left - right)
            let h = max(1, sz.height - top - bot)
            let baseY = top + h
            let slot = w / CGFloat(bars.count)
            let barW = min(44, slot * 0.46)

            for (i, b) in bars.enumerated() {
                let cx = left + (CGFloat(i) + 0.5) * slot
                let bh = CGFloat(b.1 / 100.0) * h
                let rect = CGRect(x: cx - barW * 0.5, y: baseY - bh, width: barW, height: bh)
                ctx.fill(
                    Path(roundedRect: rect, cornerRadius: 7),
                    with: .linearGradient(
                        Gradient(colors: [b.3.opacity(0.95), b.3.opacity(0.35)]),
                        startPoint: CGPoint(x: cx, y: baseY - bh),
                        endPoint: CGPoint(x: cx, y: baseY)
                    )
                )
                ctx.draw(
                    Text(b.2).font(.system(size: 10.5, weight: .bold, design: .rounded)).foregroundStyle(b.3),
                    at: CGPoint(x: cx, y: baseY - bh - 9)
                )
                ctx.draw(
                    Text(b.0).font(.system(size: 8.5, weight: .medium)).foregroundStyle(CadenceStudioPalette.secondaryInk),
                    at: CGPoint(x: cx, y: baseY + 15)
                )
            }
        }
    }

    // Figure 5: Cadence v5 5-layer production architecture
    private var pipelineDiagram: some View {
        let layers: [(String, String, Color)] = [
            ("L5 交互与反馈", "25/50/75 四档标尺、活动时段标识与 0.1 Hz 慢呼吸引导", CadenceStudioPalette.mintCalm),
            ("L4 融合与预警", "75 min 实测锚定、三槽保峰滤波与双重确认滞后预警", CadenceStudioPalette.skyBalance),
            ("L3 个人基线", "28 日清醒静息中位数、1.4826·MAD 与多源指标隔离", CadenceStudioPalette.violetAdaptive),
            ("L2 活动门控", "5 min <15 步、3 min 冷却窗及 60 s 睡眠边界校验", CadenceStudioPalette.tangerine),
            ("L1 信号质控", "HKHeartbeatSeries 逐拍筛查与 6 min 40% 分位聚合", CadenceStudioPalette.coralOverload),
        ]
        return VStack(spacing: 6) {
            ForEach(layers, id: \.0) { layer in
                HStack(spacing: 9) {
                    Text(layer.0)
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(layer.2)
                        .frame(width: 78, alignment: .leading)
                    Text(layer.1)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(CadenceStudioPalette.ink.opacity(0.88))
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6.5)
                .background(CadenceStudioPalette.canvas.opacity(dark ? 0.45 : 0.65), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
        }
    }
}
