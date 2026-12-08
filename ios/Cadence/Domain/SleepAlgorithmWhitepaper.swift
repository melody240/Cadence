import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Cadence Sleep Algorithm Open-Source Whitepaper Domain Models

enum SleepWhitepaperFigureID: String, Equatable, Sendable, CaseIterable {
    case cadenceArchitecture = "cadence_architecture"
    case sleepDurationGate = "sleep_duration_gate"
    case sleepBank14d = "sleep_bank_14d"
    case readinessAttribution = "readiness_attribution"
    case snoreDistanceAnchor = "snore_distance_anchor"
    case bayesColdStart = "bayes_cold_start"
}

struct SleepWhitepaperListItem: Identifiable, Equatable, Sendable {
    let id: String
    let marker: String?
    let text: String
}

enum SleepWhitepaperBlockKind: Equatable, Sendable {
    case subheading(String)
    case paragraph(String)
    case callout(title: String?, body: String)
    case list(ordered: Bool, items: [SleepWhitepaperListItem])
    case formula(label: String?, lines: [String], rawLatex: String)
    case table(headers: [String], rows: [[String]])
    case code(language: String, title: String, source: String)
    case figure(SleepWhitepaperFigureID)
}

struct SleepWhitepaperBlock: Identifiable, Equatable, Sendable {
    let id: String
    let kind: SleepWhitepaperBlockKind
}

struct SleepWhitepaperSection: Identifiable, Equatable, Sendable {
    let id: String
    let shortTitle: String
    let fullTitle: String
    let badge: String?
    let blocks: [SleepWhitepaperBlock]
}

struct SleepWhitepaperCitationEntry: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let urlString: String?
}

struct SleepWhitepaperCitationGroup: Identifiable, Equatable, Sendable {
    let id: String
    let index: Int
    let topic: String
    let entries: [SleepWhitepaperCitationEntry]
}

struct SleepWhitepaperDocument: Equatable, Sendable {
    let title: String
    let manifestoTitle: String
    let manifestoBody: String
    let sections: [SleepWhitepaperSection]
    let citations: [SleepWhitepaperCitationGroup]
    let cleanExportMarkdown: String

    var totalCitationLinks: Int {
        citations.reduce(0) { $0 + $1.entries.count }
    }

    static let shared: SleepWhitepaperDocument = SleepWhitepaperParser.loadBundled()
}

// MARK: - Transferable One-Tap Markdown Whitepaper Exporter

struct SleepWhitepaperExportFile: Transferable, Sendable {
    static let exportFileName = "Cadence-睡眠与恢复算法开源白皮书.md"

    let markdown: String

    static var shared: SleepWhitepaperExportFile {
        SleepWhitepaperExportFile(markdown: SleepWhitepaperDocument.shared.cleanExportMarkdown)
    }

    static var transferRepresentation: some TransferRepresentation {
        let mdType = UTType(filenameExtension: "md") ?? .plainText
        FileRepresentation(exportedContentType: mdType) { file in
            let url = try file.materializeURL()
            return SentTransferredFile(url)
        }
    }

    func materializeURL() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CadenceWhitepaperExport", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fileURL = dir.appendingPathComponent(Self.exportFileName)
        let data = Data(markdown.utf8)
        try data.write(to: fileURL, options: .atomic)
        return fileURL
    }
}

// MARK: - Dual-Format Whitepaper Exporter (A4 PDF + Full LaTeX Markdown)

enum SleepWhitepaperExportFormat: Sendable {
    case pdf
    case markdown
}

enum SleepWhitepaperExporter {
    static let pdfFileName = "Cadence-睡眠与恢复算法开源白皮书.pdf"
    static let mdFileName = SleepWhitepaperExportFile.exportFileName

