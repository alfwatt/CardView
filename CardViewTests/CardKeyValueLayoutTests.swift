import Foundation
import Testing
@testable import CardView
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// A `.keyValue` card's lines: the key column a fixed width, its keys truncated to fit; side by side, the key right
/// aligned, the gap, then the value, in a card at least 3 times as wide as the key column; stacked in a narrower one, the
/// key from the leading edge, then the value on the next line, after the gap; and the card no narrower than 1.5 times the
/// key column. The card's text doesn't change.
@MainActor struct CardKeyValueLayoutTests {

    static let key: CGFloat = 100
    static let gap: CGFloat = 20
    static let columns: [CardColumn] = [.right(.points(key)), .left(.points(gap))]

    func layOut(_ card: CardTextView) {
#if canImport(AppKit)
        card.layout()
#else
        card.layoutSubviews()
#endif
    }

    /// A card whose text is `width` wide, with a line for each key and value, laid out.
    func card(_ lines: [(String, String)], width: CGFloat, editable: Bool = true,
              columns: [CardColumn] = CardKeyValueLayoutTests.columns) -> CardTextView {
        let card = makeCard()
        card.isEditable = editable
        card.useColumns(columns, layout: .keyValue)
        for (index, line) in lines.enumerated() {
            if index > 0 { card.appendNewline() }
            card.append("\t\(line.0)\t\(line.1)")
        }
        resize(card, width: width + (card.frame.width - card.textWidth))
        layOut(card)
        layOut(card)
        return card
    }

    func location(of text: String, in card: CardTextView) -> Int {
        (card.storage.string as NSString).range(of: text).location
    }

    func line(of text: String, in card: CardTextView) -> NSRange {
        (card.storage.string as NSString).paragraphRange(for: NSRange(location: location(of: text, in: card), length: 0))
    }

    func shown(_ text: String, in card: CardTextView) -> String? {
        card.shownParagraph(line(of: text, in: card))?.attributedString.string
    }

    func isStacked(_ text: String, in card: CardTextView) -> Bool {
        shown(text, in: card)?.contains("\u{2028}") == true
    }

#if canImport(AppKit)
    /// The padding at the start of the card's lines, which the layout's x positions include.
    func padding(_ card: CardTextView) -> CGFloat {
        card.textContainer?.lineFragmentPadding ?? 0
    }

    /// Where `text` is laid out in the card: its first character's x, its last character's trailing x, and its line's y.
    func frame(of text: String, in card: CardTextView) throws -> (x: CGFloat, maxX: CGFloat, y: CGFloat) {
        let manager = try #require(card.textLayoutManager)
        manager.ensureLayout(for: manager.documentRange)
        let start = location(of: text, in: card)
        func point(_ location: Int, trailing: Bool) throws -> (CGFloat, CGFloat) {
            let position = try #require(manager.location(manager.documentRange.location, offsetBy: location))
            let fragment = try #require(manager.textLayoutFragment(for: position))
            let index = location - manager.offset(from: manager.documentRange.location, to: fragment.rangeInElement.location)
            let line = try #require(fragment.textLineFragments.first { NSLocationInRange(index, $0.characterRange) })
            let x = line.locationForCharacter(at: trailing ? index + 1 : index).x
            return (fragment.layoutFragmentFrame.minX + line.typographicBounds.minX + x,
                    fragment.layoutFragmentFrame.minY + line.typographicBounds.minY)
        }
        let first = try point(start, trailing: false)
        let last = try point(start + (text as NSString).length - 1, trailing: true)
        return (first.0, last.0, first.1)
    }

    /// At least 3 times the key column, the key's right aligned in it, then the gap, then the value, on one line.
    @Test func aWideCardHasItsKeysBesideTheirValues() throws {
        let card = card([("state", "new")], width: 320)
        #expect(!isStacked("state", in: card))
        let key = try frame(of: "state", in: card)
        let value = try frame(of: "new", in: card)
        #expect(abs(key.maxX - padding(card) - Self.key) < 1, "key \(key)")
        #expect(abs(value.x - padding(card) - Self.key - Self.gap) < 1, "value \(value)")
        #expect(value.y == key.y)
    }

    /// Narrower, the key's on its line from the leading edge, and the value's on the next, from the leading edge too when
    /// it has no control, with no line between them.
    @Test func aNarrowCardStacksItsKeysOverTheirValues() throws {
        let card = card([("state", "new")], width: 280)
        #expect(isStacked("state", in: card))
        let key = try frame(of: "state", in: card)
        let value = try frame(of: "new", in: card)
        #expect(abs(key.x - padding(card)) < 1, "key \(key)")
        #expect(value.y > key.y && value.y - key.y < card.fontSize * 1.6, "key \(key) value \(value)")
        #expect(abs(value.x - padding(card)) < 1, "value \(value)")
    }

