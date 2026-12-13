// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
import UniformTypeIdentifiers

struct AccessibilityBundleTests {
    @Test
    func appDeclaresEnglishForItsInstructions() {
        #expect(Bundle.main.developmentLocalization == "en")
        #expect(Bundle.main.infoDictionary?["CFBundleDevelopmentRegion"] as? String == "en")
    }

    @Test
    func checkAppResourcesForMediaAndWebPages() throws {
        let root = try #require(Bundle.main.resourceURL)
        try #require(
            Bundle.main.url(forResource: "MoonRabbitBuildRevision", withExtension: "txt") != nil)
        let files = try resourcesForReview(in: root)
        #expect(files.isEmpty, "Check alternatives and text spacing for new resources \(files)")
    }

    @Test
    func inventoryFindsMediaAndWebPagesInLocalizedHelp() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appending(path: UUID().uuidString)
        let help = root.appending(path: "en.lproj/Help")
        try manager.createDirectory(at: help, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        let review = [
            "lesson.mp4", "introduction.m4a", "help.html", "help.xhtml", "help.webarchive",
        ]
        for name in review + ["history.zsh", "notes.txt", "logo.icns"] {
            try Data().write(to: help.appending(path: name))
        }
        let files = try resourcesForReview(in: root)
        #expect(files.map(\.lastPathComponent).sorted() == review.sorted())
    }

    private func resourcesForReview(in directory: URL) throws -> [URL] {
        let reviewTypes: [UTType] = [
            .audiovisualContent, .html, .webArchive, try #require(UTType("public.xhtml")),
        ]
        let contents = FileManager.default.enumerator(
            at: directory, includingPropertiesForKeys: [.contentTypeKey]
        ) { _, error in
            Issue.record(error)
            return false
        }
        let entries = try #require(contents)
        return try entries.compactMap { entry in
            let url = try #require(entry as? URL)
            let values = try url.resourceValues(forKeys: [.contentTypeKey])
            guard let type = values.contentType else { return nil }
            return reviewTypes.contains(where: type.conforms(to:)) ? url : nil
        }
    }
}
