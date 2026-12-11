import AppKit
import Testing

@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func ordinaryLinksKeepTheDefaultRoute() {
        let terminal = LocalProcessTerminalView(frame: .zero)
        var directoryReads = 0
        let directory: () -> String? = {
            directoryReads += 1
            return "/private/tmp"
        }
        let absolute = TerminalLinkRequest(
            link: "/tmp/relative.swift:12", params: [:], isExplicit: false)
        let explicit = TerminalLinkRequest(
            link: "./relative.swift:12", params: [:], isExplicit: true)
        let url = TerminalLinkRequest(link: "https://example.com", params: [:], isExplicit: false)
        for request in [absolute, explicit, url] {
            #expect(
                terminal.unreportedRelativeFileCandidate(for: request, directory: directory) == nil)
        }
        #expect(directoryReads == 0)
    }

    @Test(arguments: [
        "/private/tmp", "file://localhost/private/tmp", "file://remote.example.com/private/tmp",
        "kitty-shell-cwd://localhost/private/tmp",
    ])
    func usableDirectoryReportsKeepTheDefaultRoute(report: String) {
        let terminal = LocalProcessTerminalView(frame: .zero)
        terminal.feed(text: "\u{1B}]7;\(report)\u{7}")
        let request = TerminalLinkRequest(
            link: "./relative.swift:12", params: [:], isExplicit: false)
        let candidate = terminal.unreportedRelativeFileCandidate(for: request) {
            Issue.record("A valid directory report already supplies the default route")
            return nil
        }
        #expect(candidate == nil)
    }

    @Test(arguments: [
        "file://remote.example.com", "file:relative", "https://localhost/private/tmp", "invalid",
    ])
    func unusableDirectoryReportCannotFallBackToALocalDirectory(report: String) {
        let terminal = LocalProcessTerminalView(frame: .zero)
        terminal.feed(text: "\u{1B}]7;\(report)\u{7}")
        let request = TerminalLinkRequest(
            link: "./relative.swift:12", params: [:], isExplicit: false)
        let candidate = terminal.unreportedRelativeFileCandidate(for: request) {
            Issue.record("An unusable report cannot authorize local directories")
            return "/private/tmp"
        }
        #expect(candidate == .unavailable)
    }

    @Test(arguments: [true, false])
    func finalFileCheckCannotSubstituteAnotherTarget(matches: Bool) {
        let confirmed = URL(fileURLWithPath: "/private/tmp/confirmed.txt")
        let checked = matches ? confirmed : URL(fileURLWithPath: "/private/tmp/different.txt")
        var opened: [URL] = []
        let policy = TerminalLinkPolicy(
            check: { link, approve in
                #expect(link == confirmed.absoluteString)
                approve(checked)
            },
            open: { opened.append($0) },
            isAllowed: { $0 == confirmed.absoluteString })
        let request = TerminalLinkRequest(
            link: "./confirmed.txt", params: [:], isExplicit: false, policy: policy)

        request.openConfirmedFile(confirmed)
        #expect(opened == (matches ? [confirmed] : []))
    }

    @Test
    func delayedDefaultOpenCannotFallBackAfterTheDirectoryReportIsCleared() async throws {
        let fixture = try RelativeFileFixture()
        defer { fixture.remove() }
        let terminal = CapturingLinkView(frame: .zero)
        terminal.requiresReportedDirectoryForRelativeFileLinks = true
        terminal.feed(text: "\u{1B}]7;file://localhost\(fixture.directory.path)\u{7}")
        var opened: [URL] = []
        terminal.activateLink(fixture.displayedLink, params: [:], isExplicit: false) { _, _, _ in
            Issue.record("An invalidated link should be discarded quietly")
        } open: {
            opened.append($0)
        }
        let request = try #require(terminal.request)
        request.openDefault()
        #expect(opened == [fixture.file])

        terminal.feed(text: "\u{1B}]7;\u{7}")
        request.openDefault()
        await drainTerminalCallbacks()
        #expect(opened == [fixture.file])
    }
}

@MainActor
private final class CapturingLinkView: LocalProcessTerminalView {
    var request: TerminalLinkRequest?

    override func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {
        self.request = request
    }
}
