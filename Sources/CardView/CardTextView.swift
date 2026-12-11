import Foundation
import SwiftUI
import KitBridge
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// A column of a card, laid out with a tab stop
public enum CardColumn: Hashable, Sendable {
    /// a column with its text on the left, starting at the width provided from the last column
    case left(CardWidth)
    /// a column with its text on the right, ending at the width provided from the last column
    case right(CardWidth)

    var width: CardWidth {
        switch self {
        case .left(let width), .right(let width): width
        }
    }

    /// the column of the old `NSNumber` encoding: negative numbers are right tabs, positive numbers left tabs,
    /// numbers between -1 and 1 are fractions of the card's width
    public init(_ number: Double) {
        let width: CardWidth = abs(number) < 1 ? .fraction(abs(number)) : .points(abs(number))
        self = number < 0 ? .right(width) : .left(width)
    }
}

public enum CardWidth: Hashable, Sendable {
    case points(CGFloat)
    /// a fraction of the width of the card's text
    case fraction(CGFloat)
}

/// How a card lays out the lines in its columns
public enum CardColumnLayout: Hashable, Sendable {
    /// as a table: its values wrap down the last column, at any character, and in a card that isn't edited, a key and its
    /// value are broken onto lines of their own when either column gets too narrow
    case table
    /// keys and values, `\tkey\tvalue`: the key's column is a fixed width, a key wider than it truncated in the middle.
    /// In a card at least `stackingRatio` times as wide as the key's column, the key is right aligned in it, then the gap
    /// after it, for a control, e.g. a drop-down, then the value, left aligned, wrapping across the card at words. In a
    /// narrower card, the key's on its own line from the card's leading edge, and the value's on the next, after its control
    /// at the leading edge when the line has one, see `controlLocations`, otherwise from the leading edge, then half an
    /// empty line before the next key. The card gets no narrower than `narrowestRatio` times the key column.
    /// The text doesn't change, the card shows it so, see `shownParagraph(_:)`, whether it's edited or not
    case keyValue
}

// MARK: -

/// A good looking text view for cards of styled text, with columns, rules, images, buttons and embedded views,
/// which reads and writes Markdown, on macOS, iOS, tvOS and visionOS
@objc(CardTextView)
@objcMembers
open class CardTextView: ILTextView {

    /// the size of the card's body text, headers are larger; changing it scales the card's text, as it is, to the new
    /// size, see `NSAttributedString.Key.cardBaseSize`
    public var fontSize: CGFloat = ILFont.cardBodySize {
        didSet {
            if fontSize != oldValue, fontSize > 0, oldValue > 0 {
                scaleText(untaggedSize: oldValue, from: oldValue)
            }
        }
    }

    /// the gaps above and below the card's rules, those appended, inserted, typed or read from Markdown after it's set,
    /// nil for the standard ones of its font size
    public var ruleMetrics: CardRuleMetrics?

    /// the URL images and links in the card's Markdown are relative to, e.g. the folder of its file
    public var baseURL: URL?

    /// provides the images of the card's Markdown, e.g. from a document which hasn't been saved, before they're loaded from their URLs
    public var imageLoader: ((URL) -> ILImage?)?

    /// convert the Markdown the user types into the styles it stands for, as they type it,
    /// e.g. `**bold**`, `_italic_`, `` `code` ``, `# ` at the start of a heading and `- ` at the start of a list item
    public var convertsTypedMarkdown = false

    /// the style stack, the top style is first
    private var styleStack: [NSParagraphStyle] = []
    /// the columns of each paragraph style made from them, so they're laid out again when the card is resized, by equal styles,
    /// not the same one, the text storage swaps a style for an equal one another text already has
    private let columnStyles = NSMapTable<NSParagraphStyle, CardColumnsBox>(keyOptions: [.strongMemory, .objectPersonality],
                                                                            valueOptions: .strongMemory)
    /// the width of the text the columns and tables were laid out in
    private var laidOutWidth: CGFloat = 0
    /// true while a key moves the insertion point backward, e.g. the left arrow, which steps back over a list item's marker
    /// to the line above. Any other change of the selection lands in the item's text: a click or tap, or one the text view
    /// makes as it's typed in, e.g. as `- ` becomes a marker, which would otherwise look like a step back, lit:4faaf080
    var isSteppingBack = false

    /// the space around the text of every card, on the Mac and iOS, unless it's given its own `margin`; a TV's cards stay
    /// inside its title safe area
    public static let defaultMargin: CGFloat = 16

    /// the space around the card's text, on the Mac and iOS, `defaultMargin` unless it's set
    public var margin: CGFloat = CardTextView.defaultMargin {
        didSet {
            if margin != oldValue { applyMargin() }
        }
    }

    /// inset the card's text by its `margin`, on the Mac and iOS
    private func applyMargin() {
#if canImport(AppKit)
        textContainerInset = NSSize(width: margin, height: margin)
#elseif !os(tvOS)
        textContainerInset = UIEdgeInsets(top: margin, left: margin, bottom: margin, right: margin)
#endif
#if canImport(AppKit)
        layoutWidth() // the columns and tables are fractions of the text's width
#else
        setNeedsLayout()
#endif
        invalidateIntrinsicContentSize()
    }

    /// the narrowest a card gets on the Mac, a narrower pane clips it rather than squeezing its text away
    public static let minimumWidth: CGFloat = 120

    /// the narrowest the card lays out at: `minimumWidth`, or for its `.keyValue` lines, `narrowestRatio` times their key
    /// column, with its insets, `minimumTextWidth`. A narrower card lays its text out at this width and clips it, so whoever
    /// sizes it, e.g. SwiftUI, gives it the width it has, and measures its text at least this wide
    public var minimumCardWidth: CGFloat {
        max(Self.minimumWidth, (minimumTextWidth + textInsets).rounded(.up))
    }

    /// the `minimumCardWidth` when the card was last laid out, to tell whoever sizes it when it changes
    private var laidOutMinimumWidth: CGFloat = CardTextView.minimumWidth

    // MARK: - Initializers

#if canImport(AppKit)
    /// a card laid out with TextKit 2, which draws its attachments' views
    public override init(frame: CGRect) {
        super.init(frame: frame)
        initView()
    }
#endif

    public override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        initView()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        initView(decoded: true)
    }

    /// set up the card, a card
    /// @param decoded from a nib or storyboard keeps the background it was given there
    private func initView(decoded: Bool = false) {
#if os(tvOS)
        textContainerInset = UIEdgeInsets(top: 60, left: 90, bottom: 60, right: 90) // inside the TV's title safe area, the same on both sides
        contentInsetAdjustmentBehavior = .never
#elseif canImport(UIKit)
        textContainerInset = UIEdgeInsets(top: margin, left: margin, bottom: margin, right: margin)
        isEditable = false
        if !decoded {
            backgroundColor = .clear
        }
        addGestureRecognizer(actionTap)
#else
        textContainerInset = NSSize(width: margin, height: margin)
        isEditable = false
        isRichText = true
        drawsBackground = false
#endif
        linkTextAttributes = [.foregroundColor: CardColor.link, .underlineStyle: NSUnderlineStyle.single.rawValue]
        NotificationCenter.default.addObserver(self, selector: #selector(storageDidEdit(_:)), name: NSTextStorage.didProcessEditingNotification,
                                               object: nil) // the storage may not be made yet, a TextKit 2 view's is made later
    }

    /// the card's text storage
    public var storage: NSTextStorage {
#if canImport(AppKit)
        textStorage!
#else
        textStorage
#endif
    }

    /// remove all content from the card, the styles on the stack are kept, cancelling the work on its promises
    public func clearCard() {
        cancelPromises()
        storage.setAttributedString(NSAttributedString())
        actions.removeAll()
        highlightedAnchor = nil
        for style in columnStyles.keyEnumerator().allObjects as! [NSParagraphStyle] where !styleStack.contains(where: { $0 === style }) {
            columnStyles.removeObject(forKey: style)
        }
    }

    // MARK: - Markdown

    /// the card's contents as Markdown, set it to show the Markdown in the card
    public var markdown: String {
        get {
            CardMarkdown.markdown(from: storage, baseURL: baseURL)
        }
        set {
            let text = (try? CardMarkdown.attributedString(from: newValue, fontSize: fontSize, paragraph: topStyle, baseURL: baseURL, width: textWidth > 0 ? textWidth : nil,
                                                         images: imageLoader, metrics: ruleMetrics))
                ?? NSAttributedString(string: newValue, attributes: CardStyle.text.attributes(fontSize: fontSize, paragraph: topStyle))
            storage.setAttributedString(text)
            laidOutWidth = textWidth
        }
    }

    /// append the
    /// @param markdown provided to the card, in its styles
    @discardableResult
    public func appendMarkdown(_ markdown: String) -> NSAttributedString {
        let text = (try? CardMarkdown.attributedString(from: markdown, fontSize: fontSize, paragraph: topStyle, baseURL: baseURL, width: textWidth > 0 ? textWidth : nil,
                                                         images: imageLoader, metrics: ruleMetrics))
            ?? NSAttributedString(string: markdown, attributes: CardStyle.text.attributes(fontSize: fontSize, paragraph: topStyle))
        storage.append(text)
        return text
    }

    // MARK: - Resizing

#if canImport(AppKit)
    open override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(NSSize(width: max(newSize.width, Self.minimumWidth), height: newSize.height))
        fitTextContainer()
        layoutWidth()
    }

    open override func layout() {
        sizeNewText()
        fitKeys() // before the text is laid out, an edit after it leaves the viewport blank until the next layout
        super.layout()
    }
#else
    open override func layoutSubviews() {
        fitTextContainer()
        layoutWidth()
        sizeNewText()
        fitKeys()
        super.layoutSubviews()
    }
