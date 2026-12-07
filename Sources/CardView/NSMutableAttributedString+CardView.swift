import Foundation
import SwiftUI
import KitBridge
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// Builds styled text for a card, in the background or on the card itself
public extension NSMutableAttributedString {

    // MARK: - Text

    /// append the
    /// @param string provided in the
    /// @param style at the
    /// @param fontSize in the
    /// @param paragraph style
    @discardableResult
    @objc(appendString:style:fontSize:paragraph:)
    func append(_ string: String, style: CardStyle = .text, fontSize: CGFloat, paragraph: NSParagraphStyle) -> NSAttributedString {
        let styled = NSAttributedString(string: string, attributes: style.attributes(fontSize: fontSize, paragraph: paragraph))
        append(styled)
        return styled
    }

    /// append a link to the
    /// @param url with the
    /// @param text provided, or the URL if there is none
    @discardableResult
    @objc(appendLink:text:fontSize:paragraph:)
    func appendLink(_ url: URL, text: String?, fontSize: CGFloat, paragraph: NSParagraphStyle) -> NSAttributedString {
        var attributes = CardStyle.text.attributes(fontSize: fontSize, paragraph: paragraph)
        attributes[.link] = url
        let link = NSAttributedString(string: text ?? url.absoluteString, attributes: attributes)
        append(link)
        return link
    }

    // MARK: - Spoilers

    /// append the
    /// @param string provided as a spoiler, hidden until it's clicked or tapped, in the
    /// @param style at the
    /// @param fontSize in the
    /// @param paragraph style, remembered by the
    /// @param identifier provided, or its text, when it's revealed
    @discardableResult
    func appendSpoiler(_ string: String, style: CardStyle = .text, identifier: String? = nil, fontSize: CGFloat,
                       paragraph: NSParagraphStyle) -> NSAttributedString {
        var attributes = style.attributes(fontSize: fontSize, paragraph: paragraph)
        attributes[.cardSpoiler] = true
        attributes[.cardSpoilerIdentifier] = identifier ?? string
        let start = length
        append(NSAttributedString(string: string, attributes: attributes))
        let range = NSRange(location: start, length: length - start)
        setSpoiler(hidden: true, range: range)
        return attributedSubstring(from: range)
    }

    /// hide or reveal the spoiler in the
    /// @param range provided, hidden text is drawn clear over a fill, so its shape shows but its text doesn't
    func setSpoiler(hidden: Bool, range: NSRange) {
        var runs: [(NSRange, ILColor?, ILColor?)] = []
        enumerateAttributes(in: range) { attributes, run, _ in
            runs.append((run, attributes[.foregroundColor] as? ILColor, attributes[.cardSpoilerColor] as? ILColor))
        }
        beginEditing()
        for (run, color, saved) in runs {
            addAttribute(.cardSpoiler, value: hidden, range: run)
            if hidden {
                if saved == nil {
                    addAttribute(.cardSpoilerColor, value: color ?? CardColor.text, range: run)
                }
                addAttribute(.foregroundColor, value: ILColor.clear, range: run)
                addAttribute(.backgroundColor, value: CardColor.spoiler, range: run)
            }
            else if let saved {
                addAttribute(.foregroundColor, value: saved, range: run)
                removeAttribute(.cardSpoilerColor, range: run)
                removeAttribute(.backgroundColor, range: run)
            }
        }
        endEditing()
    }

    /// hide the text marked as spoilers which isn't drawn hidden yet, e.g. text read from Markdown
    func hideSpoilers() {
        var ranges: [NSRange] = []
        enumerateAttribute(.cardSpoiler, in: NSRange(location: 0, length: length)) { value, range, _ in
            if value as? Bool == true {
                ranges.append(range)
            }
        }
        for range in ranges {
            setSpoiler(hidden: true, range: range)
        }
    }

    // MARK: - Spacing

    @discardableResult
    @objc(appendNewlineWithFontSize:paragraph:)
    func appendNewline(fontSize: CGFloat, paragraph: NSParagraphStyle) -> NSAttributedString {
        append("\n", fontSize: fontSize, paragraph: paragraph)
    }

    /// start a new line, with a newline in the
    /// @param fontSize and
    /// @param paragraph style provided, unless the text is empty or already ends with a line break, e.g. a rule's, so a row
    /// which starts its own line doesn't leave a blank one after a rule or a row which ended its line
    @objc(startLineWithFontSize:paragraph:)
    func startLine(fontSize: CGFloat, paragraph: NSParagraphStyle) {
        guard let last = string.unicodeScalars.last, !"\n\r\u{2028}\u{2029}".unicodeScalars.contains(last) else { return }
        appendNewline(fontSize: fontSize, paragraph: paragraph)
    }

