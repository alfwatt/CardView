import Foundation
import KitBridge
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

#if !os(tvOS) // a TV's cards are never edited

/// Pastes Markdown in the styles it stands for, when `convertsTypedMarkdown` is set, as typed Markdown is converted:
/// the Markdown type on the pasteboard first, then the plain string, never RTF or HTML, because the card's text is
/// saved as Markdown and their foreign styles can't be kept, lit:d628d658. Elsewhere, e.g. in an app's fields where
/// typed Markdown isn't converted, a paste is the text view's own
extension CardTextView {

    /// the pasteboard type of Markdown, a card's copy writes the selection's Markdown, which a card's paste reads first
    static let markdownPasteboardType = "net.daringfireball.markdown"

    /// true if a paste is read as Markdown: the card is editable and converts the Markdown typed in it
    var pastesMarkdown: Bool {
        isEditable && convertsTypedMarkdown
    }

    /// @returns the Markdown of the
    /// @param ranges of the card's text provided, e.g. its selected ranges, as its Markdown is written, with its key and
    /// value lines as `key: value`
    func markdown(of ranges: [NSRange]) -> String {
        ranges.filter { $0.length > 0 }
            .map { CardMarkdown.markdown(from: keyValueLinesAsText(storage.attributedSubstring(from: $0)), baseURL: baseURL) }
            .joined(separator: "\n\n")
    }

