// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import SwiftSyntax

private let platformTypeModules: Set<String> = ["Foundation", "Swift", "_Concurrency"]

enum PolicyEffects {
    private static let effectOwners: Set<String> = [
        "FileManager", "NotificationCenter", "ProcessInfo", "UserDefaults",
    ]
    private static let ambientMembers: [String: Set<String>] = [
        "Bundle": ["main"],
        "Calendar": ["current", "autoupdatingCurrent"],
        "ContinuousClock": ["now"],
        "Date": ["now"],
        "FileHandle": ["standardInput", "standardOutput", "standardError"],
        "Locale": ["current", "autoupdatingCurrent"],
        "RunLoop": ["current", "main"],
        "SuspendingClock": ["now"],
        "TimeZone": ["current", "autoupdatingCurrent"],
        "Timer": ["scheduledTimer"],
    ]
    private static let ambientConstructors: Set<String> = [
        "Date", "NSDate", "SystemRandomNumberGenerator", "UUID",
    ]
    private static let effectfulConstructors: Set<String> = ["FileHandle", "Process", "Timer"]
    private static let effectfulInitializerLabels: [String: Set<String>] = [
        "Data": ["contentsOf"],
        "Date": ["timeIntervalSinceNow"],
        "NSDate": ["timeIntervalSinceNow"],
        "String": ["contentsOf", "contentsOfFile"],
    ]
    private static let randomMethods: Set<String> = [
        "random", "randomElement", "shuffle", "shuffled",
    ]

    static func readsPlatformState(_ reference: DeclReferenceExprSyntax) -> Bool {
        let name = reference.baseName.name
        guard name == "NSHomeDirectory" else { return effectOwners.contains(name) }
        guard let member = reference.parent?.as(MemberAccessExprSyntax.self),
            member.declName == reference
        else { return true }
        return member.base?.as(DeclReferenceExprSyntax.self)?.baseName.name == "Foundation"
    }

    static func readsPlatformState(_ member: MemberAccessExprSyntax) -> Bool {
        let name = member.declName.baseName.name
        // The static property reads the clock. The instance property converts a supplied date.
        if name == "timeIntervalSinceReferenceDate" { return isDateType(member.base) }
        guard let owner = memberOwner(member) else { return false }
        return ambientMembers[owner]?.contains(name) == true
    }

    static func readsPlatformState(_ call: FunctionCallExprSyntax) -> Bool {
        let name = call.calledExpression.platformTypeName ?? implicitInitializerType(call)
        if let name, effectfulConstructors.contains(name) { return true }
        if let name, call.arguments.isEmpty, ambientConstructors.contains(name) { return true }
        if let name, let label = call.arguments.first?.label?.name,
            effectfulInitializerLabels[name]?.contains(label) == true
        {
            return true
        }
        guard let member = call.calledExpression.as(MemberAccessExprSyntax.self),
            randomMethods.contains(member.declName.baseName.name)
        else { return false }
        return !call.arguments.contains { $0.label?.text == "using" }
    }

    private static func isDateType(_ base: ExprSyntax?) -> Bool {
        guard let base, !base.is(FunctionCallExprSyntax.self) else { return false }
        if let tuple = base.as(TupleExprSyntax.self), tuple.elements.count == 1 {
            return isDateType(tuple.elements.first?.expression)
        }
        if let member = base.as(MemberAccessExprSyntax.self),
            member.declName.baseName.name == "self"
        {
            return isDateType(member.base)
        }
        let name = base.platformTypeName
        return name == "Date" || name == "NSDate"
    }

    private static func memberOwner(_ member: MemberAccessExprSyntax) -> String? {
        if let base = member.base { return base.platformTypeName }
        return ExprSyntax(member).explicitContextTypeName
    }

    private static func implicitInitializerType(_ call: FunctionCallExprSyntax) -> String? {
        guard let member = call.calledExpression.as(MemberAccessExprSyntax.self),
            member.base == nil, member.declName.baseName.name == "init"
        else { return nil }
        return ExprSyntax(call).explicitContextTypeName
    }
}

extension TokenSyntax {
    var name: String { text.trimmingCharacters(in: CharacterSet(charactersIn: "`")) }
}

extension VariableDeclSyntax {
    var allowsSharedMutation: Bool {
        bindingSpecifier.tokenKind == .keyword(.var) && isShared
            && bindings.contains(where: \.isWritable)
    }

    private var isShared: Bool {
        if modifiers.contains(where: { ["static", "class"].contains($0.name.text) }) {
            return true
        }
        var ancestor = parent
        while let node = ancestor {
            if node.is(SourceFileSyntax.self) { return true }
            if node.is(MemberBlockSyntax.self) || node.is(CodeBlockSyntax.self)
                || node.is(ClosureExprSyntax.self) || node.is(AccessorBlockSyntax.self)
            {
                return false
            }
            ancestor = node.parent
        }
        return false
    }
}

