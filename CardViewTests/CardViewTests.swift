import Foundation
import Testing
@testable import CardView
#if canImport(AppKit)
import AppKit
typealias ILFont = NSFont
typealias ILImage = NSImage
typealias ILColor = NSColor
#else
import UIKit
typealias ILFont = UIFont
typealias ILImage = UIImage
typealias ILColor = UIColor
#endif

/// a card wide enough to lay out columns and tables in
@MainActor func makeCard() -> CardTextView {
    let card = CardTextView(frame: CGRect(x: 0, y: 0, width: 432, height: 600))
    card.fontSize = 12
    return card
}

@MainActor func resize(_ card: CardTextView, width: CGFloat) {
#if canImport(AppKit)
    card.setFrameSize(CGSize(width: width, height: 600))
#else
    card.frame.size = CGSize(width: width, height: 600)
    card.layoutSubviews()
#endif
}

func symbol(_ name: String) -> ILImage {
#if canImport(AppKit)
    ILImage(systemSymbolName: name, accessibilityDescription: nil)!
#else
    ILImage(systemName: name)!
#endif
}

@MainActor struct CardTextViewTests {

    @Test func textKit2() {
        #expect(makeCard().textLayoutManager != nil)
    }

    @Test func clearCard() {
        let card = makeCard()
        card.appendNewline()
        card.clearCard()
        #expect(card.storage.string.isEmpty)
    }

    // MARK: - Style Stack

    @Test func pushStyle() {
        let card = makeCard()
        let top = NSMutableParagraphStyle()
        top.alignment = .center
        card.push(top)
        #expect(card.topStyle === top)
        #expect(card.popStyle() === top)
        #expect(card.topStyle == NSParagraphStyle.default)
        #expect(card.popStyle() == nil)
    }

    @Test func pushStyles() {
        let card = makeCard()
        let styles = [NSTextAlignment.left, .center, .right].map { alignment in
            let style = NSMutableParagraphStyle()
            style.alignment = alignment
            card.push(style)
            return style
        }
        for style in styles.reversed() {
            #expect(card.topStyle === style)
            #expect(card.popStyle() === style)
        }
        #expect(card.topStyle == NSParagraphStyle.default)
    }

    // MARK: - Columns

    @Test func columns() {
        let card = makeCard()
        let width = card.textWidth
        let style = card.paragraphStyle(columns: [.right(.fraction(0.25)), .left(.points(5))])
        #expect(style.tabStops.count == 2)
        #expect(style.tabStops[0].alignment == .right)
        #expect(abs(style.tabStops[0].location - (width * 0.25)) < 0.01)
        #expect(style.tabStops[1].alignment == .left)
        #expect(abs(style.tabStops[1].location - ((width * 0.25) + 5)) < 0.01)
        #expect(style.headIndent == style.tabStops[1].location)
    }

    @Test func columnNumbers() {
        #expect(CardColumn(-0.33) == .right(.fraction(0.33)))
        #expect(CardColumn(5) == .left(.points(5)))
        #expect(CardColumn(-100) == .right(.points(100)))
    }

    @Test func columnsFollowWidth() {
        let card = makeCard()
        card.useColumns([.left(.fraction(0.5))])
        card.append("Name")
        card.appendTab()
        card.append("Value")
        let before = (card.storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as! NSParagraphStyle).tabStops[0].location
        resize(card, width: 832)
        let after = (card.storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as! NSParagraphStyle).tabStops[0].location
        #expect(abs(after - (before + 200)) < 0.01)
        #expect(abs((card.topStyle.tabStops[0].location) - after) < 0.01)
    }

    /// a card's columns follow its width when another card has the same columns, and the storage swaps the style for that card's
    @Test func columnsFollowWidthBesideAnotherCard() {
        func card() -> CardTextView {
            let card = makeCard()
            card.useColumns([.right(.fraction(0.3)), .left(.points(5))])
            card.appendTab()
            card.append("name", style: .strong)
            card.appendTab()
            card.append("value")
            return card
        }
        let first = card(), second = card()
        resize(second, width: 832)
        let stops = (second.storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as! NSParagraphStyle).tabStops
        #expect(abs(stops[0].location - second.textWidth * 0.3) < 0.01)
        #expect(first.storage.length > 0)
    }

    /// the text of the key on the card's first line, after its leading tab
    func key(_ card: CardTextView) -> String {
        String(card.storage.string.split(separator: "\t", omittingEmptySubsequences: false)[1])
    }

    func layOut(_ card: CardTextView) {
#if canImport(AppKit)
        card.layout()
#else
        card.layoutSubviews()
#endif
    }

    @Test func longKeysTruncateInTheMiddle() {
        let card = makeCard()
        card.useColumns([.right(.fraction(0.3)), .left(.points(5))])
        let long = "BluetoothDeviceAddressDataWhichIsFarTooLongForItsColumn"
        card.appendTab()
        card.append(long, style: .strong)
        card.appendTab()
        card.append("value")
        layOut(card)
        let shown = key(card)
        #expect(shown.contains("…"))
        #expect(shown.hasPrefix("Blue"))
        #expect(shown.hasSuffix("umn"))
        #expect(card.storage.attribute(.cardFullKey, at: 1, effectiveRange: nil) as? String == long)
        let width = NSAttributedString(string: shown, attributes: [.font: card.storage.attribute(.font, at: 1, effectiveRange: nil)!]).size().width
        #expect(width <= card.textWidth * 0.3)
        #expect(card.storage.string.hasSuffix("\tvalue"))
        #expect(card.markdown.contains(long)) // written whole

        resize(card, width: 2400) // room for all of it again
        layOut(card)
        #expect(key(card) == long)
        #expect(card.storage.attribute(.cardFullKey, at: 1, effectiveRange: nil) == nil)
    }

    @Test func narrowCardsBreakKeysFromValues() {
        let card = makeCard()
        card.useColumns([.right(.fraction(0.3)), .left(.points(5))])
        let long = "BluetoothDeviceAddressData"
        for (key, value) in [(long, "00:11:22:33:44:55"), ("name", "Keyboard")] {
            card.appendNewline()
            card.appendTab()
            card.append(key, style: .strong)
            card.appendTab()
            card.append(value)
        }
        #expect(card.keysNeedFitting)
        resize(card, width: 180) // too narrow for the columns
        #expect(card.keysNeedFitting)
        layOut(card)
        #expect(!card.keysNeedFitting)
        #expect(card.storage.string == "\n\(long)\u{2028}00:11:22:33:44:55\nname\u{2028}Keyboard")
        let broken = card.storage.attribute(.paragraphStyle, at: 1, effectiveRange: nil) as! NSParagraphStyle
        #expect(broken.tabStops.isEmpty && broken.headIndent > 0)

        resize(card, width: 432) // room for the columns again
        layOut(card)
        let joined = card.storage.string.components(separatedBy: "\n")
        #expect(joined.count == 3)
        #expect(joined[1].hasPrefix("\tBlue") && joined[1].hasSuffix("\t00:11:22:33:44:55"))
        #expect(joined[2] == "\tname\tKeyboard")
        #expect((card.storage.attribute(.paragraphStyle, at: 1, effectiveRange: nil) as! NSParagraphStyle).tabStops.count == 2)

        resize(card, width: 180) // and narrow again, with the whole key
        layOut(card)
        #expect(card.storage.string.hasPrefix("\n\(long)\u{2028}"))
    }

    @Test func shortKeysStay() {
        let card = makeCard()
        card.useColumns([.right(.fraction(0.3)), .left(.points(5))])
        card.appendTab()
        card.append("name", style: .strong)
        card.appendTab()
        card.append("value")
        layOut(card)
        #expect(card.storage.string == "\tname\tvalue")
    }

#if canImport(AppKit)
    /// every row is laid out in a window after the keys are fitted, broken or joined, and the card is no narrower than its minimum
    @Test func fittedKeysAreLaidOut() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 432, height: 600), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        let scroll = NSScrollView(frame: window.contentView!.bounds)
        scroll.autoresizingMask = [.width, .height]
        let card = CardTextView(frame: scroll.bounds)
        card.autoresizingMask = [.width]
        scroll.documentView = card
        window.contentView!.addSubview(scroll)
        for width in [432.0, 300, 150, 100, 432] {
            card.clearCard()
            card.useColumns([.right(.fraction(0.3)), .left(.points(5))])
            for (key, value) in [("address", "00:11:22:33:44:55"), ("ManufacturerDataLongKeyName", "4C 00 10 05"), ("Model Number String", "A1644")] {
                card.appendNewline()
                card.appendTab()
                card.append(key, style: .strong)
                card.appendTab()
                card.append(value)
            }
            window.layoutIfNeeded()
            window.setContentSize(NSSize(width: width, height: 600))
            window.layoutIfNeeded()
            var fragments = 0, laidOut = 0
            card.textLayoutManager!.enumerateTextLayoutFragments(from: card.textLayoutManager!.documentRange.location, options: []) { fragment in
                fragments += 1
                if fragment.state == .layoutAvailable { laidOut += 1 }
                return true
            }
            #expect(fragments == 4 && laidOut == fragments, "\(laidOut) of \(fragments) rows laid out at \(width)")
            #expect(card.frame.width >= CardTextView.minimumWidth)
        }
    }
