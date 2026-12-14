import AppKit
import SwiftUI

/// A read-only, selectable code view backed by NSTextView. That gives native
/// find (⌘F), text selection, and fast scrolling without a web view.
struct CodeTextView: NSViewRepresentable {
    var text: String
    var format: DataFormat
    var wrapLines: Bool
    var highlight: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = true
        scroll.backgroundColor = .textBackgroundColor
        scroll.scrollerStyle = .overlay

        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.allowsUndo = false
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.textColor = .labelColor
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = true
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.autoresizingMask = []
        scroll.documentView = textView

        context.coordinator.textView = textView
        configureWrap(textView: textView, scroll: scroll, wrap: wrapLines)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? NSTextView else { return }
        context.coordinator.textView = textView

        if context.coordinator.text != text
            || context.coordinator.format != format
            || context.coordinator.highlight != highlight {
            let attributed = SyntaxHighlighter.attributed(text, format: format, highlight: highlight)
            textView.textStorage?.setAttributedString(attributed)
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            textView.scrollRangeToVisible(NSRange(location: 0, length: 0))
            context.coordinator.text = text
            context.coordinator.format = format
            context.coordinator.highlight = highlight
        }

        if context.coordinator.wrap != wrapLines {
            configureWrap(textView: textView, scroll: scroll, wrap: wrapLines)
            context.coordinator.wrap = wrapLines
        }
    }

    private func configureWrap(textView: NSTextView, scroll: NSScrollView, wrap: Bool) {
        let width = max(scroll.contentSize.width, 320)
        textView.textContainer?.widthTracksTextView = wrap
        textView.isHorizontallyResizable = !wrap
        textView.autoresizingMask = wrap ? [.width] : []
        textView.textContainer?.containerSize = NSSize(width: wrap ? width : CGFloat.greatestFiniteMagnitude,
                                                       height: CGFloat.greatestFiniteMagnitude)
        scroll.hasHorizontalScroller = !wrap
    }

    final class Coordinator {
        weak var textView: NSTextView?
        var text = ""
        var format: DataFormat?
        var wrap: Bool?
        var highlight = true
    }
}

/// Light syntax coloring for JSON and XML. Large documents skip highlighting
/// so the viewer stays responsive; selection and find still work.
enum SyntaxHighlighter {
    private static var baseFont: NSFont { NSFont.monospacedSystemFont(ofSize: 12, weight: .regular) }

    static func attributed(_ text: String, format: DataFormat, highlight: Bool) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2
        let attributes: [NSAttributedString.Key: Any] = [
            .font: baseFont,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
        ]
        let result = NSMutableAttributedString(string: text, attributes: attributes)
        guard highlight, format != .text, text.utf8.count <= 1_500_000 else { return result }
        switch format {
        case .json: highlightJSON(result, text: text)
        case .xml: highlightXML(result, text: text)
        case .text: break
        }
        return result
    }

    // MARK: JSON

    private static let jsonString = try! NSRegularExpression(pattern: #""(?:\\.|[^"\\])*""#)
    private static let jsonNumber = try! NSRegularExpression(
        pattern: #"(?<![\w"])-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?(?![\w"])"#)
    private static let jsonLiteral = try! NSRegularExpression(pattern: #"\b(?:true|false|null)\b"#)
    private static let jsonPunctuation = try! NSRegularExpression(pattern: #"[{}\[\],:]"#)

    private static func highlightJSON(_ result: NSMutableAttributedString, text: String) {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        var strings: [NSRange] = []

        jsonString.enumerateMatches(in: text, range: full) { match, _, _ in
            guard let range = match?.range else { return }
            strings.append(range)
            let suffix = ns.substring(from: range.upperBound)
            let isKey = suffix.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix(":")
            result.addAttribute(.foregroundColor,
                                value: isKey ? NSColor.systemBlue : NSColor.systemGreen,
                                range: range)
        }

        for (regex, color) in [(jsonNumber, NSColor.systemPurple), (jsonLiteral, NSColor.systemOrange)] {
            regex.enumerateMatches(in: text, range: full) { match, _, _ in
                guard let range = match?.range, !overlaps(range, strings) else { return }
                result.addAttribute(.foregroundColor, value: color, range: range)
            }
        }

        jsonPunctuation.enumerateMatches(in: text, range: full) { match, _, _ in
            guard let range = match?.range, !overlaps(range, strings) else { return }
            result.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: range)
        }
    }

    // MARK: XML

    private static let xmlComment = try! NSRegularExpression(
        pattern: #"<!--[\s\S]*?-->"#)
    private static let xmlTag = try! NSRegularExpression(
        pattern: #"</?[A-Za-z_][\w:.-]*"#)
    private static let xmlAttribute = try! NSRegularExpression(
        pattern: #"\b[A-Za-z_][\w:.-]*(?=\s*=)"#)
    private static let xmlValue = try! NSRegularExpression(
        pattern: #""[^"]*""#)

    private static func highlightXML(_ result: NSMutableAttributedString, text: String) {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        var comments: [NSRange] = []

        xmlComment.enumerateMatches(in: text, range: full) { match, _, _ in
            guard let range = match?.range else { return }
            comments.append(range)
            result.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: range)
        }

        for (regex, color) in [(xmlTag, NSColor.systemBlue),
                               (xmlAttribute, NSColor.systemOrange),
                               (xmlValue, NSColor.systemGreen)] {
            regex.enumerateMatches(in: text, range: full) { match, _, _ in
                guard let range = match?.range, !overlaps(range, comments) else { return }
                result.addAttribute(.foregroundColor, value: color, range: range)
            }
        }
    }

    private static func overlaps(_ range: NSRange, _ others: [NSRange]) -> Bool {
        others.contains { NSIntersectionRange($0, range).length > 0 }
    }
}