#endif

    // MARK: - Scaling

    /// set while the text's scaled, whose edits don't need sizing again
    private var scalingText = false
    /// the text's been edited since it was last sized, see `sizeNewText()`
    private var textNeedsSizing = false

    /// a paragraph style scaled by a ratio, the scaled styles of a pass are shared, as the styles they're made from are
    private struct ScaledStyle: Hashable {
        let style: NSParagraphStyle
        let ratio: CGFloat
    }

    /// tag the text added since the last layout, appended, typed, pasted or put back by undo, with the card's font size,
    /// the size it's made at, and scale any that's tagged with another, e.g. pasted from another card
    private func sizeNewText() {
        guard textNeedsSizing else { return }
        scaleText(untaggedSize: fontSize, from: nil)
    }

    /// scale the card's text to its `fontSize`, each run from the size it's tagged with, see `cardBaseSize`, or from the
    /// @param untaggedSize provided, then, when the font size changed
    /// @param from the previous size, the styles of what's appended and typed next
    private func scaleText(untaggedSize: CGFloat, from previous: CGFloat?) {
        textNeedsSizing = false
        scalingText = true
        defer { scalingText = false }
        let storage = storage
        var styles: [ScaledStyle: NSParagraphStyle] = [:]
        var runs: [(range: NSRange, base: CGFloat?)] = []
        storage.enumerateAttribute(.cardBaseSize, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            let base = value as? CGFloat
            if base != fontSize { runs.append((range, base)) }
        }
        if !runs.isEmpty {
            storage.beginEditing()
            for run in runs {
                let base = run.base ?? untaggedSize
                if base != fontSize, base > 0 {
                    let ratio = fontSize / base
                    storage.enumerateAttributes(in: run.range) { attributes, range, _ in
                        storage.addAttributes(scaled(attributes, by: ratio, styles: &styles), range: range)
                    }
                }
                storage.addAttribute(.cardBaseSize, value: fontSize, range: run.range)
            }
            storage.endEditing()
            setKeysNeedFitting() // the keys' widths changed with their fonts
        }
        guard let previous else { return }
        let ratio = fontSize / previous
        styleStack = styleStack.map { scaled($0, by: ratio, block: nil, styles: &styles) }
        ruleMetrics = ruleMetrics.map { CardRuleMetrics(above: ($0.above * ratio).rounded(), below: ($0.below * ratio).rounded()) }
        var typing = typingAttributes
        let typingBase = typing[.cardBaseSize] as? CGFloat ?? previous
        if typingBase != fontSize, typingBase > 0 {
            typing.merge(scaled(typing, by: fontSize / typingBase, styles: &styles)) { $1 }
        }
        typing[.cardBaseSize] = fontSize
        typingAttributes = typing
    }

    /// @returns the size dependent ones of the
    /// @param attributes provided, scaled by the
    /// @param ratio provided: the font, the paragraph style, the baseline offset and kerning, and an image's widest
    private func scaled(_ attributes: [NSAttributedString.Key: Any], by ratio: CGFloat,
                        styles: inout [ScaledStyle: NSParagraphStyle]) -> [NSAttributedString.Key: Any] {
        var scaled: [NSAttributedString.Key: Any] = [:]
        if let font = attributes[.font] as? ILFont {
            scaled[.font] = font.cardScaled(by: ratio)
        }
        if let graph = attributes[.paragraphStyle] as? NSParagraphStyle {
            scaled[.paragraphStyle] = self.scaled(graph, by: ratio, block: attributes[.cardBlock] as? CardBlock, styles: &styles)
        }
        if let offset = attributes[.baselineOffset] as? CGFloat, offset != 0 {
            scaled[.baselineOffset] = offset * ratio
        }
        if let kern = attributes[.kern] as? CGFloat, kern != 0 {
            scaled[.kern] = kern * ratio
        }
        if let image = attributes[.attachment] as? CardImageAttachment, let maxWidth = image.maxWidth {
            image.maxWidth = maxWidth * ratio
        }
        return scaled
    }

    /// @returns the
    /// @param graph paragraph style provided, its indents, spacing and tab stops scaled by the
    /// @param ratio provided: the card's columns made again with their widths in points scaled, a table row's laid
    /// out again across the card, at most one new style for each style and ratio in
    /// @param styles scaled so far
    private func scaled(_ graph: NSParagraphStyle, by ratio: CGFloat, block: CardBlock?,
                        styles: inout [ScaledStyle: NSParagraphStyle]) -> NSParagraphStyle {
        let key = ScaledStyle(style: graph, ratio: ratio)
        if let done = styles[key] { return done }
        let result: NSParagraphStyle
        if let box = columnStyles.object(forKey: graph) { // the card's columns, or keys broken or stacked from them
            result = columnStyle(box.columns.map { $0.scaled(by: ratio) }, layout: box.layout, form: box.form)
        }
        else {
            let style = graph.mutableCopy() as! NSMutableParagraphStyle
            style.firstLineHeadIndent *= ratio
            style.headIndent *= ratio
            style.tailIndent *= ratio
            style.lineSpacing *= ratio
            style.paragraphSpacing = (style.paragraphSpacing * ratio).rounded() // whole points, as they're made
            style.paragraphSpacingBefore = (style.paragraphSpacingBefore * ratio).rounded()
            style.minimumLineHeight = (style.minimumLineHeight * ratio).rounded()
            style.maximumLineHeight = (style.maximumLineHeight * ratio).rounded()
            style.defaultTabInterval *= ratio
            style.tabStops = graph.tabStops.map { NSTextTab(textAlignment: $0.alignment, location: $0.location * ratio, options: $0.options) }
            if case .tableRow(_, let alignments)? = block, textWidth > 0 { // its columns are fractions of the card's width
                result = CardMarkdown.tableStyle(alignments, width: textWidth, paragraph: style)
            } else {
                result = style
            }
        }
        styles[key] = result
        return result
    }

    // MARK: - Keys

    /// the keys are fitted to their columns at the next layout, after the text changes or the card's width does
    private(set) var keysNeedFitting = false
    /// the keys are being fitted, their edits don't need fitting again
    private var fittingKeys = false

    @objc private func storageDidEdit(_ note: Notification) {
        if !scalingText, let edited = note.object as? NSTextStorage, edited === textStorage {
            textNeedsSizing = true // new text's tagged with its size at the next layout, or scaled if it's for another
        }
        guard !fittingKeys, let edited = note.object as? NSTextStorage, edited === textStorage, edited.editedMask.contains(.editedCharacters) else { return }
        setKeysNeedFitting()
#if canImport(UIKit) && !os(tvOS)
        if isFirstResponder { keepInsertionPointVisible() }
#endif
    }

#if canImport(UIKit) && !os(tvOS)
    /// set while the insertion point's waiting to be scrolled to, once for many edits
    private var keepsInsertionPointVisible = false

    /// once the edit's laid out, on the next turn of the main queue, scroll the view the card's in, a card that doesn't
    /// scroll itself, so the insertion point's in it, after the card's lines have been stacked or restyled, its height
    /// measured again, or the keyboard's bar has come or gone
    private func keepInsertionPointVisible() {
        guard !isScrollEnabled, !keepsInsertionPointVisible else { return }
        keepsInsertionPointVisible = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            keepsInsertionPointVisible = false
            guard isFirstResponder, let end = selectedTextRange?.end else { return }
            var scroller = superview
            while let view = scroller, !(view is UIScrollView && (view as! UIScrollView).isScrollEnabled) {
                scroller = view.superview
            }
            guard let scrollView = scroller as? UIScrollView else { return }
            layoutIfNeeded()
            let caret = caretRect(for: end).insetBy(dx: 0, dy: -font(at: end).lineHeight / 2)
            scrollView.scrollRectToVisible(convert(caret, to: scrollView), animated: false)
        }
    }

    /// the font at the
    /// @param position provided, or the body text's, for the room around the insertion point
    private func font(at position: UITextPosition) -> UIFont {
        let location = offset(from: beginningOfDocument, to: position)
        let at = min(max(location - 1, 0), max(storage.length - 1, 0))
        return (storage.length > 0 ? storage.attribute(.font, at: at, effectiveRange: nil) as? UIFont : nil) ?? .cardFont(size: fontSize)
    }
