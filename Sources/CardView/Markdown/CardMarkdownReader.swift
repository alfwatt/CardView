import Foundation
import KitBridge
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// Reads and writes the Markdown of a card
public enum CardMarkdown {

    /// @returns the styled text of the
    /// @param markdown provided, at the
    /// @param fontSize in the
    /// @param paragraph style provided, with images and links relative to the
    /// @param baseURL and tables laid out across the
    /// @param width provided, the
    /// @param images closure provides the images of URLs, before they're loaded from the URL, and rules have the gaps of the
    /// @param metrics provided, or the standard ones of the font size
    public static func attributedString(from markdown: String, fontSize: CGFloat = ILFont.cardBodySize,
                                        paragraph: NSParagraphStyle = .default, baseURL: URL? = nil,
                                        width: CGFloat? = nil, images: ((URL) -> ILImage?)? = nil,
                                        metrics: CardRuleMetrics? = nil) throws -> NSAttributedString {
        let reader = CardMarkdownReader(fontSize: fontSize, paragraph: paragraph, baseURL: baseURL, width: width, images: images,
                                        metrics: metrics ?? .standard(fontSize: fontSize))
        return try reader.read(markdown)
    }

    /// @returns the Markdown of the
    /// @param text provided, with the sources of images and links relative to the
    /// @param baseURL provided
    public static func markdown(from text: NSAttributedString, baseURL: URL? = nil) -> String {
        CardMarkdownWriter(baseURL: baseURL).write(withFullKeys(text))
    }

    /// @returns the text with the keys truncated to fit their columns whole again
    static func withFullKeys(_ text: NSAttributedString) -> NSAttributedString {
        var keys: [(range: NSRange, key: String)] = []
        text.enumerateAttribute(.cardFullKey, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if let key = value as? String {
                keys.append((range, key))
            }
        }
        guard !keys.isEmpty else { return text }
        let whole = NSMutableAttributedString(attributedString: text)
        for (range, key) in keys.reversed() {
            whole.replaceCharacters(in: range, with: key)
            whole.removeAttribute(.cardFullKey, range: NSRange(location: range.location, length: (key as NSString).length))
        }
        return whole
    }

    // MARK: - Layout

    /// the indent of each level of lists and quotes, relative to the font size
    static let indentScale: CGFloat = 1.5

    /// @returns the paragraph style of a table row with the
    /// @param alignments of its columns, across the
    /// @param width provided, based on the
    /// @param paragraph style provided
    public static func tableStyle(_ alignments: [CardTableAlignment], width: CGFloat, paragraph: NSParagraphStyle) -> NSParagraphStyle {
        let style = paragraph.mutableCopy() as! NSMutableParagraphStyle
        let column = width / CGFloat(max(alignments.count, 1))
        style.tabStops = alignments.enumerated().dropFirst().map { index, alignment in
            let start = column * CGFloat(index)
            return switch alignment {
            case .left: NSTextTab(textAlignment: .left, location: start)
            case .center: NSTextTab(textAlignment: .center, location: start + (column / 2))
            case .right: NSTextTab(textAlignment: .right, location: start + column - 4)
            }
        }
        style.defaultTabInterval = column
        style.lineBreakMode = .byTruncatingTail
        return style
    }

