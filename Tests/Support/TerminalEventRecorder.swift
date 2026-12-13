import SwiftTerm

@testable import MoonRabbit

@MainActor
final class TerminalEventRecorder: LocalProcessTerminalViewDelegate {
    enum Event: Equatable {
        case title(String)
        case attention(Bool)
        case directory

        var isAttention: Bool {
            if case .attention = self { return true }
            return false
        }
    }

    var events: [Event] = []
    private(set) var bells: [BellStyle] = []
    private let session: SwiftTermSession

    init(_ session: SwiftTermSession) { self.session = session }

    func bellRang(source: LocalProcessTerminalView, style: BellStyle) {
        // Keep native tests silent while recording the requests that would play a system beep.
        bells.append(style)
    }

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        events.append(.title(title))
        session.setTerminalTitle(source: source, title: title)
    }

    func programStatusChanged(source: TerminalView, records: [TerminalProgramStatus]) {
        events.append(.attention(session.programStatuses.contains(where: \.needsInput)))
        session.programStatusChanged(source: source, records: records)
    }

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        events.append(.directory)
        session.hostCurrentDirectoryUpdate(source: source, directory: directory)
    }
    func processTerminated(source: TerminalView, exitCode: Int32?) {
        session.processTerminated(source: source, exitCode: exitCode)
    }
}