    private static func exportDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CadenceWhitepaperExport", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func exportMarkdown() throws -> URL {
        let url = try exportDirectory().appendingPathComponent(mdFileName)
        let md = SleepWhitepaperDocument.shared.cleanExportMarkdown
        try Data(md.utf8).write(to: url, options: .atomic)
        return url
    }

    static func exportPDF() throws -> URL {
        let url = try exportDirectory().appendingPathComponent(pdfFileName)
        let data = renderPDFData(for: SleepWhitepaperDocument.shared)
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func stripInlineMarkdown(_ text: String) -> String {
        text
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
    }

    private static func renderPDFData(for doc: SleepWhitepaperDocument) -> Data {
        let pageW: CGFloat = 595.2
        let pageH: CGFloat = 841.8
        let marginX: CGFloat = 44
        let marginTop: CGFloat = 46
        let marginBottom: CGFloat = 50
        let contentW = pageW - marginX * 2
        let pageRect = CGRect(x: 0, y: 0, width: pageW, height: pageH)

        let ink = UIColor(red: 0.11, green: 0.13, blue: 0.17, alpha: 1.0)
        let secondaryInk = UIColor(red: 0.36, green: 0.40, blue: 0.47, alpha: 1.0)
        let accentIndigo = UIColor(red: 0.31, green: 0.27, blue: 0.90, alpha: 1.0)
        let cardFill = UIColor(red: 0.95, green: 0.96, blue: 0.99, alpha: 1.0)
        let headerFill = UIColor(red: 0.92, green: 0.94, blue: 0.98, alpha: 1.0)
        let hairline = UIColor(red: 0.84, green: 0.86, blue: 0.91, alpha: 1.0)

        let bodyPara = NSMutableParagraphStyle()
        bodyPara.lineSpacing = 4.0
        bodyPara.lineBreakMode = .byWordWrapping

        let tightPara = NSMutableParagraphStyle()
        tightPara.lineSpacing = 2.6
        tightPara.lineBreakMode = .byWordWrapping

        let titleFont = UIFont.systemFont(ofSize: 19.5, weight: .bold)
        let h2Font = UIFont.systemFont(ofSize: 14, weight: .bold)
        let h3Font = UIFont.systemFont(ofSize: 11.8, weight: .bold)
        let bodyFont = UIFont.systemFont(ofSize: 10, weight: .regular)
        let quoteFont = UIFont.systemFont(ofSize: 9.6, weight: .medium)
        let monoFont = UIFont.monospacedSystemFont(ofSize: 9.2, weight: .medium)
        let codeFont = UIFont.monospacedSystemFont(ofSize: 7.8, weight: .regular)
        let tableHeaderFont = UIFont.systemFont(ofSize: 8.2, weight: .bold)
        let tableCellFont = UIFont.systemFont(ofSize: 7.9, weight: .regular)
        let footerFont = UIFont.systemFont(ofSize: 8.2, weight: .regular)
        let refFont = UIFont.systemFont(ofSize: 8.1, weight: .regular)

        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextCreator as String: "Cadence",
            kCGPDFContextTitle as String: doc.title,
            kCGPDFContextAuthor as String: "Cadence"
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect, format: format)

        return renderer.pdfData { ctx in
            var pageNumber = 0
            var cursorY: CGFloat = marginTop

            func drawFooter() {
                let leftAttr: [NSAttributedString.Key: Any] = [.font: footerFont, .foregroundColor: secondaryInk]
                ("Cadence 睡眠与恢复算法 · 实现规范与研究报告" as NSString).draw(
                    at: CGPoint(x: marginX, y: pageH - 30),
                    withAttributes: leftAttr
                )
                let pageStr = "第 \(pageNumber) 页" as NSString
                let size = pageStr.size(withAttributes: leftAttr)
                pageStr.draw(at: CGPoint(x: pageW - marginX - size.width, y: pageH - 30), withAttributes: leftAttr)
            }

            func beginPage() {
                if pageNumber > 0 { drawFooter() }
                ctx.beginPage()
                pageNumber += 1
                cursorY = marginTop
            }

            func ensureSpace(_ needed: CGFloat) {
                if cursorY + needed > pageH - marginBottom {
                    beginPage()
                }
            }

            func drawWrapped(
                _ text: String,
                font: UIFont,
                color: UIColor,
                x: CGFloat? = nil,
                width: CGFloat? = nil,
                paragraphStyle: NSParagraphStyle? = nil,
                afterSpacing: CGFloat = 8
            ) {
                let drawX = x ?? marginX
                let drawW = width ?? contentW
                let style = paragraphStyle ?? bodyPara
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: color,
                    .paragraphStyle: style
                ]
                let ns = text as NSString
                let bounds = ns.boundingRect(
                    with: CGSize(width: drawW, height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: attrs,
                    context: nil
                )
                let h = ceil(bounds.height)
                if h < pageH - marginTop - marginBottom {
                    ensureSpace(h + afterSpacing)
                    ns.draw(in: CGRect(x: drawX, y: cursorY, width: drawW, height: h + 2), withAttributes: attrs)
                    cursorY += h + afterSpacing
                } else {
                    for line in text.components(separatedBy: .newlines) {
                        let lineNS = line as NSString
                        let lb = lineNS.boundingRect(
                            with: CGSize(width: drawW, height: .greatestFiniteMagnitude),
                            options: [.usesLineFragmentOrigin, .usesFontLeading],
                            attributes: attrs,
                            context: nil
                        )
                        let lh = max(11, ceil(lb.height))
                        ensureSpace(lh + 2)
                        lineNS.draw(in: CGRect(x: drawX, y: cursorY, width: drawW, height: lh + 2), withAttributes: attrs)
                        cursorY += lh + 2
                    }
                    cursorY += afterSpacing
                }
            }

            func drawBox(
                _ text: String,
                title: String? = nil,
                font: UIFont,
                fill: UIColor,
                accent: UIColor?
            ) {
                let innerW = contentW - 22
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: ink,
                    .paragraphStyle: tightPara
                ]
                let titleH: CGFloat = title == nil ? 0 : 16
                let bodyBounds = (text as NSString).boundingRect(
                    with: CGSize(width: innerW, height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: attrs,
                    context: nil
                )
                let boxH = ceil(bodyBounds.height) + titleH + 18
                if boxH > pageH - marginTop - marginBottom {
                    if let title {
                        drawWrapped(title, font: h3Font, color: accent ?? accentIndigo, afterSpacing: 4)
                    }
                    drawWrapped(text, font: font, color: ink, x: marginX + 10, width: contentW - 10, paragraphStyle: tightPara, afterSpacing: 8)
                    return
                }
                ensureSpace(boxH + 10)
                let rect = CGRect(x: marginX, y: cursorY, width: contentW, height: boxH)
                let path = UIBezierPath(roundedRect: rect, cornerRadius: 7)
                fill.setFill()
                path.fill()
                hairline.setStroke()
                path.lineWidth = 0.6
                path.stroke()

                if let accent {
                    let bar = UIBezierPath(roundedRect: CGRect(x: rect.minX + 3, y: rect.minY + 6, width: 2.5, height: rect.height - 12), cornerRadius: 1.2)
                    accent.setFill()
                    bar.fill()
                }

                var ty = rect.minY + 9
                if let title {
                    (title as NSString).draw(
                        at: CGPoint(x: rect.minX + 12, y: ty),
                        withAttributes: [.font: UIFont.systemFont(ofSize: 9.2, weight: .bold), .foregroundColor: accent ?? accentIndigo]
                    )
                    ty += titleH
                }
                (text as NSString).draw(
                    in: CGRect(x: rect.minX + 12, y: ty, width: innerW, height: ceil(bodyBounds.height) + 4),
                    withAttributes: attrs
                )
                cursorY += boxH + 10
            }

            func drawTable(headers: [String], rows: [[String]]) {
                let cols = max(1, headers.count)
                let colW = contentW / CGFloat(cols)

                func rowHeight(_ cells: [String], font: UIFont) -> CGFloat {
                    var maxH: CGFloat = 16
                    let attrs: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: tightPara]
                    for c in 0..<cols {
                        let txt = stripInlineMarkdown(c < cells.count ? cells[c] : "")
                        let b = (txt as NSString).boundingRect(
                            with: CGSize(width: colW - 8, height: .greatestFiniteMagnitude),
                            options: [.usesLineFragmentOrigin, .usesFontLeading],
                            attributes: attrs,
                            context: nil
                        )
                        maxH = max(maxH, ceil(b.height) + 10)
                    }
                    return maxH
                }

                func renderRow(_ cells: [String], font: UIFont, fill: UIColor) {
                    let h = rowHeight(cells, font: font)
                    ensureSpace(h + 2)
                    let rect = CGRect(x: marginX, y: cursorY, width: contentW, height: h)
                    fill.setFill()
                    UIRectFill(rect)
                    hairline.setStroke()
                    let border = UIBezierPath(rect: rect)
                    border.lineWidth = 0.5
                    border.stroke()

                    let attrs: [NSAttributedString.Key: Any] = [
                        .font: font,
                        .foregroundColor: ink,
                        .paragraphStyle: tightPara
                    ]
                    for c in 0..<cols {
                        let txt = stripInlineMarkdown(c < cells.count ? cells[c] : "")
                        let cellRect = CGRect(x: marginX + CGFloat(c) * colW + 4, y: cursorY + 5, width: colW - 8, height: h - 8)
                        (txt as NSString).draw(in: cellRect, withAttributes: attrs)
                    }
                    cursorY += h
                }

                ensureSpace(44)
                renderRow(headers, font: tableHeaderFont, fill: headerFill)
                for (rIdx, row) in rows.enumerated() {
                    renderRow(row, font: tableCellFont, fill: rIdx.isMultiple(of: 2) ? .white : cardFill)
                }
                cursorY += 10
            }

            beginPage()

            // Masthead
            drawWrapped(doc.title, font: titleFont, color: ink, afterSpacing: 10)
            drawBox(doc.manifestoBody, title: nil, font: quoteFont, fill: cardFill, accent: accentIndigo)

            // Sections
            for section in doc.sections {
                ensureSpace(32)
                cursorY += 6
                drawWrapped(section.fullTitle, font: h2Font, color: accentIndigo, afterSpacing: 8)

                for block in section.blocks {
                    switch block.kind {
                    case .subheading(let sub):
                        ensureSpace(24)
                        drawWrapped(sub, font: h3Font, color: ink, afterSpacing: 5)
                    case .paragraph(let text):
                        drawWrapped(stripInlineMarkdown(text), font: bodyFont, color: ink, afterSpacing: 7)
                    case .callout(_, let body):
                        drawBox(stripInlineMarkdown(body), font: quoteFont, fill: cardFill, accent: secondaryInk)
                    case .list(let ordered, let items):
                        for item in items {
                            let prefix = ordered ? "\(item.marker ?? "•"). " : "• "
                            drawWrapped(prefix + stripInlineMarkdown(item.text), font: bodyFont, color: ink, x: marginX + 8, width: contentW - 8, afterSpacing: 4)
                        }
                        cursorY += 4
                    case .formula(let label, let lines, _):
                        drawBox(lines.joined(separator: "\n"), title: label ?? "数学模型", font: monoFont, fill: cardFill, accent: accentIndigo)
                    case .table(let headers, let rows):
                        drawTable(headers: headers, rows: rows)
                    case .code(_, let title, let source):
                        drawBox(source, title: title, font: codeFont, fill: cardFill, accent: secondaryInk)
                    case .figure:
                        break
                    }
                }
            }

            // References
            if !doc.citations.isEmpty {
                ensureSpace(34)
                cursorY += 6
                drawWrapped("七、参考来源（\(doc.citations.count) 组）", font: h2Font, color: accentIndigo, afterSpacing: 8)
                for group in doc.citations {
                    let head = "\(group.index). \(group.topic)"
                    drawWrapped(head, font: UIFont.systemFont(ofSize: 9.2, weight: .bold), color: ink, afterSpacing: 2)
                    for entry in group.entries {
                        let line = entry.urlString.map { "  - \(entry.title)  [\($0)]" } ?? "  - \(entry.title)"
                        drawWrapped(line, font: refFont, color: secondaryInk, x: marginX + 6, width: contentW - 6, paragraphStyle: tightPara, afterSpacing: 2)
                    }
                    cursorY += 3
                }
            }

            drawFooter()
        }
    }
}