    /// @returns the attributes of a paragraph of the
    /// @param block provided, at the
    /// @param fontSize in the
    /// @param paragraph style provided, tables are laid out across the
    /// @param width provided
    public static func attributes(for block: CardBlock, fontSize: CGFloat, paragraph: NSParagraphStyle,
                                  width: CGFloat? = nil) -> [NSAttributedString.Key: Any] {
        let graph = paragraph.mutableCopy() as! NSMutableParagraphStyle
        let indent = fontSize * indentScale
        graph.paragraphSpacing = (fontSize * 0.5).rounded()
        var style = CardStyle.text
        switch block {
        case .paragraph:
            break
        case .heading(let level):
            style = level == 1 ? .header : (level == 2 ? .subheader : .strong)
            graph.paragraphSpacingBefore = (fontSize * 0.25).rounded()
        case .codeBlock:
            style = .code
            graph.firstLineHeadIndent += indent
            graph.headIndent += indent
            graph.paragraphSpacing = 0
        case .quote:
            style = .gray
            graph.firstLineHeadIndent += indent
            graph.headIndent += indent
        case .listItem(_, let depth):
            let start = graph.headIndent + (indent * CGFloat(depth))
            graph.firstLineHeadIndent = start
            graph.headIndent = start + indent
            graph.tabStops = [NSTextTab(textAlignment: .left, location: start + indent)]
            graph.paragraphSpacing = (fontSize * 0.25).rounded()
        case .tableRow(let header, let alignments):
            style = header ? .strong : .text
            graph.paragraphSpacing = (fontSize * 0.25).rounded()
            let width = width ?? (fontSize * 10 * CGFloat(alignments.count))
            var attributes = style.attributes(fontSize: fontSize, paragraph: tableStyle(alignments, width: width, paragraph: graph))
            attributes[.cardBlock] = block
            return attributes
        }
        var attributes = style.attributes(fontSize: fontSize, paragraph: graph)
        attributes[.cardBlock] = block
        return attributes
    }

    /// @returns the marker of a list item, its bullet or the
    /// @param number provided
    static func listMarker(ordered: Bool, number: Int) -> String {
        ordered ? "\(number)." : "•"
    }
}

// MARK: -

public extension NSAttributedString.Key {
    /// marks raw HTML in Markdown, which is written out as it was read
    static let cardHTML = NSAttributedString.Key("CardHTML")
}

// MARK: -

/// Reads Markdown, parsed by Foundation, into the styles of a card
struct CardMarkdownReader {
    let fontSize: CGFloat
    let paragraph: NSParagraphStyle
    let baseURL: URL?
    let width: CGFloat?
    let images: ((URL) -> ILImage?)?
    /// the gaps around rules
    let metrics: CardRuleMetrics

    /// a paragraph of the text, from the blocks the Markdown parser found it in
    struct Block {
        /// the identity of the paragraph, or the row of a table
        var key: Int
        var block: CardBlock
        var attributes: [NSAttributedString.Key: Any]
        /// the list item it's the first paragraph of, it gets the item's marker
        var listItem: Int?
        var marker: String?
        /// the column of a table cell
        var cell: Int?
        /// true if it's a rule, which is spaced from what's around it by its metrics
        var rule = false

        /// space the paragraph from the one before it
        mutating func spaceBefore(_ space: CGFloat) {
            guard let style = attributes[.paragraphStyle] as? NSParagraphStyle, style.paragraphSpacingBefore < space else { return }
            let spaced = style.mutableCopy() as! NSMutableParagraphStyle
            spaced.paragraphSpacingBefore = space
            attributes[.paragraphStyle] = spaced
        }
    }

    // MARK: - Spoilers

    /// the private use characters which stand for `>!` and `!<` while Foundation parses the Markdown, which doesn't know spoilers,
    /// and would read `>!` at the start of a line as a quote
    static let spoilerStart: Character = "\u{E000}"
    static let spoilerEnd: Character = "\u{E001}"