    @discardableResult
    @objc(appendTabWithFontSize:paragraph:)
    func appendTab(fontSize: CGFloat, paragraph: NSParagraphStyle) -> NSAttributedString {
        append("\t", fontSize: fontSize, paragraph: paragraph)
    }

    // MARK: - Rules

    /// append a rule across the card in the
    /// @param color provided, the pale text color by default, at the
    /// @param width provided, with the standard `CardRuleMetrics` of the font size. Each rule is its own paragraph,
    /// ended by its newline, the next line follows right below it, without a blank line
    @discardableResult
    @objc(appendRuleWithColor:width:fontSize:paragraph:)
    func appendRule(color: ILColor? = nil, width: CGFloat = 1, fontSize: CGFloat, paragraph: NSParagraphStyle) -> NSAttributedString {
        appendRule(color: color, width: width, fontSize: fontSize, paragraph: paragraph, metrics: nil)
    }

    /// append a rule across the card in the
    /// @param color provided, the pale text color by default, at the
    /// @param width provided, with the gaps of the
    /// @param metrics provided, or the standard ones of the font size, from the paragraph above it,
    /// and to text appended after it in the same paragraph style. Each rule is its own paragraph, ended by its newline,
    /// so what's appended next starts on the line right below it, without a blank line: in the rule's paragraph it would
    /// be held to the rule's short line, and drawn over it
    @discardableResult
    func appendRule(color: ILColor? = nil, width: CGFloat = 1, fontSize: CGFloat, paragraph: NSParagraphStyle,
                    metrics: CardRuleMetrics? = nil) -> NSAttributedString {
        appendNewline(fontSize: fontSize, paragraph: paragraph)
        let rule = CardRuleAttachment(color: color, width: width)
        rule.textStyle = paragraph
        let start = length
        appendAttachment(rule, fontSize: fontSize, paragraph: paragraph)
        appendNewline(fontSize: fontSize, paragraph: paragraph)
        fitRule(at: start, metrics: metrics ?? .standard(fontSize: fontSize)) // the rule and its newline
        return attributedSubstring(from: NSRange(location: start, length: length - start))
    }

    /// give the rule at the start of the paragraph at the
    /// @param index provided the paragraph style for the gaps of the
    /// @param metrics provided, from the spacing after the paragraph above it and before the one below it,
    /// or before its own text's paragraph style when there's nothing below it yet, as there isn't when it's appended
    func fitRule(at index: Int, metrics: CardRuleMetrics) {
        guard index < length, let rule = attribute(.attachment, at: index, effectiveRange: nil) as? CardRuleAttachment else { return }
        let text = string as NSString
        let paragraph = text.paragraphRange(for: NSRange(location: index, length: 0))
        let style = rule.textStyle ?? attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle ?? .default
        var spacingAbove: CGFloat = 0
        if paragraph.location > 0 {
            let above = text.paragraphRange(for: NSRange(location: paragraph.location - 1, length: 0))
            spacingAbove = (attribute(.paragraphStyle, at: above.location, effectiveRange: nil) as? NSParagraphStyle)?.paragraphSpacing ?? 0
        }
        var below = style
        if NSMaxRange(paragraph) < length {
            below = attribute(.paragraphStyle, at: NSMaxRange(paragraph), effectiveRange: nil) as? NSParagraphStyle ?? .default
        }
        let spacingBelow = below.paragraphSpacingBefore + below.lineSpacing // TextKit 2 puts the line spacing above a paragraph's first line too
        addAttribute(.paragraphStyle, value: metrics.paragraphStyle(style, width: rule.width, spacingAbove: spacingAbove, spacingBelow: spacingBelow),
                     range: paragraph)
    }

    /// append a section's
    /// @param title as a subheader, on a new line, after a small
    /// @param image if there is one, both with the
    /// @param attributes provided, e.g. a card's `actionAttributes`, with a rule under it, with the gaps of the
    /// @param metrics provided, or the standard ones
    @discardableResult
    func appendSection(_ title: String, image: ILImage? = nil, attributes: [NSAttributedString.Key: Any] = [:],
                       fontSize: CGFloat, paragraph: NSParagraphStyle, metrics: CardRuleMetrics? = nil) -> NSAttributedString {
        let start = length
        appendNewline(fontSize: fontSize, paragraph: paragraph)
        let header = length
        if let image {
            appendAttachment(CardImageAttachment(image: image, maxWidth: fontSize), style: .subheader, fontSize: fontSize, paragraph: paragraph) // centered on the title's x height
            append(" ", fontSize: fontSize, paragraph: paragraph)
        }
        append(title, style: .subheader, fontSize: fontSize, paragraph: paragraph)
        addAttributes(attributes, range: NSRange(location: header, length: length - header))
        appendRule(fontSize: fontSize, paragraph: paragraph, metrics: metrics)
        return attributedSubstring(from: NSRange(location: start, length: length - start))
    }