// MARK: - Mathematical Notation Formatter (LaTeX -> Clean Native Unicode Math)

enum SleepWhitepaperMathFormatter {
    /// Formats a display math (`$$...$$`) block into clean, aligned readable lines for native iOS display.
    static func formatDisplayBlock(_ latex: String) -> (label: String?, lines: [String]) {
        let trimmed = latex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (nil, []) }

        // Split multi-equation lines joined by ", \quad " or ", \qquad " at top level
        if trimmed.contains("\\begin{cases}") {
            return formatCasesExpression(trimmed)
        }

        let topSplit = trimmed
            .replacingOccurrences(of: ", \\qquad ", with: "\n")
            .replacingOccurrences(of: ",\\qquad ", with: "\n")
            .replacingOccurrences(of: ", \\quad ", with: "\n")
            .replacingOccurrences(of: ",\\quad ", with: "\n")

        let lines = topSplit
            .components(separatedBy: "\n")
            .map { formatInlineMath($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let label = inferLabel(from: trimmed)
        return (label, lines)
    }

    /// Replaces inline `$...$` spans within prose with clean Unicode mathematical notation.
    static func cleanProseMath(_ text: String) -> String {
        guard text.contains("$") else { return text }
        var output = ""
        var idx = text.startIndex
        while idx < text.endIndex {
            if text[idx] == "$" {
                let next = text.index(after: idx)
                if next < text.endIndex, text[next] == "$" {
                    output.append("$")
                    idx = next
                    continue
                }
                if let end = text[next...].firstIndex(of: "$") {
                    let inner = String(text[next..<end])
                    output.append(formatInlineMath(inner))
                    idx = text.index(after: end)
                    continue
                }
            }
            output.append(text[idx])
            idx = text.index(after: idx)
        }
        return output
    }

    static func formatInlineMath(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return "" }

        // Strip sizing and spacing macros
        let stripTokens = [
            "\\left", "\\right", "\\Big", "\\big", "\\bigl", "\\bigr",
            "\\Bigl", "\\Bigr", "\\!", "\\,", "\\;", "\\:"
        ]
        for token in stripTokens {
            s = s.replacingOccurrences(of: token, with: token == "\\," || token == "\\;" || token == "\\:" ? " " : "")
        }
        s = s.replacingOccurrences(of: "\\qquad", with: "   ")
        s = s.replacingOccurrences(of: "\\quad", with: "  ")
        s = s.replacingOccurrences(of: "\\ ", with: " ")

        // Resolve nested \text{...}, \hat{...}, \bar{...}, \frac{a}{b}, \sqrt{a}
        for _ in 0..<6 {
            let before = s
            s = replaceCommandWithOneArg(in: s, command: "\\text") { $0 }
            s = replaceCommandWithOneArg(in: s, command: "\\mathrm") { $0 }
            s = replaceCommandWithOneArg(in: s, command: "\\hat") { "\($0)\u{0302}" }
            s = replaceCommandWithOneArg(in: s, command: "\\bar") { "\($0)\u{0304}" }
            s = replaceCommandWithOneArg(in: s, command: "\\sqrt") { "√(\($0))" }
            s = replaceFrac(in: s)
            if s == before { break }
        }

        // Standard mathematical operators and Greek symbols
        let symbolMap: [(String, String)] = [
            ("\\sum_{k}", "∑ₖ"),
            ("\\sum_{i=1}^{K}", "∑ᵢ₌₁ᴷ"),
            ("\\sum_{i=1}^{M}", "∑ᵢ₌₁ᴹ"),
            ("\\sum", "∑"),
            ("\\times", "×"),
            ("\\cdot", "·"),
            ("\\le", "≤"),
            ("\\ge", "≥"),
            ("\\pm", "±"),
            ("\\approx", "≈"),
            ("\\neq", "≠"),
            ("\\in", "∈"),
            ("\\rightarrow", "→"),
            ("\\to", "→"),
            ("\\Delta", "Δ"),
            ("\\gamma", "γ"),
            ("\\tau", "τ"),
            ("\\mu", "μ"),
            ("\\sigma", "σ"),
            ("\\theta", "θ"),
            ("\\beta", "β"),
            ("\\lambda", "λ"),
            ("\\kappa", "κ"),
            ("\\rho", "ρ"),
            ("\\exp", "exp"),
            ("\\ln", "ln"),
            ("\\max", "max"),
            ("\\min", "min"),
            ("\\_", "_"),
            ("\\%", "%"),
        ]
        for (k, v) in symbolMap {
            s = s.replacingOccurrences(of: k, with: v)
        }

        // Clean simple braced subscripts/superscripts: x_{abc} -> x_abc, ^{2} -> ²
        s = replaceSimpleSuperscripts(in: s)
        s = replaceBracedSubscripts(in: s)

        // Collapse duplicate spaces
        while s.contains("  ") {
            s = s.replacingOccurrences(of: "  ", with: " ")
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    private static func formatCasesExpression(_ raw: String) -> (label: String?, lines: [String]) {
        // Handle expressions that contain one or two \begin{cases}...\end{cases}
        var lines: [String] = []
        let label = inferLabel(from: raw)

        // Check for comma-separated second equation before/after cases (e.g. S_arch = ..., S_deep = cases OR SleepScore = ..., G(r) = cases)
        var working = raw
        if let splitRange = working.range(of: ", \\quad "),
           let casesStart = working.range(of: "\\begin{cases}"),
           splitRange.lowerBound < casesStart.lowerBound {
            let lead = String(working[..<splitRange.lowerBound])
            lines.append(formatInlineMath(lead))
            working = String(working[splitRange.upperBound...])
        }

        // Check if there are TWO cases blocks in one equation (e.g., S_cv = 0.60 * cases + 0.40 * cases)
        let casesParts = working.components(separatedBy: "\\begin{cases}")
        if casesParts.count == 3 {
            let head = formatInlineMath(casesParts[0]).trimmingCharacters(in: .whitespaces)
            if !head.isEmpty {
                lines.append(head)
            }
            for idx in 1..<casesParts.count {
                let part = casesParts[idx]
                let sub = part.components(separatedBy: "\\end{cases}")
                let caseBody = sub.first ?? ""
                let trailing = sub.count > 1 ? formatInlineMath(sub[1]).trimmingCharacters(in: .whitespaces) : ""
                for branch in parseCaseBranches(caseBody) {
                    lines.append("  • \(branch)")
                }
                if !trailing.isEmpty {
                    lines.append(trailing)
                }
            }
            return (label, lines)
        }

        if let start = working.range(of: "\\begin{cases}"),
           let end = working.range(of: "\\end{cases}") {
            let prefix = formatInlineMath(String(working[..<start.lowerBound])).trimmingCharacters(in: .whitespaces)
            let body = String(working[start.upperBound..<end.lowerBound])
            let suffix = formatInlineMath(String(working[end.upperBound...])).trimmingCharacters(in: .whitespaces)

            if !prefix.isEmpty {
                lines.append(prefix)
            }
            for branch in parseCaseBranches(body) {
                lines.append("  • \(branch)")
            }
            if !suffix.isEmpty {
                lines.append("范围约束：\(suffix.trimmingCharacters(in: CharacterSet(charactersIn: ",) ")))")
            }
            return (label, lines)
        }

        return (label, [formatInlineMath(working)])
    }

    private static func parseCaseBranches(_ body: String) -> [String] {
        body
            .components(separatedBy: "\\\\")
            .compactMap { rawRow -> String? in
                let trimmed = rawRow.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                let cols = trimmed.components(separatedBy: "&")
                if cols.count >= 2 {
                    let expr = formatInlineMath(cols[0]).trimmingCharacters(in: CharacterSet(charactersIn: ", "))
                    let cond = formatInlineMath(cols[1]).trimmingCharacters(in: .whitespaces)
                    return "\(expr)   〔条件：\(cond)〕"
                }
                return formatInlineMath(trimmed)
            }
    }

    private static func inferLabel(from latex: String) -> String? {
        if latex.contains("HR}_{\\text{dip}}") { return "夜间心率下探率" }
        if latex.contains("S_{\\text{dur}}") { return "睡眠时长非线性子分" }
        if latex.contains("S_{\\text{eff") { return "睡眠效率与入睡潜伏期子分" }
        if latex.contains("S_{\\text{cont}}") { return "连续性与长觉醒子分" }
        if latex.contains("S_{\\text{arch}}") { return "年龄自适应深睡结构子分" }
        if latex.contains("S_{\\text{rem}}") { return "REM 占比双尾约束子分" }
        if latex.contains("S_{\\text{cv}}") { return "夜间心血管下探与最低点时机" }
        if latex.contains("S_{\\text{reg}}") { return "圆周入睡规律性子分" }
        if latex.contains("SleepScore") { return "睡眠综合分与短睡软门控" }
        if latex.contains("B_t =") { return "14 天不对称衰减睡眠债状态机" }
        if latex.contains("Z_{\\text{hrv,eff}}") { return "急慢性混合 HRV 标准化偏离" }
        if latex.contains("\\Delta L_{\\text{eff}") { return "鼾声-安静呼吸锚定比校准" }
        if latex.contains("E_{\\text{night}}") { return "夜间打鼾心理声学能量密度" }
        if latex.contains("SnoreIndex") { return "综合打鼾强度指数" }
        if latex.contains("w_{\\text{pers}}") { return "贝叶斯共轭收缩后验均值" }
        if latex.contains("\\hat{\\sigma}_n") { return "贝叶斯后验自适应标准差" }
        return nil
    }

    private static func replaceCommandWithOneArg(in input: String, command: String, transform: (String) -> String) -> String {
        var result = input
        let prefix = command + "{"
        while let start = result.range(of: prefix) {
            let argStart = start.upperBound
            guard let argEnd = matchingClosingBrace(in: result, from: argStart) else { break }
            let arg = String(result[argStart..<argEnd])
            let replacement = transform(arg)
            result.replaceSubrange(start.lowerBound...argEnd, with: replacement)
        }
        return result
    }

    private static func replaceFrac(in input: String) -> String {
        var result = input
        while let start = result.range(of: "\\frac{") {
            let numStart = start.upperBound
            guard let numEnd = matchingClosingBrace(in: result, from: numStart) else { break }
            let afterNum = result.index(after: numEnd)
            guard afterNum < result.endIndex, result[afterNum] == "{" else { break }
            let denStart = result.index(after: afterNum)
            guard let denEnd = matchingClosingBrace(in: result, from: denStart) else { break }
            let num = String(result[numStart..<numEnd])
            let den = String(result[denStart..<denEnd])
            let numFormatted = (num.contains("+") || num.contains("-")) ? "(\(num))" : num
            let denFormatted = (den.contains("+") || den.contains("-")) ? "(\(den))" : den
            result.replaceSubrange(start.lowerBound...denEnd, with: "\(numFormatted) / \(denFormatted)")
        }
        return result
    }

    private static func replaceSimpleSuperscripts(in input: String) -> String {
        var s = input
        let directMap: [(String, String)] = [
            ("^2", "²"),
            ("^{2}", "²"),
            ("^3", "³"),
            ("^{3}", "³"),
            ("^{1.55}", "^1.55"),
            ("^{1.45}", "^1.45"),
            ("^{1.15}", "^1.15"),
            ("^{0.85}", "^0.85"),
            ("^{0.90}", "^0.90"),
            ("^{1.5}", "^1.5"),
            ("^{1.6}", "^1.6"),
        ]
        for (k, v) in directMap {
            s = s.replacingOccurrences(of: k, with: v)
        }
        return s
    }

    private static func replaceBracedSubscripts(in input: String) -> String {
        var result = input
        while let start = result.range(of: "_{") {
            let argStart = start.upperBound
            guard let argEnd = matchingClosingBrace(in: result, from: argStart) else { break }
            let arg = String(result[argStart..<argEnd])
            result.replaceSubrange(start.lowerBound...argEnd, with: "_\(arg)")
        }
        return result
    }

    private static func matchingClosingBrace(in text: String, from start: String.Index) -> String.Index? {
        var depth = 1
        var idx = start
        while idx < text.endIndex {
            let ch = text[idx]
            if ch == "{" {
                depth += 1
            } else if ch == "}" {
                depth -= 1
                if depth == 0 { return idx }
            }
            idx = text.index(after: idx)
        }
        return nil
    }
}

// MARK: - Bundled Markdown Whitepaper Parser

enum SleepWhitepaperParser {
    static func loadBundled() -> SleepWhitepaperDocument {
        guard let url = Bundle.main.url(forResource: "CadenceSleepAlgorithmReport", withExtension: "md"),
              let raw = try? String(contentsOf: url, encoding: .utf8),
              !raw.isEmpty else {
            return fallbackDocument()
        }
        return parse(markdown: raw)
    }

