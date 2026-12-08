import Foundation
import Testing

@testable import MoonRabbit

struct TerminalFolderRequestTests {
    @Test(arguments: [
        ("file:///private/tmp/a%20b", "/private/tmp/a b"),
        ("file://LOCALHOST/private/tmp/lapin%20%F0%9F%90%87", "/private/tmp/lapin 🐇"),
        ("file:///private/tmp/a%252Fb", "/private/tmp/a%2Fb"),
        ("file:///", "/"),
    ])
    func readsLocalFilePaths(_ example: (url: String, path: String)) throws {
        let url = try #require(URL(string: example.url))
        #expect(TerminalFolderRequest.localPath(for: url) == example.path)
    }

    @Test(arguments: [
        "https://localhost/private/tmp", "file://remote.example.com/private/tmp", "file:relative",
        "file:///private/tmp/start%00end", "file:///private/tmp/a%2Fb", "file:///private/tmp/a%2fb",
    ])
    func rejectsNonlocalOrInvalidPaths(_ address: String) throws {
        let url = try #require(URL(string: address))
        #expect(TerminalFolderRequest.localPath(for: url) == nil)
    }

    @Test
    func keepsTheFirstOccurrenceOfEachResolvedDirectory() {
        let paths = ["/private/tmp/b", "/private/tmp/a", "/private/tmp/b", "/private/tmp/c"]
        #expect(TerminalFolderRequest.distinctDirectories(paths) == [paths[0], paths[1], paths[3]])
    }
}
