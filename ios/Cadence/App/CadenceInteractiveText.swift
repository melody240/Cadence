import SwiftUI
import UIKit

@MainActor
enum CadenceTextSelectionRegistry {
    private final class ObserverBridge: NSObject {
        @objc func didBeginEditing(_ note: Notification) {
            guard let view = note.object as? UIView else { return }
            if Thread.isMainThread {
                MainActor.assumeIsolated { CadenceTextSelectionRegistry.activeInput = view }
            }
        }

        @objc func didEndEditing(_ note: Notification) {
            guard let view = note.object as? UIView else { return }
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    if CadenceTextSelectionRegistry.activeInput === view {
                        CadenceTextSelectionRegistry.activeInput = nil
                    }
                }
            }
        }
    }

    private static let views = NSHashTable<UITextView>.weakObjects()
    private static weak var activeInput: UIView?
    private static let bridge = ObserverBridge()
    private static var installed = false

    private static func installObserversIfNeeded() {
        guard !installed else { return }
        installed = true
        let center = NotificationCenter.default
        center.addObserver(bridge, selector: #selector(ObserverBridge.didBeginEditing(_:)), name: UITextView.textDidBeginEditingNotification, object: nil)
        center.addObserver(bridge, selector: #selector(ObserverBridge.didEndEditing(_:)), name: UITextView.textDidEndEditingNotification, object: nil)
        center.addObserver(bridge, selector: #selector(ObserverBridge.didBeginEditing(_:)), name: UITextField.textDidBeginEditingNotification, object: nil)
        center.addObserver(bridge, selector: #selector(ObserverBridge.didEndEditing(_:)), name: UITextField.textDidEndEditingNotification, object: nil)
    }

    static func register(_ textView: UITextView) {
        installObserversIfNeeded()
        views.add(textView)
    }

    static func unregister(_ textView: UITextView) {
        views.remove(textView)
    }

    static func hasActiveSelection(in scrollView: UIScrollView) -> Bool {
        installObserversIfNeeded()
        if let input = activeInput, input.isFirstResponder, input.isDescendant(of: scrollView) {
            return true
        }
        for tv in views.allObjects {
            if (tv.selectedRange.length > 0 || tv.isFirstResponder) && tv.isDescendant(of: scrollView) {
                return true
            }
        }
        return false
    }
}

/// Global unified English reading surface:
/// - Single tap on any word opens contextual WordView lookup.
/// - Double tap or long press selects the enclosing sentence and shows the edit menu with 「句子精读」 first.
/// - Dragging selection handles preserves exact user-selected text for 「句子精读」 / 「复制此句」 / 「语境查词」.
struct CadenceReadableText: View {
    @Environment(Store.self) private var store
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme

    let text: String
    var fontTextStyle: UIFont.TextStyle = .body
    var useSerif = true
    var lineSpacing: CGFloat = 6
    var secondaryColor = false
    let origin: String
    var translation: String? = nil
    var evidence: [ExamLocation.Evidence.Span] = []
    var highlightedTerms: [String] = []
    var allowSentenceStudy = true
    var customTapWord: ((Token) -> Void)? = nil
    var maximumLines = 0

    var body: some View {
        CadenceInteractiveText(
            text: text,
            maximumLines: maximumLines,
            fontTextStyle: fontTextStyle,
            useSerif: useSerif,
            lineSpacing: lineSpacing,
            secondaryColor: secondaryColor,
            evidence: evidence,
            highlightedTerms: highlightedTerms,
            allowSentenceStudy: allowSentenceStudy,
            tintColor: UIColor(theme.tint),
            forceLightMode: false,
            isDarkMode: colorScheme == .dark,
            onTapWord: { token in
                if let customTapWord {
                    customTapWord(token)
                } else {
                    store.openWord(
                        token: token,
                        in: text,
                        origin: origin,
                        translation: translation
                    )
                }
            },
            onCopySentence: { sentence in
                store.copySentence(sentence)
            },
            onStudySentence: { sentence in
                store.openInSentenceStudy(sentence)
            },
            onSelectionHaptic: {
                store.playHaptic(.selection)
            }
        )
    }
}

private struct CadenceInteractiveText: UIViewRepresentable {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let text: String
    let maximumLines: Int
    let fontTextStyle: UIFont.TextStyle
    let useSerif: Bool
    let lineSpacing: CGFloat
    let secondaryColor: Bool
    let evidence: [ExamLocation.Evidence.Span]
    let highlightedTerms: [String]
    let allowSentenceStudy: Bool
    let tintColor: UIColor
    let forceLightMode: Bool
    let isDarkMode: Bool
    let onTapWord: (Token) -> Void
    let onCopySentence: (String) -> Void
    let onStudySentence: (String) -> Void
    let onSelectionHaptic: () -> Void

    fileprivate struct StyleKey: Equatable {
        let text: String
        let maximumLines: Int
        let fontTextStyle: UIFont.TextStyle
        let useSerif: Bool
        let lineSpacing: CGFloat
        let secondaryColor: Bool
        let evidence: [ExamLocation.Evidence.Span]
        let highlightedTerms: [String]
        let forceLightMode: Bool
        let isDarkMode: Bool
        let dynamicTypeSize: DynamicTypeSize
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.required, for: .vertical)
        view.tintColor = tintColor
        view.overrideUserInterfaceStyle = forceLightMode ? .light : .unspecified
        view.accessibilityHint = allowSentenceStudy
            ? "轻点单词查义，双击或长按选中句子进入精读"
            : "轻点单词查义，双击或长按选中句子复制"

        let coordinator = context.coordinator
        coordinator.textView = view
        view.delegate = coordinator

        let tap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.numberOfTapsRequired = 1
        tap.delegate = coordinator
        coordinator.tapRecognizer = tap
        view.addGestureRecognizer(tap)

        let press = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        press.minimumPressDuration = 0.36
        press.delegate = coordinator
        coordinator.pressRecognizer = press
        view.addGestureRecognizer(press)

        view.addInteraction(coordinator.sentenceMenu)
        CadenceTextSelectionRegistry.register(view)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.owner = self
        view.tintColor = tintColor
        view.overrideUserInterfaceStyle = forceLightMode ? .light : .unspecified
        view.accessibilityHint = allowSentenceStudy
            ? "轻点单词查义，双击或长按选中句子进入精读"
            : "轻点单词查义，双击或长按选中句子复制"

        let key = StyleKey(
            text: text,
            maximumLines: maximumLines,
            fontTextStyle: fontTextStyle,
            useSerif: useSerif,
            lineSpacing: lineSpacing,
            secondaryColor: secondaryColor,
            evidence: evidence,
            highlightedTerms: highlightedTerms,
            forceLightMode: forceLightMode,
            isDarkMode: isDarkMode,
            dynamicTypeSize: dynamicTypeSize
        )
        guard coordinator.styleKey != key else { return }
        coordinator.styleKey = key
        view.textContainer.maximumNumberOfLines = maximumLines
        view.textContainer.lineBreakMode = maximumLines > 0 ? .byTruncatingTail : .byWordWrapping
        coordinator.cancelPendingTap()
        coordinator.tokens = Grammar.lookupTokens(in: text)

        let baseFont = UIFont.preferredFont(forTextStyle: fontTextStyle, compatibleWith: view.traitCollection)
        let resolvedFont: UIFont = if useSerif, let serif = baseFont.fontDescriptor.withDesign(.serif) {
            UIFont(descriptor: serif, size: baseFont.pointSize)
        } else {
            baseFont
        }
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = lineSpacing

        let resolvedTraits = UITraitCollection(userInterfaceStyle: (forceLightMode ? .light : (isDarkMode ? .dark : .light)))
        let inkColor: UIColor = (secondaryColor ? CadenceStudioPalette.secondaryInkUI : CadenceStudioPalette.inkUI)
            .resolvedColor(with: resolvedTraits)
        let attributed = NSMutableAttributedString(
            string: text,
            attributes: [
                .font: resolvedFont,
                .foregroundColor: inkColor,
                .paragraphStyle: paragraphStyle,
            ]
        )

        let source = text as NSString
        if !evidence.isEmpty {
            let markerColor = isDarkMode
                ? UIColor(red: 202.0 / 255.0, green: 138.0 / 255.0, blue: 4.0 / 255.0, alpha: 0.34)
                : UIColor(red: 254.0 / 255.0, green: 240.0 / 255.0, blue: 138.0 / 255.0, alpha: 0.62)
            for span in evidence where span.start >= 0 && span.start < span.end && span.end <= source.length {
                attributed.addAttribute(
                    .backgroundColor,
                    value: markerColor,
                    range: NSRange(location: span.start, length: span.end - span.start)
                )
            }
        }

        if !highlightedTerms.isEmpty {
            let termSet = Set(highlightedTerms.map(Grammar.key))
            let underlineColor = tintColor.withAlphaComponent(0.45)
            for token in coordinator.tokens where Grammar.isWord(token.text) && termSet.contains(Grammar.key(token.text)) {
                let range = NSRange(location: token.start, length: token.end - token.start)
                if range.location >= 0, NSMaxRange(range) <= source.length {
                    attributed.addAttributes([
                        .underlineStyle: NSUnderlineStyle.single.rawValue,
                        .underlineColor: underlineColor,
                    ], range: range)
                }
            }
        }

        coordinator.isProgrammaticSelection = true
        view.attributedText = attributed
        coordinator.isProgrammaticSelection = false
    }

    static func dismantleUIView(_ uiView: UITextView, coordinator: Coordinator) {
        coordinator.cancelPendingTap()
        CadenceTextSelectionRegistry.unregister(uiView)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite else { return nil }
        let fit = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: ceil(fit.height))
    }

    final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate, UIEditMenuInteractionDelegate {
        lazy var sentenceMenu = UIEditMenuInteraction(delegate: self)
        weak var textView: UITextView?
        weak var tapRecognizer: UITapGestureRecognizer?
        weak var pressRecognizer: UILongPressGestureRecognizer?

        var owner: CadenceInteractiveText
        fileprivate var styleKey: StyleKey?
        var tokens: [Token] = []
        var isProgrammaticSelection = false

        private var selectedSentence = ""
        private var programmaticRange = NSRange(location: 0, length: 0)
        private var suppressTapUntil: TimeInterval = 0
        private var lastTapTime: TimeInterval = 0
        private var lastTapPoint: CGPoint = .zero
        private var pendingTap: DispatchWorkItem?

        init(_ owner: CadenceInteractiveText) {
            self.owner = owner
        }

        deinit {
            pendingTap?.cancel()
        }

        func cancelPendingTap() {
            pendingTap?.cancel()
            pendingTap = nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let touchView = touch.view else { return true }
            let typeName = String(describing: type(of: touchView))
            if typeName.contains("Grabber") || typeName.contains("Handle") {
                return false
            }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            guard other !== tapRecognizer,
                  other !== pressRecognizer,
                  other.view === gestureRecognizer.view else {
                return false
            }
            return other is UITapGestureRecognizer || other is UILongPressGestureRecognizer
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view as? UITextView else { return }
            let point = recognizer.location(in: view)

            if view.selectedRange.length > 0 {
                cancelPendingTap()
                lastTapTime = 0
                if let offset = characterOffset(at: point, in: view),
                   NSLocationInRange(offset, view.selectedRange) {
                    let target = currentSelectionText(in: view)
                    if !target.isEmpty {
                        selectedSentence = target
                        sentenceMenu.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: point))
                        return
                    }
                }
                clearSelection(in: view)
            }

            let now = CACurrentMediaTime()
            guard now >= suppressTapUntil else { return }

            if now - lastTapTime <= 0.24,
               hypot(point.x - lastTapPoint.x, point.y - lastTapPoint.y) <= 34 {
                cancelPendingTap()
                lastTapTime = 0
                selectSentence(at: point, in: view)
                return
            }

            cancelPendingTap()
            guard let token = wordToken(at: point, in: view) else { lastTapTime = 0; return }
            lastTapTime = now
            lastTapPoint = point
            let work = DispatchWorkItem { [weak self, weak view] in
                guard let self, let view, view.window != nil,
                      view.selectedRange.length == 0,
                      !Self.isEnclosingScrollActive(view) else { return }
                self.owner.onTapWord(token)
            }
            pendingTap = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
        }

        private static func isEnclosingScrollActive(_ view: UIView) -> Bool {
            var cursor = view.superview
            while let current = cursor {
                if let sv = current as? UIScrollView, sv.isDragging || sv.isTracking || sv.isDecelerating {
                    return true
                }
                cursor = current.superview
            }
            return false
        }

        @objc func handleLongPress(_ press: UILongPressGestureRecognizer) {
            guard let view = press.view as? UITextView else { return }
            switch press.state {
            case .began:
                cancelPendingTap()
                lastTapTime = 0
                suppressTapUntil = .infinity
                selectSentence(at: press.location(in: view), in: view)
            case .ended, .cancelled, .failed:
                suppressTapUntil = CACurrentMediaTime() + 0.25
            default:
                break
            }
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard !isProgrammaticSelection else { return }
            if textView.selectedRange.length == 0 || textView.selectedRange != programmaticRange {
                sentenceMenu.dismissMenu()
            }
        }

        func editMenuInteraction(
            _ interaction: UIEditMenuInteraction,
            menuFor configuration: UIEditMenuConfiguration,
            suggestedActions: [UIMenuElement]
        ) -> UIMenu? {
            let target = currentSelectionText(in: textView)
            guard !target.isEmpty else { return nil }
            return UIMenu(children: menuActions(for: target, in: textView) + suggestedActions)
        }

        func textView(
            _ textView: UITextView,
            editMenuForTextIn range: NSRange,
            suggestedActions: [UIMenuElement]
        ) -> UIMenu? {
            guard range.length > 0, let swiftRange = Range(range, in: owner.text) else { return nil }
            let selected = Grammar.clean(String(owner.text[swiftRange]))
            guard !selected.isEmpty else { return nil }
            return UIMenu(children: menuActions(for: selected, in: textView) + suggestedActions)
        }

        private func selectSentence(at point: CGPoint, in view: UITextView) {
            let totalUTF16 = (owner.text as NSString).length
            guard totalUTF16 > 0 else { return }
            let rawOffset = characterOffset(at: point, in: view) ?? 0
            let clamped = min(max(0, rawOffset), totalUTF16 - 1)
            let range = Grammar.sentenceRange(in: owner.text, offset: clamped)
                ?? (owner.text.startIndex..<owner.text.endIndex)
            let nsRange = NSRange(range, in: owner.text)
            let sentence = Grammar.clean(String(owner.text[range]))
            guard !sentence.isEmpty else { return }

            selectedSentence = sentence
            programmaticRange = nsRange
            isProgrammaticSelection = true
            view.becomeFirstResponder()
            view.selectedRange = nsRange
            isProgrammaticSelection = false
            owner.onSelectionHaptic()

            var sourcePoint = point
            if let startPos = view.position(from: view.beginningOfDocument, offset: nsRange.location),
               let endPos = view.position(from: startPos, offset: min(nsRange.length, max(1, nsRange.length))),
               let textRange = view.textRange(from: startPos, to: endPos) {
                let firstRect = view.firstRect(for: textRange)
                if !firstRect.isNull, !firstRect.isEmpty, firstRect.minX.isFinite, firstRect.minY.isFinite {
                    sourcePoint = CGPoint(x: firstRect.midX, y: max(0, firstRect.minY))
                }
            }
            sentenceMenu.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: sourcePoint))
        }

        private func characterOffset(at point: CGPoint, in view: UITextView) -> Int? {
            if let range = view.characterRange(at: point) {
                return view.offset(from: view.beginningOfDocument, to: range.start)
            }
            if let pos = view.closestPosition(to: point) {
                return view.offset(from: view.beginningOfDocument, to: pos)
            }
            return nil
        }

        private func wordToken(at point: CGPoint, in view: UITextView) -> Token? {
            guard let charRange = view.characterRange(at: point) else { return nil }
            let charRect = view.firstRect(for: charRange)
            if !charRect.isNull, !charRect.isEmpty, !charRect.insetBy(dx: -10, dy: -8).contains(point) {
                return nil
            }
            let offset = view.offset(from: view.beginningOfDocument, to: charRange.start)
            return Grammar.lookupToken(at: offset, in: tokens)
        }

        private func currentSelectionText(in view: UITextView?) -> String {
            if let view, view.selectedRange.length > 0,
               let swiftRange = Range(view.selectedRange, in: owner.text) {
                let trimmed = Grammar.clean(String(owner.text[swiftRange]))
                if !trimmed.isEmpty { return trimmed }
            }
            return selectedSentence
        }

        private func clearSelection(in view: UITextView?) {
            guard let view else { return }
            sentenceMenu.dismissMenu()
            programmaticRange = NSRange(location: 0, length: 0)
            isProgrammaticSelection = true
            view.selectedRange = NSRange(location: 0, length: 0)
            isProgrammaticSelection = false
            view.resignFirstResponder()
        }

        private func menuActions(for text: String, in view: UITextView?) -> [UIAction] {
            var actions: [UIAction] = []
            if owner.allowSentenceStudy && text.range(of: "[A-Za-z]", options: .regularExpression) != nil {
                actions.append(UIAction(title: "句子精读", image: UIImage(systemName: "sparkles")) { [weak self, weak view] _ in
                    guard let self else { return }
                    let study = self.owner.onStudySentence
                    self.clearSelection(in: view)
                    Task { @MainActor in
                        study(text)
                    }
                })
            }
            actions.append(UIAction(title: "复制所选内容", image: UIImage(systemName: "doc.on.doc")) { [weak self, weak view] _ in
                self?.clearSelection(in: view)
                self?.owner.onCopySentence(text)
            })
            if Grammar.lookupTokens(in: text).first?.text == text {
                let selectedLocation = view?.selectedRange.location ?? 0
                let matchedToken = tokens.first {
                    Grammar.key($0.text) == Grammar.key(text) && abs($0.start - selectedLocation) <= 4
                } ?? Token(id: -1, text: text, start: selectedLocation, end: selectedLocation + text.utf16.count)
                actions.append(UIAction(title: "查词", image: UIImage(systemName: "character.book.closed")) { [weak self, weak view] _ in
                    self?.clearSelection(in: view)
                    self?.owner.onTapWord(matchedToken)
                })
            }
            return actions
        }
    }
}
