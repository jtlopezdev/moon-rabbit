// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import CoreMedia
import CoreVideo
import Darwin
import QuartzCore
import ScreenCaptureKit

@c(moonRabbitStartWindowProbe)
func startWindowProbe(_: UnsafeMutableRawPointer?) {
    Task { @MainActor in
        await WindowProbe().run()
    }
}

private func seconds(_ clock: clockid_t) -> Double {
    var value = timespec()
    clock_gettime(clock, &value)
    return Double(value.tv_sec) + Double(value.tv_nsec) / 1e9
}

private func log(_ message: String) {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
}

private func fail(_ reason: String) -> Never {
    log("Latency probe: \(reason)")
    exit(1)
}

// Channel offsets in a BGRA pixel.
private enum Band: Int {
    case blue, green, red
}

private func showsBand(_ band: Band, in image: CVPixelBuffer) -> Bool {
    guard CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess else { return false }
    defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
    guard let pixels = CVPixelBufferGetBaseAddress(image) else { return false }
    let width = CVPixelBufferGetWidth(image)
    let stride = CVPixelBufferGetBytesPerRow(image)
    for row in 0..<(CVPixelBufferGetHeight(image) / 2) {
        if rowShowsBand(pixels + row * stride, width: width, channel: band.rawValue) { return true }
    }
    return false
}

private func rowShowsBand(_ row: UnsafeRawPointer, width: Int, channel: Int) -> Bool {
    // Require a wide patch so a titlebar icon or shell prompt cannot count as an echo.
    for column in stride(from: width / 3, through: 2 * width / 3, by: 8) {
        let pixel = row + 4 * column
        let color = pixel.load(fromByteOffset: channel, as: UInt8.self)
        let other = max(
            pixel.load(fromByteOffset: (channel + 1) % 3, as: UInt8.self),
            pixel.load(fromByteOffset: (channel + 2) % 3, as: UInt8.self))
        if Int(color) <= Int(other) + 96 { return false }
    }
    return true
}

private struct Report: Encodable {
    let renderer: String
    let samplesMs: [Double]
    let cpuPercent: Double
}

@MainActor
private final class WindowProbe: NSObject, @preconcurrency SCStreamOutput, SCStreamDelegate {
    private let environment = ProcessInfo.processInfo.environment
    private let window: NSWindow
    private let renderer: String
    private var expected: Band?
    private var warmups = 8
    private var samples: [Double] = []
    private var sent: Double?
    private var started = 0.0
    private var startingCPU = 0.0
    private var completion: CheckedContinuation<Report, Never>?

    override init() {
        guard
            let window = NSApp.windows.first(where: {
                $0.isVisible && $0.firstResponder is NSTextInputClient
            }),
            let view = window.firstResponder as? NSView
        else { fail("Moon Rabbit has no visible terminal window") }
        self.window = window
        if view is NSTextView {
            renderer = "AppKit text"
        } else {
            renderer =
                view.subviews.contains { $0.layer is CAMetalLayer } ? "Metal" : "Core Graphics"
        }
        super.init()
    }

    func run() async {
        guard let path = environment["MOON_RABBIT_BENCH_RESULT"] else {
            fail("Missing result path")
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        do {
            let stream = try await startCapture()
            let report = await withCheckedContinuation { continuation in
                completion = continuation
                startWorkload()
            }
            try await stream.stopCapture()
            let encoder = JSONEncoder()
            encoder.keyEncodingStrategy = .convertToSnakeCase
            try encoder.encode(report).write(to: URL(fileURLWithPath: path), options: .atomic)
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func startCapture() async throws -> SCStream {
        log("Locating Moon Rabbit window \(window.windowNumber)")
        let content = try await SCShareableContent.currentProcess
        guard let target = content.windows.first(where: { $0.windowID == window.windowNumber })
        else {
            fail("Moon Rabbit window is unavailable for capture")
        }

        log("Starting own-window capture")
        let filter = SCContentFilter(desktopIndependentWindow: target)
        let config = SCStreamConfiguration()
        config.width = 360
        config.height = 225
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
        try await stream.startCapture()
        return stream
    }

    private func startWorkload() {
        // The native text view delegates input to a separate composition client.
        guard let view = window.firstResponder as? NSView, let terminal = view.inputContext?.client,
            let command = environment["MOON_RABBIT_BENCH_COMMAND"]
        else { fail("Missing terminal input or benchmark command") }
        log("Starting PTY workload")
        terminal.insertText(command, replacementRange: NSRange(location: NSNotFound, length: 0))
        expected = .blue
        send("\r", code: 36)
    }

    private func send(_ key: String, code: UInt16) {
        guard
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false,
                keyCode: code)
        else { fail("Could not create key event") }
        window.sendEvent(event)
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: any Error) {
        fail(error.localizedDescription)
    }

    // The stream delivers samples directly on the main queue configured in startCapture().
    func stream(
        _ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        let observed = seconds(CLOCK_MONOTONIC)
        guard let expected, let image = CMSampleBufferGetImageBuffer(sampleBuffer),
            showsBand(expected, in: image)
        else { return }

        if let sent {
            record((observed - sent) * 1000)
        } else {
            log("Observed ready band; starting load")
            send("p", code: 35)
        }
        self.expected = nil
        if samples.count == 60 {
            finish(at: observed)
        } else {
            scheduleKey(for: expected == .red ? .green : .red)
        }
    }

    private func record(_ milliseconds: Double) {
        if warmups == 0 {
            samples.append(milliseconds)
        } else {
            warmups -= 1
        }
    }

    private func scheduleKey(for band: Band) {
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(75)) {
            if self.warmups == 0 && self.samples.isEmpty {
                log("Warmup complete; recording samples")
                self.send("s", code: 1)
                self.started = seconds(CLOCK_MONOTONIC)
                self.startingCPU = seconds(CLOCK_PROCESS_CPUTIME_ID)
            }
            self.expected = band
            self.sent = seconds(CLOCK_MONOTONIC)
            let (key, code): (String, UInt16) = band == .red ? ("r", 15) : ("g", 5)
            self.send(key, code: code)
        }
    }

    private func finish(at observed: Double) {
        let cpu = seconds(CLOCK_PROCESS_CPUTIME_ID) - startingCPU
        send("q", code: 12)
        let continuation = completion
        completion = nil
        continuation?.resume(
            returning: Report(
                renderer: renderer, samplesMs: samples, cpuPercent: 100 * cpu / (observed - started)
            ))
    }
}