#endif

    @Test func truncatingMiddle() {
        let attributes: [NSAttributedString.Key: Any] = [.font: ILFont.systemFont(ofSize: 12)]
        #expect(CardTextView.truncatingMiddle("short", attributes: attributes, toFit: 200) == "short")
        let fitted = CardTextView.truncatingMiddle("abcdefghijklmnopqrstuvwxyz", attributes: attributes, toFit: 60)
        #expect(fitted.hasPrefix("a") && fitted.hasSuffix("z") && fitted.contains("…"))
        #expect(NSAttributedString(string: fitted, attributes: attributes).size().width <= 60)
    }

    // MARK: - Promises

    @Test func promise() {
        let card = makeCard()
        let promise = card.appendPromise()
        #expect(card.storage.string == "…")
        card.fulfill(promise, with: NSAttributedString(string: "Promised"))
        #expect(card.storage.string == "Promised")
        card.fulfill(promise, with: NSAttributedString(string: "Again"))
        #expect(card.storage.string == "Again")
    }

    @Test func promiseWorkFinishesAndIsForgotten() async {
        let card = makeCard()
        let promise = card.appendPromise()
        await card.fulfillPromises {
            card.fulfill(promise, with: NSAttributedString(string: "Done"))
        }.value
        #expect(card.storage.string == "Done")
        #expect(!card.isFulfillingPromises)
    }

    @Test func cancellingPromisesCancelsTheirWork() async {
        let card = makeCard()
        let promise = card.appendPromise()
        let task = card.fulfillPromises {
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled {
                card.fulfill(promise, with: NSAttributedString(string: "Too late"))
            }
        }
        #expect(card.isFulfillingPromises)
        card.cancelPromises()
        await task.value
        #expect(task.isCancelled)
        #expect(card.storage.string == "…")
        #expect(!card.isFulfillingPromises)
    }

    @Test func clearingTheCardCancelsItsPromises() async {
        let card = makeCard()
        _ = card.appendPromise()
        let task = card.fulfillPromises {
            try? await Task.sleep(for: .seconds(10))
        }
        card.clearCard()
        await task.value
        #expect(task.isCancelled)
    }

    @Test func multiplePromises() {
        let card = makeCard()
        let first = card.appendPromise()
        let second = card.appendPromise()
        #expect(card.storage.string == "……")
        card.fulfill(first, with: NSAttributedString(string: "First"))
        #expect(card.storage.string == "First…")
        card.fulfill(second, with: NSAttributedString(string: "Second"))
        #expect(card.storage.string == "FirstSecond")
    }

    @Test func promiseWithRuns() {
        let card = makeCard()
        let promise = card.appendPromise()
        card.append(" after")
        let runs = NSMutableAttributedString(string: "bold", attributes: [.font: ILFont.boldSystemFont(ofSize: 12)])
        runs.append(NSAttributedString(string: " plain"))
        card.fulfill(promise, with: runs)
        card.fulfill(promise, with: NSAttributedString(string: "done"))
        #expect(card.storage.string == "done after")
    }

    // MARK: - Formatter Registry

    @Test func formatterRegistry() {
        let formatter = CardDataFormatter()
        CardTextView.register(formatter, for: NSData.self)
        #expect(CardTextView.registeredFormatter(for: NSData.self) === formatter)
        #expect(CardTextView.registeredFormatter(for: NSMutableData.self) === formatter) // a subclass
        #expect(CardTextView.formatted(Data(count: 420), attributes: [:]).string == "420\u{202F}Bytes")
        #expect(CardTextView.formatted(nil, attributes: [:]).string == "-")
    }

    @Test func promiseWithFormatted() {
        CardTextView.register(CardDataFormatter(), for: NSData.self)
        let card = makeCard()
        let promise = card.appendPromise()
        card.fulfill(promise, formatted: Data(count: 2000))
        #expect(card.storage.string == "2.0\u{202F}kB")
    }

    // MARK: - Sections

    @Test func section() {
        let card = makeCard()
        card.append("Before")
        let section = card.appendSection("Title")
        #expect(card.storage.string.hasPrefix("Before\nTitle\n"))
        #expect(card.storage.string.hasSuffix(section.string))
        var hasRule = false
        card.storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: card.storage.length)) { value, _, _ in
            hasRule = hasRule || value is CardRuleAttachment
        }
        #expect(hasRule)
    }

    @Test func aSectionsActionHasItsTextAsRTFAndShowsItWasDone() throws {
        let card = makeCard()
        card.append("Before")
        var copied: Data?
        let header = card.storage.length + 1
        card.appendSection("First", image: ILImage(systemName: "doc"), attributes: card.sectionAttributes { copied = $0 })
        card.append("Key\tValue")
        card.appendNewline()
        card.appendSection("Second", image: nil, attributes: card.sectionAttributes { _ in })
        card.append("Not in the first")
        card.action(at: header)?()
        let rtf = try #require(copied)
        let text = try NSAttributedString(data: rtf, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
        #expect(text.string == "First\nKey\tValue")
        #expect(card.storage.attribute(.backgroundColor, at: header, effectiveRange: nil) != nil) // highlighted for a moment
    }

    @Test func appendAttributed() {
        let card = makeCard()
        let bold = NSAttributedString(string: "bold", attributes: [.font: ILFont.boldSystemFont(ofSize: 20)])
        card.appendAttributed(bold)
        #expect(card.storage.string == "bold")
        #expect((card.storage.attribute(.font, at: 0, effectiveRange: nil) as? ILFont)?.pointSize == 20)
    }

    @Test func attributes() {
        let card = makeCard()
        #expect((card.attributes(.text)[.font] as? ILFont)?.pointSize == 12)
        #expect((card.attributes(.text, size: 20)[.font] as? ILFont)?.pointSize == 20)
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        #expect((card.attributes(.text, paragraph: centered)[.paragraphStyle] as? NSParagraphStyle)?.alignment == .center)
    }

    @Test func action() {
        let card = makeCard()
        card.append("Before ")
        var performed = 0
        let line = card.appendAction(image: symbol("doc.on.doc"), {
            card.append("Action", style: .subheader)
        }, action: { performed += 1 })
        card.appendNewline()
        card.append("After")
        #expect(line.string.hasSuffix(" Action"))
        #expect(card.action(at: 0) == nil)
        let start = (card.storage.string as NSString).range(of: "Action").location
        card.action(at: start)?()
        card.action(at: start + 6)?() // the end of the line
        #expect(performed == 2)
        #expect(card.action(at: card.storage.length - 1) == nil)
        card.clearCard()
        #expect(card.action(at: 0) == nil)
    }

    @Test func anchor() {
        let card = makeCard()
        card.appendLink(URL(string: "#second")!, text: "Go")
        card.append(" ")
        card.appendLink(URL(string: "#missing")!, text: "Nowhere")
        card.appendNewline()
        card.appendAnchor("first") { card.append("First", style: .subheader) }
        card.appendNewline()
        for line in 0..<40 {
            card.append("line \(line)")
            card.appendNewline()
        }
        let second = card.appendAnchor("second") {
            card.append("Second", style: .subheader)
            card.append(" more")
        }
        #expect(second.string == "Second more")
        let range = card.anchorRange("second")
        #expect(range.map { (card.storage.string as NSString).substring(with: $0) } == "Second more")
        #expect(card.anchorRange("missing") == nil)
        #expect(card.anchorLink(at: 0) == "second") // a link to an anchor the card has
        #expect(card.anchorLink(at: 4) == nil) // to one it doesn't
        #expect(card.anchorLink(at: card.storage.length - 1) == nil) // not a link
        let first = card.anchorRect("first")
        let secondRect = card.anchorRect("second")
        #expect(first != nil && secondRect != nil)
        #expect((first?.minY ?? 0) < (secondRect?.minY ?? 0))
        #expect(card.scrollToAnchor("second"))
        #expect(!card.scrollToAnchor("missing"))

        card.highlightAnchor("first")
        #expect(card.highlightedAnchor == "first")
        #expect(card.storage.attribute(.backgroundColor, at: card.anchorRange("first")!.location, effectiveRange: nil) != nil)
        card.highlightAnchor("second")
        #expect(card.storage.attribute(.backgroundColor, at: card.anchorRange("first")!.location, effectiveRange: nil) == nil)
        #expect(card.storage.attribute(.backgroundColor, at: card.anchorRange("second")!.location, effectiveRange: nil) != nil)
        card.highlightAnchor(nil)
        #expect(card.highlightedAnchor == nil)
        #expect(card.storage.attribute(.backgroundColor, at: card.anchorRange("second")!.location, effectiveRange: nil) == nil)
        card.clearCard()
        #expect(card.anchorRange("first") == nil)
    }

    @Test func spoiler() {
        let card = makeCard()
        card.append("Serial ")
        card.appendSpoiler("C02XL0GHJGH5", identifier: "serial")
        let start = (card.storage.string as NSString).range(of: "C02").location
        #expect(card.storage.attribute(.cardSpoiler, at: start, effectiveRange: nil) as? Bool == true)
        #expect(card.storage.attribute(.foregroundColor, at: start, effectiveRange: nil) as? ILColor == .clear)
        #expect(card.spoiler(at: 0) == nil)
        #expect(card.toggleSpoiler(at: start + 3))
        #expect(card.storage.attribute(.cardSpoiler, at: start, effectiveRange: nil) as? Bool == false)
        #expect(card.storage.attribute(.foregroundColor, at: start, effectiveRange: nil) as? ILColor != .clear)
        #expect(card.revealedSpoilers == ["serial"])

        card.clearCard() // built again, it's still revealed
        card.appendSpoiler("C02XL0GHJGH5", identifier: "serial")
        #expect(card.storage.attribute(.cardSpoiler, at: 0, effectiveRange: nil) as? Bool == false)
        #expect(card.toggleSpoiler(at: 0))
        #expect(card.revealedSpoilers.isEmpty)
        #expect(card.storage.attribute(.cardSpoiler, at: 0, effectiveRange: nil) as? Bool == true)
        #expect(card.markdown == ">!C02XL0GHJGH5!<")
    }

    @Test func spoilersStayHidden() {
        let card = makeCard()
        card.revealsSpoilers = false
        card.revealedSpoilers = ["secret"]
        card.appendSpoiler("secret")
        #expect(!card.toggleSpoiler(at: 0))
        #expect(card.storage.attribute(.cardSpoiler, at: 0, effectiveRange: nil) as? Bool == true)
    }

    @Test func safeContentWidth() {
        #expect(makeCard().safeContentWidth == 432)
        #expect(CardTextView(frame: .zero, textContainer: nil).safeContentWidth == 320)
    }
}

// MARK: -

struct FormatterTests {

    @Test func bytes() {
        let bytes = CardBytesFormatter()
        #expect(bytes.string(for: 999) == "999\u{202F}Bytes")
        #expect(bytes.string(for: 1_500) == "1.5\u{202F}kB")
        #expect(bytes.string(for: 2_000_000) == "2.0\u{202F}MB")
        #expect(bytes.string(for: 3_250_000_000_000) == "3.25\u{202F}TB")
    }

    @Test func units() {
        let units = CardUnitsFormatter()
        units.units = "dBm"
        units.prefix = "≈"
        #expect(units.string(for: -62.5) == "≈\u{202F}-62.5\u{202F}dBm")
        let attributed = units.attributedString(for: NSNumber(value: 1), withDefaultAttributes: [.font: ILFont.systemFont(ofSize: 12)])
        #expect(attributed?.string == "≈\u{202F}1\u{202F}dBm")
    }

    @Test func fraction() {
        #expect(CardFractionFormatter.fraction(0.5) == (1, 2))
        #expect(CardFractionFormatter.fraction(0.75) == (3, 4))
        #expect(CardFractionFormatter.fraction(Double.pi, accuracy: 1000) == (355, 113))
        #expect(CardFractionFormatter().string(for: 1.25) == "5\u{2044}4")
    }

    @Test func timecode() {
        let timecode = CardTimecodeFormatter.timecode(3723.5, frameInterval: 0)
        #expect(timecode.hours == 1)
        #expect(timecode.minutes == 2)
        #expect(timecode.seconds == 3)
        #expect(timecode.frames == 12)
        let formatter = CardTimecodeFormatter()
        #expect(formatter.string(for: 3723.5) == "01h 02m 3.5000s")
        formatter.decimalSeconds = false
        formatter.unitSeparators = false
        #expect(formatter.string(for: 3723.5) == "01:02:03:12")
    }

    @Test func boolean() {
        let boolean = CardBooleanFormatter()
        #expect(boolean.string(for: true) == "Yes")
        #expect(boolean.string(for: false) == "No")
        #expect(boolean.string(for: "x") == "-")
    }

    @Test func array() {
        let array = CardArrayFormatter()
        #expect(array.string(for: [1, 2, 3]) == "1, 2, 3")
        array.separator = " / "
        array.itemFormatter = CardBooleanFormatter()
        #expect(array.string(for: [true, false]) == "Yes / No")
        #expect(array.attributedString(for: [true, false], withDefaultAttributes: [:])?.string == "Yes / No")
    }

    @Test func hexData() {
        let data = CardDataFormatter()
        data.formatAsHex = true
        data.hexLineBytes = 4
        #expect(data.string(for: Data("abc\n".utf8)) == "0x6162630a abc␊")
    }

