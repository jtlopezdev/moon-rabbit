// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MoonRabbit

struct TerminalNotificationMessageTests {
    @Test(arguments: [
        (9, "  Build; terminé \n", "Terminal", "Build; terminé"),
        (9, "42", "Terminal", "42"),
        (9, " 4;1;50", "Terminal", "4;1;50"),
        (777, "notify; Test runner ; passed; no retries", "Test runner", "passed; no retries"),
        (777, "notify;;Body only", "Terminal", "Body only"),
        (777, "notify;Title only;", "Title only", ""),
        (777, "notify;Title;\u{0301}body", "Title", "\u{0301}body"),
    ])
    func decodesNotification(code: Int, payload: String, title: String, body: String) throws {
        let message = try #require(
            TerminalNotificationMessage.decode(code: code, payload: Array(payload.utf8)))
        #expect(message.title == title && message.body == body)
    }

    @Test(arguments: [
        (9, "4"), (9, "5"), (9, "10"), (9, "12"), (9, "4;1;50"), (9, "9;/tmp"),
        (9, "123;reserved"), (9, " \n"),
        (777, "other;title;body"), (777, "notify;missing-body"), (777, "notify; ; "),
        (99, ";Hello"),
    ])
    func rejectsNonNotification(code: Int, payload: String) {
        #expect(TerminalNotificationMessage.decode(code: code, payload: Array(payload.utf8)) == nil)
    }

    @Test
    func acceptsNewReportsOnlyWhileThereIsRoom() {
        expectPolicy(
            TerminalNotificationMessage.hasCapacity,
            (0, true), (7, true), (8, false), (9, false))
    }

    @Test
    func requiresValidUTF8WithinThePayloadLimit() {
        #expect(TerminalNotificationMessage.decode(code: 9, payload: [0xFF]) == nil)
        let body = String(repeating: "é", count: 1024)
        #expect(
            TerminalNotificationMessage.decode(code: 9, payload: Array(body.utf8))?.body == body)
        #expect(
            TerminalNotificationMessage.decode(code: 9, payload: Array((body + "!").utf8)) == nil)
    }
}

struct KittyNotificationFragmentTests {
    @Test
    func base64FragmentsAcceptTheEncodedLimitAndRejectValidLongerText() throws {
        let bytes = Data(repeating: 0x78, count: 3072)
        let exact = bytes.base64EncodedString()
        try #require(exact.utf8.count == 4096)
        let header = "e=1:x="
        let metadata = header + String(repeating: "x", count: 1024 - header.utf8.count)
        let payload = Array("\(metadata);\(exact)".utf8)
        #expect(KittyNotificationFragment.payloadPrefixLimit == payload.count)
        let fragment = try #require(KittyNotificationFragment(payload))
        #expect(fragment.text == Array(bytes))

        let oversized = (bytes + Data([0x78])).base64EncodedString().prefix(4098)
        let rejected = try #require(KittyNotificationFragment(Array("e=1;\(oversized)".utf8)))
        #expect(rejected.text == nil)
    }
}

extension KittyNotificationAssembly {
    /// Only the final chunk may publish the expected message. Check each earlier delivery immediately.
    fileprivate mutating func receive(
        _ chunks: String..., title: String? = nil, body: String = "",
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        for (index, chunk) in chunks.enumerated() {
            let result = receiving(Array(chunk.utf8))
            self = result.state
            let context: Comment = "Chunk \(index + 1) \(chunk.prefix(80).debugDescription)"
            if let title, index == chunks.count - 1 {
                #expect(result.message?.title == title, context, sourceLocation: sourceLocation)
                #expect(result.message?.body == body, context, sourceLocation: sourceLocation)
            } else {
                #expect(result.message == nil, context, sourceLocation: sourceLocation)
            }
        }
    }
}

struct KittyNotificationAssemblyTests {
    @Test(arguments: [
        (";Build complete", "Build complete"),
        ("p=body; Finished task ", "Finished task"),
        ("p=title:d=1:e=0:i=A4._+-;Done", "Done"),
        ("f=YXBwPQ==:future=a=b;Unknown attributes are ignored", "Unknown attributes are ignored"),
        (
            "future-flag;An incomplete unknown attribute is ignored",
            "An incomplete unknown attribute is ignored"
        ),
        ("p=buttons:p=title;Last metadata value wins", "Last metadata value wins"),
        ("e=1;Y2Fmw6k", "café"),
    ])
    func receivesASingleMessage(_ payload: String, title: String) {
        var stream = KittyNotificationAssembly()
        stream.receive(payload, title: title)
    }

