@testable import DoxieDocsCore
import Foundation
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

private let package = [
    "Sources/Auth/Manager.swift": auth, "Sources/Auth/Deep/Manager+Extra.swift": authExtension, "Sources/Billing/Billing.swift": billing,
]

private func excerpt(_ symbol: String, _ part: Reference.Part = .declaration, in files: [String: String] = package) throws -> Excerpt {
    let root = try temporaryDirectory(files)
    let modules = Generator.packageModules(root: root).mapValues { root.appendingPathComponent($0) }
    return try SymbolIndex(modules: modules, root: root).resolve(symbol).excerpt(part)
}

private func code(_ symbol: String, _ part: Reference.Part = .declaration) throws -> String {
    try excerpt(symbol, part).code.joined(separator: "\n")
}

private func message(_ symbol: String, _ part: Reference.Part = .declaration) -> String {
    do { return "unexpectedly found:\n" + (try code(symbol, part)) } catch { return "\(error)" }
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
    #expect(try code("Manager.restore(_:fallback:)", .signature) == signature)
    #expect(try code("Manager.restore(_:fallback:)", .body) == body)
    let whole = try code("Manager.restore(_:fallback:)")
    #expect(whole.hasPrefix(signature + " {\n    // {"))
    #expect(whole.hasSuffix("return []\n}"))
}

@Test func protocolsInitializersAndOtherKinds() throws {
    #expect(try code("Vault").hasPrefix("protocol Vault {\n    associatedtype Item"))
    #expect(try code("Vault.load()") == "func load() async throws -> Item")
    #expect(try code("Vault.subscript(key:)").hasPrefix("subscript(key: String)"))
    #expect(try code("Vault", .signature) == "protocol Vault")
    #expect(try code("Manager.init(token:)") == "init(token: Token?) { self.token = token }")
    #expect(try code("Manager.Token.init(raw:)", .signature) == "init?(raw: String)")
    #expect(try code("Manager.isActive", .body) == "token != nil")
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
    #expect(try code("Billing.Configuration.validate()", .body) == "print(\"billing\")")
    #expect(message("Configuration.validate()").contains("ambiguous"))
}

@Test func missingSymbols() {
    #expect(message("Manager.nope()") == "no declaration matches 'Manager.nope()'")
    #expect(message("Manager.restroe()").contains("did you mean:\n  Auth.Manager.restore("))
    #expect(message("restore()").contains("did you mean:\n  Auth.Manager.restore(_: S, fallback: () -> Token) -> [Token]"))
    #expect(message("Manager.local()").contains("no declaration"))
    #expect(message("Vault.load()", .body).contains("has no body"))
    #expect(message("").contains("cannot read the symbol"))
}

@Test func everySuggestionCanBePastedBack() throws {
    for symbol in ["Manager.signIn", "Manager.decode()", "Configuration", "restore"] {
        let references = message(symbol).split(separator: "\n").dropFirst().map { $0.split(separator: "  ")[0].trimmingCharacters(in: .whitespaces) }
        #expect(!references.isEmpty)
        for reference in references { #expect(throws: Never.self) { try code(reference) } }
    }
}

@Test func movingADeclarationNeedsNoChange() throws {
    let before = try excerpt("S.f()", in: ["Sources/M/A.swift": "struct S {\n    func f() { 1 }\n}", "Sources/M/B.swift": ""])
    let after = try excerpt("S.f()", in: ["Sources/M/A.swift": "struct S {}", "Sources/M/B.swift": "extension S {\n    func f() { 1 }\n}"])
    #expect(before.code == after.code)
    #expect(after.file.lastPathComponent == "B.swift")
}

@Test func linesPointAtTheOriginalFile() throws {
    let line = try #require(auth.components(separatedBy: "\n").firstIndex { $0.contains("with assertion: Assertion") }) + 1
    #expect(try excerpt("Manager.signIn(with: Assertion)").lines == line...line)
    let body = try excerpt("Manager.restore(_:fallback:)", .body)
    let first = try #require(auth.components(separatedBy: "\n").firstIndex { $0.contains("unbalanced brace in a comment") }) + 1
    #expect(body.lines == first...(first + 4))
}

@Test func escapedNames() throws {
    let files = ["Sources/M/A.swift": "enum Mode {\n    case `default`\n    static func `repeat`(`in`: Int) {}\n}\nextension Mode.`Type` { func f() {} }"]
    #expect(try excerpt("Mode.default", in: files).code == ["case `default`"])
    #expect(try excerpt("Mode.`default`", in: files).code == ["case `default`"])
    #expect(try excerpt("Mode.repeat(in:)", in: files).code == ["static func `repeat`(`in`: Int) {}"])
}

@Test func tutorialCodeIsNotPartOfTheModule() throws {
    let files = ["Sources/M/A.swift": "struct S {}", "Sources/M/M.docc/Resources/step-1.swift": "struct S { let draft = 1 }"]
    #expect(try excerpt("S", in: files).code == ["struct S {}"])
}

/// What a parser cannot know. These tests pin down the limits that the README describes.
@Test func syntaxOnlyLimits() throws {
    #expect(message("Manager.throughAlias()").contains("no declaration"), "type aliases are not resolved")
    #expect(try code("Boss.throughAlias()") == "func throughAlias() {}")
    #expect(message("platform()").contains("declared more than once"), "inactive #if branches are not evaluated")
    #expect(message("Manager.pick(_: T)").contains("declared more than once"), "generic constraints are not compared")
}