#endif

    private func setKeysNeedFitting() {
        keysNeedFitting = true
#if canImport(AppKit)
        needsLayout = true
#else
        setNeedsLayout()
#endif
    }

    /// the narrowest a key's column and its value's column get, in ems of the card's font size, a narrower card breaks the
    /// key and its value onto lines of their own
    static let narrowestKey: CGFloat = 4
    static let narrowestValue: CGFloat = 6

    /// fit the keys in a right aligned first column to the card's width, e.g. `\tBluetoothDeviceAddressData\tvalue`: in a narrow
    /// card each key is on a line of its own with its value indented below it, otherwise a key wider than its column is truncated
    /// in the middle, so it doesn't push its value out of the next column, a wider card shows more of it again,
    /// an editable card's keys are left as they're typed
    private func fitKeys() {
#if os(tvOS)
        let editable = false // a TV's cards are never edited
#else
        let editable = isEditable
#endif
        guard keysNeedFitting, textWidth > 0 else { return }
        keysNeedFitting = false
        fittingKeys = true
        defer { fittingKeys = false }
        restyledKeys = false
        let length = storage.length
        storage.beginEditing()
        layOutKeyValues()
        if !editable {
            breakOrJoinKeys()
            truncateKeys()
        }
        storage.endEditing()
        if restyledKeys || storage.length != length { // after this layout, which its size was measured before
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                invalidateIntrinsicContentSize()
                NotificationCenter.default.post(name: Self.keyValueLinesDidChange, object: self)
            }
        }
    }

    /// set as the keys are fitted when a line's style changes, which its height may have with
    private var restyledKeys = false

    // MARK: - Keys and Values

    /// a `.keyValue` line's key and value are stacked in a card narrower than this many times its key's column
    public static let stackingRatio: CGFloat = 3
    /// a card with `.keyValue` lines gets no narrower than this many times their key's column, see `minimumCardWidth`
    public static let narrowestRatio: CGFloat = 1.5

    /// stack the card's `.keyValue` lines whatever its width, e.g. on an iPhone, whose card is a column of the screen
    public var stacksKeyValues = false {
        didSet {
            if stacksKeyValues != oldValue { setKeysNeedFitting() }
        }
    }

    /// whether the card's `.keyValue` lines with a key column `key` wide are stacked: when it `stacksKeyValues`, or
    /// it's narrower than `stackingRatio` times the key column
    public func isStacking(key: CGFloat) -> Bool {
        stacksKeyValues || textWidth < Self.stackingRatio * key
    }
    /// the space between `.keyValue` lines, in ems of the card's font size, more than its text's, so they read as a list
    public static let keyValueLeadingScale: CGFloat = 1 / 3

    /// the locations in the card's text of its controls, e.g. its drop-downs', see `CardDropDowns`: a stacked `.keyValue`
    /// line with one keeps the room for it before its value, one without starts its value at the leading edge
    public var controlLocations: [Int] = [] {
        didSet {
            if controlLocations != oldValue { setKeysNeedFitting() }
        }
    }

    /// @returns the x, in the text container, of a control on the `.keyValue` line at the
    /// @param location provided, the control
    /// @param width wide and
    /// @param spacing from its value, and whether the card's lines are stacked: at the leading edge when they are,
    /// otherwise centred in the gap after its key, with equal room either side of it; or nil when it isn't such a line
    public func keyValueControlX(at location: Int, width: CGFloat, spacing: CGFloat) -> (x: CGFloat, stacked: Bool)? {
        guard storage.length > 0 else { return nil }
        let at = min(max(location, 0), storage.length - 1)
        guard let style = storage.attribute(.paragraphStyle, at: at, effectiveRange: nil) as? NSParagraphStyle,
              let box = columnStyles.object(forKey: style), box.layout == .keyValue else { return nil }
        let edges = columnEdges(box.columns)
        guard let key = edges.first, key > 0 else { return nil }
#if canImport(AppKit)
        let padding = textContainer?.lineFragmentPadding ?? 0
#else
        let padding = textContainer.lineFragmentPadding
#endif
        if isStacking(key: key) {
            return (padding, true)
        }
        let value = edges.count > 1 ? edges[edges.count - 1] : key + spacing * 2 + width
        return (padding + (key + value - width) / 2, false)
    }

    /// the space between `.keyValue` lines, at the card's font size
    var keyValueLeading: CGFloat {
        (fontSize * Self.keyValueLeadingScale).rounded()
    }

    /// the space after a stacked `.keyValue` line, between it and the next key: half a line of the card's text, its
    /// height and leading
    var stackedLineSpacing: CGFloat {
        let font = ILFont.cardFont(size: fontSize)
        return ((font.ascender - font.descender + font.leading + keyValueLeading) / 2).rounded()
    }

    /// the width around the card's text, its insets and its lines' padding
    private var textInsets: CGFloat {
#if canImport(AppKit)
        textContainerInset.width * 2 + (textContainer?.lineFragmentPadding ?? 0) * 2
#else
        textContainerInset.left + textContainerInset.right + textContainer.lineFragmentPadding * 2
#endif
    }

    /// lay the text out at least its `minimumTextWidth`, and tell whoever sizes the card when its `minimumCardWidth` has
    /// changed, so it's measured again
    private func noteMinimumWidth() {
        fitTextContainer()
        let minimum = minimumCardWidth
        guard minimum != laidOutMinimumWidth else { return }
        laidOutMinimumWidth = minimum
        DispatchQueue.main.async { [weak self] in
            self?.invalidateIntrinsicContentSize()
        }
    }
    /// the room left of a key in its column
    static let keyPadding: CGFloat = 4

    /// the card's paragraphs in its columns, each without its line's end, and its columns' box
    private func columnParagraphs() -> [(range: NSRange, box: CardColumnsBox)] {
        let text = storage.string as NSString
        var paragraphs: [(NSRange, CardColumnsBox)] = []
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: [.byParagraphs, .substringNotRequired]) { _, paragraph, enclosing, _ in
            guard enclosing.length > 0,
                  let style = self.storage.attribute(.paragraphStyle, at: enclosing.location, effectiveRange: nil) as? NSParagraphStyle,
                  let box = self.columnStyles.object(forKey: style) else { return }
            paragraphs.append((paragraph, box))
        }
        return paragraphs
    }

    /// the range of the key in the `\tkey\tvalue`
    /// @param paragraph provided, between its first and second tabs
    private func keyRange(in paragraph: NSRange) -> NSRange? {
        let text = storage.string as NSString
        guard paragraph.length > 1, NSMaxRange(paragraph) <= text.length, text.character(at: paragraph.location) == 9 else { return nil }
        let start = paragraph.location + 1
        let end = text.range(of: "\t", range: NSRange(location: start, length: NSMaxRange(paragraph) - start)).location
        guard end != NSNotFound else { return nil }
        return NSRange(location: start, length: end - start)
    }

    /// the gap after the key's column, between its edge and the next column's, or an em
    private func keyGap(_ edges: [CGFloat]) -> CGFloat {
        edges.count > 1 ? edges[1] - edges[0] : fontSize
    }

    /// lay out the `.keyValue` lines, side by side in a card at least `stackingRatio` times as wide as their key's column,
    /// stacked in a narrower one
    private func layOutKeyValues() {
        let paragraphs = columnParagraphs().filter { $0.box.layout == .keyValue && $0.box.form != .broken }
        noteMinimumWidth()
        guard !paragraphs.isEmpty else { return }
        showKeys()
        let text = storage.string as NSString
        var joined: [JoinedStyle: NSParagraphStyle] = [:]
        var stacked: [StackedStyle: NSParagraphStyle] = [:]
        func isKeyless(_ paragraph: NSRange) -> Bool { keyRange(in: paragraph)?.length == 0 }
        for (index, (paragraph, box)) in paragraphs.enumerated() {
            guard let key = columnEdges(box.columns).first, key > 0 else { continue }
            let line = text.paragraphRange(for: paragraph)
            let current = storage.attribute(.paragraphStyle, at: line.location, effectiveRange: nil) as? NSParagraphStyle
            let style: NSParagraphStyle
            if isStacking(key: key), keyRange(in: paragraph) != nil { // a line that's a key and value
                // half an empty line between it and the next key and value, but not one without a key, another of its values,
                // or the end of the lines, e.g. the empty line for a new one
                let next = paragraphs.dropFirst(index + 1).first
                let spaced = next.map { NSMaxRange(line) == $0.range.location && (keyRange(in: $0.range)?.length ?? 0) > 0 } ?? false
                let indented = controlLocations.contains { NSLocationInRange($0, line) }
                let target = StackedStyle(columns: box.columns, spaced: spaced, keyless: isKeyless(paragraph), indented: indented)
                style = stacked[target] ?? stackedStyle(box.columns, spaced: target.spaced, keyless: target.keyless, indented: indented)
                stacked[target] = style
            } else {
                // a line that can't be edited, e.g. a link with its title, is one line, truncated, so its control's on it
                let truncates = storage.attribute(.cardReadOnly, at: line.location, effectiveRange: nil) != nil
                let target = JoinedStyle(columns: box.columns, truncates: truncates)
                style = joined[target] ?? joinedStyle(box.columns, truncates: truncates)
                joined[target] = style
            }
            guard current != style else { continue }
            storage.addAttribute(.paragraphStyle, value: style, range: line)
            restyledKeys = true
        }
    }

    /// a side by side `.keyValue` line's style: its columns, and whether it's truncated to one line
    private struct JoinedStyle: Hashable {
        let columns: [CardColumn]
        let truncates: Bool
    }

    /// a paragraph style for a `.keyValue` line side by side, its value wrapping across the card, or when it
    /// @param truncates, on one line, truncated at its end
    private func joinedStyle(_ columns: [CardColumn], truncates: Bool) -> NSParagraphStyle {
        let style = paragraphStyle(columns: columns, layout: .keyValue)
        guard truncates else { return style }
        let truncated = style.mutableCopy() as! NSMutableParagraphStyle
        truncated.lineBreakMode = .byTruncatingTail
        columnStyles.setObject(CardColumnsBox(columns, layout: .keyValue, form: .joined), forKey: truncated)
        return truncated
    }

    /// a stacked `.keyValue` line's style: its columns, whether it has half an empty line after it, and whether it has a key
    private struct StackedStyle: Hashable {
        let columns: [CardColumn]
        let spaced: Bool
        let keyless: Bool
        let indented: Bool
    }

    /// a paragraph style for a `.keyValue` line in the
    /// @param columns provided, stacked: the key on its line from the card's leading edge and the value on the next, a
    /// line with columns after its value's, e.g. a count then its value, starting the next line with the count, its later
    /// columns at their places from the key's edge; then when it's
    /// @param spaced half an empty line before the next key. A line
    /// @param keyless, with an empty key, has no key's line, e.g. another of the values of the key on the line above. A value
    /// @param indented has the room for its control before it, otherwise it's from the leading edge
    private func stackedStyle(_ columns: [CardColumn], spaced: Bool = true, keyless: Bool = false, indented: Bool = false) -> NSParagraphStyle {
        let edges = columnEdges(columns)
        let key = edges.first ?? 0
        let style = NSMutableParagraphStyle()
        style.tabStops = zip(columns, edges).dropFirst(2).map { column, edge in
            if case .right = column {
                return NSTextTab(textAlignment: .right, location: edge - key)
            }
            return NSTextTab(textAlignment: .left, location: edge - key)
        }
        // a control's room before the value: the control from the leading edge, its spacing, then the value
        style.headIndent = columns.count > 2 || !indented ? 0 : CardDropDowns.size.width + CardDropDowns.spacing
        style.firstLineHeadIndent = keyless ? style.headIndent : 0
        style.lineBreakMode = .byWordWrapping
        style.lineSpacing = keyValueLeading
        style.paragraphSpacing = spaced ? stackedLineSpacing : 0 // TextKit 2 puts the line spacing above the next line too
        columnStyles.setObject(CardColumnsBox(columns, layout: .keyValue, form: .stacked), forKey: style)
        return style
    }

    /// @returns the paragraph of the card's text in the
    /// @param range provided, a `.keyValue` line, as the card shows it, or nil to show it as it is: a key wider than its
    /// column truncated in the middle, an ellipsis then zero width spaces, and when it's stacked, the tab before the key a
    /// zero width space and the one after it a line separator. It's the same length as the text, so the selection and
    /// edits are where they are in the text, which keeps the whole key
    public func shownParagraph(_ range: NSRange) -> NSTextParagraph? {
        let storage = storage
        guard range.length > 2, NSMaxRange(range) <= storage.length,
              let style = storage.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle,
              let box = columnStyles.object(forKey: style), box.layout == .keyValue, box.form != .broken,
              let key = keyRange(in: range) else { return nil }
        var shown: NSMutableAttributedString?
        func showing() -> NSMutableAttributedString {
            if let shown { return shown }
            let made = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: range))
            shown = made
            return made
        }
        if let truncation = keyTruncation(key, width: keyWidth(box) - Self.keyPadding) {
            let hidden = String(repeating: "\u{200B}", count: truncation.length - 1) // zero width, one for each
            showing().replaceCharacters(in: NSRange(location: key.location - range.location + truncation.location, length: truncation.length),
                                        with: "…" + hidden)
        }
        if box.form == .stacked { // the key on its line, unless it's empty, then the value's line
            showing().replaceCharacters(in: NSRange(location: key.location - 1 - range.location, length: 1), with: "\u{200B}")
            showing().replaceCharacters(in: NSRange(location: NSMaxRange(key) - range.location, length: 1),
                                        with: key.length == 0 ? "\u{200B}" : "\u{2028}")
        }
        return shown.map { NSTextParagraph(attributedString: $0) }
    }

    /// @returns the width a key of a line in the
    /// @param box of its columns has: its column's beside its value, or the card's text's when it's stacked, on a line
    /// of its own
    private func keyWidth(_ box: CardColumnsBox) -> CGFloat {
        box.form == .stacked ? textWidth : columnEdges(box.columns).first ?? 0
    }

    /// @returns whether the card shows the key of the `.keyValue` line at the
    /// @param location provided truncated, wider than its column
    public func isKeyTruncated(at location: Int) -> Bool {
        guard storage.length > 0 else { return false }
        let line = (storage.string as NSString).paragraphRange(for: NSRange(location: min(max(location, 0), storage.length - 1), length: 0))
        guard let style = storage.attribute(.paragraphStyle, at: line.location, effectiveRange: nil) as? NSParagraphStyle,
              let box = columnStyles.object(forKey: style), box.layout == .keyValue,
              let key = keyRange(in: line) else { return false }
        return keyTruncation(key, width: keyWidth(box) - Self.keyPadding) != nil
    }

    /// @returns the middle of the
    /// @param key range provided which the card shows as an ellipsis, relative to the key, so it fits the
    /// @param width provided, as `truncatingMiddle` truncates it, or nil when it fits
    private func keyTruncation(_ key: NSRange, width: CGFloat) -> NSRange? {
        guard key.length > 2, width > 0 else { return nil }
        let string = (storage.string as NSString).substring(with: key)
        guard !string.contains("\u{FFFC}") else { return nil }
        let fitted = Self.truncatingMiddle(string, attributes: storage.attributes(at: key.location, effectiveRange: nil), toFit: width)
        guard fitted != string else { return nil }
        let characters = Array(string)
        let kept = fitted.count - 1
        let head = String(characters.prefix((kept + 1) / 2)).utf16.count
        let tail = String(characters.suffix(kept - (kept + 1) / 2)).utf16.count
        let middle = key.length - head - tail
        return middle > 0 ? NSRange(location: head, length: middle) : nil
    }

    /// shows the card's `.keyValue` lines, see `shownParagraph(_:)`
    private var shownKeys: CardShownKeys?

    // MARK: - Resizing the Key Column

    /// posted with the card as its object as its key column's dragged, before it moves, e.g. to hide the controls in its
    /// gaps, which don't follow it
    public static let keyColumnDragWillBegin = Notification.Name("CardTextViewKeyColumnDragWillBegin")
    /// posted with the card as its object when its key column's been dragged, and its lines laid out again
    public static let keyColumnDragDidEnd = Notification.Name("CardTextViewKeyColumnDragDidEnd")
    /// posted with the card as its object after its `.keyValue` lines are laid out again, stacked or side by side, or with
    /// their key column resized, e.g. to move the controls beside their values
    public static let keyValueLinesDidChange = Notification.Name("CardTextViewKeyValueLinesDidChange")

    /// called with the width of the `.keyValue` lines' key column when it's dragged to a new one, at the card's font size,
    /// e.g. to keep it for the cards made after
    public var onKeyColumnResize: ((CGFloat) -> Void)?

    /// the width of the key column of the card's `.keyValue` lines, nil if it has none
    public var keyColumnWidth: CGFloat? {
        columnParagraphs().first { $0.box.layout == .keyValue }.flatMap { columnEdges($0.box.columns).first }
            ?? styleStack.lazy.compactMap { self.columnStyles.object(forKey: $0) }.first { $0.layout == .keyValue }
                .flatMap { self.columnEdges($0.columns).first }
    }

    /// the narrowest a key column's dragged to, in ems of the card's font size
    static let narrowestKeyColumn: CGFloat = 2

    /// lay the card's `.keyValue` lines, and the ones appended after, out again with their key column the
    /// @param width provided, in points
    public func resizeKeyColumn(to width: CGFloat) {
        func resized(_ columns: [CardColumn]) -> [CardColumn] {
            guard let first = columns.first else { return columns }
            switch first {
            case .right: return [.right(.points(width))] + columns.dropFirst()
            case .left: return [.left(.points(width))] + columns.dropFirst()
            }
        }
        var styles: [CardColumnsBox: NSParagraphStyle] = [:]
        func style(for box: CardColumnsBox) -> NSParagraphStyle {
            let target = CardColumnsBox(resized(box.columns), layout: box.layout, form: box.form)
            if let style = styles[target] { return style }
            let style = columnStyle(target.columns, layout: target.layout, form: target.form)
            styles[target] = style
            return style
        }
        let text = storage.string as NSString
        let paragraphs = columnParagraphs().filter { $0.box.layout == .keyValue }
        if !paragraphs.isEmpty {
            storage.beginEditing()
            for (paragraph, box) in paragraphs {
                storage.addAttribute(.paragraphStyle, value: style(for: box), range: text.paragraphRange(for: paragraph))
            }
            storage.endEditing()
        }
        for (index, graph) in styleStack.enumerated() {
            if let box = columnStyles.object(forKey: graph), box.layout == .keyValue {
                styleStack[index] = style(for: box)
            }
        }
        setKeysNeedFitting() // stacked or side by side, and the keys truncated, at the new width
    }

    /// @returns the columns and key column width of the side by side `.keyValue` line whose gap between its key and its
    /// value is at the
    /// @param point provided, in the card's coordinates, on the line's first line, or nil: a line that's a key and a value,
    /// not e.g. an empty one for a new one, and not over a control in the gap, e.g. a drop-down, which has its own clicks
    func keyValueGap(at point: CGPoint) -> (columns: [CardColumn], key: CGFloat)? {
        guard let manager = textLayoutManager, let content = manager.textContentManager else { return nil }
#if canImport(AppKit)
        let controls = subviews.filter { $0 is NSControl }
#else
        let controls = subviews.filter { $0 is UIControl }
#endif
        if controls.contains(where: { !$0.isHidden && $0.frame.contains(point) }) {
            return nil
        }
#if canImport(AppKit)
        let origin = textContainerOrigin
        let padding = textContainer?.lineFragmentPadding ?? 0
#else
        let origin = CGPoint(x: textContainerInset.left, y: textContainerInset.top)
        let padding = textContainer.lineFragmentPadding
#endif
        let inText = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
        guard let fragment = manager.textLayoutFragment(for: inText),
              let line = fragment.textLineFragments.first,
              inText.y < fragment.layoutFragmentFrame.minY + line.typographicBounds.maxY else { return nil } // its first line
        let start = content.offset(from: content.documentRange.location, to: fragment.rangeInElement.location)
        guard start < storage.length,
              let style = storage.attribute(.paragraphStyle, at: start, effectiveRange: nil) as? NSParagraphStyle,
              let box = columnStyles.object(forKey: style), box.layout == .keyValue, box.form == .joined,
              keyRange(in: (storage.string as NSString).paragraphRange(for: NSRange(location: start, length: 0))) != nil else { return nil }
        let edges = columnEdges(box.columns)
        guard let key = edges.first, let value = edges.last, edges.count > 1 else { return nil }
        let x = inText.x - padding
        return x >= key - 2 && x <= value ? (box.columns, key) : nil
    }

    /// the card's TextKit 2 content storage, if it has one
    private var contentStorage: NSTextContentStorage? {
#if canImport(AppKit)
        textContentStorage
#else
        textLayoutManager?.textContentManager as? NSTextContentStorage
#endif
    }

    /// show the `.keyValue` lines as the content storage's delegate, unless it has one already, and show its paragraphs
    /// again, in the storage's editing
    private func showKeys() {
        guard shownKeys == nil, let content = contentStorage, content.delegate == nil else { return }
        let shower = CardShownKeys()
        shower.card = self
        content.delegate = shower
        shownKeys = shower
        storage.edited(.editedAttributes, range: NSRange(location: 0, length: storage.length), changeInLength: 0)
    }

    /// the edges of the columns, from the card's leading edge, at its width
    private func columnEdges(_ columns: [CardColumn]) -> [CGFloat] {
        var edge: CGFloat = 0
        return columns.map { column in
            let width: CGFloat = switch column.width {
            case .points(let points): points
            case .fraction(let fraction): textWidth * fraction
            }
            edge += width
            return edge
        }
    }

    /// @returns the paragraph style of the
    /// @param columns provided, laid out as the
    /// @param layout provided, in the
    /// @param form provided: side by side, broken by a line break, or stacked
    private func columnStyle(_ columns: [CardColumn], layout: CardColumnLayout, form: CardColumnsForm) -> NSParagraphStyle {
        switch form {
        case .joined: paragraphStyle(columns: columns, layout: layout)
        case .broken: brokenStyle(columns, from: paragraphStyle(columns: columns, layout: layout))
        case .stacked: stackedStyle(columns)
        }
    }

    /// a paragraph style for the columns' keys and values on lines of their own, the value indented under its key
    private func brokenStyle(_ columns: [CardColumn], from style: NSParagraphStyle) -> NSParagraphStyle {
        let broken = NSMutableParagraphStyle()
        broken.setParagraphStyle(style)
        broken.tabStops = []
        broken.firstLineHeadIndent = 0
        broken.headIndent = fontSize
        columnStyles.setObject(CardColumnsBox(columns, layout: .table, form: .broken), forKey: broken) // laid out again at a new width
        return broken
    }

    /// break the keys and their values onto lines of their own in a narrow card, `key⏎value`, the line break marked, and join them
    /// again as `\tkey\tvalue` when the card is wider, in the storage's editing
    private func breakOrJoinKeys() {
        let storage = storage
        let text = storage.string as NSString
        var paragraphs: [NSRange] = []
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: [.byParagraphs, .substringNotRequired]) { _, paragraph, _, _ in
            paragraphs.append(paragraph)
        }
        var broken: [[CardColumn]: NSParagraphStyle] = [:]
        var joined: [[CardColumn]: NSParagraphStyle] = [:]
        for paragraph in paragraphs.reversed() where paragraph.length > 1 { // from the end, so the earlier ranges stay put
            guard let style = storage.attribute(.paragraphStyle, at: paragraph.location, effectiveRange: nil) as? NSParagraphStyle,
                  let box = columnStyles.object(forKey: style), box.layout == .table, let first = box.columns.first,
                  case .right = first else { continue }
            let columns = box.columns
            let edges = columnEdges(columns)
            let em = fontSize
            let narrow = edges[0] < CardTextView.narrowestKey * em || textWidth - (edges.last ?? 0) < CardTextView.narrowestValue * em
            var lineBreak: Int?
            storage.enumerateAttribute(.cardKeyBreak, in: paragraph) { value, range, stop in
                if value != nil {
                    lineBreak = range.location
                    stop.pointee = true
                }
            }
            let current = storage.string as NSString
            if let lineBreak {
                let whole = NSRange(location: paragraph.location, length: lineBreak + 1 - paragraph.location)
                if narrow { // stays broken, in the broken style, which the card's width reset
                    let brokenStyle = broken[columns] ?? brokenStyle(columns, from: style)
                    broken[columns] = brokenStyle
                    storage.addAttribute(.paragraphStyle, value: brokenStyle, range: current.paragraphRange(for: whole))
                    continue
                }
                var attributes = storage.attributes(at: lineBreak, effectiveRange: nil) // join: the line break a tab again, and a tab before the key
                attributes[.cardKeyBreak] = nil
                storage.replaceCharacters(in: NSRange(location: lineBreak, length: 1), with: NSAttributedString(string: "\t", attributes: attributes))
                storage.insert(NSAttributedString(string: "\t", attributes: attributes), at: paragraph.location)
                let joinedStyle = joined[columns] ?? paragraphStyle(columns: columns)
                joined[columns] = joinedStyle
                storage.addAttribute(.paragraphStyle, value: joinedStyle, range: (storage.string as NSString).paragraphRange(for: NSRange(location: paragraph.location, length: 0)))
                continue
            }
            guard narrow, paragraph.length > 2, current.character(at: paragraph.location) == 9 else { continue }
            let start = paragraph.location + 1
            let end = current.range(of: "\t", range: NSRange(location: start, length: NSMaxRange(paragraph) - start)).location
            guard end != NSNotFound, end > start, !current.substring(with: NSRange(location: start, length: end - start)).contains("\u{FFFC}") else { continue }
            // break: the tab after the key a line break, the whole key, and no tab before it
            var breakAttributes = storage.attributes(at: end, effectiveRange: nil)
            breakAttributes[.cardKeyBreak] = true
            storage.replaceCharacters(in: NSRange(location: end, length: 1), with: NSAttributedString(string: "\u{2028}", attributes: breakAttributes))
            var keyAttributes = storage.attributes(at: start, effectiveRange: nil)
            if let key = keyAttributes[.cardFullKey] as? String {
                keyAttributes[.cardFullKey] = nil
#if canImport(AppKit)
                keyAttributes[.toolTip] = nil
#endif
                storage.replaceCharacters(in: NSRange(location: start, length: end - start), with: NSAttributedString(string: key, attributes: keyAttributes))
            }
            storage.deleteCharacters(in: NSRange(location: paragraph.location, length: 1))
            let brokenStyle = broken[columns] ?? brokenStyle(columns, from: style)
            broken[columns] = brokenStyle
            storage.addAttribute(.paragraphStyle, value: brokenStyle, range: (storage.string as NSString).paragraphRange(for: NSRange(location: paragraph.location, length: 0)))
        }
    }

    /// truncate the keys wider than their columns, in the storage's editing
    private func truncateKeys() {
        let storage = storage
        let columnStyles = columnStyles
        let text = storage.string as NSString
        let tab = unichar(9)
        var edits: [(range: NSRange, key: NSAttributedString)] = []
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: [.byParagraphs, .substringNotRequired]) { _, paragraph, _, _ in
            guard paragraph.length > 2, text.character(at: paragraph.location) == tab,
                  let style = storage.attribute(.paragraphStyle, at: paragraph.location, effectiveRange: nil) as? NSParagraphStyle,
                  columnStyles.object(forKey: style)?.layout == .table, // the card's columns, not a Markdown table's
                  let column = style.tabStops.first, column.alignment == .right else { return }
            let start = paragraph.location + 1
            let end = text.range(of: "\t", range: NSRange(location: start, length: NSMaxRange(paragraph) - start)).location
            guard end != NSNotFound, end > start else { return }
            let range = NSRange(location: start, length: end - start)
            let shown = text.substring(with: range)
            guard !shown.contains("\u{FFFC}") else { return } // an image or a view, not a key
            var attributes = storage.attributes(at: start, effectiveRange: nil)
            let key = attributes[.cardFullKey] as? String ?? shown
            attributes[.cardFullKey] = nil
#if canImport(AppKit)
            attributes[.toolTip] = nil
#endif
            let fitted = CardTextView.truncatingMiddle(key, attributes: attributes, toFit: column.location - 4) // a little space before the column's edge
            guard fitted != shown else { return }
            if fitted != key {
                attributes[.cardFullKey] = key
#if canImport(AppKit)
                attributes[.toolTip] = key
#endif
            }
            edits.append((range, NSAttributedString(string: fitted, attributes: attributes)))
        }
        for edit in edits.reversed() {
            storage.replaceCharacters(in: edit.range, with: edit.key)
        }
    }

    /// @returns the string, or its start and end with an ellipsis between them, as much of it as fits the width in the attributes
    static func truncatingMiddle(_ string: String, attributes: [NSAttributedString.Key: Any], toFit width: CGFloat) -> String {
        var measured = attributes
        measured[.paragraphStyle] = nil
        func fits(_ text: String) -> Bool {
            NSAttributedString(string: text, attributes: measured).size().width <= width
        }
        guard width > 0, !fits(string) else { return string }
        let characters = Array(string)
        func kept(_ count: Int) -> String {
            let head = (count + 1) / 2
            return String(characters.prefix(head)) + "…" + String(characters.suffix(count - head))
        }
        var low = 0, high = characters.count - 1 // the characters kept, the most which fit
        while low < high {
            let middle = (low + high + 1) / 2
            if fits(kept(middle)) { low = middle } else { high = middle - 1 }
        }
        return kept(low)
    }

    /// the width of the text, inside the text container's insets and padding, the columns are fractions of it
    /// at least `minimumTextWidth`, which a narrower card clips
    public var textWidth: CGFloat {
        max(frame.width - textInsets, minimumTextWidth)
    }

    /// the narrowest the card's text is laid out: `narrowestRatio` times the key column of its `.keyValue` lines, those in
    /// points, or nothing. A narrower card clips its text, which doesn't compress any further
    public var minimumTextWidth: CGFloat {
        let key = columnParagraphs().filter { $0.box.layout == .keyValue }.compactMap { paragraph -> CGFloat? in
            guard case .points(let points)? = paragraph.box.columns.first?.width else { return nil }
            return points
        }.max() ?? 0
        return (Self.narrowestRatio * key).rounded(.up)
    }

    /// the text container as wide as the card's text, `textWidth`, with its padding, which may be wider than the card
    /// while it's clipped, narrower than its minimum; otherwise the container tracks the card's width, as a text view's
    /// does, which an iOS text view that doesn't scroll sizes itself and finds its insertion point by
    private func fitTextContainer() {
#if canImport(AppKit)
        guard let container = textContainer else { return }
#else
        let container = textContainer
#endif
        let isClipped = minimumTextWidth > frame.width - textInsets
        if container.widthTracksTextView != !isClipped {
            container.widthTracksTextView = !isClipped
        }
        let width = textWidth + container.lineFragmentPadding * 2
        if isClipped, container.size.width != width {
            container.size = CGSize(width: width, height: container.size.height)
        }
    }

    /// the columns and tables are fractions of the card's width, lay them out again when it changes
    private func layoutWidth() {
        let width = textWidth
        guard width > 0, abs(width - laidOutWidth) >= 0.5 else {
            return
        }
        let storage = storage
        var changes: [(NSRange, NSParagraphStyle)] = []
        var styles: [CardColumnsBox: NSParagraphStyle] = [:] // one new style for each set of columns, layout and form
        func style(for box: CardColumnsBox) -> NSParagraphStyle {
            if let style = styles[box] { return style }
            let style = box.form == .broken ? paragraphStyle(columns: box.columns, layout: box.layout) // broken again as the keys are fitted
                                            : columnStyle(box.columns, layout: box.layout, form: box.form)
            styles[box] = style
            return style
        }
        storage.enumerateAttributes(in: NSRange(location: 0, length: storage.length)) { attributes, range, _ in
            if let block = attributes[.cardBlock] as? CardBlock, case .tableRow(_, let alignments) = block,
               let graph = attributes[.paragraphStyle] as? NSParagraphStyle {
                changes.append((range, CardMarkdown.tableStyle(alignments, width: width, paragraph: graph)))
            }
            else if let graph = attributes[.paragraphStyle] as? NSParagraphStyle, let box = columnStyles.object(forKey: graph) {
                changes.append((range, style(for: box)))
            }
        }
        storage.beginEditing()
        for (range, style) in changes {
            storage.addAttribute(.paragraphStyle, value: style, range: range)
        }
        storage.endEditing()
        for (index, graph) in styleStack.enumerated() { // and the styles of what's appended next
            if let box = columnStyles.object(forKey: graph) {
                styleStack[index] = style(for: box)
            }
        }
        laidOutWidth = width
        setKeysNeedFitting() // the columns moved
    }

    // MARK: - Style Stack

    /// the top style on the style stack, or the default paragraph style if the stack is empty
    public var topStyle: NSParagraphStyle {
        styleStack.first ?? .default
    }

    /// push a new style on to the stack, making it the top style
    /// @returns the number of styles on the stack
    @discardableResult
    @objc(pushStyle:)
    public func push(_ style: NSParagraphStyle) -> Int {
        styleStack.insert(style, at: 0)
        return styleStack.count
    }

    /// pop the top style off the stack
    /// @returns the style that was last pushed onto the stack, or nil if the stack is empty
    @discardableResult
    public func popStyle() -> NSParagraphStyle? {
        styleStack.isEmpty ? nil : styleStack.removeFirst()
    }

    // MARK: - Columns

    /// @returns a paragraph style with the
    /// @param columns provided as tab stops, e.g. `[.right(.fraction(0.33)), .left(.points(5))]` is a right tab
    /// a third of the way across the card, and a left tab five points to the right of that
    /// laid out as the
    /// @param layout provided, a table by default
    public func paragraphStyle(columns: [CardColumn], layout: CardColumnLayout = .table) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        var edge: CGFloat = 0
        style.tabStops = columns.map { column in
            let width: CGFloat = switch column.width {
            case .points(let points): points
            case .fraction(let fraction): textWidth * fraction
            }
            edge += width
            if case .right = column {
                return NSTextTab(textAlignment: .right, location: edge)
            }
            return NSTextTab(textAlignment: .left, location: edge)
        }
        style.firstLineHeadIndent = 0
        switch layout {
        case .table:
            style.lineBreakMode = .byCharWrapping
            style.headIndent = edge
        case .keyValue: // values are text, not a column's cells, wrapping across the card, with room between the lines
            style.lineBreakMode = .byWordWrapping
            style.headIndent = 0
            style.lineSpacing = keyValueLeading
        }
        columnStyles.setObject(CardColumnsBox(columns, layout: layout, form: .joined), forKey: style)
        laidOutWidth = textWidth
        return style
    }

    /// push the style for the
    /// @param columns provided onto the style stack, text appended after uses the columns until it's popped
    /// @returns the number of styles on the stack
    @discardableResult
    public func pushColumns(_ columns: [CardColumn], layout: CardColumnLayout = .table) -> Int {
        push(paragraphStyle(columns: columns, layout: layout))
    }

    /// replace the styles on the stack with the style for the
    /// @param columns provided, for cards which change columns between sections
    public func useColumns(_ columns: [CardColumn], layout: CardColumnLayout = .table) {
        styleStack.removeAll()
        pushColumns(columns, layout: layout)
    }

    /// push columns in the `NSNumber` encoding of `CardColumn(_:)`
    @discardableResult
    @objc(pushColumns:)
    public func pushColumnWidths(_ widths: [NSNumber]) -> Int {
        pushColumns(widths.map { CardColumn($0.doubleValue) })
    }

    /// use columns in the `NSNumber` encoding of `CardColumn(_:)`
    @objc(useColumns:)
    public func useColumnWidths(_ widths: [NSNumber]) {
        useColumns(widths.map { CardColumn($0.doubleValue) })
    }

    // MARK: - Text

    /// append the
    /// @param string provided in the
    /// @param style provided, at the card's font size in its top style
    @discardableResult
    @objc(appendString:style:)
    public func append(_ string: String, style: CardStyle = .text) -> NSAttributedString {
        storage.append(string, style: style, fontSize: fontSize, paragraph: topStyle)
    }

    @discardableResult
    @objc(appendLink:text:)
    public func appendLink(_ url: URL, text: String? = nil) -> NSAttributedString {
        storage.appendLink(url, text: text, fontSize: fontSize, paragraph: topStyle)
    }

    @discardableResult
    public func appendNewline() -> NSAttributedString {
        storage.appendNewline(fontSize: fontSize, paragraph: topStyle)
    }

    /// start a new line, unless the card is empty or already ends with a line break, e.g. a rule's, so a row which
    /// starts its own line doesn't leave a blank one after a rule or a row which ended its line
    @objc public func startLine() {
        storage.startLine(fontSize: fontSize, paragraph: topStyle)
    }

    @discardableResult
    public func appendTab() -> NSAttributedString {
        storage.appendTab(fontSize: fontSize, paragraph: topStyle)
    }

    /// append the
    /// @param string provided as it is, in its own attributes
    @discardableResult
    @objc(appendAttributedString:)
    public func appendAttributed(_ string: NSAttributedString) -> NSAttributedString {
        storage.append(string)
        return string
    }

    /// append a section's
    /// @param title as a subheader, on a new line, with a rule under it
    @discardableResult
    @objc(appendSection:)
    public func appendSection(_ title: String) -> NSAttributedString {
        appendSection(title, image: nil)
    }

    /// append a section's
    /// @param title as a subheader, on a new line, after a small
    /// @param image if there is one, as an action has, with a rule under it
    @discardableResult
    @objc(appendSection:image:)
    public func appendSection(_ title: String, image: ILImage?) -> NSAttributedString {
        let start = storage.length
        appendNewline()
        if let image {
            storage.appendAttachment(CardImageAttachment(image: image, maxWidth: fontSize), style: .subheader, fontSize: fontSize,
                                     paragraph: topStyle) // centered on the title's x height
            append(" ")
        }
        append(title, style: .subheader)
        appendRule()
        return storage.attributedSubstring(from: NSRange(location: start, length: storage.length - start))
    }

    /// append a section's
    /// @param title as a subheader, on a new line, after a small
    /// @param image if there is one, both with the
    /// @param attributes provided, e.g. the `sectionAttributes` of an action, with a rule under it
    @discardableResult
    public func appendSection(_ title: String, image: ILImage?, attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
        storage.appendSection(title, image: image, attributes: attributes, fontSize: fontSize, paragraph: topStyle, metrics: ruleMetrics)
    }

    /// @returns the attributes of text in the
    /// @param style provided, at the
    /// @param size provided or the card's font size, in the
    /// @param paragraph style provided or the card's top style
    public func attributes(_ style: CardStyle, size: CGFloat? = nil, paragraph: NSParagraphStyle? = nil) -> [NSAttributedString.Key: Any] {
        style.attributes(fontSize: size ?? fontSize, paragraph: paragraph ?? topStyle)
    }

    /// the width of the card for scaling its images, a new card's frame can be empty before it's laid out
    /// and an image scaled to no width can't be drawn, so it's 320 points until the card has a width
    public var safeContentWidth: CGFloat {
        frame.width > 0 ? frame.width : 320
    }

    // MARK: - Rules

    /// append a rule across the card, in the
    /// @param color provided or the pale text color, at the
    /// @param width provided, with the card's `ruleMetrics`, in a paragraph of its own ended by its newline,
    /// so what's appended next starts on the line below it
    @discardableResult
    @objc(appendRuleWithColor:width:)
    public func appendRule(color: ILColor? = nil, width: CGFloat = 1) -> NSAttributedString {
        storage.appendRule(color: color, width: width, fontSize: fontSize, paragraph: topStyle, metrics: ruleMetrics)
    }

    // MARK: - Attachments

    /// append an
    /// @param image centered on the card, from the
    /// @param source URL if it has one, so it's written out as Markdown
    @discardableResult
    @objc(appendImage:source:)
    public func appendImage(_ image: ILImage, source: URL? = nil) -> NSAttributedString {
        storage.appendImage(image, source: source, fontSize: fontSize, paragraph: topStyle)
    }

    /// append a button with the
    /// @param title and
    /// @param image provided, which performs the
    /// @param action when it's pressed
    @discardableResult
    @objc(appendButton:image:action:)
    public func appendButton(_ title: String, image: ILImage? = nil, action: @escaping @MainActor () -> Void) -> NSAttributedString {
        storage.appendButton(title, image: image, fontSize: fontSize, paragraph: topStyle, action: action)
    }

    /// append a button with the
    /// @param title provided, which opens the
    /// @param url when it's pressed
    @discardableResult
    @objc(appendButton:url:)
    public func appendButton(_ title: String, url: URL) -> NSAttributedString {
        storage.appendButton(title, url: url, fontSize: fontSize, paragraph: topStyle)
    }

    /// embed a
    /// @param view in the card, at the
    /// @param size provided or its fitting size if it's zero
    @discardableResult
    @objc(appendView:size:)
    public func appendView(_ view: ILView, size: CGSize = .zero) -> NSAttributedString {
        storage.appendView(view, size: size, fontSize: fontSize, paragraph: topStyle)
    }

    /// embed a SwiftUI
    /// @param view in the card, at the
    /// @param size provided or its ideal size
    @discardableResult
    public func appendView(_ view: some View, size: CGSize? = nil) -> NSAttributedString {
        storage.appendView(view, size: size, fontSize: fontSize, paragraph: topStyle)
    }

    // MARK: - Actions

    /// the actions of the card's text, by the identifiers in their `.cardAction` attributes
    private var actions: [String: @MainActor () -> Void] = [:]

    /// append text which performs an
    /// @param action when it's clicked or tapped: a small
    /// @param image if there is one, then the text appended by the
    /// @param content closure provided
    /// @returns the text appended
    @discardableResult
    public func appendAction(image: ILImage? = nil, _ content: () -> Void, action: @escaping @MainActor () -> Void) -> NSAttributedString {
        let start = storage.length
        if let image {
            storage.appendAttachment(CardImageAttachment(image: image, maxWidth: fontSize), fontSize: fontSize, paragraph: topStyle)
            append(" ")
        }
        content()
        let range = NSRange(location: start, length: storage.length - start)
        storage.addAttributes(actionAttributes(action), range: range)
        return storage.attributedSubstring(from: range)
    }

    /// @returns the attributes of text which performs an
    /// @param action when it's clicked or tapped, for text built apart from the card, e.g. to fulfill a promise
    public func actionAttributes(_ action: @escaping @MainActor () -> Void) -> [NSAttributedString.Key: Any] {
        let identifier = UUID().uuidString
        actions[identifier] = action
        var attributes: [NSAttributedString.Key: Any] = [.cardAction: identifier]
#if canImport(AppKit)
        attributes[.cursor] = NSCursor.pointingHand
#endif
        return attributes
    }

    // MARK: - Anchors

    /// the anchor whose text is highlighted, see `highlightAnchor(_:)`
    public private(set) var highlightedAnchor: String?

    /// append the text appended by the
    /// @param content closure provided as the anchor with the
    /// @param name provided, which `#name` links in the card and `scrollToAnchor(_:)` scroll to
    /// @returns the text appended
    @discardableResult
    public func appendAnchor(_ name: String, _ content: () -> Void) -> NSAttributedString {
        let start = storage.length
        content()
        let range = NSRange(location: start, length: storage.length - start)
        storage.addAttribute(.cardAnchor, value: name, range: range)
        return storage.attributedSubstring(from: range)
    }

    /// @returns the range of the anchor with the
    /// @param name provided, from the start of its first run to the end of its last, or nil if there isn't one
    public func anchorRange(_ name: String) -> NSRange? {
        var found: NSRange?
        storage.enumerateAttribute(.cardAnchor, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard value as? String == name else { return }
            found = found.map { NSUnionRange($0, range) } ?? range
        }
        return found
    }

    /// @returns the name of the anchor a `#name` link at the
    /// @param index provided, or the character before it, goes to, if the card has that anchor
    func anchorLink(at index: Int) -> String? {
        let storage = storage
        for location in [index, index - 1] where location >= 0 && location < storage.length {
            let link = storage.attribute(.link, at: location, effectiveRange: nil)
            guard let string = (link as? URL)?.relativeString ?? link as? String else { continue }
            guard string.hasPrefix("#") else { return nil }
            let name = String(string.dropFirst()).removingPercentEncoding ?? String(string.dropFirst())
            return anchorRange(name) == nil ? nil : name
        }
        return nil
    }

    /// @returns the rect of the anchor with the
    /// @param name provided, in the card's coordinates, or nil if there isn't one
    public func anchorRect(_ name: String) -> CGRect? {
        guard let range = anchorRange(name), let manager = textLayoutManager, let content = manager.textContentManager,
              let start = content.location(content.documentRange.location, offsetBy: range.location),
              let end = content.location(start, offsetBy: range.length),
              let textRange = NSTextRange(location: start, end: end) else { return nil }
        manager.ensureLayout(for: textRange)
        var rect: CGRect?
        manager.enumerateTextSegments(in: textRange, type: .standard, options: []) { _, frame, _, _ in
            rect = rect.map { $0.union(frame) } ?? frame
            return true
        }
#if canImport(AppKit)
        let origin = textContainerOrigin
#else
        let origin = CGPoint(x: textContainerInset.left, y: textContainerInset.top)
#endif
        return rect?.offsetBy(dx: origin.x, dy: origin.y)
    }

    /// scroll the card's enclosing scroll view, or the card when it scrolls itself, so the anchor with the
    /// @param name provided is at the top, as far as it can be
    /// @returns true if there was an anchor to scroll to
    @discardableResult
    public func scrollToAnchor(_ name: String) -> Bool {
        guard let rect = anchorRect(name) else { return false }
#if canImport(AppKit)
        // a rect as tall as the visible part of the scroll view, so the anchor ends up at the top rather than the bottom
        let visible = enclosingScrollView?.contentView.bounds.height ?? rect.height
        scrollToVisible(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: max(rect.height, visible)))
