// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

private struct Failure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@MainActor
private func fixtureConfiguration() -> NSWorkspace.OpenConfiguration {
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = false
    configuration.addsToRecentItems = false
    configuration.allowsRunningApplicationSubstitution = false
    configuration.promptsUserIfNeeded = false
    configuration.arguments = ["--fixture"]
    return configuration
}

// A disposable app receives real open events without registering another Finder handler.
@MainActor
private final class FolderProbe: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        let directory = Bundle.main.bundleURL.deletingLastPathComponent()
        let expected = directory.appending(path: "Folder-\(getpid())")
        guard urls.count == 1,
            urls[0].resolvingSymlinksInPath().path == expected.resolvingSymlinksInPath().path,
            FileManager.default.createFile(
                atPath: expected.appending(path: "opened").path, contents: nil)
        else { exit(EXIT_FAILURE) }
    }

    static func verify(in directory: URL, using app: NSRunningApplication)
        async throws
    {
        let folder = directory.appending(path: "Folder-\(app.processIdentifier)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        guard let url = app.bundleURL else { throw Failure(message: "No running bundle.") }
        let opened = try await NSWorkspace.shared.open(
            [folder], withApplicationAt: url, configuration: fixtureConfiguration())
        guard opened.processIdentifier == app.processIdentifier else {
            throw Failure(message: "Folder opening used a different process.")
        }
        for _ in 0..<100 {
            if FileManager.default.fileExists(atPath: folder.appending(path: "opened").path) {
                return
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw Failure(message: "The selected app did not receive the folder.")
    }
}

@main
@MainActor
enum NotificationActivation {
    static func main() async {
        let arguments = CommandLine.arguments.dropFirst()
        guard arguments.count == 1, let argument = arguments.first else {
            fail(Failure(message: "Expected the release Info.plist."))
        }
        if argument == "--fixture" {
            let app = NSApplication.shared
            let delegate = FolderProbe()
            app.delegate = delegate
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { app.terminate(nil) }
            withExtendedLifetime(delegate) { app.run() }
            return
        }
        do {
            try await verifyActivation(using: URL(fileURLWithPath: argument))
        } catch {
            fail(error)
        }
    }

    private static func verifyActivation(using infoURL: URL) async throws {
        let info = try readInfo(at: infoURL)
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let id = "local.moonrabbit.activation-test.\(directory.lastPathComponent)"
        defer {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) {
                app.forceTerminate()
            }
            try? FileManager.default.removeItem(at: directory)
        }
        let (app, alternate) = try await launch(using: info, in: directory, bundleID: id)
        try await FolderProbe.verify(in: directory, using: app)
        try await verifyReuse(of: app, opening: alternate, bundleID: id)
        print("The running app received the folder and opening the alternate copy reused it.")
    }

    private static func launch(using info: [String: Any], in directory: URL, bundleID: String)
        async throws
        -> (NSRunningApplication, URL)
    {
        var info = info
        info["CFBundleIdentifier"] = bundleID
        info["CFBundleName"] = "Moon Rabbit Launch Test"
        info["CFBundleDisplayName"] = "Moon Rabbit Launch Test"
        info["CFBundleDocumentTypes"] = nil
        info["LSUIElement"] = true
        let source = try makeFixture(named: "Source-\(bundleID)", in: directory, info: info)
        let alternate = try makeFixture(named: "Alternate-\(bundleID)", in: directory, info: info)
        let app = try await NSWorkspace.shared.openApplication(
            at: source, configuration: fixtureConfiguration())
        guard app.bundleIdentifier == bundleID else {
            throw Failure(message: "Launch Services selected a different app.")
        }
        return (app, alternate)
    }

    private static func verifyReuse(
        of running: NSRunningApplication, opening alternate: URL, bundleID: String
    ) async throws {
        // Notification Center may activate a specific bundle URL other than the sender's.
        let activated = try await NSWorkspace.shared.openApplication(
            at: alternate, configuration: fixtureConfiguration())
        guard activated.processIdentifier == running.processIdentifier, !running.isTerminated else {
            throw Failure(
                message: "Opening the alternate copy started PID \(activated.processIdentifier)"
                    + " instead of reusing PID \(running.processIdentifier).")
        }
        let instances = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        guard instances.map(\.processIdentifier) == [running.processIdentifier] else {
            throw Failure(message: "Expected only the original Moon Rabbit process to be running.")
        }
    }

    private static func readInfo(at url: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: url)
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        guard let info = plist as? [String: Any] else {
            throw Failure(message: "Expected an app Info.plist dictionary.")
        }
        return info
    }

    private static func makeFixture(named name: String, in directory: URL, info: [String: Any])
        throws -> URL
    {
        let bundle = directory.appending(path: name + ".app")
        let contents = bundle.appending(path: "Contents")
        let binaries = contents.appending(path: "MacOS")
        try FileManager.default.createDirectory(at: binaries, withIntermediateDirectories: true)
        var info = info
        info["CFBundleExecutable"] = "LaunchFixture"
        let plist = try PropertyListSerialization.data(
            fromPropertyList: info, format: .xml, options: 0)
        try plist.write(to: contents.appending(path: "Info.plist"))
        let runner = URL(fileURLWithPath: CommandLine.arguments[0])
        try FileManager.default.copyItem(
            at: runner, to: binaries.appending(path: "LaunchFixture"))
        let signer = Process()
        signer.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        signer.arguments = ["--force", "--sign", "-", bundle.path]
        try signer.run()
        signer.waitUntilExit()
        guard signer.terminationStatus == 0 else {
            throw Failure(message: "Could not sign the temporary launch fixture.")
        }
        return bundle
    }

    private static func fail(_ error: any Error) -> Never {
        FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
        exit(EXIT_FAILURE)
    }
}