    /// @returns the
    /// @param text provided with each of its `⇥key⇥value` lines as `key: value`, its whole key if it's truncated, in plain text
    /// with the value as it's styled, e.g. a link. Markdown reads a line which starts with a tab as an indented code block
    private func keyValueLinesAsText(_ text: NSAttributedString) -> NSAttributedString {
        let string = text.string as NSString
        let plain = attributes(.text)
        var lines: [(range: NSRange, line: NSAttributedString)] = []
        string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: [.byParagraphs, .substringNotRequired]) { _, paragraph, _, _ in
            guard paragraph.length > 1, string.character(at: paragraph.location) == 9, // the key column's tab
                  text.attribute(.cardBlock, at: paragraph.location, effectiveRange: nil) as? CardBlock ?? .paragraph == .paragraph,
                  let keyValue = CardKeyValueText.line(in: string, paragraph: paragraph) else { return }
            let line = NSMutableAttributedString()
            if keyValue.keyRange.length > 0 {
                let key = text.attribute(.cardFullKey, at: keyValue.keyRange.location, effectiveRange: nil) as? String
                    ?? string.substring(with: keyValue.keyRange)
                line.append(NSAttributedString(string: key.trimmingCharacters(in: .whitespaces), attributes: plain))
            }
            if keyValue.valueRange.length > 0 {
                if line.length > 0 {
                    line.append(NSAttributedString(string: ": ", attributes: plain))
                }
                line.append(text.attributedSubstring(from: keyValue.valueRange))
            }
            lines.append((paragraph, line))
        }
        guard !lines.isEmpty else { return text }
        let converted = NSMutableAttributedString(attributedString: text)
        for (range, line) in lines.reversed() {
            converted.replaceCharacters(in: range, with: line)
        }
        return converted
    }

    /// paste the
    /// @param markdown from the pasteboard, or the
    /// @param plain string if it has no Markdown, in place of the selection, in the card's styles, as one edit which can
    /// be undone, with the insertion point after it. In a code block the plain string is pasted as it is, as code
    /// @returns true if it was pasted, false if there was no text, and the text view's own paste should have the pasteboard
    @discardableResult
    func pasteMarkdown(_ markdown: String?, plain: String?) -> Bool {
        let range = selection
        let block = storage.length == 0 || (range.location >= storage.length && storage.string.hasSuffix("\n")) // an empty last paragraph
            ? typingAttributes[.cardBlock] as? CardBlock ?? .paragraph
            : block(at: range.location)
        let pasted: NSMutableAttributedString
        if case .codeBlock = block {
            guard let code = (plain ?? markdown).map(CardKeyValueText.plainText), !code.isEmpty else { return false }
            pasted = NSMutableAttributedString(string: code, attributes: CardMarkdown.attributes(for: block, fontSize: fontSize, paragraph: topStyle))
        }
        else {
            guard let text = markdown ?? plain.map(CardKeyValueText.plainText), !text.isEmpty else { return false }
            // in the card's font and styles, with its rules' gaps and its width for tables, as `appendMarkdown(_:)` reads it
            let read = (try? CardMarkdown.attributedString(from: text, fontSize: fontSize, paragraph: topStyle, baseURL: baseURL,
                                                           width: textWidth > 0 ? textWidth : nil, images: imageLoader, metrics: ruleMetrics))
                ?? NSAttributedString(string: text, attributes: CardStyle.text.attributes(fontSize: fontSize, paragraph: topStyle))
            pasted = NSMutableAttributedString(attributedString: read)
            land(pasted, at: range)
        }
        guard pasted.length > 0 else { return false }

#if canImport(AppKit)
        guard shouldChangeText(in: range, replacementString: pasted.string) else { return true } // the delegate refused it
        replacePasted(range, with: pasted)
        didChangeText()
#else
        guard delegate?.textView?(self, shouldChangeTextIn: range, replacementText: pasted.string) ?? true else { return true }
        let before = NSAttributedString(attributedString: storage)
        replacePasted(range, with: pasted)
        delegate?.textViewDidChange?(self) // UIKit doesn't tell the delegate about changes made to the storage
#endif
        normalizeBlocks() // the pasted list items' markers numbered in the list they're pasted in
#if canImport(UIKit)
        registerUndo(restoring: before, selection: range)
#endif
        scrollRangeToVisible(selection)
        return true
    }

    /// replace the
    /// @param range of the selection with the
    /// @param pasted text, fit its rules to the paragraphs around them, and put the insertion point after it
    private func replacePasted(_ range: NSRange, with pasted: NSAttributedString) {
        let metrics = ruleMetrics ?? .standard(fontSize: fontSize)
        storage.beginEditing()
        storage.replaceCharacters(in: range, with: pasted)
        pasted.enumerateAttribute(.attachment, in: NSRange(location: 0, length: pasted.length)) { value, attachment, _ in
            if value is CardRuleAttachment {
                storage.fitRule(at: range.location + attachment.location, metrics: metrics)
            }
        }
        storage.endEditing()
        selection = NSRange(location: range.location + pasted.length, length: 0)
    }

    /// the first paragraph of the
    /// @param pasted text takes on the paragraph it lands in at the
    /// @param range of the selection, keeping only its inline styles, bold, italic, code and links, when it joins what's
    /// there: text before it in the paragraph or a list item's marker, or text after it when it's one paragraph, or the
    /// block typed in an empty paragraph, e.g. `# `, when it's one plain paragraph. Its later paragraphs keep their blocks,
    /// headings, lists, quotes and code, and the text after the selection joins the last one, as it is
    private func land(_ pasted: NSMutableAttributedString, at range: NSRange) {
        let string = storage.string as NSString
        let first = (pasted.string as NSString).paragraphRange(for: NSRange(location: 0, length: 0))
        let single = NSMaxRange(first) >= pasted.length
        var start = 0, end = 0
        string.getParagraphStart(&start, end: nil, contentsEnd: nil, for: NSRange(location: range.location, length: 0))
        string.getParagraphStart(nil, end: nil, contentsEnd: &end, for: NSRange(location: NSMaxRange(range), length: 0))
        let block: CardBlock
        if range.location > start { // after text or a marker
            block = self.block(at: start)
        }
        else if single, NSMaxRange(range) < end { // before text
            block = self.block(at: NSMaxRange(range))
        }
        else if single, pasted.attribute(.cardBlock, at: 0, effectiveRange: nil) as? CardBlock ?? .paragraph == .paragraph,
                let typed = typingAttributes[.cardBlock] as? CardBlock, typed != .paragraph, NSMaxRange(range) >= end {
            block = typed // in an empty paragraph typed as a block
        }
        else {
            return
        }
        let attributes = CardMarkdown.attributes(for: block, fontSize: fontSize, paragraph: topStyle, width: textWidth)
        _ = restyle(pasted, range: first, attributes: attributes, block: block)
    }

