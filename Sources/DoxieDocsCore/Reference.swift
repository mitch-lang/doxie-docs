/// What the `path` of an `@Snippet` asks for.
///
///     SessionManager.restoreSession()              Sources/Auth/SessionManager.swift
///     SessionManager.restoreSession()#body         Sources/Auth/SessionManager.swift#sign-in
///     SessionManager.restoreSession()#signature    Sources/Auth/SessionManager.swift#L20-L35
enum Reference: Equatable {
    enum Part: String, CaseIterable { case declaration, signature, body }
    enum Selection: Equatable { case all, region(String), lines(Int, Int) }

    case symbol(String, Part)
    case file(String, Selection)

    init(_ path: String) throws(DoxieDocsError) {
        let pieces = path.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let (target, selector) = (pieces[0], pieces.count > 1 ? pieces[1] : nil)
        guard !target.isEmpty, selector != "" else {
            throw DoxieDocsError("cannot read '\(path)'; expected a symbol or a file, optionally followed by '#' and what to show")
        }
        // Only a file has a slash in its name. A slash in an argument list belongs to a type.
        if target.prefix(while: { $0 != "(" }).contains("/") {
            if let selector, let range = selector.wholeMatch(of: /L(\d+)-L(\d+)/), let first = Int(range.1), let last = Int(range.2) {
                self = .file(target, .lines(first, last))
            } else {
                self = .file(target, selector.map(Selection.region) ?? .all)
            }
        } else {
            guard let part = Part(rawValue: selector ?? "declaration") else {
                throw DoxieDocsError("cannot show '#\(selector!)' of a symbol; expected #declaration, #signature, or #body")
            }
            self = .symbol(target, part)
        }
    }
}
