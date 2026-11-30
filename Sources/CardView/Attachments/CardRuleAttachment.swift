import Foundation
import KitBridge
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// A rule across the card, from where it starts to the right of the text
@objc(CardRuleAttachment)
open class CardRuleAttachment: CardAttachment, @unchecked Sendable {
    public let color: ILColor
    public let width: CGFloat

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

    @MainActor open override func size(of view: ILView, lineWidth: CGFloat, font: ILFont?) -> CGSize {
        CGSize(width: lineWidth, height: width + 2)
    }

    open override func baselineOffset(for size: CGSize, font: ILFont?) -> CGFloat {
        0
    }

    // MARK: - Paragraph Style

    /// the height of a rule's line, relative to the font size: the rule is only a point or two, so a line as tall as the text's
    /// leaves a gap above it, between it and the text it's under
    static let lineScale: CGFloat = 0.6
    /// the room below a rule's paragraph, more than a paragraph of text has, so the text below doesn't crowd the rule
    static let extraSpacing: CGFloat = 2

    /// @returns the paragraph style of a rule's line, made from the
    /// @param paragraph style of the text around it, at the
    /// @param fontSize provided, a short line with a little more room below it
    public static func paragraphStyle(_ paragraph: NSParagraphStyle, fontSize: CGFloat) -> NSParagraphStyle {
        let style = paragraph.mutableCopy() as! NSMutableParagraphStyle
        style.maximumLineHeight = (fontSize * lineScale).rounded()
        style.minimumLineHeight = min(style.minimumLineHeight, style.maximumLineHeight) // a taller minimum would win
        style.paragraphSpacing += extraSpacing
        return style
    }

    /// @returns the paragraph style of the text a rule's
    /// @param style was made from, for what's typed in the empty paragraph after the rule, which would take the rule's short line
    static func textStyle(_ style: NSParagraphStyle) -> NSParagraphStyle {
        let text = style.mutableCopy() as! NSMutableParagraphStyle
        text.maximumLineHeight = 0
        text.paragraphSpacing = max(text.paragraphSpacing - extraSpacing, 0)
        return text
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

    override func draw(_ dirtyRect: CGRect) {
        color.setFill()
        let line = CGRect(x: 0, y: ((bounds.height - width) / 2).rounded(), width: bounds.width, height: width)
#if canImport(AppKit)
        line.fill()
#else
        UIRectFill(line)
#endif
    }
}