    static func parse(markdown raw: String) -> SleepWhitepaperDocument {
        let lines = raw.components(separatedBy: .newlines)
        var title = "Cadence 睡眠质量、今日电量与打鼾评估：算法实现与研究过程"
        var manifestoTitle = "开源声明（Open Science · Cadence Sleep Engine）"
        var manifestoLines: [String] = []

        var sections: [SleepWhitepaperSection] = []
        var citations: [SleepWhitepaperCitationGroup] = []

        var currentSectionTitle: String? = nil
        var currentBlocks: [SleepWhitepaperBlock] = []
        var inCitationsSection = false
        var seenFirstSection = false
        var lastSubheading: String? = nil

        var idx = 0
        var blockSeq = 0

        func nextBlockID() -> String {
            blockSeq += 1
            return "wp.blk.\(blockSeq)"
        }

        func flushSection() {
            guard let secTitle = currentSectionTitle else { return }
            if !inCitationsSection {
                let meta = sectionMetadata(for: secTitle, index: sections.count)
                sections.append(
                    SleepWhitepaperSection(
                        id: "wp.sec.\(sections.count)",
                        shortTitle: meta.short,
                        fullTitle: secTitle,
                        badge: meta.badge,
                        blocks: currentBlocks
                    )
                )
            }
            currentBlocks = []
            lastSubheading = nil
        }

        while idx < lines.count {
            let line = lines[idx]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Skip horizontal rules & blank lines
            if trimmed.isEmpty || trimmed == "---" {
                idx += 1
                continue
            }

            // H1 title
            if trimmed.hasPrefix("# ") && !trimmed.hasPrefix("## ") {
                title = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                idx += 1
                continue
            }

            // Manifesto quote before first H2
            if !seenFirstSection && trimmed.hasPrefix("> ") {
                let content = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if content.hasPrefix("**") && content.contains("开源声明") {
                    manifestoTitle = content.replacingOccurrences(of: "**", with: "")
                } else if !content.isEmpty {
                    manifestoLines.append(content)
                }
                idx += 1
                continue
            }

            // H2 chapter heading
            if trimmed.hasPrefix("## ") {
                flushSection()
                seenFirstSection = true
                let heading = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                currentSectionTitle = heading
                inCitationsSection = heading.contains("参考来源")
                idx += 1
                continue
            }

            // Citations chapter custom parsing
            if inCitationsSection {
                if let groupMatch = parseCitationGroupHeader(trimmed) {
                    var entries: [SleepWhitepaperCitationEntry] = []
                    idx += 1
                    while idx < lines.count {
                        let subLine = lines[idx].trimmingCharacters(in: .whitespaces)
                        if subLine.hasPrefix("- ") {
                            let parsedEntry = parseCitationEntry(String(subLine.dropFirst(2)), id: "cit.\(groupMatch.index).\(entries.count)")
                            entries.append(parsedEntry)
                            idx += 1
                        } else if subLine.isEmpty {
                            idx += 1
                        } else {
                            break
                        }
                    }
                    citations.append(
                        SleepWhitepaperCitationGroup(
                            id: "cit.grp.\(groupMatch.index)",
                            index: groupMatch.index,
                            topic: groupMatch.topic,
                            entries: entries
                        )
                    )
                    continue
                }
                idx += 1
                continue
            }

            // Figure marker: <!-- FIGURE:id -->
            if trimmed.hasPrefix("<!-- FIGURE:") && trimmed.hasSuffix("-->") {
                let rawID = trimmed
                    .replacingOccurrences(of: "<!-- FIGURE:", with: "")
                    .replacingOccurrences(of: "-->", with: "")
                    .trimmingCharacters(in: .whitespaces)
                if let figID = SleepWhitepaperFigureID(rawValue: rawID) {
                    currentBlocks.append(SleepWhitepaperBlock(id: nextBlockID(), kind: .figure(figID)))
                }
                idx += 1
                continue
            }

            // H3 subheading
            if trimmed.hasPrefix("### ") {
                let sub = String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespaces)
                lastSubheading = sub
                currentBlocks.append(SleepWhitepaperBlock(id: nextBlockID(), kind: .subheading(sub)))
                idx += 1
                continue
            }

            // Fenced code block
            if trimmed.hasPrefix("```") {
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                idx += 1
                while idx < lines.count && !lines[idx].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    codeLines.append(lines[idx])
                    idx += 1
                }
                if idx < lines.count { idx += 1 }
                let codeTitle = lastSubheading ?? "参考实现（\(lang.isEmpty ? "Code" : lang)）"
                currentBlocks.append(
                    SleepWhitepaperBlock(
                        id: nextBlockID(),
                        kind: .code(language: lang.isEmpty ? "python" : lang, title: codeTitle, source: codeLines.joined(separator: "\n"))
                    )
                )
                continue
            }

