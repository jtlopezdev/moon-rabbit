// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import SwiftTerm
    import Testing

    @testable import MoonRabbit

    extension TerminalWindowTests {
        @Test
        func liveActivityClassifiesCopyDispatch() async throws {
            let fixture = CopyRoutingFixture.liveActivity()
            defer { fixture.close() }
            let view = try await fixture.selectMarker()
            let window = try #require(view.window)
            let copy = NSMenuItem(
                title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
            try #require(view.validateUserInterfaceItem(copy))
            #expect(fixture.activity.runtime.events.isEmpty)
            view.copy(copy)
            #expect(fixture.left.string(forType: .string) == fixture.marker)
            let written = fixture.left.changeCount
            // Simulate an already dispatched command after losing focus and selection.
            try #require(window.makeFirstResponder(nil))
            view.selectNone()
            view.copy(copy)
            #expect(fixture.left.changeCount == written)
            try fixture.select(fixture.marker, in: view, board: fixture.left)
            let restored = fixture.left.changeCount
            window.close()
            try #require(view.getSelection() == fixture.marker)
            view.copy(copy)
            #expect(fixture.left.changeCount == restored)
            let events = fixture.activity.runtime.events
            #expect(events.map(\.action) == [.copy, .copy, .copy])
            #expect(events.map(\.outcome) == [.writeAccepted, .noSelection, .staleTarget])
            try fixture.checkRecordedActivity()
        }

        @Test
        func liveActivityRecordsFindDispatchOnly() async throws {
            let fixture = CopyRoutingFixture.liveActivity()
            defer { fixture.close() }
            let main = try #require(fixture.app.application.mainMenu)
            let find = try #require(
                main.item(withTitle: "Edit")?.submenu?.item(withTitle: "Find")?.submenu)
            let selection = try #require(find.item(withTitle: "Use Selection for Find"))
            let next = try #require(find.item(withTitle: "Find Next"))
            let previous = try #require(find.item(withTitle: "Find Previous"))
            find.update()
            try #require(!selection.isEnabled)
            try fixture.dispatch(selection)
            let view = try await fixture.selectMarker()
            find.update()
            try #require(selection.isEnabled && next.isEnabled && previous.isEnabled)
            #expect(fixture.activity.runtime.events.isEmpty)
            try fixture.dispatch(selection)
            #expect(fixture.app.findPasteboard.string(forType: .string) == fixture.marker)
            #expect((view.window?.firstResponder as? NSTextView)?.string == fixture.marker)
            try fixture.dispatch(next)
            try fixture.dispatch(previous)
            let events = fixture.activity.runtime.events
            #expect(events.map(\.action) == [.useSelectionForFind, .findNext, .findPrevious])
            #expect(events.map(\.outcome) == [.dispatched, .dispatched, .dispatched])
            try fixture.checkRecordedActivity()
        }

        @Test
        func liveActivityRecordsExplicitFindBarNavigationOnly() async throws {
            let fixture = CopyRoutingFixture(findNavigationPlan)
            defer { fixture.close() }
            let app = fixture.app
            app.delegate.copyActivity = fixture.activity
            let terminal = try await findNavigationTerminal(in: app)
            let field = try enterFindQuery(fixture.marker, in: terminal, app: app)
            let editor = try #require(field.currentEditor() as? NSTextView)
            try replaceFindQuery("q", in: field)
            let log = fixture.activity.runtime
            #expect(log.events.isEmpty)
            try await verifyFindNavigation(
                field: field, editor: editor, terminal: terminal, app: app)
            let events = log.events
            #expect(
                events.map(\.action) == [
                    .findNext, .findPrevious, .findNext, .findPrevious, .findNext,
                ])
            #expect(events.allSatisfy { $0.outcome == .dispatched })
            fixture.activity.isPaused = true
            try await verifyFindNavigation(
                field: field, editor: editor, terminal: terminal, app: app)
            #expect(log.events == events)
            try fixture.checkRecordedActivity()
        }

        @Test
        func liveActivityRecordsExportBeforeChoosingDestination() async throws {
            let fixture = CopyRoutingFixture.liveActivity()
            defer { fixture.close() }
            _ = try await fixture.selectMarker()
            let main = try #require(fixture.app.application.mainMenu)
            let file = try #require(main.item(withTitle: "File")?.submenu)
            let item = try #require(file.item(withTitle: "Export Scrollback…"))
            let log = fixture.activity.runtime
            var observed: [[TerminalRuntimeLog.Event]] = []
            fixture.app.delegate.scrollbackExports.chooseDestination = { _, _, reply in
                observed.append(log.events)
                reply(nil)
            }
            file.update()
            try #require(item.isEnabled)
            #expect(log.events.isEmpty && observed.isEmpty)
            try fixture.dispatch(item)
            #expect(log.events.map(\.action) == [.exportScrollback])
            #expect(log.events.map(\.outcome) == [.captured])
            let captured = log.events
            fixture.activity.isPaused = true
            try fixture.dispatch(item)
            #expect(observed == [captured, captured])
            #expect(log.events == captured)
            try fixture.checkRecordedActivity()
        }
    }

    extension CopyRoutingFixture {
        fileprivate var marker: String { "StarlitMarker" }

        fileprivate static func liveActivity() -> Self {
            let fixture = Self(
                shellFixture("printf 'StarlitMarker StarlitMarker\\n'; IFS= read -r line"))
            fixture.app.delegate.copyActivity = fixture.activity
            return fixture
        }

        fileprivate func selectMarker() async throws -> LocalProcessTerminalView {
            let view = try #require(app.delegate.controllers.first?.terminal)
            try #require(view.findPasteboard === app.findPasteboard && left.name != .general)
            try await waitFor("the activity fixture to print both matches") {
                view.visibleRowsText(0..<1) == [marker + " " + marker]
            }
            try select(marker, in: view, board: left)
            return view
        }

        fileprivate func dispatch(_ item: NSMenuItem) throws {
            try #require(item.target === app.delegate)
            let action = try #require(item.action)
            try #require(app.application.sendAction(action, to: item.target, from: item))
        }

        fileprivate func checkRecordedActivity() throws {
            let events = activity.runtime.events
            try #require(!events.isEmpty)
            #expect(events.map(\.sequence) == Array(1...events.count))
            #expect(events.allSatisfy { $0.microseconds >= 0 })
            #expect(TerminalRuntimeLog(defaults: defaults).events == events)
            let domain = try #require(defaults.persistentDomain(forName: suite))
            let bytes = try PropertyListSerialization.data(
                fromPropertyList: domain, format: .binary, options: 0)
            #expect(bytes.range(of: Data(marker.utf8)) == nil)
        }
    }
#endif