    /// A stacked line with a control has room for it before its value, the control at the leading edge; the others don't.
    @Test func aStackedLineWithAControlKeepsTheGap() throws {
        let card = card([("state", "new"), ("type", "change")], width: 280)
        card.controlLocations = [location(of: "new", in: card)]
        layOut(card)
        #expect(abs(try frame(of: "new", in: card).x - padding(card) - CardDropDowns.size.width - CardDropDowns.spacing) < 1)
        #expect(abs(try frame(of: "change", in: card).x - padding(card)) < 1)
    }

    /// A stacked value with a control, too long for its line, wraps after the control's room.
    @Test func aLongStackedValueWrapsFromTheGap() throws {
        let card = card([("plan", "a value long enough to wrap over the lines of this narrow card, more than once")], width: 200)
        card.controlLocations = [location(of: "a value", in: card)]
        layOut(card)
        let value = try frame(of: "a value", in: card)
        #expect(abs(value.x - padding(card) - CardDropDowns.size.width - CardDropDowns.spacing) < 1, "value \(value)")
    }

    /// A stacked line with a count between its key and value starts the next line with the count, and its value's at its
    /// place from the key's edge.
    @Test func aStackedCountAndValue() throws {
        let card = card([("Priority", "12\tthe value")], width: 200,
                        columns: [.right(.points(Self.key)), .right(.points(Self.gap)), .left(.points(4))])
        let key = try frame(of: "Priority", in: card)
        let count = try frame(of: "12", in: card)
        let value = try frame(of: "the value", in: card)
        #expect(abs(key.x - padding(card)) < 1, "key \(key)")
        #expect(count.y > key.y && abs(count.x - padding(card)) < 1, "count \(count)")
        #expect(value.y == count.y && abs(value.x - padding(card) - Self.gap - 4) < 1, "value \(value)")
    }

    /// The card's minimum width is 1.5 times its key column, with its insets, which whoever sizes it gives it at least, and
    /// it follows the key column.
    @Test func theCardsMinimumWidthIsOneAndAHalfKeyColumns() {
        let card = card([("state", "new")], width: 300)
        let insets = card.frame.width - card.textWidth
        #expect(card.minimumCardWidth == (Self.key * CardTextView.narrowestRatio + insets).rounded(.up))
        card.resizeKeyColumn(to: 60)
        layOut(card)
        #expect(card.minimumCardWidth == max(CardTextView.minimumWidth, (60 * CardTextView.narrowestRatio + insets).rounded(.up)))
    }

    /// A card narrower than its minimum keeps the width it's given, and lays its text out at its minimum, clipping it.
    @Test func aNarrowerCardClipsItsTextAtItsMinimum() {
        let card = card([("state", "new")], width: 300)
        let insets = card.frame.width - card.textWidth
        resize(card, width: 100)
        layOut(card)
        #expect(card.frame.width == max(100, CardTextView.minimumWidth)) // the Mac's card is at least its own minimum
        #expect(card.textWidth == Self.key * CardTextView.narrowestRatio)
#if canImport(AppKit)
        #expect(card.textContainer?.size.width == card.textWidth + (card.textContainer?.lineFragmentPadding ?? 0) * 2)
#endif
        #expect(card.frame.width < card.textWidth + insets)
    }
#endif

    /// A key wider than its column is shown truncated in the middle beside its value, and the text keeps it.
    @Test func aKeyWiderThanItsColumnIsTruncated() throws {
        let long = "a key much too long for its column"
        let card = card([(long, "value")], width: 400)
        let text = card.storage.string
        let shown = try #require(shown(long, in: card))
        #expect(shown.contains("…"))
        #expect((shown as NSString).length == (text as NSString).length)
        #expect(card.storage.string == text)
    }

    /// Stacked, a key has the card's width, on its own line, so it's truncated only when it's wider than the card.
    @Test func aStackedKeyHasTheCardsWidth() throws {
        let long = "a key much too long for its column"
        let card = card([(long, "value")], width: 280)
        let shown = try #require(shown(long, in: card)) // stacked
        #expect(!shown.contains("…"))
        #expect(!card.isKeyTruncated(at: location(of: "value", in: card)))
        let longer = self.card([(String(repeating: long + " ", count: 4), "value")], width: 280)
        #expect(longer.isKeyTruncated(at: location(of: "value", in: longer)))
    }

