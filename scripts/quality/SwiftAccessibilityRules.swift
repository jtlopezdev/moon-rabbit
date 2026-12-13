// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import SwiftParser
import SwiftSyntax

private let accessibleNameSetters: Set<String> = [
    "setAccessibilityDescription", "setAccessibilityLabel", "setAccessibilityTitle",
]
private let accessibleNameMembers: Set<String> = [
    "accessibilityDescription", "accessibilityLabel", "accessibilityTitle",
]
private let accessibleNameArguments = [
    "NSAccessibilityCustomAction": "name",
    "NSAccessibilityCustomRotor": "label",
    "NSImage": "accessibilityDescription",
]
private let otherAnnouncementKeys: Set<String> = ["priority", "uiElements"]

extension FunctionDeclSyntax {
    var returnsBlankAccessibleName: Bool {
        guard accessibleNameMembers.contains(name.name),
            modifiers.contains(where: { $0.name.text == "override" }),
            signature.parameterClause.parameters.isEmpty,
            let statements = body?.statements
        else { return false }
        if statements.count == 1, case .expr(let expression) = statements.first?.item {
            return expression.isBlankAccessibilityString
        }
        return statements.contains { statement in
            statement.item.as(ReturnStmtSyntax.self)?.expression?.isBlankAccessibilityString == true
        }
    }
}

extension SequenceExprSyntax {
    var assignsBlankAccessibleName: Bool {
        // The parser leaves assignments as an unfolded expression sequence.
        // Only a literal right-hand side is decidable here.
        guard elements.count == 3,
            let member = elements.first?.unparenthesized.as(MemberAccessExprSyntax.self),
            accessibleNameMembers.contains(member.declName.baseName.name),
            elements.dropFirst().first?.is(AssignmentExprSyntax.self) == true
        else { return false }
        return elements.last?.isBlankAccessibilityString == true
    }
}

extension FunctionCallExprSyntax {
    var hasBlankAccessibleName: Bool {
        let callee = calledExpression.unparenthesized
        if let name = callee.accessibilityMemberName, accessibleNameSetters.contains(name) {
            return arguments.first?.expression.isBlankAccessibilityString == true
        }
        guard let type = callee.accessibilityInitializerName,
            let label = accessibleNameArguments[type]
        else { return false }
        return argument(labeled: label)?.isBlankAccessibilityString == true
    }

    var hasInvalidAccessibilityAnnouncement: Bool {
        guard let member = calledExpression.unparenthesized.as(MemberAccessExprSyntax.self),
            member.declName.baseName.name == "post",
            member.base?.appKitTypeName == "NSAccessibility",
            argument(labeled: "notification")?.appKitMemberName(in: "NSAccessibility.Notification")
                == "announcementRequested"
        else { return false }
        guard let info = argument(labeled: "userInfo")?.unparenthesized,
            !info.is(NilLiteralExprSyntax.self)
        else { return true }
        guard let dictionary = info.as(DictionaryExprSyntax.self) else { return false }
        return dictionary.hasMissingOrBlankAnnouncement
    }

    private func argument(labeled label: String) -> ExprSyntax? {
        arguments.first { $0.label?.name == label }?.expression
    }
}

extension DictionaryExprSyntax {
    fileprivate var hasMissingOrBlankAnnouncement: Bool {
        guard case .elements(let elements) = content else { return true }
        if let announcement = elements.first(where: {
            $0.key.appKitMemberName(in: "NSAccessibility.NotificationUserInfoKey") == "announcement"
        }) {
            return announcement.value.isInvalidAnnouncementText
        }
        // A computed key can be the announcement key.
        return elements.allSatisfy { element in
            guard
                let name = element.key.appKitMemberName(
                    in: "NSAccessibility.NotificationUserInfoKey")
            else { return false }
            return otherAnnouncementKeys.contains(name)
        }
    }
}

extension ExprSyntax {
    fileprivate var unparenthesized: ExprSyntax {
        var expression = self
        while let tuple = expression.as(TupleExprSyntax.self),
            tuple.elements.count == 1, let element = tuple.elements.first
        {
            expression = element.expression
        }
        return expression
    }

    fileprivate var accessibilityInitializerName: String? {
        guard let member = self.as(MemberAccessExprSyntax.self),
            member.declName.baseName.name == "init"
        else { return appKitTypeName }
        return member.base?.appKitTypeName
    }

    fileprivate var appKitTypeName: String? {
        let type = unparenthesized
        if let name = type.as(DeclReferenceExprSyntax.self)?.baseName.name { return name }
        guard let member = type.as(MemberAccessExprSyntax.self),
            member.base?.trimmedDescription == "AppKit"
        else { return nil }
        return member.declName.baseName.name
    }

    fileprivate func appKitMemberName(in type: String) -> String? {
        guard let member = unparenthesized.as(MemberAccessExprSyntax.self) else { return nil }
        if let owner = member.base?.unparenthesized.trimmedDescription,
            owner != type && owner != "AppKit.\(type)"
        {
            return nil
        }
        return member.declName.baseName.name
    }

    fileprivate var accessibilityMemberName: String? {
        self.as(MemberAccessExprSyntax.self)?.declName.baseName.name
            ?? self.as(DeclReferenceExprSyntax.self)?.baseName.name
    }

    fileprivate var isBlankAccessibilityString: Bool {
        guard let value = unparenthesized.as(StringLiteralExprSyntax.self)?.representedLiteralValue
        else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            let properties = scalar.properties
            return properties.isWhitespace || properties.isDefaultIgnorableCodePoint
                || properties.generalCategory == .control
        }
    }

    fileprivate var isInvalidAnnouncementText: Bool {
        switch unparenthesized.kind {
        case .arrayExpr, .booleanLiteralExpr, .dictionaryExpr, .floatLiteralExpr,
            .integerLiteralExpr, .nilLiteralExpr:
            return true
        default:
            return isBlankAccessibilityString
        }
    }
}
