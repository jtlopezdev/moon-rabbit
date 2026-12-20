// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import SwiftParser
import SwiftSyntax

@main
enum SwiftSourceRules {
    static func main() throws {
        let arguments = CommandLine.arguments.dropFirst()
        guard let root = arguments.first, arguments.count > 1 else {
            FileHandle.standardError.write(Data("usage: swift-source-rules root source...\n".utf8))
            exit(2)
        }

        let directory = URL(filePath: root).standardizedFileURL.path + "/"
        let issues = try arguments.dropFirst().flatMap { path in
            try diagnostics(for: URL(filePath: path).standardizedFileURL, under: directory)
        }
        for issue in issues {
            FileHandle.standardError.write(Data("\(issue)\n".utf8))
        }
        if !issues.isEmpty { exit(1) }
    }

    private static func diagnostics(for file: URL, under root: String) throws -> [String] {
        let source = Parser.parse(source: try String(contentsOf: file, encoding: .utf8))
        let visitor = SourceRuleVisitor(
            file: file.path, source: source, root: root)
        visitor.walk(source)
        return visitor.issues
    }
}

private final class SourceRuleVisitor: SyntaxVisitor {
    private static let policyModules: Set<String> = ["CoreGraphics", "Foundation", "Swift"]

    private let file: String
    private let locations: SourceLocationConverter
    private let sourceDirectory: String
    private let prism: PrismTarget?
    private let isAppSource: Bool
    private let isPolicy: Bool
    private var checksEffects: Bool { isPolicy || prism == .library }
    private(set) var issues: [String] = []

    init(file: String, source: SourceFileSyntax, root: String) {
        self.file = file
        sourceDirectory = root + "Sources/"
        prism = PrismTarget(file: file, root: root)
        locations = SourceLocationConverter(fileName: file, tree: source)
        isAppSource = file.hasPrefix(sourceDirectory)
        isPolicy = file.hasPrefix(sourceDirectory + "Policy/")
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: ImportDeclSyntax) -> SyntaxVisitorContinueKind {
        guard let module = node.path.first?.name.name else { return .visitChildren }
        if let prism, !prism.permits(module) {
            report("Keep Moon Prism independent of \(module).", .prismImport, at: node)
        } else if isPolicy, !Self.policyModules.contains(module) {
            report("Pass data into policy from \(module) at the boundary.", .policyImport, at: node)
        } else if isAppSource, let restriction = appImportRestriction(module, node) {
            report("Import \(module) only \(restriction).", .appDependencyImport, at: node)
        }
        return .visitChildren
    }

    private func appImportRestriction(_ module: String, _ node: ImportDeclSyntax) -> String? {
        switch module {
        case "SwiftTerm" where !node.isTransportImport(file: file, sources: sourceDirectory):
            return "by naming PTY declarations in Sources/SwiftTerm/"
        case "MoonPrism":
            let adapters = ["TerminalSelectionCopy.swift", "PrismSession.swift"]
            guard adapters.contains(where: { file == sourceDirectory + "SwiftTerm/" + $0 })
            else { return "in the Copy or live session adapter in Sources/SwiftTerm/" }
            return nil
        case "Sparkle" where file != sourceDirectory + "TerminalUpdater.swift":
            return "in Sources/TerminalUpdater.swift"
        default:
            return nil
        }
    }

    override func visit(_ node: DeclModifierSyntax) -> SyntaxVisitorContinueKind {
        if node.name.text == "nonisolated", node.detail?.detail.text == "unsafe" {
            reportUnchecked(at: node)
        }
        return .visitChildren
    }

