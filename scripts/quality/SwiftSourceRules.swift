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

        let policyDirectory = URL(filePath: root).standardizedFileURL.path + "/Sources/Policy/"
        let issues = try arguments.dropFirst().flatMap { path in
            try diagnostics(for: URL(filePath: path).standardizedFileURL, under: policyDirectory)
        }
        for issue in issues {
            FileHandle.standardError.write(Data("\(issue)\n".utf8))
        }
        if !issues.isEmpty { exit(1) }
    }

    private static func diagnostics(for file: URL, under policyDirectory: String) throws -> [String]
    {
        let source = Parser.parse(source: try String(contentsOf: file, encoding: .utf8))
        let visitor = SourceRuleVisitor(
            file: file.path, source: source, isPolicy: file.path.hasPrefix(policyDirectory))
        visitor.walk(source)
        return visitor.issues
    }
}

private final class SourceRuleVisitor: SyntaxVisitor {
    private static let policyModules: Set<String> = ["CoreGraphics", "Foundation", "Swift"]
    private static let effectOwners: Set<String> = [
        "FileManager", "NotificationCenter", "ProcessInfo", "UserDefaults",
    ]
    private static let clocks: Set<String> = ["ContinuousClock", "Date", "SuspendingClock"]
    private static let ambientConstructors: Set<String> = [
        "Date", "SystemRandomNumberGenerator", "UUID",
    ]
    private static let randomMethods: Set<String> = [
        "random", "randomElement", "shuffle", "shuffled",
    ]

    private let file: String
    private let locations: SourceLocationConverter
    private let isPolicy: Bool
    private(set) var issues: [String] = []

    init(file: String, source: SourceFileSyntax, isPolicy: Bool) {
        self.file = file
        locations = SourceLocationConverter(fileName: file, tree: source)
        self.isPolicy = isPolicy
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: ImportDeclSyntax) -> SyntaxVisitorContinueKind {
        if isPolicy, let module = node.path.first?.name.name, !Self.policyModules.contains(module) {
            report("Pass data into policy from \(module) at the boundary.", .policyImport, at: node)
        }
        return .visitChildren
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
        if isPolicy, Self.effectOwners.contains(node.baseName.name) {
            reportEffect(at: node)
        }
        return .visitChildren
    }

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        if isPolicy, readsAmbientValue(node) { reportEffect(at: node) }
        return .visitChildren
    }

    override func visit(_ node: MemberAccessExprSyntax) -> SyntaxVisitorContinueKind {
        if isPolicy, let owner = expressionName(node.base) {
            let member = node.declName.baseName.name
            if (member == "now" && Self.clocks.contains(owner))
                || (member == "main" && owner == "Bundle")
            {
                reportEffect(at: node)
            }
        }
        return .visitChildren
    }

    private func expressionName(_ expression: ExprSyntax?) -> String? {
        if let reference = expression?.as(DeclReferenceExprSyntax.self) {
            return reference.baseName.name
        }
        if let call = expression?.as(FunctionCallExprSyntax.self) {
            return expressionName(call.calledExpression)
        }
        guard let member = expression?.as(MemberAccessExprSyntax.self) else { return nil }
        let name = member.declName.baseName.name
        return name == "init" ? expressionName(member.base) : name
    }

    private func readsAmbientValue(_ call: FunctionCallExprSyntax) -> Bool {
        guard let name = expressionName(call.calledExpression) else { return false }
        if call.arguments.isEmpty, Self.ambientConstructors.contains(name) { return true }
        guard call.calledExpression.is(MemberAccessExprSyntax.self),
            Self.randomMethods.contains(name)
        else { return false }
        return !call.arguments.contains { $0.label?.text == "using" }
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

    private func reportUnchecked(at node: some SyntaxProtocol) {
        report("Use actor isolation or compiler-checked Sendable.", .uncheckedConcurrency, at: node)
    }

    private func reportEffect(at node: some SyntaxProtocol) {
        report(
            "Read platform state at the boundary and pass in the value.", .policyEffect, at: node)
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
    case emptySwiftTest = "empty_swift_test"
    case formatSuppression = "format_suppression"
    case policyEffect = "policy_effect"
    case policyImport = "policy_import"
    case uncheckedConcurrency = "unchecked_concurrency"
}

extension TokenSyntax {
    fileprivate var name: String { text.trimmingCharacters(in: CharacterSet(charactersIn: "`")) }
}