            // Display math block $$ ... $$
            if trimmed.hasPrefix("$$") {
                var mathLines: [String] = []
                if trimmed == "$$" {
                    idx += 1
                    while idx < lines.count && lines[idx].trimmingCharacters(in: .whitespaces) != "$$" {
                        mathLines.append(lines[idx])
                        idx += 1
                    }
                    if idx < lines.count { idx += 1 }
                } else {
                    let single = trimmed
                        .replacingOccurrences(of: "$$", with: "")
                        .trimmingCharacters(in: .whitespaces)
                    mathLines.append(single)
                    idx += 1
                }
                let rawLatex = mathLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                let formatted = SleepWhitepaperMathFormatter.formatDisplayBlock(rawLatex)
                if !formatted.lines.isEmpty {
                    currentBlocks.append(
                        SleepWhitepaperBlock(
                            id: nextBlockID(),
                            kind: .formula(label: formatted.label, lines: formatted.lines, rawLatex: rawLatex)
                        )
                    )
                }
                continue
            }

            // Blockquote callout
            if trimmed.hasPrefix("> ") {
                var quoteLines: [String] = []
                while idx < lines.count {
                    let qt = lines[idx].trimmingCharacters(in: .whitespaces)
                    if qt.hasPrefix("> ") {
                        quoteLines.append(String(qt.dropFirst(2)).trimmingCharacters(in: .whitespaces))
                        idx += 1
                    } else if qt == ">" {
                        idx += 1
                    } else {
                        break
                    }
                }
                let joined = SleepWhitepaperMathFormatter.cleanProseMath(quoteLines.joined(separator: "\n"))
                currentBlocks.append(SleepWhitepaperBlock(id: nextBlockID(), kind: .callout(title: nil, body: joined)))
                continue
            }