    override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
        if node.body?.statements.isEmpty == true, node.attributes.contains(where: isTestAttribute) {
            report("A Swift Testing test needs a test body.", .emptySwiftTest, at: node)
        }
        if node.returnsBlankAccessibleName { reportBlankName(at: node) }
        return .visitChildren
    }

    override func visit(_ node: VariableDeclSyntax) -> SyntaxVisitorContinueKind {
        if isAppSource || prism == .library, node.allowsSharedMutation {
            report("Give mutable state an instance owner.", .sharedMutation, at: node)
        }
        return .visitChildren
    }

    override func visit(_ node: ClassDeclSyntax) -> SyntaxVisitorContinueKind {
        checkPolicyReferenceType(at: node)
        return .visitChildren
    }

    override func visit(_ node: ActorDeclSyntax) -> SyntaxVisitorContinueKind {
        checkPolicyReferenceType(at: node)
        return .visitChildren
    }

    override func visit(_ node: TokenSyntax) -> SyntaxVisitorContinueKind {
        if node.tokenKind == .atSign, node.nextToken(viewMode: .sourceAccurate)?.name == "unchecked"
        {
            reportUnchecked(at: node)
        }
        checkComments(node.leadingTrivia, startingAt: node.position)
        checkComments(node.trailingTrivia, startingAt: node.endPositionBeforeTrailingTrivia)
        return .visitChildren
    }

    override func visit(_ node: DeclReferenceExprSyntax) -> SyntaxVisitorContinueKind {
        if checksEffects, PolicyEffects.readsPlatformState(node) { reportEffect(at: node) }
        return .visitChildren
    }

    override func visit(_ node: SequenceExprSyntax) -> SyntaxVisitorContinueKind {
        if node.assignsBlankAccessibleName { reportBlankName(at: node) }
        return .visitChildren
    }

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        if checksEffects, PolicyEffects.readsPlatformState(node) { reportEffect(at: node) }
        if node.hasBlankAccessibleName { reportBlankName(at: node) }
        if node.hasInvalidAccessibilityAnnouncement {
            report(
                "Supply nonblank text under the accessibility announcement key.",
                .invalidAccessibilityAnnouncement, at: node)
        }
        return .visitChildren
    }

    override func visit(_ node: MemberAccessExprSyntax) -> SyntaxVisitorContinueKind {
        if checksEffects, PolicyEffects.readsPlatformState(node) { reportEffect(at: node) }
        return .visitChildren
    }

    private func isTestAttribute(_ element: AttributeListSyntax.Element) -> Bool {
        let name = element.as(AttributeSyntax.self)?.attributeName.trimmedDescription
        return name == "Test" || name == "Testing.Test"
    }

    private func checkComments(_ trivia: Trivia, startingAt start: AbsolutePosition) {
        var position = start
        for piece in trivia {
            if case .lineComment(let text) = piece, Self.isFormatterDirective(text) {
                record("Use the shared formatter rules.", .formatSuppression, at: position)
            }
            position = position.advanced(by: piece.sourceLength.utf8Length)
        }
    }

    private static func isFormatterDirective(_ comment: String) -> Bool {
        let content = comment.dropFirst(2)
        let command = content.prefix { $0 != ":" }.trimmingCharacters(in: .whitespaces)
        return command == "swift-format-ignore" || command == "swift-format-ignore-file"
    }

    private func reportBlankName(at node: some SyntaxProtocol) {
        report("Supply a nonblank accessibility name.", .emptyAccessibleName, at: node)
    }

    private func reportUnchecked(at node: some SyntaxProtocol) {
        report("Use actor isolation or compiler-checked Sendable.", .uncheckedConcurrency, at: node)
    }

    private func reportEffect(at node: some SyntaxProtocol) {
        report(
            "Read platform state at the boundary and pass in the value.", .policyEffect, at: node)
    }

    private func checkPolicyReferenceType(at node: some SyntaxProtocol) {
        if isPolicy { report("Use value types for policy.", .policyReferenceType, at: node) }
    }

    private func report(_ message: String, _ rule: SourceRule, at node: some SyntaxProtocol) {
        record(message, rule, at: node.positionAfterSkippingLeadingTrivia)
    }

    private func record(_ message: String, _ rule: SourceRule, at position: AbsolutePosition) {
        let location = locations.location(for: position)
        issues.append(
            "\(file):\(location.line):\(location.column): error: \(message) (\(rule.rawValue))")
    }
}

private enum SourceRule: String {
    case appDependencyImport = "app_dependency_import"
    case emptyAccessibleName = "empty_accessible_name"
    case emptySwiftTest = "empty_swift_test"
    case formatSuppression = "format_suppression"
    case invalidAccessibilityAnnouncement = "invalid_accessibility_announcement"
    case policyEffect = "policy_effect"
    case policyImport = "policy_import"
    case policyReferenceType = "policy_reference_type"
    case prismImport = "prism_import"
    case sharedMutation = "shared_mutation"
    case uncheckedConcurrency = "unchecked_concurrency"
}

extension ImportDeclSyntax {
    fileprivate func isTransportImport(file: String, sources: String) -> Bool {
        guard file.hasPrefix(sources + "SwiftTerm/"), path.count == 2 else { return false }
        return switch (importKindSpecifier?.name, path.last?.name.name) {
        case ("class", "LocalProcess"), ("protocol", "LocalProcessDelegate"): true
        case ("enum", "LocalProcessError"), ("enum", "LocalProcessLaunchDirectory"): true
        default: false
        }
    }
}

private enum PrismTarget {
    case manifest, library, tests

    init?(file: String, root: String) {
        let package = root + "Packages/MoonPrism/"
        guard file.hasPrefix(package) else { return nil }
        if file.hasPrefix(package + "Sources/") {
            self = .library
        } else if file.hasPrefix(package + "Tests/") {
            self = .tests
        } else {
            self = .manifest
        }
    }

    func permits(_ module: String) -> Bool {
        switch self {
        case .manifest: module == "PackageDescription" || module == "Swift"
        case .library: module == "Swift"
        case .tests: ["Swift", "Testing", "MoonPrism"].contains(module)
        }
    }
}