    @Test func markdownFormatter() {
        let markdown = CardMarkdownFormatter()
        #expect(markdown.string(for: ["b": 2, "a": "x*y"]) == "- **a**: x\\*y\n- **b**: 2")
        #expect(markdown.string(for: ["one", "two"]) == "1. one\n2. two")
    }
}

// MARK: -

@MainActor struct MarkdownTests {

    func read(_ markdown: String) throws -> NSAttributedString {
        try CardMarkdown.attributedString(from: markdown, fontSize: 12, width: 400)
    }

    func blocks(_ text: NSAttributedString) -> [CardBlock] {
        var blocks: [CardBlock] = []
        let string = text.string as NSString
        string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: .byParagraphs) { _, range, _, _ in
            blocks.append(text.attribute(.cardBlock, at: range.location, effectiveRange: nil) as? CardBlock ?? .paragraph)
        }
        return blocks
    }

    @Test func headings() throws {
        let text = try read("# One\n\n## Two\n\n### Three\n\nBody")
        #expect(text.string == "One\nTwo\nThree\nBody")
        #expect(blocks(text) == [.heading(1), .heading(2), .heading(3), .paragraph])
        let font = text.attribute(.font, at: 0, effectiveRange: nil) as! ILFont
        #expect(font.isBold)
        #expect(font.pointSize == 15)
    }

    @Test func inline() throws {
        let text = try read("Some **bold**, *italic*, `code` and [a link](https://istumbler.net).")
        #expect(text.string == "Some bold, italic, code and a link.")
        #expect((text.attribute(.font, at: 5, effectiveRange: nil) as! ILFont).isBold)
        #expect((text.attribute(.font, at: 11, effectiveRange: nil) as! ILFont).isItalic)
        #expect((text.attribute(.font, at: 19, effectiveRange: nil) as! ILFont).isMonospace)
        #expect(text.attribute(.link, at: 28, effectiveRange: nil) as? URL == URL(string: "https://istumbler.net"))
    }

    @Test func lists() throws {
        let text = try read("- one\n- two\n    1. nested\n\nAfter")
        #expect(text.string == "•\tone\n•\ttwo\n1.\tnested\nAfter")
        #expect(blocks(text) == [.listItem(ordered: false, depth: 0), .listItem(ordered: false, depth: 0),
                                 .listItem(ordered: true, depth: 1), .paragraph])
    }

    @Test func quoteAndCode() throws {
        let text = try read("> quoted\n\n```swift\nlet x = 1\n\nlet y = 2\n```")
        #expect(text.string == "quoted\nlet x = 1\n\nlet y = 2")
        #expect(blocks(text) == [.quote, .codeBlock(language: "swift"), .codeBlock(language: "swift"), .codeBlock(language: "swift")])
    }

    @Test func table() throws {
        let text = try read("| Name | Value |\n|---|--:|\n| a | 1 |")
        #expect(text.string == "Name\tValue\na\t1")
        let alignments: [CardTableAlignment] = [.left, .right]
        #expect(blocks(text) == [.tableRow(header: true, alignments: alignments), .tableRow(header: false, alignments: alignments)])
        let style = text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as! NSParagraphStyle
        #expect(style.tabStops.count == 1)
        #expect(style.tabStops[0].alignment == .right)
    }

    @Test func ruleAndImage() throws {
        let base = URL(fileURLWithPath: "/tmp/Card.deck/")
        let text = try CardMarkdown.attributedString(from: "Above\n\n---\n\n![An image](Images/a.png)", fontSize: 12, baseURL: base)
        #expect(text.attribute(.attachment, at: 6, effectiveRange: nil) is CardRuleAttachment)
        let image = text.attribute(.attachment, at: 8, effectiveRange: nil) as? CardImageAttachment
        #expect(image?.alt == "An image")
        #expect(image?.source?.absoluteURL == base.appendingPathComponent("Images/a.png"))
        #expect(CardMarkdown.markdown(from: text, baseURL: base) == "Above\n\n---\n\n![An image](Images/a.png)")
    }

    @Test(arguments: [
        "# Title\n\nSome **bold**, *italic*, `code` and [a link](https://istumbler.net).",
        "## Subhead\n\n- one\n- two\n    1. nested\n    2. again\n- three\n\nAfter the list",
        "> a quote\n\n```swift\nlet x = 1\n\nlet y = 2\n```",
        "| Name | Value |\n| --- | --: |\n| a | 1 |\n| b | 2 |",
        "Above\n\n---\n\nBelow, with a line\\\nbreak",
        "1\\. starts like a list, with \\*stars\\* and snake_case",
        "The serial is >!C02XL0GHJGH5!<, and >!**bold** secret!< too",
        ">!a spoiler!< starts the line",
        "\\>!not a spoiler!\\< or a quote",
        "- [ ] to do\n- [x] done",
        "\\[a\\](b) isn't a link, \\[not\\] a box",
    ])
    func roundTrip(_ markdown: String) throws {
        let written = CardMarkdown.markdown(from: try read(markdown))
        #expect(written == markdown)
        #expect(CardMarkdown.markdown(from: try read(written)) == written)
    }

    @Test func spoilers() throws {
        let text = try read("The serial is >!C02XL0GHJGH5!<, and >!**bold** secret!<")
        #expect(text.string == "The serial is C02XL0GHJGH5, and bold secret")
        let string = text.string as NSString
        var range = NSRange()
        #expect(text.attribute(.cardSpoiler, at: string.range(of: "C02").location, effectiveRange: &range) as? Bool == true)
        #expect(range == string.range(of: "C02XL0GHJGH5"))
        #expect(text.attribute(.foregroundColor, at: range.location, effectiveRange: nil) as? ILColor == .clear)
        #expect(text.attribute(.cardSpoiler, at: string.range(of: ", and").location, effectiveRange: nil) == nil)
        let bold = string.range(of: "bold").location
        #expect(text.attribute(.cardSpoiler, at: bold, effectiveRange: nil) as? Bool == true)
        #expect((text.attribute(.font, at: bold, effectiveRange: nil) as! ILFont).isBold)
        #expect(text.attribute(.cardSpoiler, at: string.range(of: "secret").location, effectiveRange: nil) as? Bool == true)
    }

    @Test func spoilerStartsALine() throws {
        let text = try read(">!hidden!< at the start\n\n> a quote")
        #expect(text.string == "hidden at the start\na quote")
        #expect(blocks(text) == [.paragraph, .quote])
        #expect(text.attribute(.cardSpoiler, at: 0, effectiveRange: nil) as? Bool == true)
    }

    @Test func spoilersNotInCode() throws {
        let text = try read("`>!code!<` and >!unclosed\n\n```\n>!fenced!<\n```")
        #expect(text.string == ">!code!< and >!unclosed\n>!fenced!<")
        var index = 0
        while index < text.length {
            #expect(text.attribute(.cardSpoiler, at: index, effectiveRange: nil) == nil)
            index += 1
        }
    }

    @Test func builderToMarkdown() {
        let card = makeCard()
        card.append("Header", style: .header)
        card.appendNewline()
        card.append("Label", style: .strong)
        card.append(" and ")
        card.append("code", style: .code)
        card.appendRule()
        card.append("Last")
        #expect(card.markdown == "# Header\n\n**Label** and `code`\n\n---\n\nLast")
    }

    @Test func imagesAfterARuleOrTextAreCentered() {
        let card = makeCard()
        card.appendSection("Image")
        card.appendImage(symbol("photo"))
        card.append(" ")
        card.appendImage(symbol("doc")) // a row of images stays on one line
        card.append("Text")
        card.appendImage(symbol("eye"))
        let text = card.storage.string as NSString
        #expect(text.components(separatedBy: "\n").count == 5) // the section's newlines, then one before each paragraph of images
        var index = 0
        while index < card.storage.length {
            if card.storage.attribute(.attachment, at: index, effectiveRange: nil) is CardImageAttachment {
                let paragraph = text.paragraphRange(for: NSRange(location: index, length: 0))
                let style = card.storage.attribute(.paragraphStyle, at: paragraph.location, effectiveRange: nil) as? NSParagraphStyle
                #expect(style?.alignment == .center)
            }
            index += 1
        }
    }

    @Test func cardMarkdown() {
        let card = makeCard()
        card.markdown = "# Title\n\n- item"
        #expect(card.storage.string == "Title\n•\titem")
        #expect(card.markdown == "# Title\n\n- item")
    }
}

// MARK: -

@MainActor struct EditingTests {

    @Test func setBlock() {
        let card = makeCard()
        card.markdown = "one\n\ntwo"
        card.selection = NSRange(location: 0, length: 5)
        card.setBlock(.listItem(ordered: true, depth: 0))
        #expect(card.markdown == "1. one\n2. two")
        card.selection = NSRange(location: 0, length: 0)
        card.setBlock(.heading(1))
        #expect(card.markdown == "# one\n\n1. two")
        card.setBlock(.paragraph)
        #expect(card.markdown == "one\n\n1. two")
    }

    @Test func toggles() {
        let card = makeCard()
        card.markdown = "plain text"
        card.selection = NSRange(location: 0, length: 5)
        card.toggleBold()
        #expect(card.markdown == "**plain** text")
        card.toggleItalic()
        #expect(card.markdown == "***plain*** text")
        card.toggleBold()
        card.toggleItalic()
        card.selection = NSRange(location: 6, length: 4)
        card.toggleCode()
        #expect(card.markdown == "plain `text`")
    }

    @Test func selectionStyle() {
        let card = makeCard()
        card.markdown = "# Title\n\n**bold** *italic* `code`"
        card.selection = NSRange(location: 1, length: 2)
        #expect(card.selectedBlock == .heading(1))
        let text = card.storage.string as NSString
        card.selection = text.range(of: "bold")
        #expect(card.selectedBlock == .paragraph && card.isSelectionBold && !card.isSelectionItalic)
        card.selection = text.range(of: "italic")
        #expect(card.isSelectionItalic && !card.isSelectionBold)
        card.selection = text.range(of: "code")
        #expect(card.isSelectionCode)
        card.selection = NSRange(location: text.range(of: "bold").location, length: 13)
        #expect(!card.isSelectionBold && !card.isSelectionItalic)
    }

    @Test func insertRuleAndLink() {
        let card = makeCard()
        card.markdown = "above"
        card.selection = NSRange(location: 5, length: 0)
        card.insertRule()
        card.insertLink(URL(string: "https://istumbler.net")!, text: "link")
        #expect(card.markdown == "above\n\n---\n\n[link](https://istumbler.net)")
    }

    /// press Backspace in the
    /// @param card provided, as its user would
    func backspace(_ card: CardTextView) {
#if canImport(AppKit)
        card.deleteBackward(nil)
#else
        card.deleteBackward()
#endif
        card.normalizeBlocks() // as Deck does after each change
    }

    /// the text view's own Backspace after a marker deletes its tab, and normalizing the blocks puts the marker back
    @Test func markerComesBack() {
        let card = makeCard()
        card.isEditable = true
        card.markdown = "- one"
        card.storage.deleteCharacters(in: NSRange(location: 1, length: 1))
        card.normalizeBlocks()
        #expect(card.markdown == "- one")
    }