            // Markdown pipe table
            if trimmed.hasPrefix("|") && idx + 1 < lines.count && isTableSeparatorLine(lines[idx + 1]) {
                let headers = parsePipeRow(trimmed).map { SleepWhitepaperMathFormatter.cleanProseMath($0) }
                idx += 2
                var rows: [[String]] = []
                while idx < lines.count {
                    let rt = lines[idx].trimmingCharacters(in: .whitespaces)
                    if rt.hasPrefix("|") {
                        rows.append(parsePipeRow(rt).map { SleepWhitepaperMathFormatter.cleanProseMath($0) })
                        idx += 1
                    } else {
                        break
                    }
                }
                currentBlocks.append(SleepWhitepaperBlock(id: nextBlockID(), kind: .table(headers: headers, rows: rows)))
                continue
            }

            // Unordered list
            if trimmed.hasPrefix("- ") {
                var items: [SleepWhitepaperListItem] = []
                while idx < lines.count {
                    let lt = lines[idx].trimmingCharacters(in: .whitespaces)
                    if lt.hasPrefix("- ") {
                        let content = SleepWhitepaperMathFormatter.cleanProseMath(String(lt.dropFirst(2)))
                        items.append(SleepWhitepaperListItem(id: "\(blockSeq).li.\(items.count)", marker: nil, text: content))
                        idx += 1
                    } else {
                        break
                    }
                }
                currentBlocks.append(SleepWhitepaperBlock(id: nextBlockID(), kind: .list(ordered: false, items: items)))
                continue
            }

