/// A problem to show to the author. Problems in articles get the file and line of the directive in front.
package struct DoxieError: Error, Equatable, CustomStringConvertible {
    package var description: String
    init(_ description: String) { self.description = description }
}