    /// Backspace right after a bullet makes the item body text, and the next one joins it to the line above
    @Test func backspaceRemovesBullet() {
        let card = makeCard()
        card.isEditable = true
        card.markdown = "above\n\n- one"
        let text = (card.storage.string as NSString).range(of: "one")
        card.selection = NSRange(location: text.location, length: 0)
        backspace(card)
        #expect(card.storage.string == "above\none")
        #expect(card.markdown == "above\n\none")
        #expect(card.block(at: card.storage.length - 1) == .paragraph)
        #expect(card.selection == NSRange(location: 6, length: 0))
        backspace(card)
        #expect(card.markdown == "aboveone")
    }

    /// Backspace in an empty item removes its bullet, in an indented one it outdents it
    @Test func backspaceEmptyAndIndented() {
        let card = makeCard()
        card.isEditable = true
        card.convertsTypedMarkdown = true
        type("- ", into: card)
        #expect(card.selectedBlock == .listItem(ordered: false, depth: 0))
        backspace(card)
        #expect(card.storage.string == "")
        #expect(card.markdown == "")

        let nested = makeCard()
        nested.isEditable = true
        nested.markdown = "- one\n    - two"
        let two = (nested.storage.string as NSString).range(of: "two")
        #expect(nested.block(at: two.location) == .listItem(ordered: false, depth: 1))
        nested.selection = NSRange(location: two.location, length: 0)
        backspace(nested)
        #expect(nested.markdown == "- one\n- two")
        #expect(nested.block(at: nested.selection.location) == .listItem(ordered: false, depth: 0))
        backspace(nested)
        #expect(nested.markdown == "- one\n\ntwo")
    }

    /// an insertion point inside or before a list marker goes to the start of the item's text,
    /// unless it's stepped back from there, when it goes to the end of the line above
    @Test func selectionAvoidsMarkers() throws {
        let text = try CardMarkdown.attributedString(from: "above\n\n- one", fontSize: 12)
        #expect(text.string == "above\n•\tone")
        func moved(_ location: Int, _ length: Int = 0, from previous: NSRange? = nil) -> NSRange {
            CardTextView.selection(NSRange(location: location, length: length), avoidingMarkersIn: text, from: previous)
        }
        #expect(moved(6) == NSRange(location: 8, length: 0)) // a click before the marker
        #expect(moved(7) == NSRange(location: 8, length: 0)) // or on it
        #expect(moved(9) == NSRange(location: 9, length: 0)) // in the text
        #expect(moved(3) == NSRange(location: 3, length: 0))
        #expect(moved(7, from: NSRange(location: 8, length: 0)) == NSRange(location: 5, length: 0)) // the left arrow
        #expect(moved(6, from: NSRange(location: 10, length: 0)) == NSRange(location: 8, length: 0)) // to the start of the line
        #expect(moved(7, 1, from: NSRange(location: 8, length: 0)) == NSRange(location: 6, length: 2)) // shift-left takes the marker
        #expect(moved(2, 5, from: NSRange(location: 2, length: 0)) == NSRange(location: 2, length: 6)) // shift-down past it

        let card = makeCard()
        card.isEditable = true
        card.markdown = "above\n\n- one"
        card.selection = NSRange(location: 6, length: 0)
        #expect(card.selection == NSRange(location: 8, length: 0))
    }

#if canImport(AppKit)
    /// A click on a bullet, with the insertion point already at its item's text, stays on the item's line: only a key
    /// that moves backward, e.g. the left arrow, steps back over the marker to the line above, lit:4faaf080
    @Test func clickOnBulletStaysOnItsLine() throws {
        let card = makeCard()
        card.isEditable = true
        card.markdown = "above\n\n- one\n- two"
        let two = (card.storage.string as NSString).range(of: "two").location
        card.selection = NSRange(location: two, length: 0)
        card.setSelectedRange(NSRange(location: two - 1, length: 0)) // the click's, on the bullet, with no key event
        #expect(card.selection == NSRange(location: two, length: 0))
        card.setSelectedRange(NSRange(location: two - 2, length: 0)) // before the bullet
        #expect(card.selection == NSRange(location: two, length: 0))

        card.moveLeft(nil) // only a key steps back over the marker, to the end of the line above
        let one = (card.storage.string as NSString).range(of: "one").location
        #expect(card.selection == NSRange(location: one + 3, length: 0))
    }
#endif

    @Test func listNumbers() {
        let card = makeCard()
        card.markdown = "1. one\n2. two"
        card.selection = NSRange(location: card.storage.length, length: 0)
        card.replace(card.selection, with: NSAttributedString(string: "\nthree", attributes: card.storage.attributes(at: card.storage.length - 1, effectiveRange: nil)))
        card.normalizeBlocks()
        #expect(card.storage.string.hasSuffix("3.\tthree"))
        #expect(card.markdown == "1. one\n2. two\n3. three")
    }
}

// MARK: -

/// type the
/// @param text into the
/// @param card one character at a time, as its user would
@MainActor func type(_ text: String, into card: CardTextView) {
    for character in text {
#if canImport(AppKit)
        if character == "\n" {
            card.insertNewline(nil)
        }
        else {
            card.insertText(String(character), replacementRange: card.selection)
        }
#else
        card.insertText(String(character))
#endif
        card.normalizeBlocks() // as Deck does after each change
    }
}

@MainActor struct TypedMarkdownTests {

    func editingCard() -> CardTextView {
        let card = makeCard()
        card.isEditable = true
        card.convertsTypedMarkdown = true
        return card
    }

    @Test(arguments: [
        ("**bold** text", "**bold** text"),
        ("__bold__ text", "**bold** text"),
        ("*italic* text", "*italic* text"),
        ("an _italic_ word", "an *italic* word"),
        ("`code` text", "`code` text"),
        ("~~struck~~ text", "~~struck~~ text"),
        ("[a link](https://istumbler.net) text", "[a link](https://istumbler.net) text"),
    ])
    func inline(typed: String, markdown: String) {
        let card = editingCard()
        type(typed, into: card)
        #expect(!card.storage.string.contains("*") && !card.storage.string.contains("_"))
        #expect(card.markdown == markdown)
    }

    @Test func spoiler() {
        let card = editingCard()
        type("a >!secret!< word", into: card)
        #expect(card.storage.string == "a secret word")
        #expect(card.storage.attribute(.cardSpoiler, at: 2, effectiveRange: nil) as? Bool == true)
        #expect(card.storage.attribute(.cardSpoiler, at: 9, effectiveRange: nil) == nil)
        #expect(card.markdown == "a >!secret!< word")
    }

    @Test func notConverted() {
        let card = editingCard()
        type("snake_case_name 2 * 3 * 4 `a*b*` \\*not\\*", into: card)
        #expect(card.storage.string == "snake_case_name 2 * 3 * 4 a*b* \\*not\\*")
    }

    @Test func plainAfterStyle() {
        let card = editingCard()
        type("**bold** plain", into: card)
        #expect(card.markdown == "**bold** plain")
    }

    @Test func blocks() {
        let card = editingCard()
        type("# Title\n- one\ntwo\n\nbody\n1. first\n\n> quoted", into: card)
        #expect(card.markdown == "# Title\n\n- one\n- two\n\nbody\n\n1. first\n\n> quoted")
    }

    /// typing after a list item's marker, with more text after it, isn't taken for the marker and replaced with it
    @Test func bulletBeforeText() throws {
        let card = editingCard()
        type("\nafter", into: card)
        card.selection = NSRange(location: 0, length: 0) // on the empty line before the text
        type("- one", into: card)
        type("x", into: card)
        #expect(card.markdown == "- onex\n\nafter")
        let word = (card.storage.string as NSString).range(of: "onex")
        try #require(word.location != NSNotFound)
        card.selection = NSRange(location: word.location, length: 0) // right after the marker
        type("w", into: card)
        #expect(card.markdown == "- wonex\n\nafter")
    }

    /// `- ` typed under a line of text makes the list's first item, with the insertion point in it, not at the end of the
    /// line above, lit:4faaf080
    @Test func firstBulletKeepsTheInsertionPoint() throws {
        let card = editingCard()
        type("above\n\nafter", into: card) // as in a Lidar section, there's text after the list
        card.selection = NSRange(location: 6, length: 0) // on the empty line under "above"
        type("- ", into: card)
        let marker = try #require(CardTextView.listMarker(at: 6, in: card.storage))
        #expect(card.selection == NSRange(location: NSMaxRange(marker), length: 0))
        type("one", into: card)
        #expect(card.markdown == "above\n\n- one\n\nafter")
#if canImport(AppKit)
        card.selection = NSRange(location: NSMaxRange(marker), length: 0)
        card.moveLeft(nil) // the left arrow still steps back to the line above
        #expect(card.selection == NSRange(location: 5, length: 0))
#endif
    }

    /// what's typed in the empty paragraph after a rule doesn't take the rule's line or spacing, but the text's style
    @Test func textAfterARule() throws {
        let card = editingCard()
        type("above\n---\nbelow", into: card)
        #expect(card.markdown == "above\n\n---\n\nbelow")
        let above = try #require(card.storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        let rule = try #require(card.storage.attribute(.paragraphStyle, at: 6, effectiveRange: nil) as? NSParagraphStyle)
        let below = try #require(card.storage.attribute(.paragraphStyle, at: card.storage.length - 1, effectiveRange: nil) as? NSParagraphStyle)
        #expect(rule.maximumLineHeight > 0)
        #expect(below == above)
        #expect(below.maximumLineHeight == 0)

        let inserted = makeCard()
        inserted.isEditable = true
        inserted.markdown = "above"
        inserted.selection = NSRange(location: 5, length: 0)
        inserted.insertRule()
        type("below", into: inserted)
        let paragraph = CardMarkdown.attributes(for: .paragraph, fontSize: 12, paragraph: inserted.topStyle)[.paragraphStyle] as? NSParagraphStyle
        let typed = inserted.storage.attribute(.paragraphStyle, at: inserted.storage.length - 1, effectiveRange: nil) as? NSParagraphStyle
        #expect(typed == paragraph)
        #expect(typed?.maximumLineHeight == 0)
    }

    @Test func ruleAndCode() {
        let card = editingCard()
        type("above\n---\n```swift\nlet a = 1\n```\nbelow", into: card)
        #expect(card.markdown == "above\n\n---\n\n```swift\nlet a = 1\n```\n\nbelow")
    }

    @Test func offByDefault() {
        let card = makeCard()
        card.isEditable = true
        type("# **not**", into: card)
        #expect(card.storage.string == "# **not**")
    }
}

// MARK: -

/// a card with an undo manager of its own, as an app's window or document gives it
final class UndoableCard: CardTextView {
    let undo = UndoManager()
    override var undoManager: UndoManager? { undo }
}

/// pasted Markdown is converted as typed Markdown is, lit:d628d658
@MainActor struct PastedMarkdownTests {

    func editingCard(_ card: CardTextView = makeCard()) -> CardTextView {
        card.isEditable = true
        card.convertsTypedMarkdown = true
        return card
    }

