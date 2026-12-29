import Foundation
import Testing

@testable import MoonRabbit

struct TerminalFolderRequestTests {
    @Test(arguments: [
        ("file:///private/tmp/a%20b", "/private/tmp/a b" as String?),
        ("file://LOCALHOST/private/tmp/lapin%20%F0%9F%90%87", "/private/tmp/lapin 🐇"),
        ("file:///private/tmp/a%252Fb", "/private/tmp/a%2Fb"),
        ("file:///", "/"),
        ("https://localhost/private/tmp", nil),
        ("file://remote.example.com/private/tmp", nil),
        ("file://%6Cocalhost/private/tmp", nil),
        ("file:relative", nil),
        ("file:///private/tmp/start%00end", nil),
        ("file:///private/tmp/a%2Fb", nil),
        ("file:///private/tmp/a%2fb", nil),
    ])
    func decodesOnlyLocalAbsoluteFilePaths(address: String, expected: String?) throws {
        let url = try #require(URL(string: address))
        #expect(TerminalFolderRequest.localPath(for: url) == expected)
    }

    @Test
    func keepsTheFirstOccurrenceOfEachResolvedDirectory() {
        let paths = ["/private/tmp/b", "/private/tmp/a", "/private/tmp/b", "/private/tmp/c"]
        #expect(TerminalFolderRequest.distinctDirectories(paths) == [paths[0], paths[1], paths[3]])
    }
}
