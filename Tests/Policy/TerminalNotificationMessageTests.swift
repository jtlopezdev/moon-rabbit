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
    func decodesNotification(_ example: (code: Int, payload: String, title: String, body: String))
        throws
    {
        let message = try #require(
            TerminalNotificationMessage.decode(
                code: example.code, payload: Array(example.payload.utf8)))
        #expect(message.title == example.title && message.body == example.body)
    }

    @Test(arguments: [
        (9, "4"), (9, "5"), (9, "10"), (9, "12"), (9, "4;1;50"), (9, "9;/tmp"),
        (9, "123;reserved"), (9, " \n"),
        (777, "other;title;body"), (777, "notify;missing-body"), (777, "notify; ; "),
        (99, ";Hello"),
    ])
    func rejectsNonNotification(_ example: (code: Int, payload: String)) {
        #expect(
            TerminalNotificationMessage.decode(
                code: example.code, payload: Array(example.payload.utf8))
                == nil)
    }

    @Test
    func rejectsInvalidUTF8() {
        #expect(TerminalNotificationMessage.decode(code: 9, payload: [0xFF]) == nil)
    }

    @Test
    func acceptsNewReportsOnlyWhileThereIsRoom() {
        #expect(TerminalNotificationMessage.hasCapacity(pending: 0))
        #expect(TerminalNotificationMessage.hasCapacity(pending: 7))
        #expect(!TerminalNotificationMessage.hasCapacity(pending: 8))
        #expect(!TerminalNotificationMessage.hasCapacity(pending: 9))
    }

    @Test
    func boundsThePayloadInUTF8Bytes() {
        let body = String(repeating: "é", count: 1024)
        #expect(
            TerminalNotificationMessage.decode(code: 9, payload: Array(body.utf8))?.body == body)
        #expect(
            TerminalNotificationMessage.decode(code: 9, payload: Array((body + "!").utf8)) == nil)
    }
}