    // MARK: - Attachments

    /// append an
    /// @param image centered on the card, from the
    /// @param source URL if it has one, so it's written out as Markdown
    @discardableResult
    @objc(appendImage:source:fontSize:paragraph:)
    func appendImage(_ image: ILImage, source: URL? = nil, fontSize: CGFloat, paragraph: NSParagraphStyle) -> NSAttributedString {
        if !isImageParagraph { // a paragraph's first character sets its alignment, so start a new one to center the image
            appendNewline(fontSize: fontSize, paragraph: paragraph)
        }
        return appendAttachment(CardImageAttachment(image: image, source: source), style: .centered, fontSize: fontSize, paragraph: paragraph)
    }

    /// append a button with the
    /// @param title and
    /// @param image provided, which performs the
    /// @param action when it's pressed
    @discardableResult
    @objc(appendButton:image:fontSize:paragraph:action:)
    func appendButton(_ title: String, image: ILImage? = nil, fontSize: CGFloat, paragraph: NSParagraphStyle,
                      action: @escaping @MainActor () -> Void) -> NSAttributedString {
        appendAttachment(CardButtonAttachment(title: title, image: image, action: action), fontSize: fontSize, paragraph: paragraph)
    }

    /// append a button with the
    /// @param title provided which opens the
    /// @param url when it's pressed
    @discardableResult
    @objc(appendButton:url:fontSize:paragraph:)
    func appendButton(_ title: String, url: URL, fontSize: CGFloat, paragraph: NSParagraphStyle) -> NSAttributedString {
        appendAttachment(CardButtonAttachment(title: title, url: url), fontSize: fontSize, paragraph: paragraph)
    }

    /// embed a
    /// @param view in the card, at the
    /// @param size provided or its fitting size
    @MainActor @discardableResult
    @objc(appendView:size:fontSize:paragraph:)
    func appendView(_ view: ILView, size: CGSize, fontSize: CGFloat, paragraph: NSParagraphStyle) -> NSAttributedString {
        appendAttachment(CardViewAttachment(view: view, size: size == .zero ? nil : size), fontSize: fontSize, paragraph: paragraph)
    }

    /// embed a SwiftUI view in the card, at the
    /// @param size provided or its ideal size
    @MainActor @discardableResult
    func appendView(_ view: some View, size: CGSize? = nil, fontSize: CGFloat, paragraph: NSParagraphStyle) -> NSAttributedString {
        appendAttachment(CardViewAttachment(view, size: size), fontSize: fontSize, paragraph: paragraph)
    }

    /// append any
    /// @param attachment in the
    /// @param style provided
    @discardableResult
    @objc(appendAttachment:style:fontSize:paragraph:)
    func appendAttachment(_ attachment: NSTextAttachment, style: CardStyle = .text, fontSize: CGFloat,
                          paragraph: NSParagraphStyle) -> NSAttributedString {
        var attributes = style.attributes(fontSize: fontSize, paragraph: paragraph)
        attributes[.attachment] = attachment
        let attached = NSAttributedString(string: String(Character(.attachmentCharacter)), attributes: attributes)
        append(attached)
        return attached
    }
}

extension NSAttributedString {
    /// true if the last paragraph is empty or has only images and spaces in it, e.g. a row of icons, so an image appended to it is centered
    var isImageParagraph: Bool {
        let text = string as NSString
        let newline = text.rangeOfCharacter(from: .newlines, options: .backwards)
        var index = newline.location == NSNotFound ? 0 : NSMaxRange(newline)
        while index < length {
            let character = text.character(at: index)
            if Int(character) == NSTextAttachment.character {
                guard attribute(.attachment, at: index, effectiveRange: nil) is CardImageAttachment else { return false }
            }
            else if !(Character(Unicode.Scalar(character) ?? " ").isWhitespace) {
                return false
            }
            index += 1
        }
        return true
    }
}

extension Unicode.Scalar {
    /// U+FFFC OBJECT REPLACEMENT CHARACTER, the character of each attachment
    static let attachmentCharacter = Unicode.Scalar(NSTextAttachment.character)!
}