            // Ordered list (e.g., "1. ...")
            if let firstOrd = parseOrderedItem(trimmed) {
                var items: [SleepWhitepaperListItem] = [
                    SleepWhitepaperListItem(
                        id: "\(blockSeq).oli.0",
                        marker: firstOrd.marker,
                        text: SleepWhitepaperMathFormatter.cleanProseMath(firstOrd.body)
                    )
                ]
                idx += 1
                while idx < lines.count {
                    let lt = lines[idx].trimmingCharacters(in: .whitespaces)
                    if let nextOrd = parseOrderedItem(lt) {
                        items.append(
                            SleepWhitepaperListItem(
                                id: "\(blockSeq).oli.\(items.count)",
                                marker: nextOrd.marker,
                                text: SleepWhitepaperMathFormatter.cleanProseMath(nextOrd.body)
                            )
                        )
                        idx += 1
                    } else {
                        break
                    }
                }
                currentBlocks.append(SleepWhitepaperBlock(id: nextBlockID(), kind: .list(ordered: true, items: items)))
                continue
            }

            // Regular paragraph
            var paraLines: [String] = [trimmed]
            idx += 1
            while idx < lines.count {
                let nextT = lines[idx].trimmingCharacters(in: .whitespaces)
                if nextT.isEmpty || nextT == "---" || nextT.hasPrefix("#") || nextT.hasPrefix(">")
                    || nextT.hasPrefix("|") || nextT.hasPrefix("```") || nextT.hasPrefix("$$")
                    || nextT.hasPrefix("<!--") || nextT.hasPrefix("- ") || parseOrderedItem(nextT) != nil {
                    break
                }
                paraLines.append(nextT)
                idx += 1
            }
            let paragraphText = SleepWhitepaperMathFormatter.cleanProseMath(paraLines.joined(separator: " "))
            currentBlocks.append(SleepWhitepaperBlock(id: nextBlockID(), kind: .paragraph(paragraphText)))
        }

