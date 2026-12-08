import Testing

@testable import MoonRabbit

struct TerminalFileDropTests {
    @Test
    func quotesAbsolutePathsInDropOrder() {
        let paths = ["/tmp/Screenshot 1.png", #"/tmp/It's $5 \! 📸.jpeg"#]
        #expect(
            TerminalFileDrop.pasteText(for: paths)
                == #"'/tmp/Screenshot 1.png' '/tmp/It'\''s $5 \! 📸.jpeg'"#)
        #expect(
            TerminalFileDrop.pasteText(for: ["/tmp/'\u{301}.png"]) == "'/tmp/'\\''\u{301}.png'")
        #expect(TerminalFileDrop.pasteText(for: ["/tmp/last'"]) == #"'/tmp/last'\'''"#)
    }

    @Test(arguments: [
        [], ["relative.png"], ["/tmp/ok.png", "/tmp/a\nb.png"], ["/tmp/a\u{1F}b.png"],
        ["/tmp/a\u{7F}b.png"],
    ])
    func rejectsEmptyDropsAndPathsTheTerminalCannotPasteVerbatim(paths: [String]) {
        #expect(TerminalFileDrop.pasteText(for: paths) == nil)
    }
}
