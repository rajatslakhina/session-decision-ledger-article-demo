import Foundation

/// What kind of entry a decision is.
public enum DecisionKind: String, Sendable, CaseIterable {
    /// A rule the code must keep ("PaymentsKit never imports UIKit").
    case constraint
    /// A choice that was made and why ("money is stored as Int64 minor units").
    case decision
    /// An approach that was tried or considered and rejected, so nobody retries it.
    case ruledOut = "ruled-out"
}

/// Whether an entry is still in force.
public enum DecisionStatus: Sendable, Equatable {
    case active
    /// Replaced by a later entry. The replacement may itself be superseded.
    case superseded(by: DecisionID)
}

/// One entry of a `DECISIONS.md` file.
public struct Decision: Sendable, Equatable {
    public let id: DecisionID
    public let kind: DecisionKind
    public let title: String
    public let why: String
    /// A command a person or CI can run to check the entry still holds. Optional.
    public let check: String?
    public let status: DecisionStatus
    /// 1-based line of the entry's `## D-…` heading.
    public let line: Int

    public init(id: DecisionID, kind: DecisionKind, title: String, why: String,
                check: String? = nil, status: DecisionStatus = .active, line: Int = 0) {
        self.id = id
        self.kind = kind
        self.title = title
        self.why = why
        self.check = check
        self.status = status
        self.line = line
    }

    public var isActive: Bool { status == .active }
}

/// Why a `DECISIONS.md` file was rejected. Every case names the 1-based line it found.
public enum LedgerError: Error, Sendable, Equatable {
    /// A heading names a decision (`# D-7`, `### D-007`, `##D-007`, `## D-x`) but isn't
    /// `## D-<digits> [kind] Title`.
    case malformedHeading(line: Int)
    /// The kind in brackets isn't `constraint`, `decision` or `ruled-out`.
    case unknownKind(String, line: Int)
    case duplicateID(DecisionID, line: Int, firstLine: Int)
    /// Every entry needs a non-empty `Why:` line.
    case missingWhy(DecisionID, line: Int)
    /// `Status:` must be `active` or `superseded by D-…`.
    case malformedStatus(line: Int)
    case supersededByUnknownID(DecisionID, by: DecisionID, line: Int)
    case supersedesItself(DecisionID, line: Int)
    /// Following `superseded by` links comes back to an entry already visited.
    case supersessionCycle([DecisionID], line: Int)
    /// A fenced code block that opens on this line never closes. Rejected rather than
    /// skipping the rest of the file, which would silently drop every entry after it.
    case unclosedFence(line: Int)
}

/// A parsed, validated `DECISIONS.md`: the decisions a long agent session must not lose.
///
/// Format (one entry per `## D-…` heading; text before the first heading is ignored):
///
///     ## D-001 [constraint] PaymentsKit never imports UIKit
///     Why: the module is shared with the watchOS target.
///     Check: `! grep -rl "import UIKit" Sources/PaymentsKit`
///
///     ## D-003 [decision] Store money as Double
///     Status: superseded by D-005
///     Why: …
///
/// Inside an entry, lines other than `Why:`, `Check:` and `Status:` are ignored, so notes
/// can sit under an entry. Any other heading (`#`, `## Notes`, `### …`) ends the entry, and
/// lines inside fenced code blocks (```` ``` ```` or `~~~`, closed by the same character at
/// least as many times) are skipped, so a fenced example of the format can't create or
/// change an entry. A fence that never closes, and a heading that names a decision in the
/// wrong shape (`### D-007 …`, `## d-007`, `## D–007`, `## D007`), are errors. HTML comments are not
/// skipped.
public struct DecisionLedger: Sendable, Equatable {
    /// Entries in file order.
    public let decisions: [Decision]

    /// Validates the entries: unique IDs, a `Why` on each, and supersession links that
    /// point at existing entries without loops.
    public init(decisions: [Decision]) throws(LedgerError) {
        var firstLine: [DecisionID: Int] = [:]
        for d in decisions {
            if let first = firstLine[d.id] {
                throw .duplicateID(d.id, line: d.line, firstLine: first)
            }
            firstLine[d.id] = d.line
            if d.why.trimmingCharacters(in: .whitespaces).isEmpty {
                throw .missingWhy(d.id, line: d.line)
            }
        }
        let byID = Dictionary(uniqueKeysWithValues: decisions.map { ($0.id, $0) })
        for d in decisions {
            guard case .superseded(let next) = d.status else { continue }
            if next == d.id { throw .supersedesItself(d.id, line: d.line) }
            if byID[next] == nil { throw .supersededByUnknownID(d.id, by: next, line: d.line) }
            var path = [d.id]
            var cursor = next
            while let entry = byID[cursor] {
                if path.contains(cursor) { throw .supersessionCycle(path + [cursor], line: d.line) }
                path.append(cursor)
                guard case .superseded(let after) = entry.status else { break }
                cursor = after
            }
        }
        self.decisions = decisions
    }

