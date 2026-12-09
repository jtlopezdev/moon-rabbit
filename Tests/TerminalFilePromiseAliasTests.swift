import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func promisedFileThroughADestinationAliasStaysReadable() async throws {
        let fixture = try AliasedPromiseDrop()
        defer { fixture.remove() }
        let app = AppFixture(aliasedPromiseShell)
        defer { app.close() }
        let terminal = try #require(
            app.delegate.controllers.first?.terminal as? SystemAppearanceTerminalView)
        let transcript = { String(decoding: terminal.getBufferAsData(), as: UTF8.self) }
        try await waitFor("the aliased drop fixture") { transcript().contains("drop-ready") }

        try await receiveAliasedPromise(fixture, in: terminal)
        #expect(FileManager.default.fileExists(atPath: fixture.callback.path))
        terminal.send(txt: "\r")
        try await waitFor("the child to finish reading the promised path") {
            transcript().contains("[aliased-promise:")
        }
        #expect(transcript().contains("[aliased-promise:retained screenshot]"))
        terminal.send(txt: "\r")
        try await waitFor("the aliased path to disappear on child exit") {
            !FileManager.default.fileExists(atPath: fixture.callback.path)
        }
    }

    private func receiveAliasedPromise(
        _ fixture: AliasedPromiseDrop, in terminal: SystemAppearanceTerminalView
    ) async throws {
        let promised = DeferredScreenshotPromiseFixture()
        let unstaged = DeferredScreenshotPromiseFixture()
        let declined = ScreenshotPromiseFixture(name: "Declined\n.png")
        try #require(terminal.receivePromisedFiles([promised, unstaged, declined]))
        let declinedFile = try #require(declined.file)
        try #require(FileManager.default.fileExists(atPath: declinedFile.path))
        try promised.finishWriting(fixture.reportFile)
        try unstaged.finishWriting { _ in fixture.source }
        try await waitFor("unaccepted entries to be removed after promise delivery") {
            !FileManager.default.fileExists(atPath: declinedFile.path)
        }
    }

    private var aliasedPromiseShell: ShellLaunchPlan {
        shellFixture(
            #"""
            printf 'drop-ready\n'
            IFS= read -r line || exit 1
            path=${line#\'}
            path=${path%\' }
            contents=''
            case "$path" in
                */Alias/Screenshots/Screenshot.png) contents=$(/bin/cat "$path") ;;
            esac
            printf '[aliased-promise:%s]\n' "$contents"
            IFS= read -r finish
            """#)
    }
}

private struct AliasedPromiseDrop {
    private let folder: URL
    private var alias: URL { folder.appending(path: "Alias", directoryHint: .isDirectory) }
    private var images: URL { folder.appending(path: "ProviderFiles", directoryHint: .isDirectory) }
    var callback: URL { alias.appending(path: "Screenshots/Screenshot.png") }
    var source: URL { images.appending(path: "Screenshot.png") }

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    }

    func reportFile(in destination: URL) throws -> URL {
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: false)
        try Data("retained screenshot".utf8).write(to: source)
        try FileManager.default.createSymbolicLink(
            at: destination.appending(path: "Screenshots"), withDestinationURL: images)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: destination)
        return callback
    }

    func remove() {
        try? FileManager.default.removeItem(at: folder)
    }
}