#else
        var scrollView: UIScrollView? = isScrollEnabled ? self : nil
        var ancestor = superview
        while scrollView == nil, let view = ancestor {
            scrollView = view as? UIScrollView
            ancestor = view.superview
        }
        guard let scrollView else { return true }
        let converted = scrollView === self ? rect : convert(rect, to: scrollView)
        let visible = scrollView.bounds.inset(by: scrollView.adjustedContentInset).height
        scrollView.scrollRectToVisible(CGRect(x: converted.minX, y: converted.minY, width: converted.width,
                                              height: max(converted.height, visible)), animated: true)
#endif
        return true
    }

    /// highlight the text of the anchor with the
    /// @param name provided, e.g. the part of the card a link went to, removing the highlight of the one before, nil removes it
    public func highlightAnchor(_ name: String?) {
        if let highlightedAnchor, let range = anchorRange(highlightedAnchor) {
            storage.removeAttribute(.backgroundColor, range: range)
        }
        highlightedAnchor = nil
        guard let name, let range = anchorRange(name) else { return }
        storage.addAttribute(.backgroundColor, value: CardColor.accent.withAlphaComponent(0.15), range: range)
        highlightedAnchor = name
    }

    // MARK: - Spoilers

    /// clicking or tapping a `>!spoiler!<` reveals it, and again hides it, when it's false spoilers stay hidden, e.g. for screenshots
    public var revealsSpoilers = true

    /// the identifiers of the spoilers which are revealed, kept when the card is cleared, so a card which is built again,
    /// e.g. to update its values, shows the spoilers that were revealed
    public var revealedSpoilers: Set<String> = []

    /// append the
    /// @param string provided as a spoiler, hidden until it's clicked or tapped, unless the spoiler with the
    /// @param identifier provided, or its text, was revealed, in the
    /// @param style provided, at the card's font size in its top style
    @discardableResult
    public func appendSpoiler(_ string: String, style: CardStyle = .text, identifier: String? = nil) -> NSAttributedString {
        let start = storage.length
        let spoiler = storage.appendSpoiler(string, style: style, identifier: identifier, fontSize: fontSize, paragraph: topStyle)
        if revealsSpoilers, revealedSpoilers.contains(identifier ?? string) {
            let range = NSRange(location: start, length: spoiler.length)
            storage.setSpoiler(hidden: false, range: range)
            return storage.attributedSubstring(from: range)
        }
        return spoiler
    }

    /// @returns the range of the spoiler at the
    /// @param index provided, or the character before it, nil if there isn't one there
    func spoiler(at index: Int) -> NSRange? {
        let storage = storage
        for location in [index, index - 1] where location >= 0 && location < storage.length {
            var range = NSRange()
            if storage.attribute(.cardSpoiler, at: location, longestEffectiveRange: &range,
                                 in: NSRange(location: 0, length: storage.length)) != nil {
                return range
            }
        }
        return nil
    }

    /// reveal the hidden spoiler, or hide the revealed spoiler, at the
    /// @param index provided
    /// @returns true if there was a spoiler there to reveal or hide
    @discardableResult
    func toggleSpoiler(at index: Int) -> Bool {
        guard revealsSpoilers, let range = spoiler(at: index) else { return false }
        let hidden = storage.attribute(.cardSpoiler, at: range.location, effectiveRange: nil) as? Bool ?? false
        let identifier = storage.attribute(.cardSpoilerIdentifier, at: range.location, effectiveRange: nil) as? String
            ?? (storage.string as NSString).substring(with: range)
        storage.setSpoiler(hidden: !hidden, range: range)
        if hidden {
            revealedSpoilers.insert(identifier)
        }
        else {
            revealedSpoilers.remove(identifier)
        }
        return true
    }

    /// @returns the action of the text at the
    /// @param index provided, or of the character before it, so the end of an action's line performs it too
    func action(at index: Int) -> (@MainActor () -> Void)? {
        let storage = storage
        for location in [index, index - 1] where location >= 0 && location < storage.length {
            if let identifier = storage.attribute(.cardAction, at: location, effectiveRange: nil) as? String {
                return actions[identifier]
            }
        }
        return nil
    }

    // MARK: - Sections

    /// the sections showing that their action was done, by their identifiers
    private var sectionsShowingDone: Set<String> = []

    /// @returns the attributes of a section's header which performs an
    /// @param action with the section's text as RTF when it's clicked or tapped, e.g. to copy it,
    /// then shows it was done, for headers built apart from the card with `appendSection(_:image:attributes:fontSize:paragraph:)`
    public func sectionAttributes(_ action: @escaping @MainActor (_ rtf: Data?) -> Void) -> [NSAttributedString.Key: Any] {
        let identifier = UUID().uuidString
        var attributes = actionAttributes { [weak self] in
            guard let self, let range = sectionRange(identifier) else { return }
            action(Self.rtf(of: storage.attributedSubstring(from: range)))
            showDone(section: identifier)
        }
        attributes[.cardSection] = identifier
        return attributes
    }

    /// @returns the range of the section with the
    /// @param identifier provided: its header, through the line before the next section's header
    func sectionRange(_ identifier: String) -> NSRange? {
        let storage = storage
        var start: Int?
        var end = storage.length
        storage.enumerateAttribute(.cardSection, in: NSRange(location: 0, length: storage.length)) { value, range, stop in
            guard let value = value as? String else { return }
            if value == identifier {
                start = start ?? range.location
            }
            else if start != nil {
                end = (storage.string as NSString).lineRange(for: NSRange(location: range.location, length: 0)).location
                stop.pointee = true
            }
        }
        guard let start else { return nil }
        return NSRange(location: start, length: max(end, start) - start)
    }

    /// @returns the
    /// @param text provided as RTF, in the colors it has in light mode so it can be read on a page,
    /// without its attachments, e.g. a section's symbol and rule, and the space or newline after each
    static func rtf(of text: NSAttributedString) -> Data? {
        let rich = NSMutableAttributedString(attributedString: text)
        rich.enumerateAttribute(.attachment, in: NSRange(location: 0, length: rich.length), options: .reverse) { value, range, _ in
            guard value != nil else { return }
            var removed = range
            if NSMaxRange(range) < rich.length, [" ", "\n"].contains((rich.string as NSString).substring(with: NSRange(location: NSMaxRange(range), length: 1))) {
                removed.length += 1
            }
            rich.deleteCharacters(in: removed)
        }
        while let last = rich.string.last, last.isWhitespace {
            rich.deleteCharacters(in: NSRange(location: rich.length - 1, length: 1))
        }
        rich.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: rich.length)) { value, range, _ in
            guard let color = value as? ILColor else { return }
#if canImport(AppKit)
            var light = color
            NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance { light = color.usingColorSpace(.sRGB) ?? color }
#else
            let light = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
#endif
            rich.addAttribute(.foregroundColor, value: light, range: range)
        }
        return try? rich.data(from: NSRange(location: 0, length: rich.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }

    /// show that the action of the section with the
    /// @param identifier provided was done, for a moment: a checkmark in place of its symbol, and its header highlighted
    func showDone(section identifier: String) {
        guard !sectionsShowingDone.contains(identifier), let range = sectionRange(identifier) else { return }
        sectionsShowingDone.insert(identifier)
        let symbol = storage.attribute(.attachment, at: range.location, effectiveRange: nil) as? CardImageAttachment
        let original = symbol?.image
        if let checkmark = ILImage(systemName: "checkmark.circle.fill") {
            symbol?.update(checkmark)
        }
        setHeaderHighlight(CardColor.accent.withAlphaComponent(0.2), section: identifier)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            if let original {
                symbol?.update(original)
            }
            self?.setHeaderHighlight(nil, section: identifier)
            self?.sectionsShowingDone.remove(identifier)
        }
    }

    /// set or remove the
    /// @param highlight color behind the header of the
    /// @param section with the identifier provided, wherever it is now, e.g. after a promise before it was fulfilled
    private func setHeaderHighlight(_ highlight: ILColor?, section identifier: String) {
        let storage = storage
        storage.enumerateAttribute(.cardSection, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard value as? String == identifier else { return }
            if let highlight {
                storage.addAttribute(.backgroundColor, value: highlight, range: range)
            }
            else {
                storage.removeAttribute(.backgroundColor, range: range)
            }
        }
    }

    /// @returns true if the
    /// @param index provided is on a line that's only attachments, e.g. a rule or a toolbar, which a click or tap
    /// leaves the selection and insertion point as they are on
    public func isAttachmentLine(at index: Int) -> Bool {
        Self.isAttachmentLine(storage.string as NSString, at: index)
    }

    /// @returns true if the
    /// @param index provided in the
    /// @param string is on a line of only attachment characters, without its newline
    static func isAttachmentLine(_ string: NSString, at index: Int) -> Bool {
        guard string.length > 0 else { return false }
        var start = 0, contentsEnd = 0
        string.getParagraphStart(&start, end: nil, contentsEnd: &contentsEnd, for: NSRange(location: min(index, string.length - 1), length: 0))
        guard contentsEnd > start else { return false }
        return string.substring(with: NSRange(location: start, length: contentsEnd - start)).unicodeScalars.allSatisfy { $0 == "\u{FFFC}" } // NSTextAttachment.character
    }

    /// @returns the URL a click or tap at the
    /// @param index provided, or the character before it, opens in a card that isn't being edited: a link's,
    /// other than a `#name` link to an anchor
    func tappedLink(at index: Int) -> URL? {
#if os(tvOS)
        return nil // a TV can't open links
#else
        guard !isEditable else { return nil } // a click or tap in an edited card puts the insertion point in the link
        let storage = storage
        for location in [index, index - 1] where location >= 0 && location < storage.length {
            let link = storage.attribute(.link, at: location, effectiveRange: nil)
            guard let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:)) else { continue }
            return url.relativeString.hasPrefix("#") ? nil : url
        }
        return nil
