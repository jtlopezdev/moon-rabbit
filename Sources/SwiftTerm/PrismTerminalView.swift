// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox

/// The session supplies a window of cells. AppKit owns only its projection,
/// current selection, and keyboard focus. It never appends or echoes input.
@MainActor
final class PrismTerminalView: NSTextView {
    var onInput: ((PrismInput) -> Void)? {
        didSet { if onInput == nil { composition.cancel() } }
    }
    var onPaste: (@MainActor (String) -> Void)?
    var onResize: ((Int, Int) -> Void)?
    var onScroll: ((Int) -> Void)?
    var optionAsMetaKey = true
    var canCopy: () -> Bool = { true }
    private(set) var copyActivity: TerminalCopyActivity?
    let filePromises = TerminalFilePromises()
    weak var fileSession: PrismSession?
    var findPasteboard = NSPasteboard(name: .find)
    private(set) var liveFind: PrismFind?
    var findSource: () -> PrismFindSource? = { nil }
    private(set) var joins = [Bool]()
    private(set) var restoringSelection = false
    private(set) var displayedRevision: UInt64?
    weak var selectedReferenceWatch: PrismSelectedReference?
    private(set) var referenceWraps = IndexSet()
    var clipboard = NSPasteboard.general

    let composition = PrismViewComposition(frame: .zero)
    override var inputContext: NSTextInputContext? { composition.context }

    private(set) var columns = 2
    private(set) var rows = 1
    private var theme = TerminalTheme.moonRabbit
    private var lines = [[PrismViewCell]]()
    private var cursor: (row: Int, column: Int)?
    private var retainedGridHeight: CGFloat?
    var selectionDrag = TerminalSelectionDrag.idle
    var linkPress: (link: PrismLink, dragged: Bool)?
    private var wheelRemainder: CGFloat = 0
    private var paint = PrismViewPaint(
        font: TerminalFontPreference.systemFont, theme: .moonRabbit, dark: false)

    var minimumViewportSize: CGSize {
        CGSize(width: ceil(paint.cell.width * 2), height: paint.cell.height)
    }

    override convenience init(frame: NSRect) {
        self.init(usingTextLayoutManager: false)
        composition.setAccessibilityElement(false)
        addSubview(composition)
        isEditable = false
        isSelectable = true
        isVerticallyResizable = false
        isHorizontallyResizable = false
        minSize = .zero
        self.frame = frame
        textContainerInset = .zero
        self.textContainer?.lineFragmentPadding = 0
        enabledTextCheckingTypes = 0
        registerForDraggedTypes([.fileURL] + TerminalFilePromises.draggedTypes)
        setAccessibilityLabel("Terminal")
        applyFont(paint.font)
    }

    func applyTheme(_ theme: TerminalTheme) {
        self.theme = theme
        applyFont(paint.font)
    }

    func applyFont(_ font: NSFont) {
        paint = PrismViewPaint(
            font: font, theme: theme, dark: effectiveAppearance.usesDarkPalette)
        if retainedGridHeight != nil { superview?.needsLayout = true }
        self.font = font
        backgroundColor = theme.backgroundColor
        // AppKit replaces the fill when focus moves to the inspector.
        // Use a matching native ink in Experimental, including inactive selections.
        selectedTextAttributes =
            copyActivity == nil
            ? [.foregroundColor: theme.backgroundColor, .backgroundColor: theme.foregroundColor]
            : [
                .foregroundColor: NSColor.selectedTextColor,
                .backgroundColor: NSColor.selectedTextBackgroundColor,
            ]
        updateGrid()
        refresh()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyTheme(theme)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateGrid()
    }

    private func updateGrid() {
        let columns = Int(min(1_000, max(2, bounds.width / paint.cell.width)))
        let height = retainedGridHeight ?? bounds.height
        let rows = Int(min(500, max(1, height / paint.cell.height)))
        guard (columns, rows) != (self.columns, self.rows) else { return }
        selectedReferenceWatch = nil
        self.columns = columns
        self.rows = rows
        onResize?(columns, rows)
    }