extension PatternBindingSyntax {
    fileprivate var isWritable: Bool {
        guard let accessors = accessorBlock?.accessors else { return true }
        guard case .accessors(let declarations) = accessors else { return false }
        return declarations.contains {
            let readers = ["get", "read", "_read", "address", "unsafeAddress"]
            return !readers.contains($0.accessorSpecifier.text)
        }
    }
}

extension ExprSyntax {
    var platformTypeName: String? {
        if let reference = self.as(DeclReferenceExprSyntax.self) { return reference.baseName.name }
        if let call = self.as(FunctionCallExprSyntax.self) {
            return call.calledExpression.platformTypeName
        }
        guard let member = self.as(MemberAccessExprSyntax.self) else { return nil }
        let name = member.declName.baseName.name
        if name == "init" { return member.base?.platformTypeName }
        guard let module = member.base?.as(DeclReferenceExprSyntax.self)?.baseName.name,
            platformTypeModules.contains(module)
        else { return nil }
        return name
    }

    var explicitContextTypeName: String? {
        if let attempt = parent?.as(TryExprSyntax.self) {
            return ExprSyntax(attempt).explicitContextTypeName
        }
        if let initializer = parent?.as(InitializerClauseSyntax.self) {
            return initializer.declaredType?.apiName
        }
        if parent?.is(ReturnStmtSyntax.self) == true { return nearestReturnType?.apiName }
        guard let item = parent?.as(CodeBlockItemSyntax.self),
            let statements = item.parent?.as(CodeBlockItemListSyntax.self), statements.count == 1
        else { return nil }
        let scope = statements.parent
        if let body = scope?.as(CodeBlockSyntax.self) {
            return body.parent?.declaredReturnType?.apiName
        }
        return scope?.declaredReturnType?.apiName
    }

    private var nearestReturnType: TypeSyntax? {
        var ancestor = parent
        while let node = ancestor {
            if let type = node.declaredReturnType { return type }
            // An untyped nested scope must not inherit the enclosing return type.
            if node.is(ClosureExprSyntax.self) || node.is(FunctionDeclSyntax.self)
                || node.is(AccessorDeclSyntax.self) || node.is(AccessorBlockSyntax.self)
            {
                return nil
            }
            ancestor = node.parent
        }
        return nil
    }
}

extension Syntax {
    fileprivate var declaredReturnType: TypeSyntax? {
        if let function = self.as(FunctionDeclSyntax.self) {
            return function.signature.returnClause?.type
        }
        if let closure = self.as(ClosureExprSyntax.self) {
            return closure.signature?.returnClause?.type ?? closure.initializerReturnType
        }
        if let accessor = self.as(AccessorDeclSyntax.self), accessor.accessorSpecifier.text == "get"
        {
            return accessor.parent?.parent?.as(AccessorBlockSyntax.self)?.propertyType
        }
        return self.as(AccessorBlockSyntax.self)?.propertyType
    }
}

extension ClosureExprSyntax {
    fileprivate var initializerReturnType: TypeSyntax? {
        parent?.as(InitializerClauseSyntax.self)?.declaredType?.as(FunctionTypeSyntax.self)?
            .returnClause.type
    }
}

extension InitializerClauseSyntax {
    fileprivate var declaredType: TypeSyntax? {
        parent?.as(PatternBindingSyntax.self)?.typeAnnotation?.type
            ?? parent?.as(FunctionParameterSyntax.self)?.type
    }
}

extension AccessorBlockSyntax {
    fileprivate var propertyType: TypeSyntax? {
        parent?.as(PatternBindingSyntax.self)?.typeAnnotation?.type
    }
}

extension TypeSyntax {
    fileprivate var apiName: String? {
        if let wrapped = self.as(OptionalTypeSyntax.self)?.wrappedType
            ?? self.as(ImplicitlyUnwrappedOptionalTypeSyntax.self)?.wrappedType
        {
            return wrapped.apiName
        }
        if let identifier = self.as(IdentifierTypeSyntax.self) {
            return apiName(identifier.name.name, arguments: identifier.genericArgumentClause)
        }
        guard let member = self.as(MemberTypeSyntax.self),
            let module = member.baseType.as(IdentifierTypeSyntax.self)?.name.name,
            platformTypeModules.contains(module)
        else { return nil }
        return module == "Swift"
            ? apiName(member.name.name, arguments: member.genericArgumentClause) : member.name.name
    }

    private func apiName(_ name: String, arguments: GenericArgumentClauseSyntax?) -> String? {
        guard name == "Optional", let arguments = arguments?.arguments, arguments.count == 1
        else { return name }
        return arguments.first?.argument.as(TypeSyntax.self)?.apiName
    }
}