    /// @returns a private pasteboard, never the general one, with the
    /// @param markdown and
    /// @param plain text provided, and the
    /// @param rtf text provided as RTF, as another app's copy has it
    func pasteboard(markdown: String? = nil, plain: String? = nil, rtf: String? = nil) -> NSPasteboard {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("CardViewTests.paste"))
        pasteboard.clearContents()
        if let markdown {
            pasteboard.setString(markdown, forType: NSPasteboard.PasteboardType(CardTextView.markdownPasteboardType))
        }
        if let plain {
            pasteboard.setString(plain, forType: .string)
        }
        if let rtf {
            let styled = NSAttributedString(string: rtf, attributes: [.font: NSFont(name: "Times New Roman", size: 30) ?? NSFont.systemFont(ofSize: 30)])
            pasteboard.setData(styled.rtf(from: NSRange(location: 0, length: styled.length)), forType: .rtf)
        }
        return pasteboard
    }

    /// paste the
    /// @param markdown provided into the
    /// @param card at its selection, as Paste does
    func paste(_ markdown: String, into card: CardTextView) {
        #expect(card.readSelection(from: pasteboard(plain: markdown)))
    }

    @Test func intoAnEmptyCard() {
        let card = editingCard()
        let markdown = "**bold**, *italic*, `code` and [a link](https://istumbler.net)\n\n# Title\n\n- one\n- two\n\n> quoted\n\n1. first\n\n```swift\nlet a = 1\n```"
        paste(markdown, into: card)
        #expect(card.markdown == markdown)
        #expect(!card.storage.string.contains("**") && !card.storage.string.contains("# "))
        #expect(card.selection == NSRange(location: card.storage.length, length: 0)) // after it
    }

    @Test func midLine() {
        let card = editingCard()
        card.markdown = "say ."
        card.selection = NSRange(location: 4, length: 0)
        paste("> a *quoted* word", into: card) // one paragraph, in the paragraph it lands in
        #expect(card.markdown == "say a *quoted* word.")
        card.markdown = "say ."
        card.selection = NSRange(location: 4, length: 0)
        paste("# A heading", into: card) // its inline styles only, not a heading's bold
        #expect(card.markdown == "say A heading.")
        card.markdown = "say ."
        card.selection = NSRange(location: 4, length: 0)
        paste("*first*\n\n## Second\n\n- third", into: card) // the first in the paragraph it lands in, the rest their own
        #expect(card.markdown == "say *first*\n\n## Second\n\n- third.")
        card.markdown = "- one\n- two"
        card.selection = NSRange(location: (card.storage.string as NSString).range(of: "one").location + 3, length: 0)
        paste("- **more**\n- items", into: card) // the first joins the list item, its marker gone, the rest are items
        #expect(card.markdown == "- one**more**\n- items\n- two")
    }

    /// one plain paragraph pasted after `# ` is typed is the heading it began
    @Test func intoATypedBlock() {
        let card = editingCard()
        type("# ", into: card)
        paste("**Title**", into: card)
        #expect(card.markdown == "# Title")
    }

    @Test func literalWhenNotConverting() {
        let card = makeCard()
        card.isEditable = true
        #expect(card.readSelection(from: pasteboard(markdown: "**md**", plain: "# **not** converted")))
        #expect(card.storage.string == "# **not** converted")
    }

    @Test func oneUndo() {
        let card = editingCard(UndoableCard(frame: CGRect(x: 0, y: 0, width: 432, height: 600)))
        card.fontSize = 12
        card.allowsUndo = true
        let undo = (card as! UndoableCard).undo
        undo.groupsByEvent = false
        card.markdown = "before"
        card.selection = NSRange(location: 6, length: 0)
        let before = NSAttributedString(attributedString: card.storage)
        undo.beginUndoGrouping()
        paste("**bold**\n\n- one\n- two\n\n---\n\nafter", into: card)
        undo.endUndoGrouping()
        #expect(card.markdown == "before**bold**\n\n- one\n- two\n\n---\n\nafter")
        undo.undo()
        #expect(card.storage.isEqual(to: before))
        undo.redo()
        #expect(card.markdown == "before**bold**\n\n- one\n- two\n\n---\n\nafter")
    }

    /// the Markdown type wins over the plain string, and RTF is never read, its styles can't be written as Markdown
    @Test func markdownTypeWins() {
        let card = editingCard()
        #expect(card.readSelection(from: pasteboard(markdown: "**md**", plain: "plain", rtf: "rtf")))
        #expect(card.markdown == "**md**")
        let plain = editingCard()
        #expect(plain.readSelection(from: pasteboard(plain: "**plain**", rtf: "rtf")))
        #expect(plain.markdown == "**plain**")
        #expect((plain.storage.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize == 12) // not the RTF's
    }

    /// a card's copy writes the selection's Markdown, which another card pastes with its formatting, and its RTF for other apps,
    /// whether it's editable or not
    @Test func copiesMarkdown() {
        let markdown = "# Title\n\n**bold** and `code`\n\n- one\n- two"
        let card = editingCard()
        card.markdown = markdown
        card.selection = NSRange(location: 0, length: card.storage.length)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("CardViewTests.copy"))
        pasteboard.clearContents()
        #expect(card.writeSelection(to: pasteboard, types: card.writablePasteboardTypes)) // as Copy does
        #expect(pasteboard.string(forType: NSPasteboard.PasteboardType(CardTextView.markdownPasteboardType)) == markdown)
        #expect(pasteboard.data(forType: .rtf) != nil)
        let other = editingCard()
        #expect(other.readSelection(from: pasteboard))
        #expect(other.markdown == markdown)

        let history = makeCard() // isn't editable
        history.append("**literal** Markdown") // shown as it is, and pasted as it is
        history.selection = NSRange(location: 0, length: history.storage.length)
        pasteboard.clearContents()
        #expect(history.writeSelection(to: pasteboard, types: history.writablePasteboardTypes))
        #expect(pasteboard.string(forType: .string) == "**literal** Markdown")
        #expect(pasteboard.data(forType: .rtf) != nil)
        #expect(pasteboard.string(forType: NSPasteboard.PasteboardType(CardTextView.markdownPasteboardType)) == "\\*\\*literal\\*\\* Markdown")
        let body = editingCard()
        #expect(body.readSelection(from: pasteboard))
        #expect(body.storage.string == "**literal** Markdown")
    }

    /// a body shown formatted in a card which isn't editable, e.g. a history, is copied and pasted into another body as the
    /// Markdown it was shown from
    @Test func copiesAFormattedBody() throws {
        let source = "**bold** and\n\n- item"
        let history = makeCard()
        history.appendKeyValueLine("type", value: "defect", labels: CardKeyValueLabels(labels: [:]), readOnly: true)
        let start = history.storage.length
        history.appendMarkdown(source)
        history.selection = NSRange(location: start, length: history.storage.length - start)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("CardViewTests.copy"))
        pasteboard.clearContents()
        #expect(history.writeSelection(to: pasteboard, types: history.writablePasteboardTypes))
        #expect(pasteboard.string(forType: NSPasteboard.PasteboardType(CardTextView.markdownPasteboardType)) == source)
        let body = editingCard()
        #expect(body.readSelection(from: pasteboard))
        #expect(body.markdown == source)
    }

    /// key and value lines are copied as `key: value`, not as Markdown's indented code, which their tab would start
    @Test func copiesKeyValueLines() {
        let labels = CardKeyValueLabels(labels: ["type": ["label": "Type"]])
        let history = makeCard()
        history.useColumns([.right(.fraction(0.3)), .left(.points(8))])
        history.appendKeyValueLine("type", value: "defect", labels: labels, readOnly: true)
        history.appendKeyValueLine("body", value: "a *b*\nc", labels: labels, readOnly: true)
        let all = NSRange(location: 0, length: history.storage.length)
        #expect(history.markdown(of: [all]) == "Type: defect\n\nbody: a \\*b\\*\\\nc")
        let body = editingCard()
        body.pasteMarkdown(history.markdown(of: [all]), plain: nil)
        #expect(body.storage.string == "Type: defect\nbody: a *b*\u{2028}c")
        #expect(body.block(at: 0) == .paragraph && body.block(at: body.storage.length - 1) == .paragraph)
    }
}

// MARK: -

@MainActor struct AttachmentTests {

    @Test func fit() {
        #expect(CardAttachment.fit(CGSize(width: 200, height: 100), in: 100) == CGSize(width: 100, height: 50))
        #expect(CardAttachment.fit(CGSize(width: 50, height: 100), in: 100) == CGSize(width: 50, height: 100))
    }

    /// a rule is as wide as what's left of its line, and as tall as the line, whatever its thickness
    @Test func ruleFillsLine() {
        let rule = CardRuleAttachment(width: 2)
        let view = rule.makeView()
        #expect(rule.size(of: view, lineWidth: 300, font: nil) == CGSize(width: 300, height: 2))
        #expect(rule.bounds(of: view, lineWidth: 300, font: nil, lineHeight: 8, baseline: 5) == CGRect(x: 0, y: -3, width: 300, height: 8))
    }

    /// a rule's line is the rule and as much of its gaps as it can take on both sides, its paragraph's spacing the rest
    @Test func ruleParagraphStyle() throws {
        let metrics = CardRuleMetrics(above: 5, below: 3)
        let text = NSMutableParagraphStyle()
        text.paragraphSpacing = 1
        text.lineSpacing = 2
        text.headIndent = 10
        let style = metrics.paragraphStyle(text, width: 1, spacingAbove: 1, spacingBelow: 0)
        #expect(style.minimumLineHeight == 7 && style.maximumLineHeight == 7) // 3 points on each side of the rule
        #expect(style.paragraphSpacingBefore == 1) // with the 1 after the paragraph above and the 3 in the line, 5
        #expect(style.paragraphSpacing == 0)
        #expect(style.lineSpacing == 0)
        #expect(style.headIndent == 10)

        let crowded = metrics.paragraphStyle(text, width: 1, spacingAbove: 8, spacingBelow: 0) // more than the gap above
        #expect(crowded.maximumLineHeight == 1)
        #expect(crowded.paragraphSpacingBefore == 0)
        #expect(crowded.paragraphSpacing == 3)

        let read = try CardMarkdown.attributedString(from: "Above\n\n---\n\nBelow", fontSize: 12)
        let rule = try #require(read.attribute(.paragraphStyle, at: 6, effectiveRange: nil) as? NSParagraphStyle)
        #expect(read.attribute(.attachment, at: 6, effectiveRange: nil) is CardRuleAttachment)
        #expect(read.attribute(.paragraphStyle, at: 7, effectiveRange: nil) as? NSParagraphStyle == rule) // and the newline ending it
        #expect((read.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?.paragraphSpacing == 3) // no more than the gap
        #expect((read.attribute(.paragraphStyle, at: 8, effectiveRange: nil) as? NSParagraphStyle)?.maximumLineHeight == 0)
    }

    /// the rule is drawn inside its short line, not clipped by it
    @Test func ruleFitsItsLine() throws {
        let card = makeCard()
        card.append("Above")
        card.appendRule()
        card.append("Below")
        let manager = try #require(card.textLayoutManager)
        manager.ensureLayout(for: manager.documentRange)
        var lines: [CGRect] = []
        var ruleFrame: CGRect?
        manager.enumerateTextLayoutFragments(from: manager.documentRange.location, options: [.ensuresLayout]) { fragment in
            lines.append(fragment.textLineFragments.first?.typographicBounds ?? .null)
            if let provider = fragment.textAttachmentViewProviders.first {
                ruleFrame = fragment.frameForTextAttachment(at: provider.location)
            }
            return true
        }
        try #require(lines.count == 3)
        let rule = try #require(ruleFrame)
        #expect(lines[1].height < lines[0].height) // shorter than the text's
        #expect(lines[1].height <= 7)
        #expect(rule.minY >= lines[1].minY && rule.maxY <= lines[1].maxY)
    }