    func show(
        _ lines: [[PrismViewCell]], cursor: (row: Int, column: Int)?, joins: [Bool] = [],
        revision: UInt64? = nil
    ) {
        displayedRevision = nil
        self.cursor = cursor
        if composition.hasMarkedText() { composition.context.invalidateCharacterCoordinates() }
        let rewrapped = self.joins != joins
        if rewrapped {
            cancelSelectionDrag()
            self.joins = joins
            selectedReferenceWatch = nil
            setSelectedRange(NSRange(location: 0, length: 0))
        }
        if self.lines != lines || (rewrapped && copyActivity != nil) {
            self.lines = lines
            refresh()
        }
        displayedRevision = revision
        needsDisplay = true
    }

    private func refresh() {
        referenceWraps.removeAll()
        let next = paint.text(
            lines, joins: copyActivity == nil ? [] : joins, wraps: &referenceWraps)
        let selected = selectedRanges
        let sameText = string.utf8.elementsEqual(next.string.utf8)
        selectionDrag = selectionDrag.invalidated(if: !sameText)
        let preserve = sameText || (selectionDrag == .idle && keepsReference(in: next))
        restoringSelection = true
        defer { restoringSelection = false }
        textStorage?.setAttributedString(next)
        if preserve {
            selectedRanges = selected
        } else {
            selectedReferenceWatch = nil
            setSelectedRange(NSRange(location: 0, length: 0))
        }
        needsDisplay = true
    }

    var cursorRect: NSRect {
        let cell = paint.cell
        return NSRect(
            x: CGFloat(cursor?.column ?? 0) * cell.width,
            y: CGFloat(cursor?.row ?? 0) * cell.height,
            width: 2, height: cell.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if composition.hasMarkedText() {
            composition.draw(at: cursorRect.origin, font: paint.font, theme: theme)
            return
        }
        guard let cursor, lines.indices.contains(cursor.row),
            lines[cursor.row].indices.contains(cursor.column)
        else { return }
        paint.colors(for: lines[cursor.row][cursor.column]).text.setFill()
        cursorRect.fill()
    }

}

extension PrismTerminalView {
    override func keyDown(with event: NSEvent) {
        guard window == nil || window?.firstResponder === self else { return }
        guard !event.modifierFlags.contains(.command) else { return super.keyDown(with: event) }
        let key = PrismViewKey(event: event, meta: optionAsMetaKey)
        if composition.hasMarkedText() || key.isText, composition.consume(event) { return }
        if event.modifierFlags.contains(.shift), let delta = pageDelta(Int(event.keyCode)) {
            onScroll?(delta)
            return
        }
        if let input = key.input { onInput?(input) }
    }

    private func pageDelta(_ code: Int) -> Int? {
        switch code {
        case kVK_PageUp: rows
        case kVK_PageDown: -rows
        default: nil
        }
    }

    override func scrollWheel(with event: NSEvent) {
        let step = event.hasPreciseScrollingDeltas ? paint.cell.height : 1
        wheelRemainder += event.scrollingDeltaY / step
        let lines = Int(wheelRemainder)
        wheelRemainder -= CGFloat(lines)
        guard lines != 0 else { return }
        guard let session = fileSession, !event.modifierFlags.contains(.shift) else {
            onScroll?(lines)
            return
        }
        let location = event.locationInWindow
        let local = event.window == nil ? window?.convertPoint(fromScreen: location) : location
        let point = local.map { convert($0, from: nil) } ?? .zero
        session.scroll(
            by: lines, wheel: (Int(point.x / paint.cell.width), Int(point.y / paint.cell.height)))
    }
}

extension PrismTerminalView {
    func recordCopy(with activity: TerminalCopyActivity) {
        copyActivity = activity
        clipboard = activity.pasteboard
    }

    override func performFindPanelAction(_ sender: Any?) {
        guard canCopy(), let item = sender as? NSMenuItem else { return }
        if liveFind == nil { liveFind = PrismFind(view: self) }
        liveFind?.perform(item, in: self)
    }
}

extension PrismTerminalView: TerminalViewport {
    // Keep Prism's grid and scrollback offset intact for a temporary look
    // at the upper rows. Restore the entire view before accepting input.
    func placeViewport(in frame: CGRect, retaining height: CGFloat?) {
        var visible = frame
        if height != nil {
            visible.size.height = DraftPaneLayout.wholeRows(
                in: frame.height, cell: paint.cell.height)
        }
        let changed = retainedGridHeight != height
        retainedGridHeight = height
        if self.frame != visible { self.frame = visible }
        if changed {
            clipsToBounds = height != nil
            updateGrid()
        }
    }
}
