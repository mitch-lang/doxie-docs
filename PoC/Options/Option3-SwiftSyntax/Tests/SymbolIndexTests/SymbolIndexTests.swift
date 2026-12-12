import EmbedCore
import Foundation
import SymbolIndex
import Testing

private let auth = #"""
import Foundation

/// Documentation is not part of a declaration excerpt.
public actor Manager {
    public struct Token: Sendable {
        let value: String
        // A comment inside the type stays.
        init?(raw: String) {
            guard raw != "}" else { return nil }
            value = raw
        }
    }

    private(set) var token: Token?
    var isActive: Bool { token != nil }

    init(token: Token?) { self.token = token }

    @discardableResult
    @available(macOS 13, *)
    public func restore<S: Sequence>(
        _ values: S,
        fallback: @escaping () -> Token
    ) async throws -> [Token] where S.Element == Token {
        // { an unbalanced brace in a comment
        let text = "} \(values) {"

        func local() -> String { text }
        return []
    }

    func signIn(with credentials: Credentials) {}
    func signIn(with assertion: Assertion) {}
    func signIn(with pair: (String, [String: Int]), at date: Date) {}

    private func secret() -> Int { 1 }
    func decode() -> Int { 1 }
    func decode() -> String { "" }

    func pick<T: Equatable>(_ value: T) {}
    func pick<T: Hashable>(_ value: T) {}
}

struct Credentials { enum Kind { case password, sso(provider: String) } }
struct Assertion {}
struct Configuration { func validate() {} }

protocol Vault {
    associatedtype Item
    func load() async throws -> Item
    subscript(key: String) -> Item? { get }
}

typealias Boss = Manager