    /// A key that fits is shown as it is, beside its value.
    @Test func aKeyThatFitsIsShownAsItIs() {
        let card = card([("state", "new")], width: 400)
        #expect(shown("state", in: card) == nil)
        #expect(!card.isKeyTruncated(at: location(of: "new", in: card)))
    }

    /// A drop-down shows its whole key at the top of its menu, which covers the card's line, truncated or not.
    @Test func aTruncatedKeysMenuHasItsKey() throws {
        let long = "a key much too long for its column"
        let card = card([(long, "value"), ("state", "new")], width: 400)
        #expect(card.isKeyTruncated(at: location(of: "value", in: card)))
        let dropDowns = CardDropDowns()
        let choices = [CardChoice(value: "value"), CardChoice(value: "other")]
        dropDowns.update(card, items: [CardDropDowns.Item(location: location(of: "value", in: card), choices: choices, current: "value",
                                                          title: long) { _ in },
                                       CardDropDowns.Item(location: location(of: "new", in: card), choices: choices, current: "new",
                                                          title: "state") { _ in }])
#if canImport(AppKit)
        let truncated = try #require(dropDowns.buttons[0] as? NSPopUpButton)
        #expect(truncated.itemArray.contains { $0.isSectionHeader && $0.title == long })
        let fits = try #require(dropDowns.buttons[1] as? NSPopUpButton)
        #expect(fits.itemArray.contains { $0.isSectionHeader && $0.title == "state" }) // always, the menu covers it
#else
        #expect((dropDowns.buttons[0] as? UIButton)?.menu?.title == long)
        #expect((dropDowns.buttons[1] as? UIButton)?.menu?.title == "state")
#endif
    }

    /// A wide card stacks its lines when they're made larger, as its key column scales with them, and sets them side by
    /// side again when they're made smaller.
    @Test func scalingCrossesTheStackingWidth() {
        let card = card([("state", "new")], width: 320)
        #expect(!isStacked("state", in: card))
        card.fontSize = 24
        layOut(card)
        #expect(isStacked("state", in: card))
        card.fontSize = 12
        layOut(card)
        #expect(!isStacked("state", in: card))
    }

    /// A card that isn't edited lays out its key and value lines the same way, without changing its text.
    @Test func aCardNotEditedStacksItsLinesToo() {
        let card = card([("state", "new")], width: 200, editable: false)
        #expect(isStacked("state", in: card))
        #expect(card.storage.string == "\tstate\tnew")
    }

    /// Key and value lines have more leading than the card's text, at its font size.
    @Test func keyValueLinesHaveMoreLeading() throws {
        for width: CGFloat in [400, 200] { // side by side, and stacked
            let card = card([("state", "new")], width: width)
            let style = try #require(card.storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
            #expect(style.lineSpacing == (card.fontSize / 3).rounded())
        }
    }

    /// Resizing the key column lays the lines out again with it, and the lines appended after use it too.
    @Test func theKeyColumnResizes() throws {
        let card = card([("state", "new")], width: 400)
        #expect(card.keyColumnWidth == Self.key)
        card.resizeKeyColumn(to: 60)
        layOut(card)
        #expect(card.keyColumnWidth == 60)
        let style = try #require(card.storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        #expect(style.tabStops.map(\.location) == [60, 60 + Self.gap])
        card.appendNewline()
        card.append("\ttype\tchange")
        let appended = try #require(card.storage.attribute(.paragraphStyle, at: location(of: "change", in: card), effectiveRange: nil) as? NSParagraphStyle)
        #expect(appended.tabStops.first?.location == 60)
    }

    /// A key column made wider stacks the lines of a card less than 3 times as wide.
    @Test func aWiderKeyColumnStacksTheLines() {
        let card = card([("state", "new")], width: 400)
        #expect(!isStacked("state", in: card))
        card.resizeKeyColumn(to: 150)
        layOut(card)
        #expect(isStacked("state", in: card))
    }

#if canImport(AppKit)
    /// A click in the gap between a key and its value is on the gap, which drags the key column; one on the key or the
    /// value, or on a stacked line, isn't.
    @Test func theGapIsFoundUnderTheMouse() throws {
        let card = card([("state", "new")], width: 400)
        let origin = card.textContainerOrigin, padding = padding(card)
        let y = origin.y + 4
        #expect(card.keyValueGap(at: CGPoint(x: origin.x + padding + Self.key + Self.gap / 2, y: y))?.key == Self.key)
        #expect(card.keyValueGap(at: CGPoint(x: origin.x + padding + Self.key - 20, y: y)) == nil) // the key
        #expect(card.keyValueGap(at: CGPoint(x: origin.x + padding + Self.key + Self.gap + 10, y: y)) == nil) // the value
        let stacked = self.card([("state", "new")], width: 200)
        #expect(stacked.keyValueGap(at: CGPoint(x: origin.x + padding + Self.key + Self.gap / 2, y: y)) == nil)
    }

