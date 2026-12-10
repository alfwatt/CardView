import Foundation
import KitBridge
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// Small drop-down buttons beside the values of an editable card, offering their choices and actions, laid over the text,
/// so the text stays only text when it's copied, and undoing typing doesn't have characters of the buttons to undo
@MainActor
public final class CardDropDowns {

    /// An action in a drop-down's menu, after its choices, e.g. to open or search for a value
    public struct Action {
        public let title: String
        /// the name of the action's SF Symbol, if it has one
        public let symbol: String?
        public let perform: @MainActor () -> Void

        public init(_ title: String, symbol: String? = nil, perform: @escaping @MainActor () -> Void) {
            self.title = title
            self.symbol = symbol
            self.perform = perform
        }
    }

    /// A drop-down beside the character at `location`, offering its `choices` then its `actions`: after the end of
    /// a value, or before its start, so the drop-downs of values in a column line up
    public struct Item {
        /// where the drop-down goes, beside `location`
        public enum Placement: Sendable {
            /// after `location`, e.g. the end of a value
            case after
            /// before `location`, e.g. the start of a value, after it instead when there's no room before it
            case before
            /// at `x` in the text container, on the line of `location`, e.g. in the column of the other drop-downs on an empty line
            case column(CGFloat)
            /// centred in the gap after a `.keyValue` line's key column, in the column of the controls before its values, or
            /// at the leading edge when the card's lines are stacked, as it's laid out, e.g. on an empty line for a new key
            case keyGap
        }

        public let location: Int
        public let placement: Placement
        public let choices: [CardChoice]
        public let current: String
        /// the choices that are checked, e.g. each item of a list, or just `current` if nil
        public let selected: Set<String>?
        /// the actions after the choices
        public let actions: [Action]
        /// the name of the button's SF Symbol, e.g. a chevron, a checkbox or a number
        public let symbol: String
        /// the button's color, or the control's own
        public let tint: ILColor?
        /// the color of a dot drawn behind the button's symbol, which keeps its own symbol and tint, e.g. to mark a value
        /// that's changed, or nil for none. The dot is the size of the symbol, so its color should be one the symbol shows over
        public let mark: ILColor?
        /// what a click does, e.g. open a link, leaving the menu to a right click or a long press, or nil to show the menu
        public let primary: (@MainActor () -> Void)?
        /// the button's tooltip
        public let help: String?
        /// the whole key of the value, shown at the top of the menu when the card shows its key truncated, see
        /// `CardTextView.isKeyTruncated(at:)`, or nil
        public let title: String?
        public let choose: @MainActor (String) -> Void

        public init(location: Int, placement: Placement = .after, choices: [CardChoice], current: String,
                    actions: [Action] = [], symbol: String = "chevron.down", tint: ILColor? = nil, mark: ILColor? = nil,
                    primary: (@MainActor () -> Void)? = nil, help: String? = nil, selected: Set<String>? = nil,
                    title: String? = nil, choose: @escaping @MainActor (String) -> Void) {
            self.location = location
            self.placement = placement
            self.choices = choices
            self.current = current
            self.actions = actions
            self.symbol = symbol
            self.tint = tint
            self.mark = mark
            self.primary = primary
            self.help = help
            self.selected = selected
            self.title = title
            self.choose = choose
        }

        /// whether the choice of `value` is checked
        public func isSelected(_ value: String) -> Bool {
            selected?.contains(value) ?? (value == current)
        }
    }

    /// the space between a drop-down and its value
    public static let spacing: CGFloat = 4
#if canImport(AppKit)
    /// the color of a button's symbol unless its item has its own, the secondary text's, so they stand out in light and dark
    public static let tint: ILColor = .secondaryLabelColor
#else
    public static let tint: ILColor = .secondaryLabel
#endif

    /// the size of a drop-down button
#if canImport(AppKit)
    public static let size = CGSize(width: 18, height: 16)
#else
    public static let size = CGSize(width: 24, height: 24)
#endif

    /// the buttons, reused in order as the items change
    public private(set) var buttons: [ILView] = []
    private var items: [Item] = []
    private weak var card: CardTextView?
    private var frameObserver: NSObjectProtocol?
    /// observe the card's key value lines being laid out again, and its key column's drag
    private var keyObservers: [NSObjectProtocol] = []
#if canImport(AppKit)
    private var trampolines: [ButtonTrampoline] = []
#endif

    public init() {}

    isolated deinit {
        if let frameObserver {
            NotificationCenter.default.removeObserver(frameObserver)
        }
        keyObservers.forEach(NotificationCenter.default.removeObserver)
    }

    /// show the drop-downs of the
    /// @param items provided in the
    /// @param card, moving them when the card's width changes
    public func update(_ card: CardTextView, items: [Item]) {
#if !os(tvOS)
        if self.card !== card {
            self.card = card
            observeFrame(of: card)
        }
        self.items = items
        card.controlLocations = items.map(\.location) // its stacked lines keep the room for them
        while buttons.count > items.count {
            buttons.removeLast().removeFromSuperview()
        }
        for (index, item) in items.enumerated() {
            if index == buttons.count {
                let button = makeButton(index)
                card.addSubview(button)
                buttons.append(button)
            }
            setMenu(of: buttons[index], to: item)
        }
        layout()
#endif
    }