    /// text appended right after a rule or section starts a paragraph of its own, since the rule ends its paragraph:
    /// in the rule's paragraph it was held to the rule's short line and drawn over the rule
    @Test(arguments: ["text", "link", "formatted", "attributed", "section text", "section link"])
    func textAfterRuleHasItsOwnParagraph(_ appended: String) throws {
        let card = makeCard()
        card.append("Above")
        if appended.hasPrefix("section") {
            card.appendSection("Section")
        }
        else {
            card.appendRule()
        }
        switch appended {
        case "link", "section link": card.appendLink(URL(string: "https://example.com/a/long/path/which/wraps/onto/a/second/line/of/the/card")!)
        case "formatted": card.appendFormatted(NSNumber(value: 2020))
        case "attributed": card.appendAttributed(NSAttributedString(string: "Below"))
        default: card.append("Below")
        }
        let text = card.storage.string as NSString
        let rule = text.range(of: String(Character(.attachmentCharacter)), options: .backwards).location
        #expect(text.character(at: rule + 1) == 0x0A) // the rule's paragraph ends right after it
        let gaps = ruleGaps(card)
        try #require(gaps.count == 1)
        let standard = CardRuleMetrics.standard(fontSize: 12)
        #expect(abs(gaps[0].below - standard.below) <= 0.5, "below \(gaps[0].below)")
    }

    /// a row which starts its own line follows a rule, or a line which has ended, without a blank line between them
    @Test func startLine() {
        let card = makeCard()
        card.startLine()
        #expect(card.storage.string.isEmpty) // an empty card is at the start of a line
        card.append("Above")
        card.appendRule()
        card.startLine()
        card.append("Row")
        card.startLine()
        card.append("Next")
        #expect(card.storage.string == "Above\n\u{FFFC}\nRow\nNext")
    }

    /// an appended rule ends its paragraph with its newline, so the next line follows right below it, without a blank line
    @Test func ruleEndsItsParagraph() {
        let card = makeCard()
        card.append("Above")
        card.appendRule()
        #expect(card.storage.string.hasSuffix("\u{FFFC}\n"))
        card.append("Below")
        #expect(card.storage.string == "Above\n\u{FFFC}\nBelow")
    }

    /// a rule runs between its paragraph's indents, whatever its alignment, as text in that paragraph does
    @Test(arguments: [NSTextAlignment.natural, .center])
    func ruleKeepsIndents(_ alignment: NSTextAlignment) throws {
        let card = makeCard()
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.firstLineHeadIndent = 50
        style.headIndent = 50
        style.tailIndent = -40 // from the trailing edge
        card.push(style)
        card.append("Above")
        card.appendRule()
        card.popStyle()
        let manager = try #require(card.textLayoutManager)
        let container = try #require(manager.textContainer)
        manager.ensureLayout(for: manager.documentRange)
        var rule: CGRect?
        manager.enumerateTextLayoutFragments(from: manager.documentRange.location, options: [.ensuresLayout]) { fragment in
            for provider in fragment.textAttachmentViewProviders where provider.textAttachment is CardRuleAttachment {
                let origin = fragment.layoutFragmentFrame.origin
                rule = fragment.frameForTextAttachment(at: provider.location).offsetBy(dx: origin.x, dy: origin.y)
            }
            return true
        }
        let frame = try #require(rule)
        let padding = container.lineFragmentPadding
        #expect(abs(frame.minX - (padding + 50)) <= 0.5, "starts at \(frame.minX)")
        #expect(abs(frame.maxX - (container.size.width - padding - 40)) <= 0.5, "ends at \(frame.maxX) of \(container.size.width)")
    }

    // MARK: - Rule Metrics

    /// the gaps between rules and the text around them, measured in the card as TextKit lays it out at 12 points,
    /// before `CardRuleMetrics`: a rule appended after a line of text, and one read from Markdown between paragraphs
    static let oldAppendedGaps: (above: CGFloat, below: CGFloat) = (2, 6)
    static let oldMarkdownGaps: (above: CGFloat, below: CGFloat) = (14, 18)

    enum RuleSource: String, CaseIterable, CustomTestStringConvertible {
        case appended, section, markdown, typed, inserted

        var testDescription: String { rawValue }

        /// @returns a card with a rule between two lines of text, from this source, with the
        /// @param metrics provided, or the standard ones
        @MainActor func card(metrics: CardRuleMetrics? = nil) -> CardTextView {
            let card = makeCard()
            card.ruleMetrics = metrics
            switch self {
            case .appended:
                card.append("Above")
                card.appendRule()
                card.append("Below")
            case .section:
                card.append("Above")
                card.appendSection("Section", image: nil, attributes: [:])
                card.append("Below")
            case .markdown:
                card.markdown = "Above\n\n---\n\nBelow"
            case .typed:
                card.isEditable = true
                card.convertsTypedMarkdown = true
                type("Above\n---\nBelow", into: card)
            case .inserted:
                card.isEditable = true
                card.append("Above")
                card.selection = NSRange(location: 5, length: 0)
                card.insertRule()
                type("Below", into: card)
            }
            return card
        }
    }

    /// a rule's gaps in the laid out card are its metrics, wherever it came from
    @Test(arguments: RuleSource.allCases)
    func standardRuleGaps(_ source: RuleSource) throws {
        let gaps = ruleGaps(source.card())
        try #require(gaps.count == 1)
        let standard = CardRuleMetrics.standard(fontSize: 12)
        #expect(standard == CardRuleMetrics(above: 3, below: 3))
        #expect(abs(gaps[0].above - standard.above) <= 0.5, "above \(gaps[0].above)")
        #expect(abs(gaps[0].below - standard.below) <= 0.5, "below \(gaps[0].below)")
    }

    /// a card's own metrics are used by each of its rules
    @Test(arguments: RuleSource.allCases)
    func customRuleGaps(_ source: RuleSource) throws {
        let metrics = CardRuleMetrics(above: 1, below: 9)
        let gaps = ruleGaps(source.card(metrics: metrics))
        try #require(gaps.count == 1)
        #expect(abs(gaps[0].above - metrics.above) <= 0.5, "above \(gaps[0].above)")
        #expect(abs(gaps[0].below - metrics.below) <= 0.5, "below \(gaps[0].below)")
    }

    /// the gaps of rules at other font sizes, and thicker rules, are their metrics too
    @Test(arguments: [10, 13, 17, 24] as [CGFloat])
    func ruleGapsAtSize(_ size: CGFloat) throws {
        let card = makeCard()
        card.fontSize = size
        card.markdown = "# Title\n\n---\n\n- item"
        card.appendRule(width: 2.5)
        card.append("Below")
        let gaps = ruleGaps(card)
        let standard = CardRuleMetrics.standard(fontSize: size)
        try #require(gaps.count == 2)
        for gap in gaps {
            #expect(abs(gap.above - standard.above) <= 0.5 && abs(gap.below - standard.below) <= 0.5, "\(gap) at \(size)")
        }
    }

    /// the spacing of the paragraphs around a rule is part of its gaps, including the line spacing TextKit 2 puts above
    /// the first line of the paragraph below it
    @Test func ruleGapsWithSpacing() throws {
        let card = makeCard()
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 1
        style.paragraphSpacing = 1
        style.paragraphSpacingBefore = 1
        card.push(style)
        card.append("One")
        card.appendNewline()
        card.append("Above")
        card.appendRule()
        card.append("Below")
        let gap = try #require(ruleGaps(card).first)
        #expect(abs(gap.above - 3) <= 0.5 && abs(gap.below - 3) <= 0.5, "\(gap)")
    }

    /// the standard gaps are tighter than the old ones: much tighter in Markdown, and below an appended rule,
    /// whose gap above was 2 points and is now a quarter of the font size, 3, so it's clear of the descenders
    @Test func standardIsTighter() throws {
        let appended = try #require(ruleGaps(RuleSource.appended.card()).first)
        let markdown = try #require(ruleGaps(RuleSource.markdown.card()).first)
        #expect(markdown.above < Self.oldMarkdownGaps.above && markdown.below < Self.oldMarkdownGaps.below)
        #expect(appended.below < Self.oldAppendedGaps.below)
        #expect(appended.above + appended.below < Self.oldAppendedGaps.above + Self.oldAppendedGaps.below)
    }

    /// a rule inserted under a paragraph with more spacing after it than the gap above can't close it, the gap is that spacing,
    /// the paragraph's style isn't changed, the gap below is still the metrics'
    @Test func ruleUnderSpacedParagraph() throws {
        let card = makeCard()
        card.isEditable = true
        card.markdown = "Above"
        let spacing = try #require((card.storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?.paragraphSpacing)
        card.selection = NSRange(location: 5, length: 0)
        card.insertRule()
        type("Below", into: card)
        let gap = try #require(ruleGaps(card).first)
        #expect(spacing == 6)
        #expect((card.storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?.paragraphSpacing == spacing)
        #expect(abs(gap.above - spacing) <= 0.5)
        #expect(abs(gap.below - 3) <= 0.5)
    }

    /// the line of text typed after a rule is as tall as the text's, not the rule's line
    @Test func lineAfterARule() throws {
        let card = RuleSource.typed.card()
        let manager = try #require(card.textLayoutManager)
        var heights: [CGFloat] = []
        manager.enumerateTextLayoutFragments(from: manager.documentRange.location, options: [.ensuresLayout]) { fragment in
            heights.append(fragment.textLineFragments.first?.typographicBounds.height ?? 0)
            return true
        }
        try #require(heights.count == 3)
        #expect(heights[2] == heights[0])
        #expect(heights[1] < heights[0])
    }

    @Test func imageScales() {
        let image = symbol("star")
        let attachment = CardImageAttachment(image: image, maxWidth: 4)
        let size = attachment.size(of: attachment.makeView(), lineWidth: 300, font: nil)
        #expect(size.width == 4)
    }

    @Test func buttonMarkdown() {
        let button = CardButtonAttachment(title: "Open", url: URL(string: "https://istumbler.net")!)
        #expect(button.markdown(relativeTo: nil) == "[Open](https://istumbler.net)")
        #expect(CardButtonAttachment(title: "Act") {}.markdown(relativeTo: nil) == nil)
    }
}

// MARK: -

@MainActor struct KeyValueTests {

    let labels = CardKeyValueLabels(labels: [
        "size": ["label": "Size", "formatter": "CardBytesFormatter"],
        "rate": ["label": "Rate", "units": "Hz"],
        "protection": ["label": "Protection", "values": ["none": "None", "complete": "Complete"]],
        "link": ["formatter": "CardLinkFormatter", "symbol": "link"],
        "Priority": ["editor": "menu", "editor/choices": ["⇈", "↑", "↓", "⇊"], "values": ["⇈": "Highest"]],
        "level": ["editor": "radio", "values": ["b": "Bee", "a": "Ay"]]
    ])

    @Test func labelsAndReadableKeys() {
        #expect(labels.label(forKey: "size") == "Size")
        #expect(labels.label(forKey: "kMDItemFSSize") == "FS Size")
        #expect(CardKeyValueLabels.readable("SubsecTimeOriginal") == "Subsec Time Original")
        #expect(CardKeyValueLabels.readable("public.url") == "public.url")
        #expect(labels.symbol(forKey: "link") == "link")
    }