#endif
    }

#if canImport(AppKit)
    /// tracks the mouse over the card, for the resize cursor over a `.keyValue` line's gap
    private var gapTracking: NSTrackingArea?

    open override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if gapTracking == nil {
            let tracking = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                          owner: self)
            addTrackingArea(tracking)
            gapTracking = tracking
        }
    }

    /// the resize cursor and the drag bar over a `.keyValue` line's gap, which drags its key column
    open override func mouseMoved(with event: NSEvent) {
        if let gap = keyValueGap(at: convert(event.locationInWindow, from: nil)) {
            NSCursor.resizeLeftRight.set()
            showDragBar(key: gap.key)
        } else {
            showDragBar(key: nil)
            super.mouseMoved(with: event)
        }
    }

    open override func mouseExited(with event: NSEvent) {
        showDragBar(key: nil)
        super.mouseExited(with: event)
    }

    /// the bar shown at the key column's edge while the mouse is over a gap, or it's dragged
    private var dragBar: CardDragBar?

    /// the width of the drag bar's view, whose line's a pixel wide
    static let dragBarWidth: CGFloat = 1

    /// @returns the x of the drag bar's line, from the text's leading edge, for the key column at the
    /// @param key width provided, before the
    /// @param value column's edge: through the middle of the gap, and of the controls centred in it, see `keyValueControlX`
    func dragBarCenter(key: CGFloat, value: CGFloat) -> CGFloat {
        (key + value) / 2
    }

    /// @returns the frame of the drag bar for the key column at the
    /// @param key width provided: just after the column's edge, the height of the card's side by side `.keyValue` lines
    func dragBarFrame(key: CGFloat) -> CGRect? {
        guard let manager = textLayoutManager, let content = manager.textContentManager else { return nil }
        let origin = textContainerOrigin
        let padding = textContainer?.lineFragmentPadding ?? 0
        var span: (CGFloat, CGFloat)?
        for (paragraph, box) in columnParagraphs() where box.layout == .keyValue && box.form == .joined {
            guard let location = content.location(content.documentRange.location, offsetBy: paragraph.location),
                  let fragment = manager.textLayoutFragment(for: location) else { continue }
            let frame = fragment.layoutFragmentFrame
            span = span.map { (min($0.0, frame.minY), max($0.1, frame.maxY)) } ?? (frame.minY, frame.maxY)
        }
        guard let span, let columns = columnParagraphs().first(where: { $0.box.layout == .keyValue && $0.box.form == .joined })?.box.columns
        else { return nil }
        let edges = columnEdges(columns)
        let value = edges.count > 1 ? edges[1] - edges[0] + key : key // the value's column edge at this key width
        let center = dragBarCenter(key: key, value: value)
        return CGRect(x: origin.x + padding + center - Self.dragBarWidth / 2, y: origin.y + span.0,
                      width: Self.dragBarWidth, height: span.1 - span.0)
    }

    /// show the drag bar at the key column of the
    /// @param key width provided, in the accent color while it's
    /// @param dragging, or hide it for nil
    private func showDragBar(key: CGFloat?, dragging: Bool = false) {
        guard let key, let frame = dragBarFrame(key: key) else {
            dragBar?.isHidden = true
            return
        }
        let bar = dragBar ?? {
            let bar = CardDragBar()
            addSubview(bar)
            dragBar = bar
            return bar
        }()
        bar.frame = frame
        bar.isDragging = dragging
        bar.isHidden = false
    }

    /// drag the key column of the `.keyValue` lines from a click in a line's gap, from `narrowestKeyColumn` ems to the
    /// widest it is with its lines side by side, then tell `onKeyColumnResize`
    private func dragKeyColumn(from event: NSEvent, key: CGFloat) {
        let startX = convert(event.locationInWindow, from: nil).x
        let narrowest = Self.narrowestKeyColumn * fontSize
        let widest = max(narrowest, (textWidth / Self.stackingRatio).rounded(.down))
        var width = key
        NSCursor.resizeLeftRight.push()
        showDragBar(key: key, dragging: true)
        NotificationCenter.default.post(name: Self.keyColumnDragWillBegin, object: self)
        defer {
            NotificationCenter.default.post(name: Self.keyColumnDragDidEnd, object: self)
            NSCursor.pop()
            showDragBar(key: keyValueGap(at: convert(window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil))?.key)
        }
        while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let x = convert(next.locationInWindow, from: nil).x
            let dragged = min(max((key + x - startX).rounded(), narrowest), widest)
            if dragged != width {
                width = dragged
                resizeKeyColumn(to: width)
                layoutSubtreeIfNeeded()
                showDragBar(key: width, dragging: true)
                displayIfNeeded()
            }
            if next.type == .leftMouseUp { break }
        }
        if width != key { onKeyColumnResize?(width) }
    }

    open override func mouseDown(with event: NSEvent) {
        if event.clickCount == 1, let gap = keyValueGap(at: convert(event.locationInWindow, from: nil)) {
            dragKeyColumn(from: event, key: gap.key)
            return
        }
        let index = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
        if isAttachmentLine(at: index) {
            return // a rule or a toolbar, the selection stays where it is
        }
        if let action = action(at: index) {
            action()
        }
        else if let anchor = anchorLink(at: index) {
            scrollToAnchor(anchor)
        }
        else if let url = tappedLink(at: index) {
            // the text view's own link tracking only put the insertion point in the link; this asks the delegate, then
            // opens it with the workspace, as a link's click does
            clicked(onLink: url, at: index)
        }
        else if toggleSpoiler(at: index), !isEditable {
            return
        }
        else { // and an editable card's click puts the insertion point in the spoiler it reveals
            super.mouseDown(with: event)
        }
    }
