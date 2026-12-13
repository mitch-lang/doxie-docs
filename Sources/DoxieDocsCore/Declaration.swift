import Foundation
import SwiftParser
import SwiftSyntax

final class SourceFile {
    let url: URL
    let utf8: [UInt8]
    let syntax: SourceFileSyntax

    init(url: URL, text: String) {
        self.url = url
        utf8 = Array(text.utf8)
        syntax = Parser.parse(source: text)
    }

    func line(at offset: Int) -> Int { utf8[..<offset].reduce(1) { $1 == UInt8(ascii: "\n") ? $0 + 1 : $0 } }
}

/// One declaration as written in source. Everything here is syntax: no types are resolved.
struct Declaration {
    struct Parameter: Equatable {
        var label: String
        var type: String
    }

    let module: String
    /// Names of the enclosing types, outermost first. Members of an extension belong to the extended type's name.
    let scope: [String]
    let name: String
    /// `nil` for declarations that are not called with arguments.
    let parameters: [Parameter]?
    let returnType: String?
    let file: SourceFile
    let node: Syntax
    /// The braces that separate signature from body, if there are any.
    let body: (open: TokenSyntax, close: TokenSyntax)?

    /// A spelling that can be pasted into an article, e.g. `AcmeAuth.SessionManager.signIn(with: Credentials) -> Session`.
    var reference: String {
        let path = ([module] + scope + [name]).joined(separator: ".")
        let arguments = parameters.map { "(" + $0.map { "\($0.label): \($0.type)" }.joined(separator: ", ") + ")" } ?? ""
        return path + arguments + (returnType.map { " -> \($0)" } ?? "")
    }

    var line: Int { file.line(at: node.positionAfterSkippingLeadingTrivia.utf8Offset) }

    func excerpt(_ part: Reference.Part, style: SnippetStyle = SnippetStyle()) throws(DoxieDocsError) -> Excerpt {
        let start = node.positionAfterSkippingLeadingTrivia.utf8Offset
        let end = node.endPositionBeforeTrailingTrivia.utf8Offset
        // The documentation comment is part of the leading trivia, after which the declaration starts.
        let head = style.documentationComments ? documentationStart ?? start : start
        switch part {
        case .declaration: return try excerpt(head..<end, style: style)
        case .signature: return try excerpt(head..<(body?.open.positionAfterSkippingLeadingTrivia.utf8Offset ?? end), style: style)
        case .body:
            guard let body else { throw DoxieDocsError("'\(reference)' has no body") }
            return try excerpt(
                body.open.endPositionBeforeTrailingTrivia.utf8Offset..<body.close.positionAfterSkippingLeadingTrivia.utf8Offset,
                style: style
            )
        }
    }

    /// Where the documentation comment starts: the `///` lines or `/** */` blocks right above the declaration, with
    /// nothing but single line breaks and indentation between them.
    private var documentationStart: Int? {
        var offset = node.positionAfterSkippingLeadingTrivia.utf8Offset
        var start: Int?
        var lineBreaks = 0
        for piece in node.leadingTrivia.reversed() {
            offset -= piece.sourceLength.utf8Length
            switch piece {
            case .docLineComment, .docBlockComment:
                start = offset
                lineBreaks = 0
            case .spaces, .tabs: continue
            case .newlines(let count), .carriageReturns(let count), .carriageReturnLineFeeds(let count):
                // Two line breaks, even with indentation between them, make a blank line.
                lineBreaks += count
                if lineBreaks > 1 { return start }
            default: return start
            }
        }
        return start
    }

    private func excerpt(_ range: Range<Int>, style: SnippetStyle) throws(DoxieDocsError) -> Excerpt {
        // Include the first line's indentation so that it takes part in removing common indentation.
        var start = range.lowerBound
        while start > 0, [UInt8(ascii: " "), UInt8(ascii: "\t")].contains(file.utf8[start - 1]) { start -= 1 }
        if start > 0, file.utf8[start - 1] != UInt8(ascii: "\n") { start = range.lowerBound }

        let selected = start..<range.upperBound
        let lines = try style.lines(of: file.utf8, selected, omitting: style.omissions(in: node, utf8: file.utf8, within: selected))
        let trimmed = { (lines: [String]) in lines.map { String($0.reversed().drop(while: \.isWhitespace).reversed()) }[...] }
        let raw = trimmed(lines.raw)
        let shown = lines.shown == lines.raw ? raw : trimmed(lines.shown)
        return try Excerpt(file: file.url, rawLines: raw, shownLines: shown, firstLine: file.line(at: start))
    }
}

/// Collects declarations. Function bodies are not entered, so local declarations are never found.
final class DeclarationCollector: SyntaxVisitor {
    private let module: String
    private let modules: Set<String>
    private let file: SourceFile
    private var scope: [String] = []
    private(set) var declarations: [Declaration] = []

    init(module: String, modules: Set<String>, file: SourceFile) {
        self.module = module
        self.modules = modules
        self.file = file
        super.init(viewMode: .sourceAccurate)
        walk(file.syntax)
    }