    @Test func formatterByClassName() {
        #expect(labels.formatter(forKey: "size") is CardBytesFormatter)
        #expect(labels.formatter(forKey: "link") is CardLinkFormatter)
        #expect(labels.formatter(forKey: "unknown") == nil)
        let rate = labels.formatter(forKey: "rate") as? CardUnitsFormatter
        #expect(rate?.units == "Hz")
        #expect(rate?.string(for: NSNumber(value: 440)) == "440\u{202F}Hz")
    }

    @Test func valuesFormatter() {
        let formatter = labels.formatter(forKey: "protection")
        #expect(formatter is CardValuesFormatter)
        #expect(formatter?.string(for: "complete") == "Complete")
        #expect(formatter?.string(for: "other") == "other")
    }

    @Test func merging() {
        let merged = labels.merging(["size": ["label": "Bytes"], "new": ["label": "New"]])
        #expect(merged.label(forKey: "size") == "Bytes")
        #expect(merged.formatter(forKey: "size") is CardBytesFormatter) // the rest of the key is kept
        #expect(merged.label(forKey: "new") == "New")
    }

    @Test func links() {
        let formatter = CardLinkFormatter()
        let commit = "data:git/commit,1e19653ad169a79cf7734a479a8fb5788b97bec8"
        #expect(formatter.string(for: commit) == "commit 1e19653")
        #expect(formatter.string(for: "lit:3f93fa15") == "lit:3f93fa15")
        #expect(formatter.string(for: "not a link") == "not a link")
        for link in ["https://istumbler.net", "lit:3f93fa15", commit] {
            let formatted = formatter.attributedString(for: link, withDefaultAttributes: [:])
            #expect((formatted?.attribute(.link, at: 0, effectiveRange: nil) as? URL)?.absoluteString == link)
        }
        #expect(formatter.attributedString(for: "plain", withDefaultAttributes: [:])?.attribute(.link, at: 0, effectiveRange: nil) == nil)
    }

    @Test func appendKeyValue() {
        let card = makeCard()
        card.appendKeyValue("size", value: NSNumber(value: 2_500), labels: labels)
        card.appendKeyValue("missing", value: nil, labels: labels)
        #expect(card.storage.string == "\tSize\t2.5\u{202F}kB\n")
    }

    @Test func appendKeyValueWithANote() {
        let card = makeCard()
        card.appendKeyValue("size", value: NSNumber(value: 2_500), labels: labels, note: "never copied")
        card.appendKeyValue("size", value: NSNumber(value: 2_500), labels: labels, note: "")
        #expect(card.storage.string == "\tSize\t2.5\u{202F}kB (never copied)\n\tSize\t2.5\u{202F}kB\n")
        let note = (card.storage.string as NSString).range(of: "(never copied)")
        let gray = card.storage.attribute(.foregroundColor, at: note.location, effectiveRange: nil) as? ILColor
        #expect(gray != nil && gray != card.storage.attribute(.foregroundColor, at: 1, effectiveRange: nil) as? ILColor)
    }

    // MARK: - Editors

    @Test func choices() {
        #expect(labels.editorType(forKey: "Priority") == .menu)
        #expect(labels.editorType(forKey: "size") == nil)
        #expect(labels.choices(forKey: "Priority").map(\.value) == ["⇈", "↑", "↓", "⇊"])
        #expect(labels.choices(forKey: "Priority").first?.label == "Highest")
        #expect(labels.choices(forKey: "level") == [CardChoice(value: "a", label: "Ay"), CardChoice(value: "b", label: "Bee")])
    }

    @Test func appendEditor() {
        let card = makeCard()
        let editor = card.appendEditor("Priority", value: "↑", editors: labels) { _ in }
        #expect(editor?.type == .menu)
        #expect(card.storage.string == "\tPriority\t\u{FFFC}\n")
        #expect(card.appendEditor("size", value: NSNumber(value: 2_000), editors: labels) { _ in } == nil) // formatted instead
    }

    /// an editor of the
    /// @param type provided for the
    /// @param value, and the values it reports
    func editor(_ type: CardEditorType, _ value: Any?, choices: [String] = []) -> (CardEditorAttachment, Reported) {
        let reported = Reported()
        let editor = CardEditorAttachment(key: "key", type: type, value: value, choices: choices.map { CardChoice(value: $0) }) {
            reported.values.append($0)
        }
        return (editor, reported)
    }

    final class Reported {
        var values: [Any?] = []
    }

    @Test func editorValues() {
        #expect(editor(.toggle, "yes").0.boolValue)
        #expect(!editor(.toggle, NSNumber(value: false)).0.boolValue)
        #expect(editor(.tags, "a, b,,c").0.tagsValue == ["a", "b", "c"])
        #expect(editor(.tags, ["x", "y"]).0.stringValue == "x, y")
        #expect(editor(.menu, "other", choices: ["a"]).0.shownChoices.map(\.value) == ["a", "other"]) // the value isn't lost
        let (kept, _) = editor(.text, "x")
        let first = kept.makeView()
        let second = kept.makeView()
        #expect(first !== second && kept.control?.superview === second) // the same control, which keeps its focus, in the newest holder
        #expect(first.subviews.isEmpty)
    }

#if canImport(AppKit)
    /// perform the action of the
    /// @param control provided
    func fire(_ control: NSControl) {
        control.sendAction(control.action, to: control.target)
    }

    @Test func textRoundTrip() {
        let (text, reported) = editor(.text, "old")
        let field = text.control(NSTextField.self)
        #expect(field.stringValue == "old")
        field.stringValue = "new"
        fire(field)
        #expect(text.value as? String == "new")
        #expect(reported.values.last as? String == "new")

        let (combo, _) = editor(.text, "a", choices: ["a", "b"])
        let box = combo.control(NSComboBox.self)
        #expect(box.numberOfItems == 2)
        box.stringValue = "b"
        fire(box)
        #expect(combo.value as? String == "b")
    }

    @Test func tagsRoundTrip() {
        let (tags, reported) = editor(.tags, ["a"])
        let field = tags.control(NSTokenField.self)
        field.objectValue = ["a", "b"]
        fire(field)
        #expect(tags.value as? [String] == ["a", "b"])
        #expect(reported.values.count == 1)
    }

    @Test func menuRoundTrip() {
        let (menu, reported) = editor(.menu, "↑", choices: ["⇈", "↑", "↓"])
        let popUp = menu.control(NSPopUpButton.self)
        #expect(popUp.indexOfSelectedItem == 1)
        popUp.selectItem(at: 2)
        fire(popUp)
        #expect(menu.value as? String == "↓")
        #expect(reported.values.last as? String == "↓")
    }

    @Test func toggleRoundTrip() {
        let (toggle, reported) = editor(.toggle, NSNumber(value: false))
        let check = toggle.control(NSButton.self)
        #expect(check.state == .off)
        check.state = .on
        fire(check)
        #expect(toggle.boolValue)
        #expect(reported.values.last as? Bool == true)
    }

    @Test func radioRoundTrip() {
        let (radio, reported) = editor(.radio, "a", choices: ["a", "b"])
        let group = radio.control(NSStackView.self)
        let buttons = group.arrangedSubviews.compactMap { $0 as? NSButton }
        #expect(buttons.map(\.state) == [.on, .off])
        fire(buttons[1])
        #expect(buttons.map(\.state) == [.off, .on])
        #expect(radio.value as? String == "b")
        #expect(reported.values.count == 1)
    }

    @Test func buttonReportsItsValue() {
        let (button, reported) = editor(.button, "Remove")
        let control = button.control(NSButton.self)
        #expect(control.title == "Remove")
        fire(control)
        fire(control)
        #expect(reported.values.compactMap { $0 as? String } == ["Remove", "Remove"])
    }

    @Test func colorRoundTrip() {
        let (color, reported) = editor(.color, "#FF8000")
        let well = color.control(NSColorWell.self)
        #expect(well.color.usingColorSpace(.sRGB)?.redComponent == 1)
        well.color = ILColor(srgbRed: 0, green: 128.0 / 255, blue: 1, alpha: 1)
        fire(well)
        #expect(color.value as? String == "#0080FF")
        #expect(reported.values.count == 1)
    }

    @Test func textFillsTheLine() {
        let (text, _) = editor(.text, "x")
        let size = text.size(of: text.makeView(), lineWidth: 300, font: nil)
        #expect(size.width == 298)
        #expect(size.height > 0)
        text.width = 120
        #expect(text.size(of: text.makeView(), lineWidth: 300, font: nil).width == 120)
        #expect(text.size(of: text.makeView(), lineWidth: 100, font: nil).width == 98)
    }
#endif
}

// MARK: -

@MainActor struct KeyValueTextTests {

    let labels = CardKeyValueLabels(labels: ["type": ["label": "Type"]])

    func text(_ string: String) -> NSAttributedString {
        NSAttributedString(string: string)
    }

    @Test func parsesLines() {
        let string = text("\tType\taffordance\nowner\tme\nplan: one\u{2028}two\n\n  \nkey only\n")
        let lines = CardKeyValueText.lines(in: string, range: NSRange(location: 0, length: string.length))
        #expect(lines.map(\.key) == ["Type", "owner", "plan", "key only"])
        #expect(lines.map(\.value) == ["affordance", "me", "one\ntwo", ""])
        #expect(lines[0].keyRange == NSRange(location: 1, length: 4))
        #expect(lines[0].valueRange == NSRange(location: 6, length: 10))
    }

    @Test func tabsBeforeColons() {
        let string = text("url\thttps://istumbler.net")
        let line = CardKeyValueText.lines(in: string, range: NSRange(location: 0, length: string.length)).first
        #expect(line?.key == "url")
        #expect(line?.value == "https://istumbler.net")
    }

    @Test func lineRoundTrip() {
        let line = CardKeyValueText.line(key: "plan", value: "1. one\n2. two")
        #expect(line == "\tplan\t1. one\u{2028}2. two")
        let parsed = CardKeyValueText.lines(in: text(line), range: NSRange(location: 0, length: (line as NSString).length))
        #expect(parsed.first?.value == "1. one\n2. two")
        #expect(CardKeyValueText.plainText("a\u{FFFC}b\u{2028}c") == "ab\nc")
    }

    @Test func readOnlyLines() {
        let card = makeCard()
        card.appendKeyValueLine("type", value: "affordance", labels: labels)
        card.appendKeyValueLine("links", value: "lit:3f93fa15", labels: labels, readOnly: true)
        card.appendKeyValueLine("owner", value: "me", labels: labels)
        #expect(card.storage.string == "\tType\taffordance\n\tlinks\tlit:3f93fa15\n\towner\tme\n")
        let lines = CardKeyValueText.lines(in: card.storage, range: NSRange(location: 0, length: card.storage.length))
        #expect(lines.map(\.key) == ["Type", "owner"])

        #expect(card.allowsKeyValueEdit(in: NSRange(location: 6, length: 3), replacement: "x")) // in a value
        #expect(!card.allowsKeyValueEdit(in: NSRange(location: 20, length: 2), replacement: "")) // in the read-only line
        #expect(!card.allowsKeyValueEdit(in: NSRange(location: 17, length: 0), replacement: "x")) // before it
        #expect(!card.allowsKeyValueEdit(in: NSRange(location: 16, length: 1), replacement: "")) // joining it to the line before
        #expect(card.allowsKeyValueEdit(in: NSRange(location: 16, length: 0), replacement: "\n")) // a new line before it
        card.appendRule()
        #expect(!card.allowsKeyValueEdit(in: NSRange(location: card.storage.length - 2, length: 2), replacement: "")) // the rule
    }