#else
    /// the tap which performs the actions of the card's text
    private lazy var actionTap = UITapGestureRecognizer(target: self, action: #selector(onActionTap(_:)))

    /// the index of the character nearest the
    /// @param point provided
    private func characterIndex(at point: CGPoint) -> Int? {
        guard let position = closestPosition(to: point) else { return nil }
        return offset(from: beginningOfDocument, to: position)
    }

    open override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === actionTap else {
            // the text view's own taps don't move the selection to a rule or a toolbar, or select a link's text,
            // which the action tap opens: UIKit's own link tap selected the text instead
            if gestureRecognizer is UITapGestureRecognizer, let index = characterIndex(at: gestureRecognizer.location(in: self)),
               isAttachmentLine(at: index) || tappedLink(at: index) != nil {
                return false
            }
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        guard let index = characterIndex(at: gestureRecognizer.location(in: self)) else { return false }
        return action(at: index) != nil || anchorLink(at: index) != nil || tappedLink(at: index) != nil
            || (revealsSpoilers && spoiler(at: index) != nil)
    }

    @objc private func onActionTap(_ tap: UITapGestureRecognizer) {
        guard let index = characterIndex(at: tap.location(in: self)) else { return }
        if let action = action(at: index) {
            action()
        }
        else if let anchor = anchorLink(at: index) {
            scrollToAnchor(anchor)
        }
        else if let url = tappedLink(at: index) {
            UIApplication.shared.open(url)
        }
        else {
            toggleSpoiler(at: index)
        }
    }
#endif

    // MARK: - Copying

#if canImport(AppKit)
    /// the selection's plain text is copied without attachment characters, and with line breaks as newlines,
    /// with its Markdown too, which a card converting typed Markdown pastes in its styles, e.g. a body copied
    /// from a history card, rather than its RTF, lit:d628d658
    open override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        let written = super.writeSelection(to: pboard, types: types)
        if written, types.contains(where: { $0 == .string || $0.rawValue == "NSStringPboardType" }) { // the text view's own copy uses the legacy name
            let ranges = selectedRanges.map(\.rangeValue)
            let text = ranges.map { storage.attributedSubstring(from: $0).string }.joined(separator: "\n")
            pboard.setString(CardKeyValueText.plainText(text), forType: .string)
            let markdownType = NSPasteboard.PasteboardType(Self.markdownPasteboardType)
            pboard.addTypes([markdownType], owner: nil)
            pboard.setString(markdown(of: ranges), forType: markdownType)
        }
        return written
    }