    private func add(
        _ node: some SyntaxProtocol, _ name: String, parameters: FunctionParameterListSyntax? = nil,
        returns: TypeSyntax? = nil, body: (TokenSyntax, TokenSyntax)? = nil
    ) {
        declarations.append(Declaration(
            module: module, scope: scope, name: withoutBackticks(name),
            parameters: parameters?.map {
                .init(label: withoutBackticks($0.firstName.text), type: spelling(of: $0.type) + ($0.ellipsis?.text ?? ""))
            },
            returnType: returns.map(spelling), file: file, node: Syntax(node), body: body
        ))
    }

    private func enter(_ node: some DeclGroupSyntax, _ name: TokenSyntax) -> SyntaxVisitorContinueKind {
        add(node, name.text, body: (node.memberBlock.leftBrace, node.memberBlock.rightBrace))
        scope.append(withoutBackticks(name.text))
        return .visitChildren
    }

    override func visit(_ node: ActorDeclSyntax) -> SyntaxVisitorContinueKind { enter(node, node.name) }
    override func visit(_ node: ClassDeclSyntax) -> SyntaxVisitorContinueKind { enter(node, node.name) }
    override func visit(_ node: EnumDeclSyntax) -> SyntaxVisitorContinueKind { enter(node, node.name) }
    override func visit(_ node: ProtocolDeclSyntax) -> SyntaxVisitorContinueKind { enter(node, node.name) }
    override func visit(_ node: StructDeclSyntax) -> SyntaxVisitorContinueKind { enter(node, node.name) }
    override func visitPost(_ node: ActorDeclSyntax) { scope.removeLast() }
    override func visitPost(_ node: ClassDeclSyntax) { scope.removeLast() }
    override func visitPost(_ node: EnumDeclSyntax) { scope.removeLast() }
    override func visitPost(_ node: ProtocolDeclSyntax) { scope.removeLast() }
    override func visitPost(_ node: StructDeclSyntax) { scope.removeLast() }

    override func visit(_ node: ExtensionDeclSyntax) -> SyntaxVisitorContinueKind {
        var extended = withoutBackticks(node.extendedType.trimmedDescription).split(separator: ".").map(String.init)
        if extended.count > 1, modules.contains(extended[0]) { extended.removeFirst() }
        scope = extended
        return .visitChildren
    }
    override func visitPost(_ node: ExtensionDeclSyntax) { scope = [] }

    override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
        add(node, node.name.text, parameters: node.signature.parameterClause.parameters,
            returns: node.signature.returnClause?.type, body: node.body.map { ($0.leftBrace, $0.rightBrace) })
        return .skipChildren
    }
    override func visit(_ node: InitializerDeclSyntax) -> SyntaxVisitorContinueKind {
        add(node, "init", parameters: node.signature.parameterClause.parameters, body: node.body.map { ($0.leftBrace, $0.rightBrace) })
        return .skipChildren
    }
    override func visit(_ node: DeinitializerDeclSyntax) -> SyntaxVisitorContinueKind {
        add(node, "deinit", body: node.body.map { ($0.leftBrace, $0.rightBrace) })
        return .skipChildren
    }
    override func visit(_ node: SubscriptDeclSyntax) -> SyntaxVisitorContinueKind {
        add(node, "subscript", parameters: node.parameterClause.parameters, returns: node.returnClause.type,
            body: node.accessorBlock.map { ($0.leftBrace, $0.rightBrace) })
        return .skipChildren
    }
    override func visit(_ node: VariableDeclSyntax) -> SyntaxVisitorContinueKind {
        for binding in node.bindings {
            guard let name = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text else { continue }
            add(node, name, body: binding.accessorBlock.map { ($0.leftBrace, $0.rightBrace) })
        }
        return .skipChildren
    }
    override func visit(_ node: EnumCaseDeclSyntax) -> SyntaxVisitorContinueKind {
        for element in node.elements { add(node, element.name.text) }
        return .skipChildren
    }
    override func visit(_ node: TypeAliasDeclSyntax) -> SyntaxVisitorContinueKind {
        add(node, node.name.text)
        return .skipChildren
    }
    override func visit(_ node: AssociatedTypeDeclSyntax) -> SyntaxVisitorContinueKind {
        add(node, node.name.text)
        return .skipChildren
    }
    override func visit(_ node: MacroDeclSyntax) -> SyntaxVisitorContinueKind {
        add(node, node.name.text, parameters: node.signature.parameterClause.parameters, returns: node.signature.returnClause?.type)
        return .skipChildren
    }
}

/// `default` and `` `default` `` are the same name.
func withoutBackticks(_ name: String) -> String { name.filter { $0 != "`" } }

/// The type as written, without `@escaping`, `inout`, and similar, and with canonical spacing.
private func spelling(of type: TypeSyntax) -> String {
    let base = type.as(AttributedTypeSyntax.self)?.baseType ?? type
    return base.trimmedDescription.split(whereSeparator: \.isWhitespace).joined(separator: " ")
}