    /// The gap of an empty line, e.g. for a new key and value, isn't a gap to drag, and neither's a control in a gap.
    @Test func anEmptyLineOrAControlIsntAGap() throws {
        let card = card([("state", "new")], width: 400)
        card.appendNewline()
        card.append("\t") // an empty line in the columns
        layOut(card)
        let origin = card.textContainerOrigin, padding = padding(card)
        let x = origin.x + padding + Self.key + Self.gap / 2
        let manager = try #require(card.textLayoutManager)
        manager.ensureLayout(for: manager.documentRange)
        let end = try #require(manager.location(manager.documentRange.location, offsetBy: card.storage.length - 1))
        let last = try #require(manager.textLayoutFragment(for: end))
        #expect(card.keyValueGap(at: CGPoint(x: x, y: origin.y + last.layoutFragmentFrame.midY)) == nil)
        let control = NSButton(frame: CGRect(x: x - 5, y: origin.y, width: 10, height: 10))
        card.addSubview(control)
        #expect(card.keyValueGap(at: CGPoint(x: x, y: origin.y + 4)) == nil)
    }

    /// The drag bar is just after the key column's edge, from the first side by side key and value line to the last.
    @Test func theDragBarSpansTheKeyValueLines() throws {
        let card = card([("state", "new"), ("type", "change"), ("priority", "↑")], width: 400)
        let bar = try #require(card.dragBarFrame(key: Self.key))
        // through the middle of the gap, and of the controls centred in it
        #expect(bar.midX == card.textContainerOrigin.x + padding(card) + Self.key + Self.gap / 2)
        let control = try #require(card.keyValueControlX(at: location(of: "new", in: card), width: 10, spacing: 4))
        #expect(!control.stacked && control.x + 5 == padding(card) + Self.key + Self.gap / 2) // equal room either side
        #expect(bar.width == CardTextView.dragBarWidth)
        #expect(bar.minY == card.textContainerOrigin.y)
        #expect(bar.height > card.fontSize * 3)
        #expect(self.card([("state", "new")], width: 200).dragBarFrame(key: Self.key) == nil) // stacked, no gap
    }
#endif

#if canImport(AppKit)
    /// Stacked lines have half an empty line between them: the next key's a line and a half below the value.
    @Test func stackedLinesHaveAnEmptyLineBetweenThem() throws {
        let card = card([("state", "new"), ("type", "change")], width: 200)
        let style = try #require(card.storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        #expect(style.paragraphSpacing == card.stackedLineSpacing)
        let key = try frame(of: "state", in: card)
        let value = try frame(of: "new", in: card)
        let next = try frame(of: "type", in: card)
        let line = value.y - key.y
        #expect(abs((next.y - value.y) - 1.5 * line) < 2, "key \(key.y) value \(value.y) next \(next.y)")
    }
#endif

#if canImport(AppKit)
    /// A key with several values, each a line with an empty key after the first, stacks as the key, then its values one
    /// to a line, then an empty line before the next key.
    @Test func aKeyWithSeveralValuesStacksThemUnderIt() throws {
        let card = makeCard()
        card.isEditable = true
        let info: [CardColumn] = [.right(.points(Self.key)), .right(.points(Self.gap - 4)), .left(.points(4))]
        card.useColumns(info, layout: .keyValue)
        card.append("\tPriority\t2\t↑↑")
        card.appendNewline()
        card.append("\t\t1\t↑")
        card.appendNewline()
        card.append("\t\t0\t↓")
        card.appendNewline()
        card.useColumns(Self.columns, layout: .keyValue)
        card.append("\tAnother\tvalue")
        resize(card, width: 200 + (card.frame.width - card.textWidth))
        layOut(card)
        layOut(card)
        let key = try frame(of: "Priority", in: card)
        let first = try frame(of: "↑↑", in: card)
        let second = try frame(of: "1", in: card)
        let third = try frame(of: "0", in: card)
        let another = try frame(of: "Another", in: card)
        let line = first.y - key.y
        #expect(abs(second.y - first.y - line) < 1, "first \(first.y) second \(second.y)") // no empty line between values
        #expect(abs(third.y - second.y - line) < 1)
        #expect(abs(second.x - padding(card)) < 1, "count \(second)") // the count from the leading edge
        #expect(abs((another.y - third.y) - 1.5 * line) < 2, "third \(third.y) another \(another.y)") // half an empty line
        #expect(abs(another.x - padding(card)) < 1)
        #expect(shown("1", in: card)?.contains("\u{2028}") == false) // no key line
    }
#endif

#if canImport(AppKit)
    /// The last stacked line has no empty line after it, and an empty line after it, e.g. for a new key and value, isn't
    /// stacked or spaced: the lines end as they do side by side.
    @Test func stackedLinesEndWithoutAnEmptyLine() throws {
        let card = card([("state", "new"), ("type", "change")], width: 200)
        card.appendNewline()
        card.append("\t")
        layOut(card)
        let last = try #require(card.storage.attribute(.paragraphStyle, at: location(of: "type", in: card), effectiveRange: nil) as? NSParagraphStyle)
        #expect(last.paragraphSpacing == 0)
        let empty = try #require(card.storage.attribute(.paragraphStyle, at: card.storage.length - 1, effectiveRange: nil) as? NSParagraphStyle)
        #expect(empty.paragraphSpacing == 0)
        let first = try #require(card.storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        #expect(first.paragraphSpacing == card.stackedLineSpacing) // between the two
    }
#endif

