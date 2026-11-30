import Foundation
import KitBridge
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// The typography of a rule, the visible gaps between it and the lines of text above and below it, in points.
/// They're measured from the bottom of the line above, below its descenders, to the rule's top edge,
/// and from the rule's bottom edge to the top of the line below, so they're the same whatever the rule's thickness
public struct CardRuleMetrics: Hashable, Sendable {
    /// the gap from the bottom of the line of text above the rule to its top edge
    public var above: CGFloat
    /// the gap from the rule's bottom edge to the top of the line of text below it
    public var below: CGFloat

    public init(above: CGFloat, below: CGFloat) {
        self.above = above
        self.below = below
    }

    /// the gap on each side of a standard rule, relative to the font size
    static let gapScale: CGFloat = 0.25

    /// @returns the metrics of a rule in text of the
    /// @param fontSize provided, a quarter of it on each side, close to the text it divides but clear of its descenders
    public static func standard(fontSize: CGFloat) -> CardRuleMetrics {
        let gap = (fontSize * gapScale).rounded()
        return CardRuleMetrics(above: gap, below: gap)
    }

    /// @returns the paragraph style of the line of a rule of the
    /// @param width provided, made from the
    /// @param paragraph style of the text around it, between a paragraph with the
    /// @param spacingAbove after it, its `paragraphSpacing`, and one with the
    /// @param spacingBelow before it, its `paragraphSpacingBefore` and `lineSpacing`, which TextKit 2 puts above a paragraph's
    /// first line too, which both add to the gaps.
    /// The rule's line is the rule and as much of the gaps as it can take evenly on both sides, so it's drawn in the middle
    /// of a line the insertion point can be seen in, the rest of each gap is the paragraph's spacing before or after it.
    /// A gap smaller than the spacing next to it can't be closed, the rule's paragraph has no spacing on that side
    /// and the gap is that spacing
    public func paragraphStyle(_ paragraph: NSParagraphStyle, width: CGFloat = 1, spacingAbove: CGFloat = 0,
                               spacingBelow: CGFloat = 0) -> NSParagraphStyle {
        let roomAbove = above - spacingAbove
        let roomBelow = below - spacingBelow
        let pad = max(0, min(roomAbove, roomBelow)).rounded(.down) // whole points, so the rule's drawn where it's placed
        let lineHeight = width + (pad * 2)
        let rule = CardRuleView.line(in: CGRect(x: 0, y: 0, width: 1, height: lineHeight), width: width) // where it's drawn in its line
        let style = paragraph.mutableCopy() as! NSMutableParagraphStyle
        style.minimumLineHeight = lineHeight
        style.maximumLineHeight = lineHeight
        style.lineHeightMultiple = 0
        style.lineSpacing = 0
        style.paragraphSpacingBefore = max(0, roomAbove - rule.minY)
        style.paragraphSpacing = max(0, roomBelow - (lineHeight - rule.maxY))
        return style
    }
}

// MARK: -

/// A rule across the card, from where it starts to the right of the text, drawn in the middle of its paragraph's line,
/// which it fills, with the gaps of its `CardRuleMetrics` above and below it
@objc(CardRuleAttachment)
open class CardRuleAttachment: CardAttachment, @unchecked Sendable {
    public let color: ILColor
    /// the rule's thickness
    public let width: CGFloat
    /// the paragraph style of the text the rule's paragraph style was made from, what's typed after the rule gets it,
    /// nil if the rule was decoded, e.g. when it was pasted
    var textStyle: NSParagraphStyle?

    public init(color: ILColor? = nil, width: CGFloat = 1) {
        self.color = color ?? CardColor.tertiary
        self.width = width
        super.init()
    }

    public required init?(coder: NSCoder) {
        color = CardColor.tertiary
        width = 1
        super.init(coder: coder)
    }

    @MainActor open override func makeView() -> ILView {
        CardRuleView(color: color, width: width)
    }

    /// the rule alone, as thick as it is, its line is usually taller
    @MainActor open override func size(of view: ILView, lineWidth: CGFloat, font: ILFont?) -> CGSize {
        CGSize(width: lineWidth, height: width)
    }

    /// the rule fills its line, from its top to its bottom, so where it's drawn doesn't depend on the font's baseline
    @MainActor open override func bounds(of view: ILView, lineWidth: CGFloat, font: ILFont?, lineHeight: CGFloat, baseline: CGFloat) -> CGRect {
        let height = max(lineHeight, width)
        return CGRect(x: 0, y: baseline - height, width: lineWidth, height: height)
    }

    // MARK: - Paragraph Style

    /// @returns the paragraph style of a rule's line, made from the
    /// @param paragraph style of the text around it, at the
    /// @param fontSize provided, with the gaps of the
    /// @param metrics provided or the standard ones, for text with the same paragraph style on both sides of it
    public static func paragraphStyle(_ paragraph: NSParagraphStyle, fontSize: CGFloat, metrics: CardRuleMetrics? = nil) -> NSParagraphStyle {
        (metrics ?? .standard(fontSize: fontSize)).paragraphStyle(paragraph, spacingAbove: paragraph.paragraphSpacing,
                                                                 spacingBelow: paragraph.paragraphSpacingBefore + paragraph.lineSpacing)
    }
}

// MARK: -

/// Draws a line across its middle, in the color as its appearance resolves it
final class CardRuleView: ILView {
    let color: ILColor
    let width: CGFloat

    init(color: ILColor, width: CGFloat) {
        self.color = color
        self.width = width
        super.init(frame: .zero)
#if canImport(UIKit)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isUserInteractionEnabled = false
#endif
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// @returns the rect of a line of the
    /// @param width provided, across the middle of the
    /// @param bounds provided, on a whole point, the rule's metrics place it with this
    nonisolated static func line(in bounds: CGRect, width: CGFloat) -> CGRect {
        CGRect(x: bounds.minX, y: bounds.minY + ((bounds.height - width) / 2).rounded(), width: bounds.width, height: width)
    }

    override func draw(_ dirtyRect: CGRect) {
        color.setFill()
        let line = Self.line(in: bounds, width: width)
#if canImport(AppKit)
        line.fill()
#else
        UIRectFill(line)
#endif
    }
}
