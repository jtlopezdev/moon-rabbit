// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension NSWindowTab {
    func updateTerminalTitle(_ label: String) {
        guard attributedTitle?.string != label else { return }
        // AppKit dims unselected tabs and further dims background windows.
        // Reinforce the fill without changing the native font or selection weight.
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.textColor
        shadow.shadowOffset = .zero
        shadow.shadowBlurRadius = 0
        // A negative width preserves the fill and strokes at 1.5% of the font size.
        attributedTitle = NSAttributedString(
            string: label,
            attributes: [.shadow: shadow, .strokeColor: NSColor.textColor, .strokeWidth: -1.5])
    }
}

// Programs can change the pane background to any color. Keep the native title and tabs
// over the theme background, even during reverse video or an OSC 11 override.
final class TerminalTitlebarBackground: NSView {
    override func draw(_: NSRect) {
        guard let window = window as? TerminalWindow else { return }
        window.theme.backgroundColor.setFill()
        // The dirty rectangle can extend past the safe-area boundary into the split divider.
        bounds.fill()
    }

    override func hitTest(_: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
}

final class TerminalTitlebar: NSView {
    private let label = NSTextField(labelWithString: "")
    private(set) var ask: TerminalAskButton?

    func enableSharing(in application: TerminalApplicationDelegate) {
        let button = TerminalAskButton(application)
        ask = button
        addSubview(button)
    }

    init() {
        super.init(frame: .zero)
        label.font = .titleBarFont(ofSize: 0)
        label.textColor = .textColor
        label.alignment = .center
        label.maximumNumberOfLines = 1
        addSubview(label)
    }

    required init?(coder: NSCoder) { nil }

    func update(title: String, subtitle: String) {
        let text = subtitle.isEmpty ? title : "\(title) – \(subtitle)"
        let truncation: NSLineBreakMode = subtitle.isEmpty ? .byTruncatingTail : .byTruncatingHead
        guard label.stringValue != text || label.lineBreakMode != truncation else { return }
        label.stringValue = text
        label.lineBreakMode = truncation
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard let window else { return }
        // AppKit places the accessory beside the traffic lights. Use equal space on
        // either side of the window midpoint within that accessory.
        let midpoint = convert(NSPoint(x: window.frame.width / 2, y: 0), from: nil).x
        var right = bounds.maxX
        if let ask, !ask.isHidden {
            let width = min(
                max(0, bounds.width - 12), max(66, ceil(ask.intrinsicContentSize.width) + 8))
            ask.frame = NSRect(x: right - width - 7, y: bounds.midY - 12, width: width, height: 24)
            right -= width + 12
        }
        let halfWidth = max(0, min(midpoint - bounds.minX, right - midpoint))
        let height = label.intrinsicContentSize.height
        label.frame = NSRect(
            x: midpoint - halfWidth, y: bounds.midY - height / 2,
            width: halfWidth * 2, height: height)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let ask, super.hitTest(point) === ask else { return nil }
        return ask
    }
}

final class TerminalPaneChrome: NSView {
    // Keep the editable part of Find and one line of feedback inside a restored or resized pane.
    private static let findViewport = CGSize(width: 112, height: 52)
    private static let horizontalInset: CGFloat = 14
    private static let compactHorizontalInset: CGFloat = 6
    private static let verticalInset: CGFloat = 11

    static func minimumPaneExtent(for direction: SplitDirection, viewportExtent: CGFloat) -> CGFloat
    {
        // Two panes with six-point side margins and the divider must fit a 260-point window.
        let minimum = direction.extent(in: findViewport)
        if viewportExtent <= minimum {
            return direction.usesVerticalDivider ? minimum + 2 * compactHorizontalInset : minimum
        }
        let inset = direction.usesVerticalDivider ? horizontalInset : verticalInset
        return 2 * inset + viewportExtent
    }

    private let terminal: NSView
    private var drafts: TerminalDraftPanel?

    init(terminal: NSView) {
        self.terminal = terminal
        super.init(frame: terminal.frame)
        addSubview(terminal)
        // AppKit applies these limits to divider drags, accessibility actions and window resizes.
        let width = Self.minimumPaneExtent(for: .right, viewportExtent: 0)
        let height = Self.minimumPaneExtent(for: .below, viewportExtent: 0)
        for limit in [
            widthAnchor.constraint(greaterThanOrEqualToConstant: width),
            heightAnchor.constraint(greaterThanOrEqualToConstant: height),
        ] {
            limit.priority = .defaultHigh
            limit.isActive = true
        }
        #if MOON_RABBIT_ACCESSIBILITY_TESTS
            MixedFileDragSource.install(in: self)
        #endif
    }