#if canImport(AppKit)
    // MARK: - AppKit

    /// the types a paste of text reads, `readSelection(from:type:)` reads the Markdown or the plain string from any of them
    private static let pastedTextTypes: Set<NSPasteboard.PasteboardType> = [
        NSPasteboard.PasteboardType(markdownPasteboardType), .string, .rtf, .rtfd, .html,
        NSPasteboard.PasteboardType("NSStringPboardType"), NSPasteboard.PasteboardType("NeXT Rich Text Format v1.0 pasteboard type"),
        NSPasteboard.PasteboardType("NeXT RTFD pasteboard type"), NSPasteboard.PasteboardType("Apple HTML pasteboard type"),
    ]

    /// a card which reads pastes as Markdown reads the Markdown type too, e.g. when it's the only text on the pasteboard
    open override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        let types = super.readablePasteboardTypes
        return pastesMarkdown ? [NSPasteboard.PasteboardType(Self.markdownPasteboardType)] + types : types
    }

    /// a paste of text, or a drop, in a card which reads pastes as Markdown is read from the pasteboard's Markdown or its
    /// plain string, whichever type the text view chose, e.g. RTF, images and files are the text view's own
    open override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        if pastesMarkdown, Self.pastedTextTypes.contains(type), pasteMarkdown(from: pboard) {
            return true
        }
        return super.readSelection(from: pboard, type: type)
    }

    /// paste the Markdown on the
    /// @param pboard provided, or its plain string, see `pasteMarkdown(_:plain:)`
    /// @returns true if it was pasted
    @discardableResult
    func pasteMarkdown(from pboard: NSPasteboard) -> Bool {
        pasteMarkdown(pboard.string(forType: NSPasteboard.PasteboardType(Self.markdownPasteboardType)), plain: pboard.string(forType: .string))
    }
#else
    // MARK: - UIKit

    /// a paste in a card which reads pastes as Markdown is read from the general pasteboard's Markdown or its plain string
    open override func paste(_ sender: Any?) {
        if !(pastesMarkdown && pasteMarkdown(from: .general)) {
            super.paste(sender)
        }
    }

    /// paste the Markdown on the
    /// @param pasteboard provided, or its plain string, see `pasteMarkdown(_:plain:)`
    /// @returns true if it was pasted
    @discardableResult
    func pasteMarkdown(from pasteboard: UIPasteboard) -> Bool {
        let markdown = pasteboard.value(forPasteboardType: Self.markdownPasteboardType)
        let text = markdown as? String ?? (markdown as? Data).flatMap { String(data: $0, encoding: .utf8) }
        return pasteMarkdown(text, plain: pasteboard.hasStrings ? pasteboard.string : nil)
    }

    /// UIKit doesn't undo changes made to the storage, so undoing the paste puts back the
    /// @param text and
    /// @param selection from before it, and redoing it puts back the paste
    private func registerUndo(restoring text: NSAttributedString, selection: NSRange) {
        let after = NSAttributedString(attributedString: storage)
        let afterSelection = self.selection
        undoManager?.registerUndo(withTarget: self) { card in
            card.storage.setAttributedString(text)
            card.selection = selection
            card.delegate?.textViewDidChange?(card)
            card.registerUndo(restoring: after, selection: afterSelection)
        }
        undoManager?.setActionName(NSLocalizedString("Paste", comment: "the undo action of a paste"))
    }
#endif
}

#endif