    /// A side by side line that can't be edited, e.g. a link and its title, is one line, truncated at its end; one that
    /// can be wraps.
    @Test func aReadOnlyLineIsTruncated() throws {
        let long = "a value long enough to wrap over the lines of this card, which it doesn't, as it's read only"
        let card = card([("Link", long), ("Notes", long)], width: 400)
        let link = (card.storage.string as NSString).paragraphRange(for: NSRange(location: 0, length: 0))
        card.storage.addAttribute(.cardReadOnly, value: true, range: link)
        resize(card, width: card.frame.width + 1) // its lines laid out again, as when it's made with the line read only
        layOut(card)
        let readOnly = try #require(card.storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        #expect(readOnly.lineBreakMode == .byTruncatingTail)
        let edited = try #require(card.storage.attribute(.paragraphStyle, at: location(of: "Notes", in: card), effectiveRange: nil) as? NSParagraphStyle)
        #expect(edited.lineBreakMode == .byWordWrapping)
#if canImport(AppKit)
        let manager = try #require(card.textLayoutManager)
        manager.ensureLayout(for: manager.documentRange)
        let fragment = try #require(manager.textLayoutFragment(for: manager.documentRange.location))
        #expect(fragment.textLineFragments.count == 1)
#endif
    }

    /// The drop-downs in a card's gaps hide while its key column's dragged, which they don't follow, and are shown again
    /// beside their values when it's done.
    @Test func dropDownsHideWhileTheKeyColumnIsDragged() throws {
        let card = card([("state", "new")], width: 400)
        let choices = [CardChoice(value: "new"), CardChoice(value: "done")]
        let dropDowns = CardDropDowns()
        dropDowns.update(card, items: [CardDropDowns.Item(location: location(of: "new", in: card), choices: choices, current: "new") { _ in }])
        let button = try #require(dropDowns.buttons.first)
        let before = button.frame
        NotificationCenter.default.post(name: CardTextView.keyColumnDragWillBegin, object: card)
        #expect(button.isHidden)
        card.resizeKeyColumn(to: 60)
        layOut(card)
        NotificationCenter.default.post(name: CardTextView.keyColumnDragDidEnd, object: card)
        #expect(!button.isHidden)
        #expect(button.frame.minX < before.minX - 30) // beside its value, which moved with the key column
    }

    /// A card's margin is its own, the default's until it's set, and its text is inset by it.
    @Test func theMarginIsTheCards() {
        let card = makeCard()
        #expect(card.margin == CardTextView.defaultMargin)
        let width = card.textWidth
        card.margin = CardTextView.defaultMargin / 2
        #expect(card.textWidth == width + CardTextView.defaultMargin)
#if canImport(AppKit)
        #expect(card.textContainerInset == NSSize(width: CardTextView.defaultMargin / 2, height: CardTextView.defaultMargin / 2))
#endif
    }

    /// A card that stacks its key and value lines does whatever its width, and sets them side by side again when it doesn't.
    @Test func aCardCanStackWhateverItsWidth() {
        let card = card([("state", "new")], width: 600)
        #expect(!isStacked("state", in: card))
        card.stacksKeyValues = true
        layOut(card)
        #expect(isStacked("state", in: card))
        card.stacksKeyValues = false
        layOut(card)
        #expect(!isStacked("state", in: card))
    }
}
