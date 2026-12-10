import Foundation
import Testing
@testable import CardView
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// Changing a card's font size scales its text as it is, from the size each run is tagged with, `.cardBaseSize`,
/// rather than making it again.
@MainActor struct CardScalingTests {

    func font(_ card: CardTextView, at location: Int) -> ILFont? {
        card.storage.attribute(.font, at: location, effectiveRange: nil) as? ILFont
    }

    func style(_ card: CardTextView, at location: Int) -> NSParagraphStyle? {
        card.storage.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle
    }

    /// Lay out the card, as its view would before drawing, which tags new text with its size.
    func layOut(_ card: CardTextView) {
#if canImport(AppKit)
        card.layout()
#else
        card.layoutSubviews()
#endif
    }

    @Test func fontsScaleWithTheCard() throws {
        let card = makeCard()
        card.append("Header", style: .header)
        card.appendNewline()
        card.append("body text")
        let header = try #require(font(card, at: 0)).pointSize
        let body = try #require(font(card, at: 8)).pointSize

        card.fontSize = 24
        #expect(try #require(font(card, at: 0)).pointSize == header * 2)
        #expect(try #require(font(card, at: 8)).pointSize == body * 2)
        #expect(card.storage.attribute(.cardBaseSize, at: 0, effectiveRange: nil) as? CGFloat == 24)
    }

    @Test func boldAndMonospaceKeepTheirTraits() throws {
        let card = makeCard()
        card.markdown = "**bold** and `code`"
        card.fontSize = 18
        let bold = try #require(font(card, at: 0))
        let code = try #require(font(card, at: 9))
        #expect(bold.pointSize == 18 && code.pointSize == 18)
#if canImport(AppKit)
        #expect(bold.fontDescriptor.symbolicTraits.contains(.bold))
        #expect(code.fontDescriptor.symbolicTraits.contains(.monoSpace))
#else
        #expect(bold.fontDescriptor.symbolicTraits.contains(.traitBold))
        #expect(code.fontDescriptor.symbolicTraits.contains(.traitMonoSpace))
#endif
    }

    /// Scaling up and back down leaves the text as it was made.
    @Test func scalingBackIsTheSameText() throws {
        let card = makeCard()
        card.markdown = "# Title\n\nA paragraph.\n\n- an item\n- another\n\n---\n\nAfter the rule."
        let made = NSAttributedString(attributedString: card.storage)
        card.fontSize = 15
        card.fontSize = 30
        card.fontSize = 12
        for location in [0, 8, 22, made.length - 2] {
            let before = try #require(made.attribute(.font, at: location, effectiveRange: nil) as? ILFont)
            #expect(abs(try #require(font(card, at: location)).pointSize - before.pointSize) < 0.001)
            let beforeStyle = try #require(made.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle)
            let afterStyle = try #require(style(card, at: location))
            #expect(abs(afterStyle.headIndent - beforeStyle.headIndent) < 0.001)
            #expect(afterStyle.paragraphSpacing == beforeStyle.paragraphSpacing)
        }
    }

    @Test func indentsAndSpacingScale() throws {
        let card = makeCard()
        card.markdown = "- an item\n- another\n\nA paragraph."
        let item = try #require(style(card, at: 3))
        card.fontSize = 24
        let scaled = try #require(style(card, at: 3))
        #expect(scaled.headIndent == item.headIndent * 2)
        #expect(scaled.paragraphSpacing == (item.paragraphSpacing * 2).rounded())
    }

    /// The card's columns in points scale with its text; columns as fractions of its width stay where they are.
    @Test func columnsInPointsScale() throws {
        let card = makeCard()
        card.pushColumns([.right(.points(100)), .left(.points(10))])
        card.append("\tkey\tvalue")
        card.popStyle()
        card.appendNewline()
        card.pushColumns([.left(.fraction(0.5))])
        card.append("\thalf")
        let half = try #require(style(card, at: card.storage.length - 2)).tabStops.first?.location

        card.fontSize = 24
        let points = try #require(style(card, at: 2)).tabStops.map(\.location)
        #expect(points == [200, 220])
        #expect(try #require(style(card, at: card.storage.length - 2)).tabStops.first?.location == half)

        resize(card, width: 632) // still the card's columns, laid out again at its width
        #expect(try #require(style(card, at: 2)).tabStops.map(\.location) == [200, 220])
    }

    /// Text added after the size changes is made at the new size, and stays it.
    @Test func textAppendedAfterIsItsSize() throws {
        let card = makeCard()
        card.append("before")
        card.fontSize = 24
        card.append(" after")
        layOut(card)
        #expect(try #require(font(card, at: 0)).pointSize == 24)
        #expect(try #require(font(card, at: 8)).pointSize == 24)
        card.fontSize = 12
        #expect(try #require(font(card, at: 8)).pointSize == 12)
    }

    /// Text tagged with another size, e.g. pasted from another card, is scaled to the card's at its next layout.
    @Test func textFromAnotherSizeIsScaled() throws {
        let card = makeCard()
        card.append("here")
        layOut(card)
        let other = makeCard()
        other.fontSize = 24
        other.append("there")
        layOut(other)
        card.storage.append(other.storage)
        layOut(card)
        #expect(try #require(font(card, at: 5)).pointSize == 12)
    }

    /// The selection stays where it was, as only the text's size changes.
    @Test func theSelectionStays() {
        let card = makeCard()
        card.markdown = "Some text to select in."
        card.selection = NSRange(location: 5, length: 4)
        card.fontSize = 20
        #expect(card.selection == NSRange(location: 5, length: 4))
        #expect(card.storage.string == "Some text to select in.")
    }

    /// What's appended next is in the style stack's columns at the new size.
    @Test func theStyleStackScales() throws {
        let card = makeCard()
        card.pushColumns([.right(.points(60))])
        card.fontSize = 18
        card.append("\tnext")
        #expect(try #require(style(card, at: 1)).tabStops.first?.location == 90)
    }
}