    @Test func stylingKeepsTheText() {
        let card = makeCard()
        card.appendKeyValueLine("type", value: "affordance", labels: labels)
        card.storage.append(NSAttributedString(string: "\tdepends\tlit:beeaa20f\n", attributes: [.font: NSFont.systemFont(ofSize: 30)]))
        let before = card.storage.string
        let all = NSRange(location: 0, length: card.storage.length)
        card.styleKeyValueLines(in: all)
        card.styleKeyValueLines(in: all)
        #expect(card.storage.string == before)
        let depends = (before as NSString).range(of: "depends")
        let value = (before as NSString).range(of: "lit:beeaa20f")
        #expect((card.storage.attribute(.font, at: value.location, effectiveRange: nil) as? NSFont)?.pointSize == 12) // the pasted font is gone
        #expect(card.storage.attribute(.font, at: depends.location, effectiveRange: nil) as? NSFont
                == card.attributes(.strong)[.font] as? NSFont)
        #expect((card.storage.attribute(.link, at: value.location, effectiveRange: nil) as? URL)?.absoluteString == "lit:beeaa20f")
    }

    @Test func copiesPlainText() {
        let card = makeCard()
        card.appendKeyValueLine("type", value: "one\ntwo", labels: labels)
        card.appendButton("Act") {}
        card.selection = NSRange(location: 0, length: card.storage.length)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("CardViewTests.copy"))
        pasteboard.clearContents()
        #expect(card.writeSelection(to: pasteboard, types: card.writablePasteboardTypes)) // as Copy does
        #expect(pasteboard.string(forType: .string) == "\tType\tone\ntwo\n")
    }

    @Test func dropDowns() {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 432, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        let card = makeCard()
        window.contentView = card
        card.appendKeyValueLine("type", value: "a", labels: labels)
        card.appendKeyValueLine("other", value: "longer value", labels: labels)
        var chosen: [String] = []
        let dropDowns = CardDropDowns()
        let choices = [CardChoice(value: "a"), CardChoice(value: "b")]
        dropDowns.update(card, items: [CardDropDowns.Item(location: 7, choices: choices, current: "a") { chosen.append($0) },
                                       CardDropDowns.Item(location: 27, choices: choices, current: "b") { chosen.append($0) }])
        #expect(dropDowns.buttons.count == 2)
        #expect(dropDowns.buttons.allSatisfy { $0.superview === card })
        let first = dropDowns.buttons[0].frame
        let second = dropDowns.buttons[1].frame
        #expect(second.minY > first.minY) // on the next line
        #expect(second.minX > first.minX) // after the longer value

        let popUp = dropDowns.buttons[0] as! NSPopUpButton
        #expect(popUp.itemArray.map(\.state) == [.off, .on, .off])
        popUp.selectItem(at: 2)
        popUp.sendAction(popUp.action, to: popUp.target)
        #expect(chosen == ["b"])

        dropDowns.update(card, items: [])
        #expect(dropDowns.buttons.isEmpty)
        #expect(popUp.superview == nil)
    }

    @Test func markdownReadInIsNormalized() throws {
        let card = makeCard()
        card.isEditable = true
        card.appendMarkdown("Before\n\n- one\n- two\n  - nested\n\n1. first\n2. second\n\n> quote\n\n---\n\nAfter")
        let read = NSAttributedString(attributedString: card.storage)
        card.normalizeBlocks()
        #expect(card.storage.string == read.string) // a numbered list after a bulleted one counts from 1
        #expect(card.storage.isEqual(to: read)) // so a card's text that isn't edited stays as it was read
    }

    @Test func formatting() {
        let card = makeCard()
        card.isEditable = true
        card.append("Some text")
        let formatting = CardFormatting()
        formatting.card = card
        card.selection = NSRange(location: 0, length: 4)
        formatting.selectionChanged()
        #expect(!formatting.isBold)
        formatting.toggleBold()
        #expect(formatting.isBold)
        #expect((card.storage.attribute(.font, at: 0, effectiveRange: nil) as! ILFont).isBold)
        formatting.setBlock(.listItem(ordered: false, depth: 0))
        #expect(formatting.isBlock(.listItem(ordered: false, depth: 3)))
        #expect(card.markdown.hasPrefix("- **Some**"))
        formatting.isEnabled = false // e.g. the selection is outside the part of the card that's formatted
        formatting.toggleItalic()
        #expect(!formatting.isItalic)
    }

    @Test func dropDownActions() {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 432, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        let card = makeCard()
        window.contentView = card
        card.appendKeyValueLine("link", value: "https://example.com", labels: labels)
        var chosen: [String] = []
        var performed: [String] = []
        let dropDowns = CardDropDowns()
        let item = CardDropDowns.Item(location: 6, choices: [CardChoice(value: "a")], current: "",
                                      actions: [CardDropDowns.Action("Open", symbol: "link") { performed.append("open") },
                                                CardDropDowns.Action("Find") { performed.append("find") }],
                                      symbol: "circle.fill", tint: .red, primary: { performed.append("primary") },
                                      help: "Changed") { chosen.append($0) }
        dropDowns.update(card, items: [item])
        let popUp = dropDowns.buttons[0] as! NSPopUpButton
        #expect(popUp.itemArray.map(\.title) == ["", "a", "", "Open", "Find"]) // the button, the choices, a separator, the actions
        #expect(popUp.itemArray[2].isSeparatorItem)
        #expect(popUp.toolTip == "Changed")
        popUp.selectItem(at: 4)
        popUp.sendAction(popUp.action, to: popUp.target)
        popUp.selectItem(at: 1)
        popUp.sendAction(popUp.action, to: popUp.target)
        #expect(performed == ["find"])
        #expect(chosen == ["a"])
        (popUp as? CardDropDownButton)?.primary?()
        #expect(performed == ["find", "primary"])
    }

    /// a marked drop-down keeps its symbol and tint, and draws its mark behind them
    @Test func dropDownMark() throws {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 432, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        let card = makeCard()
        window.contentView = card
        card.appendKeyValueLine("type", value: "a", labels: labels)
        card.appendKeyValueLine("other", value: "b", labels: labels)
        let choices = [CardChoice(value: "a"), CardChoice(value: "b")]
        let marked = CardDropDowns.Item(location: 7, choices: choices, current: "a", tint: .blue, mark: .red) { _ in }
        #expect(marked.symbol == "chevron.down") // a plain chevron, the default
        #expect(marked.tint == .blue && marked.mark == .red)
        #expect(CardDropDowns.Item(location: 7, choices: choices, current: "a") { _ in }.mark == nil)

        let dropDowns = CardDropDowns()
        dropDowns.update(card, items: [marked, CardDropDowns.Item(location: 16, choices: choices, current: "b") { _ in }])
        let images = try dropDowns.buttons.map { try #require(($0 as? NSPopUpButton)?.itemArray.first?.image) }
        #expect(images[1].isTemplate) // unmarked, as it was

        /// the counts of the image's pixels which are mostly red, the mark, and mostly blue, the tinted symbol
        func inks(_ image: NSImage) throws -> (red: Int, blue: Int) {
            let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 30, pixelsHigh: 30, bitsPerSample: 8, samplesPerPixel: 4,
                                                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            image.draw(in: CGRect(x: 0, y: 0, width: 30, height: 30))
            NSGraphicsContext.restoreGraphicsState()
            var red = 0, blue = 0
            for y in 0..<30 {
                for x in 0..<30 {
                    guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), color.alphaComponent > 0.5 else { continue }
                    if color.redComponent > 0.8, color.blueComponent < 0.3 { red += 1 }
                    if color.blueComponent > 0.8, color.redComponent < 0.3 { blue += 1 }
                }
            }
            return (red, blue)
        }
        let ink = try inks(images[0])
        #expect(ink.red > 100) // the dot behind
        #expect(ink.blue > 20) // the chevron and its circle over it
    }

    @Test func dropDownsBeforeValues() {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 432, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        let card = makeCard()
        window.contentView = card
        card.useColumns([.right(.points(100)), .left(.points(CardDropDowns.size.width + CardDropDowns.spacing * 2))])
        card.appendKeyValueLine("type", value: "a", labels: labels) // "\tType\ta\n", its value at 6
        card.appendKeyValueLine("other", value: "longer value", labels: labels) // "\tOther\tlonger value\n", at 15
        card.append("plain") // at 28, at the start of the line, with no room before it
        let dropDowns = CardDropDowns()
        let choices = [CardChoice(value: "a"), CardChoice(value: "b")]
        dropDowns.update(card, items: [6, 15, 28].map { CardDropDowns.Item(location: $0, placement: .before, choices: choices, current: "a") { _ in } })
        let frames = dropDowns.buttons.map(\.frame)
        #expect(frames.count == 3)
        #expect(frames[0].minX == frames[1].minX) // lined up, whatever the values' lengths
        #expect(frames[1].minY > frames[0].minY)
        let valueStart = card.textContainerOrigin.x + (card.textContainer?.lineFragmentPadding ?? 0) + 100
            + CardDropDowns.size.width + CardDropDowns.spacing * 2
        #expect(frames[0].maxX <= valueStart.rounded(.up)) // before the value
        #expect(frames[2].minX > card.textContainerOrigin.x) // after the plain text's start instead
    }
}

// MARK: -

extension CardEditorAttachment {
    /// the editor's control, laid out in a holder, as the type provided
    @MainActor func control<Control>(_ type: Control.Type) -> Control {
        _ = makeView()
        return control as! Control
    }
}

// MARK: - Rule Gaps

/// @returns the gaps above and below each rule in the
/// @param card provided, as TextKit lays it out: from the bottom of the last line of the fragment before the rule's to the top
/// of the line the rule's view draws, and from its bottom to the top of the first line of the fragment after it
@MainActor func ruleGaps(_ card: CardTextView) -> [(above: CGFloat, below: CGFloat)] {
    guard let manager = card.textLayoutManager else { return [] }
    manager.ensureLayout(for: manager.documentRange)
    var lines: [(top: CGFloat, bottom: CGFloat)] = [] // the top of each fragment's first line and the bottom of its last
    var rules: [(index: Int, rect: CGRect)] = []
    manager.enumerateTextLayoutFragments(from: manager.documentRange.location, options: [.ensuresLayout]) { fragment in
        let origin = fragment.layoutFragmentFrame.origin
        let first = fragment.textLineFragments.first?.typographicBounds ?? .zero
        let last = fragment.textLineFragments.last?.typographicBounds ?? .zero
        for provider in fragment.textAttachmentViewProviders {
            if let rule = provider.textAttachment as? CardRuleAttachment {
                let frame = fragment.frameForTextAttachment(at: provider.location).offsetBy(dx: origin.x, dy: origin.y)
                rules.append((lines.count, CardRuleView.line(in: frame, width: rule.width)))
            }
        }
        lines.append((origin.y + first.minY, origin.y + last.maxY))
        return true
    }
    return rules.map { index, rect in
        let above = index > 0 ? rect.minY - lines[index - 1].bottom : rect.minY
        let below = index + 1 < lines.count ? lines[index + 1].top - rect.maxY : .infinity
        return (above, below)
    }
}
