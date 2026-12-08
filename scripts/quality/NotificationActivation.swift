// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@main
@MainActor
enum NotificationActivation {
    private struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func main() async {
        guard let argument = CommandLine.arguments.dropFirst().first else {
            fail(Failure(message: "Expected the path to Moon Rabbit's built Info.plist."))
        }
        if argument == "--fixture" {
            let app = NSApplication.shared
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { app.terminate(nil) }
            app.run()
            return
        }
        do {
            try await verifyActivation(using: URL(fileURLWithPath: argument))
        } catch {
            fail(error)
        }
    }

    private static func verifyActivation(using infoURL: URL) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let bundleID = "local.moonrabbit.activation-test.\(directory.lastPathComponent)"
        defer {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
                app.forceTerminate()
            }
            try? FileManager.default.removeItem(at: directory)
        }
        var info = try readInfo(at: infoURL)
        info["CFBundleIdentifier"] = bundleID
        info["CFBundleName"] = "Moon Rabbit Launch Test"
        info["CFBundleDisplayName"] = "Moon Rabbit Launch Test"
        info["CFBundleDocumentTypes"] = nil
        info["LSUIElement"] = true
        let source = try makeFixture(named: "Source", in: directory, info: info)
        let alternate = try makeFixture(named: "Alternate", in: directory, info: info)
        let running = try await open(source)
        try await verifyReuse(of: running, opening: alternate, bundleID: bundleID)
        print("Opening the alternate copy reused the running app.")
    }

    private static func verifyReuse(
        of running: NSRunningApplication, opening alternate: URL, bundleID: String
    ) async throws {
        // Notification Center may activate a specific bundle URL other than the sender's.
        let activated = try await open(alternate)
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

    private static func open(_ url: URL) async throws -> NSRunningApplication {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.allowsRunningApplicationSubstitution = false
        configuration.promptsUserIfNeeded = false
        configuration.arguments = ["--fixture"]
        return try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    private static func fail(_ error: any Error) -> Never {
        FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
        exit(EXIT_FAILURE)
    }
}
