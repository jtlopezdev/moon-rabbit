// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MoonPrism

@testable import MoonRabbit

@MainActor
struct PrismAttentionTests {
    @Test(arguments: [false, true])
    func exitKeepsOnlyAnUnacknowledgedResultUntilClose(acknowledged: Bool) throws {
        let attention = PrismAttention()
        attention.receive(status: "state=blocked:id=question", job: nil)
        attention.receive(status: "state=done", job: nil)
        let episode = try #require(attention.episodes.current[.resultReady])
        let result = ProgramStatus(id: "", state: .done, isAcknowledged: false)
        if acknowledged { attention.acknowledge() }
        attention.stop(keepingResult: true)
        #expect(attention.statuses == (acknowledged ? [] : [result]))
        #expect(attention.episodes.current == (acknowledged ? [:] : [.resultReady: episode]))
        #expect(!attention.poll())
        attention.stop()
        #expect(attention.statuses.isEmpty && attention.episodes.current.isEmpty)
    }

    @Test
    func resetForgetsActionTitlesAndStartsANewEpisode() throws {
        let attention = PrismAttention()
        attention.receive(status: "state=working:app=codex", job: nil)
        attention.receive(title: "[ ! ] Action Required", job: nil)
        let first = try #require(attention.episodes.current[.needsInput])
        var changes = 0
        attention.changed = { changes += 1 }
        attention.receive(.reset)
        #expect(attention.statuses.isEmpty)
        #expect(attention.episodes.current.isEmpty)
        #expect(changes == 1)
        attention.receive(.reset)
        attention.receive(status: "state=working:app=codex", job: nil)
        #expect(attention.episodes.current.isEmpty)
        #expect(changes == 1)
        attention.receive(title: "[ ! ] Action Required", job: nil)
        let next = try #require(attention.episodes.current[.needsInput])
        #expect(next != first)
        #expect(changes == 2)
    }

    @Test
    func invalidPathsCannotChangeOrClearTheRoot() {
        let attention = PrismAttention()
        attention.receive(status: "state=done", job: nil)
        let initial = attention.episodes
        #expect(initial.current[.resultReady] != nil)
        let long = String(repeating: "a", count: 32)
        let invalid = [
            "", " ", "/", "/a", "a/", "a//b", "a b", "a=b", "a,b", "🪴", "a!",
            "a/b/c/d/e/f/g/h/i", long + "a",
            Array(repeating: long, count: 4).joined(separator: "/"),
        ]
        for path in invalid {
            for state in ["blocked", "clear"] {
                let report = "state=\(state):id=\(path)"
                attention.receive(status: report, job: nil)
                #expect(attention.episodes == initial, "Unexpected change for \(report)")
            }
        }
        attention.receive(status: "state=blocked:id=:id=valid", job: nil)
        #expect(attention.episodes == initial)
    }

    @Test
    func blockedAndClearFollowTheReportStream() throws {
        var terminal = LiveSession(size: try #require(LiveSize(columns: 20, rows: 4)))
        try #require(terminal.start() == true)
        let attention = PrismAttention()
        let steps = [
            ("state=blocked:id=", false),
            ("bad::unknown=x:state=done: state \t= blocked : id = a_b.1+/x-y ", true),
            ("state=clear:id=", true),
            ("state=clear:id=a_b.1", true),
            ("state=clear:id=a_b.1+:title=YR==", true),
            (" state = clear : id = a_b.1+ ", false),
            ("state=blocked:msg=SGk:title=SGk=:progress=9:kind=question", true),
            ("state=clear:msg=AA==:msg=SGk=", true),
            ("state=clear:state=future", true),
            ("state=clear:msg=bad!", false),
        ]
        for (body, expected) in steps {
            let bytes = Array("\u{1b}]7501;\(body)\u{7}".utf8)
            let reports = terminal.receive(bytes[...])
            try #require(reports == [.report(code: 7501, text: body)])
            attention.receive(status: body, job: nil)
            #expect((attention.episodes.current[.needsInput] != nil) == expected, "\(body)")
        }
    }

    @Test
    func invalidFieldsRejectTheEntireReportBeforeReplacement() {
        let attention = PrismAttention()
        attention.receive(status: "state=blocked", job: nil)
        let initial = attention.episodes
        let largeMessage = Data(repeating: 65, count: 2_049).base64EncodedString()
        let invalid = [
            "abcdefghijklmnopq=value", "app=" + String(repeating: "a", count: 33),
            "msg=" + largeMessage, "title=" + String(repeating: "A", count: 257),
            "msg=YQ=", "msg=a", "title=Y=Q=", "msg=____", "title=/w==", "title=woA=",
        ]
        for field in invalid {
            attention.receive(status: "state=clear:\(field):title=:msg=:app=valid", job: nil)
            #expect(attention.episodes == initial, "\(field)")
        }
        let title = Data(repeating: 65, count: 192).base64EncodedString()
        let message = Data(repeating: 65, count: 2_048).base64EncodedString()
        let valid =
            "state=clear:msg=\(message):title=\(title):app=" + String(repeating: "a", count: 32)
        let exact = valid + String(repeating: " ", count: 4_087 - valid.utf8.count)
        attention.receive(status: exact + " ", job: nil)
        #expect(attention.episodes == initial)
        attention.receive(status: exact, job: nil)
        #expect(attention.episodes.current.isEmpty)
    }

    @Test
    func promptClearsActiveReportsAndActionTitlesButKeepsResults() {
        let attention = PrismAttention()
        var changes = 0
        attention.changed = { changes += 1 }
        attention.receive(status: "state=done", job: nil)
        let ready = attention.episodes.current
        attention.receive(status: "state=blocked:id=jobs/test", job: nil)
        #expect(attention.episodes.current[.needsInput] != nil)
        attention.receive(.prompt)
        #expect(attention.episodes.current == ready)
        attention.receive(.prompt)
        #expect(changes == 3)
        attention.receive(status: "state=working:app=codex", job: nil)
        attention.receive(title: "[ ! ] Action Required", job: nil)
        #expect(attention.episodes.current[.needsInput] != nil)
        attention.receive(.prompt)
        #expect(attention.episodes.current.isEmpty)
        attention.receive(status: "state=working:app=codex", job: nil)
        #expect(attention.episodes.current.isEmpty)
    }
}