    /// place the buttons beside their values
    public func layout() {
        guard let card, let manager = card.textLayoutManager else { return }
        manager.ensureLayout(for: manager.documentRange)
#if canImport(AppKit)
        let origin = card.textContainerOrigin
#else
        let origin = CGPoint(x: card.textContainerInset.left, y: card.textContainerInset.top)
#endif
        for (button, item) in zip(buttons, items) {
            guard let location = manager.location(manager.documentRange.location, offsetBy: item.location) else { continue }
            let caret = NSTextRange(location: location)
            var rect = CGRect.null
            manager.enumerateTextSegments(in: caret, type: .standard, options: []) { _, frame, _, _ in
                rect = frame
                return false
            }
            guard !rect.isNull else { continue }
            let before = rect.minX - Self.spacing - Self.size.width
            // a control on a `.keyValue` line goes in its key's gap, or at the leading edge when the lines are stacked
            let keyGap = card.keyValueControlX(at: item.location, width: Self.size.width, spacing: Self.spacing)
            let x = switch item.placement {
            case .after: rect.maxX + Self.spacing
            case .before where keyGap != nil: keyGap?.x ?? before // centred in the gap, or at the edge when stacked
            case .before: before >= 0 ? before : rect.maxX + Self.spacing // no room before, e.g. a value under its key
            case .column(let x): x
            case .keyGap: keyGap?.x ?? rect.maxX + Self.spacing
            }
            button.frame = CGRect(x: (origin.x + x).rounded(), y: (origin.y + rect.midY - Self.size.height / 2).rounded(),
                                  width: Self.size.width, height: Self.size.height)
        }
    }

    /// show or hide the buttons, e.g. while the card's key column's dragged, which they don't follow
    private func setButtonsHidden(_ hidden: Bool) {
        for button in buttons {
            button.isHidden = hidden
        }
    }

    /// @returns the
    /// @param item's title, its whole key, to show at the top of its menu, when the card shows its key truncated
    private func shownTitle(of item: Item) -> String? {
        guard let title = item.title, card?.isKeyTruncated(at: item.location) == true else { return nil }
        return title
    }

    private func observeFrame(of card: CardTextView) {
        if let frameObserver {
            NotificationCenter.default.removeObserver(frameObserver)
        }
        keyObservers.forEach(NotificationCenter.default.removeObserver)
        let center = NotificationCenter.default
        keyObservers = [
            center.addObserver(forName: CardTextView.keyValueLinesDidChange, object: card, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.layout() }
            },
            center.addObserver(forName: CardTextView.keyColumnDragWillBegin, object: card, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setButtonsHidden(true) }
            },
            center.addObserver(forName: CardTextView.keyColumnDragDidEnd, object: card, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.layout()
                    self?.setButtonsHidden(false)
                }
            },
        ]
#if canImport(AppKit)
        card.postsFrameChangedNotifications = true
        frameObserver = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: card, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layout() }
        }
#endif
    }

    // MARK: - Buttons