#elseif !os(tvOS)
    /// the selection's plain text is copied without attachment characters, and with line breaks as newlines,
    /// with its Markdown too, see `writeSelection(to:types:)` on the Mac, lit:d628d658
    open override func copy(_ sender: Any?) {
        super.copy(sender)
        var item = UIPasteboard.general.items.first ?? [:]
        item["public.utf8-plain-text"] = CardKeyValueText.plainText(storage.attributedSubstring(from: selectedRange).string)
        item[Self.markdownPasteboardType] = markdown(of: [selectedRange])
        UIPasteboard.general.items = [item]
    }
#endif

    // MARK: - Formatter Registry

    private static var formatters: [ObjectIdentifier: Formatter] = [:]

    /// register a
    /// @param formatter for values of the
    /// @param type provided and its subclasses, e.g. `NSData.self` for `Data`
    @objc(registerFormatter:forClass:)
    public static func register(_ formatter: Formatter, for type: AnyClass) {
        formatters[ObjectIdentifier(type)] = formatter
    }

    /// @returns the formatter registered for the
    /// @param type provided, or its closest superclass
    @objc(registeredFormatterForClass:)
    public static func registeredFormatter(for type: AnyClass) -> Formatter? {
        var type: AnyClass? = type
        while let current = type {
            if let formatter = formatters[ObjectIdentifier(current)] {
                return formatter
            }
            type = current.superclass()
        }
        return nil
    }

    /// @returns the
    /// @param value formatted with the formatter registered for its class, in the
    /// @param attributes provided, a dash if there's no value
    @objc(formatted:withAttributes:)
    public static func formatted(_ value: Any?, attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
        guard let value else {
            return NSAttributedString(string: "-", attributes: attributes)
        }
        guard let formatter = registeredFormatter(for: type(of: value as AnyObject)) else {
            return NSAttributedString(string: String(describing: value), attributes: attributes)
        }
        return CardFormatter.attributedString(value, formatter: formatter, attributes: attributes)
    }

    // MARK: - Formatted Values

    /// append the
    /// @param value provided, formatted with the formatter registered for its class
    @discardableResult
    @objc(appendFormatted:)
    public func appendFormatted(_ value: Any?) -> NSAttributedString {
        let formatted = Self.formatted(value, attributes: CardStyle.text.attributes(fontSize: fontSize, paragraph: topStyle))
        storage.append(formatted)
        return formatted
    }

    /// append the
    /// @param value formatted with the
    /// @param formatter provided, in the
    /// @param attributes provided or the card's plain style
    @discardableResult
    @objc(append:formatter:attributes:)
    public func append(_ value: Any, formatter: Formatter, attributes: [NSAttributedString.Key: Any]? = nil) -> NSAttributedString {
        let formatted = CardFormatter.attributedString(value, formatter: formatter,
                                                       attributes: attributes ?? CardStyle.text.attributes(fontSize: fontSize, paragraph: topStyle))
        storage.append(formatted)
        return formatted
    }

    // MARK: - Promises

    /// promise to append text later, an ellipsis `…` with the
    /// @param attributes provided is appended to the card in its place
    /// @returns the promise
    @objc(appendPromiseWithAttributes:)
    public func appendPromise(attributes: [NSAttributedString.Key: Any]? = nil) -> UUID {
        let promise = UUID()
        var promised = attributes ?? CardStyle.text.attributes(fontSize: fontSize, paragraph: topStyle)
        promised[.cardPromise] = promise.uuidString
        storage.append(NSAttributedString(string: "…", attributes: promised))
        return promise
    }

    /// the tasks fulfilling the card's promises, by an ID of their own, which `cancelPromises()` cancels
    private var promiseTasks: [UUID: Task<Void, Never>] = [:]

    /// is any work on the card's promises still running?
    public var isFulfillingPromises: Bool {
        !promiseTasks.isEmpty
    }

    /// run the
    /// @param work that fulfills the card's promises, in a task the card keeps until it's done, so closing or clearing
    /// the card cancels it, see `cancelPromises()`. The work runs on the main actor: it does its slow parts in async
    /// functions that aren't isolated to an actor, which run in the background as child tasks and see the cancellation,
    /// rather than in `Task.detached`, which doesn't
    @discardableResult
    public func fulfillPromises(priority: TaskPriority? = nil, _ work: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let id = UUID()
        let task = Task(priority: priority) { [weak self] in
            await work()
            self?.promiseTasks[id] = nil
        }
        promiseTasks[id] = task
        return task
    }

    /// cancel the work on the card's promises, when it's closed or cleared, so it stops reading, fetching and
    /// computing what the card would no longer show
    public func cancelPromises() {
        for task in promiseTasks.values {
            task.cancel()
        }
        promiseTasks.removeAll()
    }

    /// fulfill a
    /// @param promise with the
    /// @param string provided. A promise can be fulfilled more than once, e.g. with loading or progress messages,
    /// the string can be built in the background in the card's styles with the `NSMutableAttributedString` extension
    @objc(fulfillPromise:withString:)
    public func fulfill(_ promise: UUID, with string: NSAttributedString) {
        let storage = storage
        var ranges: [NSRange] = []
        storage.enumerateAttribute(.cardPromise, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            if value as? String == promise.uuidString {
                ranges.append(range)
            }
        }
        guard let first = ranges.first else { return }
        let fulfilled = NSMutableAttributedString(attributedString: string)
        fulfilled.addAttribute(.cardPromise, value: promise.uuidString, range: NSRange(location: 0, length: fulfilled.length))
        storage.beginEditing()
        for range in ranges.dropFirst().reversed() { // the string may have had several runs, scrub them in reverse so the ranges stay put
            storage.replaceCharacters(in: range, with: "")
        }
        storage.replaceCharacters(in: first, with: fulfilled)
        storage.endEditing()
    }

    /// fulfill a
    /// @param promise with the
    /// @param value provided, formatted with the formatter registered for its class
    @objc(fulfillPromise:withFormatted:)
    public func fulfill(_ promise: UUID, formatted value: Any?) {
        fulfill(promise, with: Self.formatted(value, attributes: CardStyle.text.attributes(fontSize: fontSize, paragraph: topStyle)))
    }

    // MARK: - Presenting