    required init?(coder: NSCoder) { nil }

    func terminal(for hit: NSView) -> NSView? {
        if hit === self || hit === terminal { return terminal }
        // A renderer can cover the terminal with a drawing surface. Leave controls and
        // partial overlays such as Find and the scroller to AppKit.
        guard hit.superview === terminal, hit.frame == terminal.bounds,
            !hit.acceptsFirstResponder, !(hit is NSControl)
        else { return nil }
        return terminal
    }

    func mountDrafts(_ sidebar: TerminalSharingSidebar) {
        let panel = TerminalDraftPanel(sidebar: sidebar, terminal: terminal)
        drafts = panel
        addSubview(panel)
        needsLayout = true
    }

    func removeDrafts() {
        drafts?.removeFromSuperview()
        drafts = nil
        terminal.isHidden = false
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    override func layout() {
        super.layout()
        var viewport = bounds
        var retainedHeight: CGFloat?
        if let drafts {
            let layout = drafts.placement(in: bounds.size)
            let below = drafts.keepsAnswerTop
            let edge: CGRectEdge = below ? .minYEdge : .maxYEdge
            let parts = bounds.divided(atDistance: layout.height, from: edge)
            if drafts.frame != parts.slice { drafts.frame = parts.slice }
            terminal.isHidden = !layout.showsTerminal
            guard layout.showsTerminal else { return }
            viewport = parts.remainder
            if below {
                retainedHeight = bounds.height - DraftPaneLayout.bar - 2 * Self.verticalInset
            }
        }
        placeTerminal(in: viewport, retaining: retainedHeight)
    }

    private func placeTerminal(in viewport: CGRect, retaining retainedHeight: CGFloat?) {
        // Give Find and one line of feedback room before adding padding.
        let horizontalPadding = max(0, (viewport.width - Self.findViewport.width) / 2)
        let verticalPadding = max(0, (viewport.height - Self.findViewport.height) / 2)
        let frame = viewport.insetBy(
            dx: min(Self.horizontalInset, horizontalPadding),
            dy: min(Self.verticalInset, verticalPadding))
        if let view = terminal as? TerminalViewport {
            view.placeViewport(in: frame, retaining: retainedHeight)
        } else if terminal.frame != frame {
            terminal.frame = frame
        }
    }
}

final class TerminalSplitView: NSSplitView {
    private weak var focusedPane: NSView?
    override var dividerThickness: CGFloat { 10 }

    func focusPane(at locationInWindow: NSPoint) {
        guard let window, let content = window.contentView, let parent = content.superview,
            let hit = content.hitTest(parent.convert(locationInWindow, from: nil))
        else { return }
        for case let pane as TerminalPaneChrome in arrangedSubviews {
            if let terminal = pane.terminal(for: hit), terminal !== window.firstResponder {
                window.makeFirstResponder(terminal)
                return
            }
        }
    }

    func setFocusedPane(_ view: NSView) {
        guard focusedPane !== view.superview else { return }
        focusedPane = view.superview
        needsDisplay = true
    }

    override func drawDivider(in rect: NSRect) {
        guard let focusedPane, let window = window as? TerminalWindow else { return }
        let edge = direction.accentEdge(in: rect, nextTo: focusedPane.frame)
        let colors = window.theme.indicatorColors(
            against: window.backgroundColor, appearance: effectiveAppearance)
        colors.fill.setFill()
        let stripe = rect.divided(atDistance: 3, from: edge).slice
        let length = isVertical ? rect.height : rect.width
        guard length >= 32 else { return stripe.fill() }

        // On matching pane backgrounds, the stripe can look like the entire divider.
        // Leave a gap for the pointer without changing the divider's drag surface.
        let margin = floor(length / 2) - 12
        stripe.divided(atDistance: margin, from: isVertical ? .minYEdge : .minXEdge).slice.fill()
        stripe.divided(atDistance: margin, from: isVertical ? .maxYEdge : .maxXEdge).slice.fill()
        drawPointer(in: rect, toward: edge)
    }

    private func drawPointer(in rect: NSRect, toward edge: CGRectEdge) {
        func point(_ across: CGFloat, _ along: CGFloat) -> NSPoint {
            if isVertical { return NSPoint(x: rect.minX + across, y: rect.midY + along) }
            return NSPoint(x: rect.midX + along, y: rect.minY + across)
        }
        let leading = edge == .minXEdge || edge == .minYEdge
        let base = leading ? dividerThickness - 1 : 1
        let path = NSBezierPath()
        path.move(to: point(leading ? 0 : dividerThickness, 0))
        path.line(to: point(base, -6))
        path.line(to: point(base, 6))
        path.close()
        path.fill()
    }
}