    @Test
    func assemblesCompleteTextAcrossRawAndEncodedChunks() {
        for leadingEmptyChunk in [false, true] {
            var stream = KittyNotificationAssembly()
            if leadingEmptyChunk { stream.receive("i=build:d=0;") }
            stream.receive(
                "i=build:d=0;Deploy ", "i=build:e=1:d=0;8J8=", "i=build:e=1:d=0;moA=",
                "i=build:p=body:d=0;Passed; ", "i=build:p=body:e=1:d=0;Y2Fmw6k=", "i=build;",
                title: "Deploy 🚀", body: "Passed; café")
            stream.receive("i=build;")
        }
    }

    @Test
    func keepsLineFeedsWhileRemovingControlScalarsFromCompletedFields() {
        let body = Data("Keep café\nnext\u{0}\u{1B}\u{7F}\u{0085}\t".utf8)
        var stream = KittyNotificationAssembly()
        stream.receive(
            "i=notify:d=0;Ready\u{0085}", "i=notify:p=body:e=1;\(body.base64EncodedString())",
            title: "Ready",
            body: "Keep café\nnext")
    }

    @Test
    func supportedIDsSupersedePendingTextWhileUnknownFramesLeaveItIntact() {
        var stream = KittyNotificationAssembly()
        stream.receive(
            "i=old:d=0;Stale", "i=new:d=0;New title", "i=new:p=?;", "i=new:p=close;",
            "i=new:p=buttons;Ignore", "i=new:d=2;Invalid completion flag",
            "i=new:e=5;Invalid encoding flag", "i=new:p=body;New body", title: "New title",
            body: "New body")
    }

    @Test(arguments: [
        "missing-delimiter", "i=;Empty", "i=blocked@id;Malformed ID", "; \t",
        ";Control\u{7}", "e=1;!", "e=1;!!!!", "e=1;/w==", "p=body:e=1;/w==",
    ])
    func rejectsInvalidFragmentsOrText(_ payload: String) {
        #expect(KittyNotificationAssembly().receiving(Array(payload.utf8)).message == nil)
    }

    @Test
    func retainsOnlyBoundedAssembledTextAndDiscardsItsSuffixAfterOverflow() {
        let text = String(repeating: "x", count: 2048)
        var exact = KittyNotificationAssembly()
        exact.receive("i=size:d=0;\(text)", "i=size;", title: text)

        let title = String(repeating: "x", count: 1024)
        let body = String(repeating: "y", count: 1024)
        var combined = KittyNotificationAssembly()
        combined.receive("i=size:p=body:d=0;\(body)")
        var oversized = combined
        combined.receive("i=size;\(title)", title: title, body: body)
        oversized.receive("i=size;\(title)x")

        var overflow = KittyNotificationAssembly()
        overflow.receive(
            "i=size:d=0;\(text)", "i=size:p=body:d=0;overflow", "i=size:d=0;discarded continuation",
            "i=size:p=body;discarded completion", "i=size;next message", title: "next message")
    }

    @Test(arguments: [
        (false, String(repeating: "x", count: 2049)),
        (true, String(repeating: "Y", count: 4100)),
        (true, "!!!!"),
    ])
    func invalidIndividualChunksDiscardTheRestOfTheMatchingMessage(
        encoded: Bool, text: String
    ) {
        var stream = KittyNotificationAssembly()
        stream.receive(
            "i=bad:d=0;Start", "i=bad:d=0:e=\(encoded ? 1 : 0);\(text)",
            "i=bad:p=body;discarded final text", "i=ok;another message", title: "another message")
    }

    @Test
    func boundsMetadataAndIdentifiersIndependentlyOfText() {
        let unknown = String(repeating: "y", count: 1022)
        let identifier = String(repeating: "a", count: 64)
        var stream = KittyNotificationAssembly()
        stream.receive("x=\(unknown);At the metadata limit", title: "At the metadata limit")
        stream.receive(
            "x=\(unknown)y;Oversized metadata", "i=\(identifier);At the ID limit",
            title: "At the ID limit")
        stream.receive("i=\(identifier)a;Oversized ID", "i=café;Non-ASCII ID")
    }
}
