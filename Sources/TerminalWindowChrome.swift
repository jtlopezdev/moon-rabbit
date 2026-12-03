import AppKit

final class TerminalPaneChrome: NSView {
    private let terminal: NSView

    init(terminal: NSView) {
        self.terminal = terminal
        super.init(frame: terminal.frame)
        addSubview(terminal)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let frame = bounds.insetBy(
            dx: min(14, bounds.width / 2), dy: min(11, bounds.height / 2))
        if terminal.frame != frame { terminal.frame = frame }
    }
}

final class TerminalSplitView: NSSplitView {
    private weak var focusedPane: NSView?
    override var dividerThickness: CGFloat { 10 }

    func setFocusedPane(_ view: NSView) {
        guard focusedPane !== view.superview else { return }
        focusedPane = view.superview
        needsDisplay = true
    }

    override func drawDivider(in rect: NSRect) {
        guard let focusedPane, let theme = (window as? TerminalWindow)?.theme else { return }
        let edge = focusedPane === arrangedSubviews.first ? CGRectEdge.minXEdge : .maxXEdge
        theme.accentColor.setFill()
        rect.divided(atDistance: 2, from: edge).slice.fill()
    }
}