#if os(Linux)
func platform() -> String { "linux" }
#else
func platform() -> String { "apple" }
#endif
"""#

private let authExtension = """
extension Manager {
    func extra() {}
    struct Nested { func deep() {} }
}
extension Boss { func throughAlias() {} }
extension Manager.Token { static func == (a: Self, b: Self) -> Bool { true } }
"""

private let billing = """
import Auth
struct Configuration { func validate() { print("billing") } }
extension Auth.Manager { func invoice() {} }
"""

private func makeIndex(_ files: [String: String]? = nil) throws -> SymbolIndex {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("index-\(UUID().uuidString)")
    let files = files ?? ["Auth/Manager.swift": auth, "Auth/Deep/Manager+Extra.swift": authExtension, "Billing/Billing.swift": billing]
    for (path, text) in files {
        let url = root.appendingPathComponent("Sources/\(path)")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
    return try SymbolIndex(root: root, modules: SymbolIndex.packageModules(root: root))
}

private func code(_ symbol: String, _ content: String = "declaration") throws -> String {
    try makeIndex().excerpt(for: ["symbol": symbol, "content": content]).code.joined(separator: "\n")
}

private func message(_ symbol: String, _ content: String = "declaration") -> String {
    do { return "unexpectedly found:\n" + (try code(symbol, content)) } catch { return "\(error)" }
}

@Test func wholeType() throws {
    let text = try code("Manager")
    #expect(text.hasPrefix("public actor Manager {\n    public struct Token"))
    #expect(text.hasSuffix("\n}"))
    #expect(!text.contains("extra()"), "members added by extensions are separate declarations")
    #expect(try code("Manager.Token").contains("// A comment inside the type stays."))
}

@Test func functionDeclarationSignatureAndBody() throws {
    let signature = """
    @discardableResult
    @available(macOS 13, *)
    public func restore<S: Sequence>(
        _ values: S,
        fallback: @escaping () -> Token
    ) async throws -> [Token] where S.Element == Token
    """
    let body = #"""
    // { an unbalanced brace in a comment
    let text = "} \(values) {"

    func local() -> String { text }
    return []
    """#
    #expect(try code("Manager.restore(_:fallback:)", "signature") == signature)
    #expect(try code("Manager.restore(_:fallback:)", "body") == body)
    let whole = try code("Manager.restore(_:fallback:)")
    #expect(whole.hasPrefix(signature + " {\n    // {"))
    #expect(whole.hasSuffix("return []\n}"))
}

@Test func protocolsInitializersAndOtherKinds() throws {
    #expect(try code("Vault").hasPrefix("protocol Vault {\n    associatedtype Item"))
    #expect(try code("Vault.load()") == "func load() async throws -> Item")
    #expect(try code("Vault.subscript(key:)").hasPrefix("subscript(key: String)"))
    #expect(try code("Vault", "signature") == "protocol Vault")
    #expect(try code("Manager.init(token:)") == "init(token: Token?) { self.token = token }")
    #expect(try code("Manager.Token.init(raw:)", "signature") == "init?(raw: String)")
    #expect(try code("Manager.isActive", "body") == "token != nil")
    #expect(try code("Manager.token") == "private(set) var token: Token?")
    #expect(try code("Manager.secret()") == "private func secret() -> Int { 1 }")
    #expect(try code("Credentials.Kind.sso") == "case password, sso(provider: String)")
    #expect(try code("Boss") == "typealias Boss = Manager")
}

@Test func declarationsInsideExtensions() throws {
    #expect(try code("Manager.extra()") == "func extra() {}")
    #expect(try code("Manager.Nested.deep()") == "func deep() {}")
    #expect(try code("Manager.invoice()") == "func invoice() {}")
    #expect(try code("Manager.Token.==") == "static func == (a: Self, b: Self) -> Bool { true }")
}

@Test func overloads() throws {
    let error = message("Manager.signIn(with:)")
    #expect(error.contains("ambiguous"))
    #expect(error.contains("Auth.Manager.signIn(with: Credentials)  (Sources/Auth/Manager.swift:"))
    #expect(error.contains("Auth.Manager.signIn(with: Assertion)"))
    #expect(try code("Manager.signIn(with: Assertion)") == "func signIn(with assertion: Assertion) {}")
    #expect(try code("Manager.signIn(with:at:)").contains("pair"))
    #expect(try code("Manager.signIn(with: (String, [String:Int]), at: Date)").contains("pair"))
    #expect(message("Manager.signIn").contains("ambiguous"))
    #expect(try code("Manager.decode() -> String").contains("\"\""))
    #expect(message("Manager.decode()").contains("Auth.Manager.decode() -> Int"))
}

@Test func sameNameInTwoModules() throws {
    #expect(message("Configuration").contains("Auth.Configuration"))
    #expect(message("Configuration").contains("Billing.Configuration"))
    #expect(try code("Billing.Configuration.validate()", "body") == "print(\"billing\")")
    #expect(message("Configuration.validate()").contains("ambiguous"))
}

@Test func missingSymbols() {
    #expect(message("Manager.nope()") == "no declaration matches 'Manager.nope()'")
    #expect(message("Manager.restroe()").contains("did you mean:\n  Auth.Manager.restore("))
    #expect(message("restore()").contains("did you mean:\n  Auth.Manager.restore(_: S, fallback: () -> Token) -> [Token]"))
    #expect(message("Manager.local()").contains("no declaration"))
    #expect(message("Vault.load()", "body").contains("has no body"))
    #expect(message("Manager", "boddy").contains("unknown content"))
    #expect(message("").contains("cannot parse"))
}

@Test func everySuggestionCanBePastedBack() throws {
    for symbol in ["Manager.signIn", "Manager.decode()", "Configuration", "restore"] {
        let references = message(symbol).split(separator: "\n").dropFirst().map { $0.split(separator: "  ")[0].trimmingCharacters(in: .whitespaces) }
        #expect(!references.isEmpty)
        for reference in references { #expect(throws: Never.self) { try code(reference) } }
    }
}

@Test func movingADeclarationNeedsNoChange() throws {
    let before = try makeIndex(["M/A.swift": "struct S {\n    func f() { 1 }\n}", "M/B.swift": ""])
    let after = try makeIndex(["M/A.swift": "struct S {}", "M/B.swift": "extension S {\n    func f() { 1 }\n}"])
    let arguments = ["symbol": "S.f()"]
    #expect(try before.excerpt(for: arguments).code == after.excerpt(for: arguments).code)
    #expect(try after.excerpt(for: arguments).path == "Sources/M/B.swift")
}

@Test func linesPointAtTheOriginalFile() throws {
    let excerpt = try makeIndex().excerpt(for: ["symbol": "Manager.signIn(with: Assertion)"])
    let line = try #require(auth.components(separatedBy: "\n").firstIndex { $0.contains("with assertion: Assertion") }) + 1
    #expect(excerpt.lines == line...line)
}

/// What a parser cannot know. These tests pin down the limits that the report describes.
@Test func syntaxOnlyLimits() throws {
    #expect(message("Manager.throughAlias()").contains("no declaration"), "type aliases are not resolved")
    #expect(try code("Boss.throughAlias()") == "func throughAlias() {}")
    #expect(message("platform()").contains("ambiguous"), "inactive #if branches are not evaluated")
    #expect(message("Manager.pick(_: T)").contains("ambiguous"), "generic constraints are not compared")
}
