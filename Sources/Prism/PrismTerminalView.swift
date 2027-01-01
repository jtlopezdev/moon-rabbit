// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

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
    var onWheel: ((PrismWheelSample) -> PrismWheelReceipt?)?
    var optionAsMetaKey = true
    var canCopy: () -> Bool = { true }
    private(set) var copyActivity: TerminalCopyActivity?
    let filePromises = TerminalFilePromises()
    weak var fileSession: PrismSession?
    lazy var findPasteboard = NSPasteboard(name: .find)
    var makeFindControls: (TerminalRuntimeLog?) -> TerminalFindControls = {
        TerminalFindControls(log: $0)
    }
    private(set) var liveFind: PrismFind?
    var findSource: () -> PrismFindSource? = { nil }
    private(set) var joins = [Bool]()
    private(set) var restoringSelection = false
    private(set) var displayedRevision: UInt64?
    weak var selectedReferenceWatch: PrismSelectedReference?
    private(set) var rowBreaks: [Int] = []
    lazy var clipboard = NSPasteboard.general

    let composition = PrismViewComposition(frame: .zero)
    override var inputContext: NSTextInputContext? { composition.context }

    private(set) var columns = 2
    private(set) var rows = 1
    private var theme = TerminalTheme.moonRabbit
    private var lines = [[PrismCell]]()
    private var storedPrefix = false
    private var backgrounds = [PrismBackgroundRun]()
    private var cursor: (row: Int, column: Int)?
    private var retainedGridHeight: CGFloat?
    private let selectionLayout = PrismSelectionLayout()
    var selectionDrag = TerminalSelectionDrag.idle
    var linkPress: (link: PrismLink, dragged: Bool)?
    var mouse = PrismMouse()
    var edgeDrag: PrismEdgeDrag?
    var historyReadingCache: PrismHistoryReading?
    var historySelections: [PrismHistorySelection] = [] {
        didSet { historyReadingCache = nil }
    }
    private(set) var paint = PrismViewPaint(
        font: TerminalFontPreference.systemFont, theme: .moonRabbit, dark: false)

    override convenience init(frame: NSRect) {
        self.init(usingTextLayoutManager: false)
        textContainer?.replaceLayoutManager(selectionLayout)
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
        installMouseTracking()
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
        applySelectionPalette(theme)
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
        _ lines: [[PrismCell]], cursor: (row: Int, column: Int)?, joins: [Bool] = [],
        backgrounds: [PrismBackgroundRun] = [], revision: UInt64? = nil
    ) {
        displayedRevision = nil
        self.cursor = cursor
        self.backgrounds = backgrounds
        if composition.hasMarkedText() { composition.context.invalidateCharacterCoordinates() }
        let rewrapped = self.joins != joins
        if rewrapped {
            cancelForRepaint()
            self.joins = joins
            selectedReferenceWatch = nil
            projectSelection(NSRange(location: 0, length: 0))
        }
        // Equal cells can end in a soft-wrapped gap on the normal page
        // and in clipped padding on the alternate page.
        let stored = fileSession?.machine.alternate == false
        if self.lines.replaceFrame(with: lines) || storedPrefix != stored {
            storedPrefix = stored
            refresh()
        }
        displayedRevision = revision
        projectHistory()
        needsDisplay = true
    }

    private func refresh() {
        selectionLayout.clearSelection()
        rowBreaks.removeAll(keepingCapacity: true)
        let next = paint.text(lines, breaks: &rowBreaks, stored: storedPrefix)
        defer { needsDisplay = true }
        if displaysSameText(as: next) {
            textStorage?.applyPrismAttributes(from: next)
            return
        }
        let selected = selectedRanges
        cancelForRepaint()
        let preserve = selectionDrag == .idle && keepsReference(in: next)
        restoringSelection = true
        defer { restoringSelection = false }
        textStorage?.setAttributedString(next)
        if preserve {
            selectedRanges = selected
        } else {
            selectedReferenceWatch = nil
            setSelectedRange(NSRange(location: 0, length: 0))
        }
    }
}

extension PrismTerminalView {
    var cursorRect: NSRect {
        let cell = paint.cell
        return NSRect(
            x: CGFloat(cursor?.column ?? 0) * cell.width,
            y: CGFloat(cursor?.row ?? 0) * cell.height,
            width: 2, height: cell.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        let ranges = selectedRange().length == 0 ? [] : selectedRanges
        selectionLayout.select(ranges, ink: theme.backgroundColor)
        super.draw(dirtyRect)
        paint.drawMargins(backgrounds, in: dirtyRect)
        if composition.hasMarkedText() {
            composition.draw(at: cursorRect.origin, font: paint.font, theme: theme)
            return
        }
        guard let cursor, lines.indices.contains(cursor.row) else { return }
        let row = lines[cursor.row]
        let style = row.indices.contains(cursor.column) ? row[cursor.column].style : PrismStyle()
        let run = backgrounds.first { $0.row == cursor.row && $0.columns.contains(cursor.column) }
        paint.colors(for: style, over: run?.color).text.setFill()
        cursorRect.fill()
    }

    private func applySelectionPalette(_ theme: TerminalTheme) {
        selectionLayout.selectionFill = theme.foregroundColor
        selectedTextAttributes = [
            .foregroundColor: theme.backgroundColor,
            .backgroundColor: selectionLayout.selectionFill,
        ]
    }

    var gridCellSize: CGSize { paint.cell }

    override func scrollWheel(with event: NSEvent) {
        guard let sample = wheelSample(event, cell: paint.cell) else { return }
        _ = onWheel?(sample)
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
    var minimumViewportSize: CGSize {
        CGSize(width: ceil(paint.cell.width * 2), height: paint.cell.height)
    }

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