#if os(tvOS)
    /// a card takes the focus, so the remote's touch surface scrolls it
    open override var canBecomeFocused: Bool {
        true
    }

    @objc private func onDismissSwipe(_ swipe: UISwipeGestureRecognizer) {
        (next as? UIViewController)?.dismiss(animated: true)
    }

    /// show the card full screen over the system's blur, Menu returns
    public func presentFullScreen(from view: UIView) {
        let controller = UIViewController()
        backgroundColor = .clear
        controller.view = self
        controller.modalPresentationStyle = .blurOverFullScreen
        isUserInteractionEnabled = true // scrolled with the remote's touch surface
        isScrollEnabled = true
        panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        showsVerticalScrollIndicator = true
        for direction in [UISwipeGestureRecognizer.Direction.left, .right] { // back and forward return too
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(onDismissSwipe(_:)))
            swipe.direction = direction
            addGestureRecognizer(swipe)
        }
        var presenter = view.window?.rootViewController
        while let presented = presenter?.presentedViewController {
            presenter = presented
        }
        presenter?.present(controller, animated: true)
    }
#endif
}

// MARK: -

/// a column in an `NSArray`, for the map of the column styles
/// how a line's key and value are laid out in their columns
enum CardColumnsForm: Hashable {
    /// side by side, `\tkey\tvalue`
    case joined
    /// broken onto lines of their own by a line break, `key⏎value`, in a `.table` card that isn't edited
    case broken
    /// a `.keyValue` line's key on its line and its value under it, shown so, see `CardTextView.shownParagraph(_:)`
    case stacked
}

/// the columns of a paragraph style made from them, their layout and the form of their lines, kept for the style, so it's
/// made again when the card's width, font size or keys change
final class CardColumnsBox: NSObject {
    let columns: [CardColumn]
    let layout: CardColumnLayout
    let form: CardColumnsForm

    init(_ columns: [CardColumn], layout: CardColumnLayout, form: CardColumnsForm) {
        self.columns = columns
        self.layout = layout
        self.form = form
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? CardColumnsBox else { return false }
        return columns == other.columns && layout == other.layout && form == other.form
    }

    override var hash: Int {
        var hasher = Hasher()
        hasher.combine(columns)
        hasher.combine(layout)
        hasher.combine(form)
        return hasher.finalize()
    }
}

/// Shows a card's `.keyValue` lines, see `CardTextView.shownParagraph(_:)`, as its content storage's delegate.
private final class CardShownKeys: NSObject, NSTextContentStorageDelegate {
    weak var card: CardTextView?

    func textContentStorage(_ textContentStorage: NSTextContentStorage, textParagraphWith range: NSRange) -> NSTextParagraph? {
        let card = card
        nonisolated(unsafe) var paragraph: NSTextParagraph?
        MainActor.assumeIsolated { paragraph = card?.shownParagraph(range) } // laid out on the main thread
        return paragraph
    }
}

extension CardColumn {
    /// the column with its width in points scaled by the
    /// @param ratio provided, a fraction of the card's width is the same fraction
    func scaled(by ratio: CGFloat) -> CardColumn {
        switch self {
        case .left(.points(let points)): .left(.points(points * ratio))
        case .right(.points(let points)): .right(.points(points * ratio))
        case .left(.fraction), .right(.fraction): self
        }
    }
}

extension ILFont {
    /// the font, its family, weight and traits, at its size scaled by the
    /// @param ratio provided
    func cardScaled(by ratio: CGFloat) -> ILFont {
#if canImport(AppKit)
        NSFont(descriptor: fontDescriptor, size: pointSize * ratio) ?? self
#else
        UIFont(descriptor: fontDescriptor, size: pointSize * ratio)
#endif
    }
}

#if canImport(AppKit)
/// The divider at a card's key column's edge which shows it can be dragged: a dotted line a pixel wide, in the system's
/// accent color while it's dragged; clicks go through it, to the card.
final class CardDragBar: NSView {
    var isDragging = false {
        didSet { needsDisplay = true }
    }

    /// the length of the line's dots and the gaps between them, in points
    static let dash: [CGFloat] = [1, 2]

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let pixel = 1 / (window?.backingScaleFactor ?? 2)
        let line = NSBezierPath()
        line.move(to: CGPoint(x: bounds.minX + pixel / 2, y: bounds.minY))
        line.line(to: CGPoint(x: bounds.minX + pixel / 2, y: bounds.maxY))
        line.lineWidth = pixel
        line.setLineDash(Self.dash, count: Self.dash.count, phase: 0)
        (isDragging ? NSColor.controlAccentColor : NSColor.tertiaryLabelColor).setStroke()
        line.stroke()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
#endif