    /// @returns the
    /// @param markdown provided with each `>!spoiler!<` on a line marked by the spoiler characters, outside of code
    static func markSpoilers(_ markdown: String) -> String {
        guard markdown.contains(">!") else { return markdown }
        var fenced = false
        return markdown.components(separatedBy: "\n").map { line in
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                fenced.toggle()
                return line
            }
            return fenced ? line : markSpoilers(inLine: line)
        }.joined(separator: "\n")
    }

    /// @returns the
    /// @param line provided with its spoilers marked, skipping code spans and escaped characters
    private static func markSpoilers(inLine line: String) -> String {
        let characters = Array(line)
        var marked: [Character] = []
        var opening: Int? // where the `>!` waiting for its `!<` is
        var fence = 0 // the backticks of the code span the line is in
        var index = 0
        while index < characters.count {
            let character = characters[index]
            let next = index + 1 < characters.count ? characters[index + 1] : nil
            if character == "`" {
                var run = 0
                while index < characters.count, characters[index] == "`" {
                    run += 1
                    index += 1
                }
                fence = fence == 0 ? run : (fence == run ? 0 : fence)
                marked += Array(repeating: "`", count: run)
                continue
            }
            if fence == 0 {
                if character == "\\", let next {
                    marked += [character, next]
                    index += 2
                    continue
                }
                if character == ">", next == "!", opening == nil {
                    opening = marked.count
                    marked += [">", "!"]
                    index += 2
                    continue
                }
                if character == "!", next == "<", let start = opening, marked.count > start + 2 {
                    marked.replaceSubrange(start..<(start + 2), with: [spoilerStart])
                    marked.append(spoilerEnd)
                    opening = nil
                    index += 2
                    continue
                }
            }
            marked.append(character)
            index += 1
        }
        return String(marked)
    }

    // MARK: - Reading

    func read(_ markdown: String) throws -> NSAttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
        let parsed = try AttributedString(markdown: Self.markSpoilers(markdown), options: options, baseURL: baseURL)
        let text = NSMutableAttributedString()
        var current: Block?
        var markedItems = Set<Int>()
        var lastCell: Int?
        var inSpoiler = false

        for run in parsed.runs {
            var block = self.block(run.presentationIntent)
            if block.key != current?.key {
                if let current {
                    text.append(NSAttributedString(string: "\n", attributes: current.attributes))
                    if !CardMarkdownWriter.continues(current.block, block.block), !current.rule, !block.rule {
                        block.spaceBefore(fontSize * 0.5) // between a list, quote, table or code block and what's around it, a rule's metrics space it
                    }
                }
                lastCell = nil
                inSpoiler = false // spoilers are marked within a line
                if let item = block.listItem, markedItems.insert(item).inserted, let marker = block.marker {
                    var markerAttributes = block.attributes
                    markerAttributes[.cardListMarker] = true
                    text.append(NSAttributedString(string: marker + "\t", attributes: markerAttributes))
                }
                current = block
            }
            if let cell = block.cell, cell != lastCell {
                if lastCell != nil {
                    text.append(NSAttributedString(string: "\t", attributes: block.attributes))
                }
                lastCell = cell
            }

            var string = String(parsed[run.range].characters)
            var attributes = block.attributes
            let inline = run.inlinePresentationIntent ?? []
            if case .codeBlock = block.block {
                if string.hasSuffix("\n") {
                    string.removeLast()
                }
            }
            else if inline.contains(.lineBreak) {
                string = "\u{2028}" // a line break, inside the paragraph
            }
            if let font = attributes[.font] as? ILFont {
                var styled = font
                if inline.contains(.stronglyEmphasized) { styled = styled.withTraits(bold: true) }
                if inline.contains(.emphasized) { styled = styled.withTraits(italic: true) }
                if inline.contains(.code) { styled = styled.monospaced(true) }
                attributes[.font] = styled
            }
            if inline.contains(.strikethrough) {
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            }
            if inline.contains(.inlineHTML) || inline.contains(.blockHTML) {
                attributes[.cardHTML] = true
            }
            if let link = run.link {
                attributes[.link] = link
            }
            if let imageURL = run.imageURL {
                attributes[.attachment] = if let image = images?(imageURL) {
                    CardImageAttachment(image: image, source: imageURL, alt: string)
                }
                else {
                    CardImageAttachment(source: imageURL, alt: string)
                }
                string = String(Character(.attachmentCharacter))
            }
            if block.block == .paragraph, string == "⸻", run.presentationIntent?.components.first?.kind == .thematicBreak {
                let rule = CardRuleAttachment()
                rule.textStyle = attributes[.paragraphStyle] as? NSParagraphStyle
                attributes[.attachment] = rule
                string = String(Character(.attachmentCharacter))
            }
            // the spoiler characters start and end spoilers, which can span runs, e.g. `>!**bold** secret!<`
            var segment = ""
            func appendSegment() {
                guard !segment.isEmpty else { return }
                var segmentAttributes = attributes
                if inSpoiler {
                    segmentAttributes[.cardSpoiler] = true
                }
                text.append(NSAttributedString(string: segment, attributes: segmentAttributes))
                segment = ""
            }
            for character in string {
                if character == Self.spoilerStart || character == Self.spoilerEnd {
                    appendSegment()
                    inSpoiler = character == Self.spoilerStart
                }
                else {
                    segment.append(character)
                }
            }
            appendSegment()
        }
        text.hideSpoilers()
        fitRules(in: text)
        return text
    }

    /// space each rule in the
    /// @param text read from the paragraphs around it with the reader's metrics. The paragraphs next to a rule
    /// are read with no more spacing on its side than the rule's gaps, which its own paragraph can't close
    func fitRules(in text: NSMutableAttributedString) {
        var rules: [Int] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if value is CardRuleAttachment {
                rules.append(range.location)
            }
        }
        let string = text.string as NSString
        /// limit the spacing of the paragraph at the location provided, if it isn't a rule's
        func limit(_ location: Int, _ spacing: WritableKeyPath<NSMutableParagraphStyle, CGFloat>, to gap: CGFloat) {
            let paragraph = string.paragraphRange(for: NSRange(location: location, length: 0))
            guard !(text.attribute(.attachment, at: paragraph.location, effectiveRange: nil) is CardRuleAttachment) else { return }
            text.enumerateAttribute(.paragraphStyle, in: paragraph) { value, range, _ in
                guard var style = (value as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle, style[keyPath: spacing] > gap else { return }
                style[keyPath: spacing] = gap
                text.addAttribute(.paragraphStyle, value: style, range: range)
            }
        }
        for location in rules {
            let paragraph = string.paragraphRange(for: NSRange(location: location, length: 0))
            if paragraph.location > 0 {
                limit(paragraph.location - 1, \.paragraphSpacing, to: metrics.above)
            }
            if NSMaxRange(paragraph) < text.length {
                limit(NSMaxRange(paragraph), \.paragraphSpacingBefore, to: metrics.below)
            }
            text.fitRule(at: location, metrics: metrics)
        }
    }

    /// @returns the block of a run of text, from its presentation intent
    func block(_ intent: PresentationIntent?) -> Block {
        let components = intent?.components ?? []
        var block = Block(key: components.first?.identity ?? -1, block: .paragraph, attributes: [:])
        var depth = -1
        var ordered: Bool?
        var quoted = false
        var tableAlignments: [CardTableAlignment]?
        var header = false

        for component in components {
            switch component.kind {
            case .thematicBreak:
                block.rule = true
            case .header(let level):
                block.block = .heading(level)
            case .codeBlock(let language):
                block.block = .codeBlock(language: language)
            case .blockQuote:
                quoted = true
            case .listItem(let ordinal):
                if block.listItem == nil {
                    block.listItem = component.identity
                    block.marker = "\(ordinal)."
                }
            case .orderedList, .unorderedList:
                depth += 1
                if ordered == nil {
                    ordered = component.kind == .orderedList
                    if component.kind == .unorderedList {
                        block.marker = "•"
                    }
                }
            case .tableCell(let column):
                block.cell = column
            case .tableHeaderRow:
                block.key = component.identity
                header = true
            case .tableRow:
                block.key = component.identity
            case .table(let columns):
                tableAlignments = columns.map { column in
                    switch column.alignment {
                    case .center: .center
                    case .right: .right
                    default: .left
                    }
                }
            default:
                break
            }
        }

        if let ordered, depth >= 0, !quoted, block.block == .paragraph {
            block.block = .listItem(ordered: ordered, depth: depth)
        }
        else if depth < 0 || quoted {
            block.listItem = nil
            block.marker = nil
        }
        if let tableAlignments {
            block.block = .tableRow(header: header, alignments: tableAlignments)
        }
        if quoted, block.block == .paragraph {
            block.block = .quote
        }
        var attributes = CardMarkdown.attributes(for: block.block, fontSize: fontSize, paragraph: paragraph, width: width)
        if quoted, block.block != .quote { // e.g. a heading in a quote
            let quote = CardMarkdown.attributes(for: .quote, fontSize: fontSize, paragraph: paragraph, width: width)
            attributes[.paragraphStyle] = quote[.paragraphStyle]
            attributes[.foregroundColor] = quote[.foregroundColor]
        }
        block.attributes = attributes
        return block
    }
}
