/// A fenced code block opener: three or more backticks or tildes at the start of a line,
/// optionally followed by an info string (```` ```swift ````).
struct Fence: Sendable, Equatable {
    let marker: Character
    let count: Int
    let line: Int

    static func opening(_ line: String, lineNumber: Int) -> Fence? {
        guard let first = line.first, first == "`" || first == "~" else { return nil }
        let count = line.prefix(while: { $0 == first }).count
        guard count >= 3 else { return nil }
        return Fence(marker: first, count: count, line: lineNumber)
    }

    /// CommonMark's rule: the same character, at least as many of it, and nothing else on
    /// the line. So ```` ```swift ```` inside a block, or ```` ``` ```` inside a ```` ```` ````
    /// block, doesn't close it.
    func isClosed(by line: String) -> Bool {
        let run = line.prefix(while: { $0 == marker }).count
        return run >= count && line.dropFirst(run).allSatisfy(\.isWhitespace)
    }
}
