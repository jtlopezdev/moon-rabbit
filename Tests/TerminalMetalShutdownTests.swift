#if DEBUG
    import AppKit
    import Testing

    @testable import SwiftTerm

    extension TerminalWindowTests {
        @Test
        func closingTheTerminalDiscardsQueuedMetalFrameEffects() async throws {
            let terminal = RangeRecordingTerminal(frame: metalTestBounds)
            let window = showMetalTestWindow(for: terminal)
            defer {
                terminal.updateUiClosed()
                window.close()
            }
            terminal.usesMetalLayerSurface = true
            try terminal.setUseMetal(true)
            await drainTerminalCallbacks()
            try queueMetalFrameEffects(in: terminal)

            terminal.updateUiClosed()
            let rangesAtClose = terminal.rangeChanges
            await drainTerminalCallbacks()
            #expect(terminal.rangeChanges == rangesAtClose)
        }

        private func queueMetalFrameEffects(in terminal: RangeRecordingTerminal) throws {
            let frames = terminal.renderOwner.completedMetalRenders
            terminal.notifyUpdateChanges = true
            terminal.feed(text: "\u{1b}[5mqueued Metal frame")
            terminal.publishFrameViewState(try #require(terminal.captureFrameViewState()))
            terminal.renderLoop?.signal()
            try whileHoldingMainActor("the render worker to submit the updated rows") {
                terminal.renderOwner.completedMetalRenders > frames
                    && !terminal.publishedBlinkRows().isEmpty
            }
        }

        @Test
        func closingTheTerminalReleasesTheViewBeforeMetalCompletion() async throws {
            let frame = try await closeTerminalWithPendingMetalFrame()
            try await waitFor("the closed pane to release while the frame is pending") {
                frame.pane == nil
            }
            #expect(frame.layer != nil && frame.renderer != nil)
            frame.complete()
            try await waitFor("Metal resources to release after command buffer completion") {
                frame.layer == nil && frame.renderer == nil
            }
        }

        private func closeTerminalWithPendingMetalFrame() async throws -> PendingMetalFrame {
            let terminal = LocalProcessTerminalView(frame: metalTestBounds)
            let window = showMetalTestWindow(for: terminal)
            defer {
                terminal.updateUiClosed()
                window.contentView = nil
                window.close()
            }
            terminal.usesMetalLayerSurface = true
            try terminal.setUseMetal(true)
            let frame = try PendingMetalFrame(terminal)
            terminal.feed(text: "frame to finish after close")
            terminal.publishFrameViewState(try #require(terminal.captureFrameViewState()))
            try #require(terminal.renderLoop).signal()
            try await waitFor("Metal to reach the gated completion handler") {
                frame.receivedCompletion()
            }
            terminal.updateUiClosed()
            #expect(!terminal.isUsingMetalRenderer)
            #expect(!terminal.isUsingRenderLoop)
            return frame
        }

        private var metalTestBounds: NSRect { NSRect(x: 0, y: 0, width: 440, height: 240) }

        private func showMetalTestWindow(for terminal: LocalProcessTerminalView) -> NSWindow {
            let window = NSWindow(
                contentRect: metalTestBounds, styleMask: [.titled], backing: .buffered, defer: false
            )
            window.isReleasedWhenClosed = false
            window.tabbingMode = .disallowed
            window.contentView = terminal
            window.orderFrontRegardless()
            return window
        }
    }

    @MainActor
    private final class RangeRecordingTerminal: LocalProcessTerminalView {
        private(set) var rangeChanges = 0

        override func rangeChanged(source: TerminalView, startY: Int, endY: Int) {
            rangeChanges += 1
        }
    }

    @MainActor
    private final class PendingMetalFrame {
        weak var pane: LocalProcessTerminalView?
        weak var layer: CAMetalLayer?
        weak var renderer: MetalTerminalRenderer?
        private let arrival = DispatchSemaphore(value: 0)
        private var releaseCompletion: (() -> Void)?

        init(_ terminal: LocalProcessTerminalView) throws {
            pane = terminal
            layer = try #require(terminal.metalView?.layer as? CAMetalLayer)
            let gate = DispatchGroup()
            gate.enter()
            releaseCompletion = { gate.leave() }
            renderer = terminal.renderOwner.delayNextMetalFrameCompletionForTesting {
                [arrival] finish in
                gate.notify(queue: .main, execute: finish)
                arrival.signal()
            }
            try #require(renderer != nil)
        }

        isolated deinit {
            complete()
        }

        func complete() {
            let release = releaseCompletion
            releaseCompletion = nil
            release?()
        }

        func receivedCompletion() -> Bool {
            arrival.wait(timeout: .now()) == .success
        }
    }
#endif