#if canImport(AppKit)
    private func makeButton(_ index: Int) -> ILView {
        let popUp = CardDropDownButton(frame: CGRect(origin: .zero, size: Self.size), pullsDown: true)
        popUp.isBordered = false
        popUp.controlSize = .mini
        (popUp.cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
        let trampoline = ButtonTrampoline { [weak self, weak popUp] in
            guard let self, let popUp, index < items.count else { return }
            if let action = popUp.selectedItem?.representedObject as? CardDropDownAction {
                action.perform()
            }
            else if let value = popUp.selectedItem?.representedObject as? String {
                items[index].choose(value)
            }
        }
        trampolines.append(trampoline)
        popUp.target = trampoline
        popUp.action = #selector(ButtonTrampoline.fire)
        return popUp
    }

    private func setMenu(of button: ILView, to item: Item) {
        guard let popUp = button as? CardDropDownButton else { return }
        popUp.removeAllItems()
        popUp.primary = item.primary
        popUp.toolTip = item.help
        let tint = item.tint ?? Self.tint
        popUp.contentTintColor = tint
        let title = NSMenuItem(title: "", action: nil, keyEquivalent: "") // a pull down's first item is its button
        var image = NSImage(systemSymbolName: item.symbol, accessibilityDescription: item.help ?? "Choices")
        if let tint = item.tint { // otherwise a template image, in the button's tint
            image = image?.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [tint]))
        }
        if let mark = item.mark, let symbol = image {
            image = Self.marked(symbol, mark: mark)
        }
        title.image = image
        popUp.menu?.addItem(title)
        if let key = shownTitle(of: item) {
            popUp.menu?.addItem(.sectionHeader(title: key))
        }
        for choice in item.choices {
            let title = choice.label.isEmpty ? choice.value : choice.label
            let menuItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            // as plain text: a menu draws a title's ↑ and ↓ as the arrow keys' solid triangles
            menuItem.attributedTitle = NSAttributedString(string: title, attributes: [.font: NSFont.menuFont(ofSize: 0)])
            menuItem.representedObject = choice.value
            menuItem.state = item.isSelected(choice.value) ? .on : .off
            popUp.menu?.addItem(menuItem)
        }
        if !item.choices.isEmpty && !item.actions.isEmpty {
            popUp.menu?.addItem(.separator())
        }
        for action in item.actions {
            let menuItem = NSMenuItem(title: action.title, action: nil, keyEquivalent: "")
            menuItem.representedObject = CardDropDownAction(action.perform)
            menuItem.image = action.symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
            popUp.menu?.addItem(menuItem)
        }
    }

    /// @returns the
    /// @param symbol drawn over a dot in the
    /// @param mark color, the size of the symbol. A pop up tints only a template image, which has one color, so a template symbol
    /// is drawn in the control's text color, as the pop up draws it. It's drawn when it's shown, so its colors follow light and dark mode
    static func marked(_ symbol: NSImage, mark: ILColor) -> NSImage {
        let colored = symbol.isTemplate
            ? symbol.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [.controlTextColor])) ?? symbol
            : symbol
        let image = NSImage(size: symbol.size, flipped: false) { rect in
            let side = min(rect.width, rect.height)
            mark.setFill()
            NSBezierPath(ovalIn: CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side)).fill()
            colored.draw(in: rect)
            return true
        }
        image.accessibilityDescription = symbol.accessibilityDescription
        return image
    }
#elseif !os(tvOS)
    private static let primaryIdentifier = UIAction.Identifier("CardDropDowns.primary")

    private func makeButton(_ index: Int) -> ILView {
        let button = CardDropDownButton(type: .system)
        button.frame.size = Self.size
        return button
    }

    private func setMenu(of button: ILView, to item: Item) {
        guard let button = button as? CardDropDownButton else { return }
        let choose = item.choose
        button.setImage(UIImage(systemName: item.symbol), for: .normal)
        button.tintColor = item.tint ?? Self.tint
        button.mark = item.mark
        button.accessibilityLabel = item.help
        let choices = UIMenu(options: .displayInline, children: item.choices.map { choice in
            UIAction(title: choice.label.isEmpty ? choice.value : choice.label, state: item.isSelected(choice.value) ? .on : .off) { _ in
                choose(choice.value)
            }
        })
        let actions = UIMenu(options: .displayInline, children: item.actions.map { action in
            UIAction(title: action.title, image: action.symbol.flatMap { UIImage(systemName: $0) }) { _ in action.perform() }
        })
        button.menu = UIMenu(title: shownTitle(of: item) ?? "", children: [choices, actions])
        // a click does the primary action and a long press shows the menu, or a tap shows it
        button.showsMenuAsPrimaryAction = item.primary == nil
        button.removeAction(identifiedBy: Self.primaryIdentifier, for: .primaryActionTriggered) // the reused button's last one
        if let primary = item.primary {
            button.addAction(UIAction(identifier: Self.primaryIdentifier) { _ in primary() }, for: .primaryActionTriggered)
        }
    }
#endif
}

#if canImport(AppKit)
/// a drop-down's button, which does its primary action when it's clicked, if it has one, and shows its menu
/// when it's right clicked, or when it hasn't
final class CardDropDownButton: NSPopUpButton {
    var primary: (@MainActor () -> Void)?

    override func mouseDown(with event: NSEvent) {
        if let primary, !event.modifierFlags.contains(.control) {
            primary()
        }
        else {
            super.mouseDown(with: event)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        super.mouseDown(with: event) // the menu
    }
}
#elseif !os(tvOS)
/// a drop-down's button, with a dot behind its symbol in the color of its `mark`, if it has one
final class CardDropDownButton: UIButton {
    /// a view, so its dynamic color follows light and dark mode
    private let markView: UIView = {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.isHidden = true
        return view
    }()

    var mark: UIColor? {
        didSet {
            markView.backgroundColor = mark
            markView.isHidden = mark == nil
            setNeedsLayout()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard mark != nil, let symbol = imageView?.frame, !symbol.isEmpty else { return }
        if markView.superview !== self {
            addSubview(markView)
        }
        sendSubviewToBack(markView) // behind the symbol, which the button adds when it's first laid out
        let side = min(symbol.width, symbol.height)
        markView.frame = CGRect(x: symbol.midX - side / 2, y: symbol.midY - side / 2, width: side, height: side)
        markView.layer.cornerRadius = side / 2
    }
}
#endif

/// an action in a drop-down's menu item, its `representedObject`
final class CardDropDownAction: NSObject {
    let perform: @MainActor () -> Void

    init(_ perform: @escaping @MainActor () -> Void) {
        self.perform = perform
    }
}