        flushSection()

        // Strip internal <!-- FIGURE:... --> comments from downloadable Markdown file
        let cleanExport = lines
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("<!-- FIGURE:") }
            .joined(separator: "\n")

        return SleepWhitepaperDocument(
            title: title,
            manifestoTitle: manifestoTitle,
            manifestoBody: manifestoLines.isEmpty
                ? "我们将 Cadence 的算法开源，以帮助共同研究完善。本报告完全离线内置于客户端，支持随时审阅与一键导出。"
                : manifestoLines.joined(separator: "\n"),
            sections: sections,
            citations: citations,
            cleanExportMarkdown: cleanExport
        )
    }

    private static func sectionMetadata(for title: String, index: Int) -> (short: String, badge: String?) {
        if title.hasPrefix("导言") { return ("导言", nil) }
        if title.hasPrefix("客户端现行实现") { return ("实装对照", nil) }
        if title.hasPrefix("一、") { return ("01 数据边界", nil) }
        if title.hasPrefix("二、") { return ("02 睡眠与睡眠债", nil) }
        if title.hasPrefix("三、") { return ("03 今日电量", nil) }
        if title.hasPrefix("四、") { return ("04 端侧打鼾", nil) }
        if title.hasPrefix("五、") { return ("05 冷启动与验证", nil) }
        if title.hasPrefix("六、") { return ("06 对比与边界", nil) }
        return ("第 \(index + 1) 章", nil)
    }

    private static func isTableSeparatorLine(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard t.hasPrefix("|") else { return false }
        let stripped = t.replacingOccurrences(of: "|", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: " ", with: "")
        return stripped.isEmpty
    }

    private static func parsePipeRow(_ line: String) -> [String] {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") { trimmed.removeLast() }
        return trimmed.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func parseOrderedItem(_ line: String) -> (marker: String, body: String)? {
        guard let dot = line.firstIndex(of: ".") else { return nil }
        let numPart = String(line[..<dot])
        guard !numPart.isEmpty, numPart.allSatisfy(\.isNumber) else { return nil }
        let afterDot = line.index(after: dot)
        guard afterDot < line.endIndex, line[afterDot] == " " else { return nil }
        let body = String(line[line.index(after: afterDot)...]).trimmingCharacters(in: .whitespaces)
        return (numPart, body)
    }

    private static func parseCitationGroupHeader(_ line: String) -> (index: Int, topic: String)? {
        guard let ord = parseOrderedItem(line), let num = Int(ord.marker) else { return nil }
        let topic = ord.body
            .replacingOccurrences(of: "**", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: " :："))
        return (num, topic)
    }

    private static func parseCitationEntry(_ raw: String, id: String) -> SleepWhitepaperCitationEntry {
        // Format: "Title — `https://...`" or "(PDF) `https://...`"
        if let tickStart = raw.firstIndex(of: "`"),
           let tickEnd = raw[raw.index(after: tickStart)...].firstIndex(of: "`") {
            let url = String(raw[raw.index(after: tickStart)..<tickEnd]).trimmingCharacters(in: .whitespaces)
            var title = String(raw[..<tickStart])
                .trimmingCharacters(in: CharacterSet(charactersIn: " —–-"))
            if title.isEmpty || title == "(PDF)" {
                title = URL(string: url)?.host ?? url
            }
            return SleepWhitepaperCitationEntry(id: id, title: title, urlString: url)
        }
        return SleepWhitepaperCitationEntry(id: id, title: raw.trimmingCharacters(in: .whitespaces), urlString: nil)
    }

    private static func fallbackDocument() -> SleepWhitepaperDocument {
        let fallback = "# Cadence 睡眠与恢复算法：算法实现与研究过程\n\n我们将 Cadence 的算法开源，以帮助共同研究完善。"
        return SleepWhitepaperDocument(
            title: "Cadence 睡眠与恢复算法：算法实现与研究过程",
            manifestoTitle: "开源声明",
            manifestoBody: "我们将 Cadence 的算法开源，以帮助共同研究完善。",
            sections: [],
            citations: [],
            cleanExportMarkdown: fallback
        )
    }
}
