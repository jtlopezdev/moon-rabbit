// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// One observation at the engine boundary. Output comes from the child.
/// Input is a request and a separate host admission decision. Neither implies echo.
public enum LiveObservation: Equatable, Sendable {
    case output([UInt8])
    case focus(Bool)
    case mouse(LiveMouseSample, admitted: Bool)
    case cancelMouse
    case promptClick(column: Int, row: Int, admitted: Bool)
    case input([UInt8], admitted: Bool)
    case key(LiveKey, modifiers: LiveKey.Modifiers = [], admitted: Bool)
    /// Signed whole lines (positive up) at a zero-based cell. Admission
    /// applies only if the current session proposes a mouse report.
    case wheel(lines: Int, column: Int, row: Int, admitted: Bool)
    /// One observed sample, including zero-distance phase transitions.
    case trackpad(LiveWheelSample, admitted: Bool)
    case resize(LiveSize)
    /// Always move the local viewport, even when mouse reporting is active.
    case scroll(by: Int)
    case clearHistory

    public static func input(_ request: LiveInput, admitted: Bool) -> Self {
        switch request {
        case .bytes(let bytes): .input(bytes, admitted: admitted)
        case .promptClick(let column, let row):
            .promptClick(column: column, row: row, admitted: admitted)
        case .key(let key, let modifiers): .key(key, modifiers: modifiers, admitted: admitted)
        }
    }
}

public struct LiveReplay: Sendable {
    public private(set) var state: LiveSession
    /// One ordered group per observation, including empty groups. These are
    /// proposals even if the host declined input. Replay performs no I/O.
    public private(set) var effects = [[LiveEffect]]()
    /// One entry per wheel or trackpad observation, including partial rows.
    public private(set) var wheelSteps = [LiveWheelStep]()
    /// One route per mouse sample, distinguishing local handling from suppressed motion.
    public private(set) var mouseActions = [LiveMouseAction]()

    fileprivate init(from session: LiveSession, observations: [LiveObservation]) {
        state = session
        effects.reserveCapacity(observations.count)
        for observation in observations {
            let group = apply(observation)
            effects.append(group)
        }
    }

    private mutating func apply(_ observation: LiveObservation) -> [LiveEffect] {
        switch observation {
        case .output(let bytes):
            return state.receive(bytes[...])
        case .resize(let size):
            _ = state.resize(size)
        case .scroll(let lines):
            state.scroll(by: lines)
        case .clearHistory:
            state.clearHistory()
        default: return proposeInput(observation)
        }
        return []
    }

    private mutating func proposeInput(_ observation: LiveObservation) -> [LiveEffect] {
        let proposal: LiveEffect?
        switch observation {
        case .input(let bytes, let admitted):
            proposal = state.input(bytes, admitted: admitted)
        case .key(let key, let modifiers, let admitted):
            let bytes = state.encode(.key(key, modifiers: modifiers))
            proposal = state.input(bytes, admitted: admitted)
        case .promptClick(let column, let row, let admitted):
            let bytes = state.encode(.promptClick(column: column, row: row))
            proposal = state.input(bytes, admitted: admitted)
        default: return applyDevice(observation)
        }
        return proposal.map { [$0] } ?? []
    }

    private mutating func applyDevice(_ observation: LiveObservation) -> [LiveEffect] {
        let proposal: LiveEffect?
        switch observation {
        case .focus(let focused): proposal = state.focus(focused)
        case .wheel(let lines, let column, let row, let admitted):
            let sample = LiveWheelSample(lines: lines, column: column, row: row)
            proposal = applyWheel(sample, admitted: admitted)
        case .trackpad(let sample, let admitted):
            proposal = applyWheel(sample, admitted: admitted)
        default: return applyPointer(observation)
        }
        return proposal.map { [$0] } ?? []
    }

    private mutating func applyPointer(_ observation: LiveObservation) -> [LiveEffect] {
        if case .cancelMouse = observation { state.cancelMouse() }
        guard case .mouse(let sample, let admitted) = observation else { return [] }
        let action = state.applyMouse(sample, admitted: admitted)
        mouseActions.append(action)
        guard case .report(let bytes) = action else { return [] }
        // A hover report is passive. It must not acknowledge pending work.
        if sample.action == .move { return [.reply(bytes)] }
        return state.input(bytes, admitted: admitted).map { [$0] } ?? []
    }

    private mutating func applyWheel(_ sample: LiveWheelSample, admitted: Bool) -> LiveEffect? {
        let step = state.applyWheel(sample)
        wheelSteps.append(step)
        guard case .report(let bytes) = step.action else { return nil }
        return state.input(bytes, admitted: admitted)
    }
}

extension LiveSession {
    /// Run a synthetic continuation without changing this session. Supply
    /// lifecycle boundaries with start, end and close on the chosen branch.
    public func replay(_ observations: [LiveObservation]) -> LiveReplay {
        LiveReplay(from: self, observations: observations)
    }
}
