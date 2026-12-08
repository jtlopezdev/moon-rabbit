import Foundation
import Testing

@testable import MoonRabbit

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
    func receivesASingleMessage(_ payload: String, title: String) throws {
        let result = KittyNotificationAssembly().receiving(Array(payload.utf8))
        let message = try #require(result.message)
        #expect(message.title == title && message.body.isEmpty)
    }

    @Test
    func assemblesCompleteTextAcrossRawAndEncodedChunks() throws {
        let partial = messages(from: [
            "i=build:d=0;",
            "i=build:d=0;Deploy ",
            "i=build:e=1:d=0;8J8=",
            "i=build:e=1:d=0;moA=",
        ])
        #expect(partial.isEmpty)
        let received = messages(from: [
            "i=build:d=0;Deploy ",
            "i=build:e=1:d=0;8J8=",
            "i=build:e=1:d=0;moA=",
            "i=build:p=body:d=0;Passed; ",
            "i=build:p=body:e=1:d=0;Y2Fmw6k=",
            "i=build;",
            "i=build;",
        ])
        let message = try #require(received.first)
        #expect(received.count == 1)
        #expect(message.title == "Deploy 🚀" && message.body == "Passed; café")
    }

    @Test
    func keepsLineFeedsWhileRemovingControlScalarsFromCompletedFields() throws {
        let body = Data("Keep café\nnext\u{0}\u{1B}\u{7F}\u{0085}\t".utf8)
        let received = messages(from: [
            "i=notify:d=0;Ready\u{0085}",
            "i=notify:p=body:e=1;\(body.base64EncodedString())",
        ])
        let message = try #require(received.first)
        #expect(message.title == "Ready" && message.body == "Keep café\nnext")
    }

    @Test
    func supportedIDsSupersedePendingTextWhileUnknownFramesLeaveItIntact() throws {
        let received = messages(from: [
            "i=old:d=0;Stale",
            "i=new:d=0;New title",
            "i=new:p=?;",
            "i=new:p=close;",
            "i=new:p=buttons;Ignore",
            "i=new:d=2;Invalid completion flag",
            "i=new:e=5;Invalid encoding flag",
            "i=new:p=body;New body",
        ])
        let message = try #require(received.first)
        #expect(received.count == 1)
        #expect(message.title == "New title" && message.body == "New body")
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
        let exact = messages(from: ["i=size:d=0;\(text)", "i=size;"])
        #expect(exact.first?.title == text)
        let title = String(repeating: "x", count: 1024)
        let body = String(repeating: "y", count: 1024)
        let pendingBody = "i=size:p=body:d=0;\(body)"
        let combined = messages(from: [pendingBody, "i=size;\(title)"])
        #expect(combined.first?.title == title && combined.first?.body == body)
        #expect(messages(from: [pendingBody, "i=size;\(title)x"]).isEmpty)
        let received = messages(from: [
            "i=size:d=0;\(text)",
            "i=size:p=body:d=0;overflow",
            "i=size:d=0;discarded continuation",
            "i=size:p=body;discarded completion",
            "i=size;next message",
        ])
        #expect(received.map(\.title) == ["next message"])
    }

    @Test(arguments: [
        (false, String(repeating: "x", count: 2049)),
        (true, String(repeating: "Y", count: 4100)),
        (true, "!!!!"),
    ])
    func invalidIndividualChunksDiscardTheRestOfTheMatchingMessage(
        encoded: Bool, text: String
    ) {
        let received = messages(from: [
            "i=bad:d=0;Start",
            "i=bad:d=0:e=\(encoded ? 1 : 0);\(text)",
            "i=bad:p=body;discarded final text",
            "i=ok;another message",
        ])
        #expect(received.map(\.title) == ["another message"])
    }

    @Test
    func boundsMetadataAndIdentifiersIndependentlyOfText() {
        let unknown = String(repeating: "y", count: 1022)
        let identifier = String(repeating: "a", count: 64)
        let received = messages(from: [
            "x=\(unknown);At the metadata limit",
            "x=\(unknown)y;Oversized metadata",
            "i=\(identifier);At the ID limit",
            "i=\(identifier)a;Oversized ID",
            "i=café;Non-ASCII ID",
        ])
        #expect(received.map(\.title) == ["At the metadata limit", "At the ID limit"])
    }

    private func messages(from chunks: [String]) -> [TerminalNotificationMessage] {
        var state = KittyNotificationAssembly()
        return chunks.compactMap { chunk in
            let result = state.receiving(Array(chunk.utf8))
            state = result.state
            return result.message
        }
    }
}
