// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import Carbon.HIToolbox

    /// The session supplies a window of cells. AppKit owns only its projection,
    /// current selection, and keyboard focus. It never appends or echoes input.
    @MainActor
    final class PrismTerminalView: NSTextView {
        var onInput: (([UInt8]) -> Void)? {
            didSet { if onInput == nil { composition.cancel() } }
        }
        var onPaste: ((String) -> Void)?
        var onResize: ((Int, Int) -> Void)?
        var onScroll: ((Int) -> Void)?
        var optionAsMetaKey = true
        var applicationCursor = false
        var canCopy: () -> Bool = { true }
        private var copyActivity: TerminalCopyActivity?
        var clipboard = NSPasteboard.general

        private let composition = PrismViewComposition(frame: .zero)
        override var inputContext: NSTextInputContext? { composition.context }

        private(set) var columns = 2
        private(set) var rows = 1
        private var theme = TerminalTheme.moonRabbit
        private var lines = [[PrismViewCell]]()
        private var cursor: (row: Int, column: Int)?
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
            usesFindPanel = true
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
            self.font = font
            backgroundColor = theme.backgroundColor
            selectedTextAttributes = [
                .foregroundColor: theme.backgroundColor, .backgroundColor: theme.foregroundColor,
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
            let rows = Int(min(500, max(1, bounds.height / paint.cell.height)))
            guard (columns, rows) != (self.columns, self.rows) else { return }
            self.columns = columns
            self.rows = rows
            onResize?(columns, rows)
        }

        func show(_ lines: [[PrismViewCell]], cursor: (row: Int, column: Int)?) {
            self.cursor = cursor
            if composition.hasMarkedText() { composition.context.invalidateCharacterCoordinates() }
            if self.lines != lines {
                self.lines = lines
                refresh()
            }
            needsDisplay = true
        }

        private func refresh() {
            let next = paint.text(lines)
            let selected = selectedRanges
            let sameText = string.utf8.elementsEqual(next.string.utf8)
            textStorage?.setAttributedString(next)
            if sameText {
                selectedRanges = selected
            } else {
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

        override func resignFirstResponder() -> Bool {
            composition.cancel()
            return super.resignFirstResponder()
        }

        override func keyDown(with event: NSEvent) {
            guard window == nil || window?.firstResponder === self else { return }
            guard !event.modifierFlags.contains(.command) else { return super.keyDown(with: event) }
            let key = PrismViewKey(
                event: event, meta: optionAsMetaKey, application: applicationCursor)
            if composition.hasMarkedText() || key.isText, composition.consume(event) { return }
            if event.modifierFlags.contains(.shift), let delta = pageDelta(Int(event.keyCode)) {
                onScroll?(delta)
                return
            }
            let bytes = key.bytes
            if !bytes.isEmpty { onInput?(bytes) }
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
            if lines != 0 { onScroll?(lines) }
        }
    }

    extension PrismTerminalView {
        func recordCopy(with activity: TerminalCopyActivity) {
            copyActivity = activity
            clipboard = activity.pasteboard
        }

        var selectedPlainText: String? {
            let text = string
            let parts = selectedRanges.compactMap { Range($0.rangeValue, in: text) }
                .filter { !$0.isEmpty }
                .map { text[$0] }
            return parts.isEmpty ? nil : parts.joined(separator: "\n")
        }

        override func copy(_ sender: Any?) {
            if let copyActivity {
                copyActivity.copySelection(
                    from: self, isOpen: canCopy, selection: { selectedPlainText }, write: write)
            } else if canCopy(), let value = selectedPlainText {
                _ = write(value)
            }
        }

        private func write(_ value: String) -> Bool {
            clipboard.clearContents()
            return clipboard.setString(value, forType: .string)
        }

        private var acceptsTerminalPaste: Bool {
            guard onPaste != nil else { return false }
            guard let window else { return true }
            return window.firstResponder === self && window.attachedSheet == nil
        }

        override func paste(_ sender: Any?) {
            // A lazy pasteboard owner can run AppKit callbacks during a read.
            let source = window
            guard acceptsTerminalPaste, let text = clipboard.string(forType: .string),
                window === source, acceptsTerminalPaste
            else { return }
            onPaste?(text)
        }

        override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
            if item.action == #selector(paste(_:)) {
                return acceptsTerminalPaste && clipboard.availableType(from: [.string]) != nil
            }
            if item.action == #selector(copy(_:)), !canCopy() { return false }
            return super.validateUserInterfaceItem(item)
        }
    }
#endif