    /// Parses and validates the text of a `DECISIONS.md` file.
    public static func parse(_ text: String) throws(LedgerError) -> DecisionLedger {
        var entries: [Decision] = []
        var current: (id: DecisionID, kind: DecisionKind, title: String, line: Int)?
        var why = ""
        var check: String?
        var status = DecisionStatus.active

        func flush() {
            guard let c = current else { return }
            entries.append(Decision(id: c.id, kind: c.kind, title: c.title, why: why,
                                    check: check, status: status, line: c.line))
            current = nil
            why = ""
            check = nil
            status = .active
        }

        // Split on any newline, so CRLF files (one "\r\n" Character) parse too.
        // A UTF-8 byte-order mark would otherwise hide the first heading.
        let body = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        let lines = body.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        var fence: Fence?
        for (index, rawLine) in lines.enumerated() {
            let lineNumber = index + 1
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            // Fenced code blocks are examples, never entries or entry fields.
            if let open = fence {
                if open.isClosed(by: line) { fence = nil }
                continue
            }
            if let open = Fence.opening(line, lineNumber: lineNumber) {
                fence = open
                continue
            }
            if line.hasPrefix("## D-") {
                flush()
                current = try parseHeading(line, lineNumber: lineNumber)
                continue
            }
            if line.hasPrefix("#") {
                // A heading that names a decision with the wrong shape is an error, never a
                // silently skipped entry.
                if namesDecision(line.drop(while: { $0 == "#" })) {
                    throw .malformedHeading(line: lineNumber)
                }
                // Any other heading ends the current entry, so a "## Notes" section can't
                // change the entry above it.
                flush()
                continue
            }
            guard current != nil else { continue }
            if let value = value(of: "Why:", in: line) {
                why = value
            } else if let value = value(of: "Check:", in: line) {
                check = value.isEmpty ? nil : value
            } else if let value = value(of: "Status:", in: line) {
                status = try parseStatus(value, lineNumber: lineNumber)
            }
        }
        if let open = fence { throw .unclosedFence(line: open.line) }
        flush()
        return try DecisionLedger(decisions: entries)
    }

    /// Entries still in force, in file order.
    public var active: [Decision] { decisions.filter(\.isActive) }

    public func decision(_ id: DecisionID) -> Decision? {
        decisions.first { $0.id == id }
    }

    /// The entry that is finally in force for `id`, following `superseded by` links.
    /// Returns `nil` for an unknown ID. Validation guarantees the walk ends.
    public func currentReplacement(for id: DecisionID) -> Decision? {
        guard var entry = decision(id) else { return nil }
        while case .superseded(let next) = entry.status, let replacement = decision(next) {
            entry = replacement
        }
        return entry
    }

    // MARK: - Parsing helpers

    private static func parseHeading(_ line: String, lineNumber: Int) throws(LedgerError)
        -> (id: DecisionID, kind: DecisionKind, title: String, line: Int) {
        // "## D-001 [constraint] Title"
        let rest = line.dropFirst(3)
        guard let space = rest.firstIndex(of: " "),
              let id = DecisionID(String(rest[..<space])) else {
            throw .malformedHeading(line: lineNumber)
        }
        let afterID = rest[space...].drop(while: { $0 == " " })
        guard afterID.first == "[", let close = afterID.firstIndex(of: "]") else {
            throw .malformedHeading(line: lineNumber)
        }
        let kindText = String(afterID[afterID.index(after: afterID.startIndex)..<close])
        guard let kind = DecisionKind(rawValue: kindText) else {
            throw .unknownKind(kindText, line: lineNumber)
        }
        let title = afterID[afterID.index(after: close)...].trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { throw .malformedHeading(line: lineNumber) }
        return (id, kind, title, lineNumber)
    }

    /// "D-7", "d-007", "D – 7", "D‑7", "D007", "D 7", "D.7", "D_7": text that reads as a
    /// decision ID (D, then an optional dash, dot or underscore, then a digit; spaces allowed).
    static func namesDecision(_ text: Substring) -> Bool {
        let separators: Set<Character> = ["-", "\u{2010}", "\u{2011}", "\u{2012}", "\u{2013}", "\u{2014}",
                                           "\u{2212}", ".", "_"]
        var rest = text.drop(while: \.isWhitespace)
        guard rest.first == "D" || rest.first == "d" else { return false }
        rest = rest.dropFirst().drop(while: \.isWhitespace)
        if let separator = rest.first, separators.contains(separator) {
            rest = rest.dropFirst().drop(while: \.isWhitespace)
        }
        return rest.first?.isASCIIDigit == true
    }

    private static func parseStatus(_ value: String, lineNumber: Int) throws(LedgerError) -> DecisionStatus {
        if value == "active" { return .active }
        let prefix = "superseded by "
        guard value.hasPrefix(prefix), let id = DecisionID(String(value.dropFirst(prefix.count))) else {
            throw .malformedStatus(line: lineNumber)
        }
        return .superseded(by: id)
    }

    private static func value(of key: String, in line: String) -> String? {
        guard line.hasPrefix(key) else { return nil }
        return line.dropFirst(key.count).trimmingCharacters(in: .whitespaces)
    }
}
