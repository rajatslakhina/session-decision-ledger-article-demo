import Foundation

/// The sections every phase handoff note must have, as `## ` headings (any letter case).
public enum HandoffSection: String, Sendable, CaseIterable {
    case done = "Done"
    case ruledOut = "Ruled out"
    case evidence = "Evidence"
    case next = "Next"
}

/// One problem in a handoff note. Lines are 1-based.
public enum HandoffFinding: Sendable, Equatable {
    case missingSection(HandoffSection)
    case emptySection(HandoffSection, line: Int)
    /// An Evidence bullet with no inline code span, so there's no command to re-run.
    case evidenceWithoutCommand(line: Int)
    /// A plain paragraph line under Evidence or Ruled out. Those sections take list items
    /// (`- `, `* `, `+ `, `1. ` or `1) `) so each one can be checked.
    case notAListItem(HandoffSection, line: Int)
    /// A fenced block under Evidence longer than the limit: pasted output instead of a
    /// command that reproduces it.
    case pastedOutput(line: Int, lines: Int)
    /// A Ruled out bullet that cites no ID, so the reason lives only in this note.
    case ruledOutWithoutID(line: Int)
    case ruledOutUnknownID(DecisionID, line: Int)
    /// The bullet cites IDs, but none of them is an in-force `ruled-out` entry.
    case ruledOutNotRecorded(line: Int)
    /// The Evidence section (heading on this line) holds fenced blocks but no list item,
    /// so there's output and no command that produced it.
    case noCommandInEvidence(line: Int)
}

/// The result of linting a handoff note.
public struct HandoffReport: Sendable, Equatable {
    public let findings: [HandoffFinding]
    public init(findings: [HandoffFinding]) { self.findings = findings }
    public var isClean: Bool { findings.isEmpty }
}

/// Lints the note an agent writes at the end of each phase, which the next phase starts from.
///
/// Rules:
/// - the four sections exist and none is empty;
/// - Evidence and Ruled out hold list items only (`- `, `* `, `+ `, `1. `, `1) `; an
///   indented line straight after an item continues it), plus
///   fenced blocks (```` ``` ```` or `~~~`) under Evidence; a fenced block under Ruled out
///   is flagged;
/// - every Evidence item carries a command in an inline code span (any span counts), and
///   Evidence that holds fenced blocks also holds at least one list item;
/// - a fenced block under Evidence may hold at most `maxPastedLines` lines (default 3:
///   room for an expected result, not a log);
/// - every Ruled out item cites at least one in-force `ruled-out` entry of the ledger,
///   so the reason survives the next compaction and the next phase; it may cite other
///   entries too, but every ID it cites must exist.
///
/// It checks shape, not truth: it can't tell whether a command passes or a reason is right.
public enum HandoffLint {
    public static let defaultMaxPastedLines = 3

    public static func lint(_ note: String, ledger: DecisionLedger,
                            maxPastedLines: Int = defaultMaxPastedLines) -> HandoffReport {
        let limit = max(0, maxPastedLines)
        let body = note.hasPrefix("\u{FEFF}") ? String(note.dropFirst()) : note
        let rawLines = body.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)

        var findings: [HandoffFinding] = []
        var seen: [HandoffSection: (line: Int, items: Int)] = [:]
        var section: HandoffSection?
        var fence: Fence?
        var fenceLines = 0
        var evidenceItems = 0
        var evidenceFences = 0
        // The list item being read: its first line number and its text, with any indented
        // continuation lines joined on.
        var item: (section: HandoffSection, line: Int, text: String)?

        func finishItem() {
            guard let current = item else { return }
            item = nil
            switch current.section {
            case .evidence:
                evidenceItems += 1
                if !hasCodeSpan(current.text) { findings.append(.evidenceWithoutCommand(line: current.line)) }
            case .ruledOut:
                findings.append(contentsOf: checkRuledOut(current.text, lineNumber: current.line, ledger: ledger))
            default:
                break
            }
        }

        func finishFence(_ open: Fence) {
            if section == .evidence, fenceLines > limit {
                findings.append(.pastedOutput(line: open.line, lines: fenceLines))
            }
            if section == .ruledOut { findings.append(.notAListItem(.ruledOut, line: open.line)) }
            if section == .evidence { evidenceFences += 1 }
            if let s = section { seen[s]?.items += 1 }
        }

        for (index, raw) in rawLines.enumerated() {
            let lineNumber = index + 1
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if let open = fence {
                if open.isClosed(by: line) {
                    finishFence(open)
                    fence = nil
                } else {
                    fenceLines += 1
                }
                continue
            }
            if let open = Fence.opening(line, lineNumber: lineNumber) {
                finishItem()
                fence = open
                fenceLines = 0
                continue
            }
            if line.hasPrefix("## ") {
                finishItem()
                let name = line.dropFirst(3).trimmingCharacters(in: .whitespaces)
                section = HandoffSection.allCases.first { $0.rawValue.lowercased() == name.lowercased() }
                if let s = section, seen[s] == nil { seen[s] = (lineNumber, 0) }
                continue
            }
            if line.hasPrefix("#") {
                finishItem()
                section = nil
                continue
            }
            if line.isEmpty {
                finishItem()
                continue
            }
            guard let s = section else { continue }

            // An indented line straight after a list item continues that item.
            let indented = raw.first == " " || raw.first == "\t"
            if indented, item != nil, !isListItem(line) {
                item?.text += " " + line
                continue
            }
            finishItem()
            seen[s]?.items += 1
            guard s == .evidence || s == .ruledOut else { continue }
            if isListItem(line) {
                item = (s, lineNumber, line)
            } else {
                findings.append(.notAListItem(s, line: lineNumber))
            }
        }
        finishItem()
        // A fence that never closes still counts: as content, as pasted output under
        // Evidence, and as a non-item under Ruled out.
        if let open = fence { finishFence(open) }
        if let info = seen[.evidence], evidenceFences > 0, evidenceItems == 0 {
            findings.append(.noCommandInEvidence(line: info.line))
        }

        for s in HandoffSection.allCases {
            guard let info = seen[s] else {
                findings.append(.missingSection(s))
                continue
            }
            if info.items == 0 { findings.append(.emptySection(s, line: info.line)) }
        }
        return HandoffReport(findings: findings)
    }

    /// `- `, `* `, `+ `, or digits followed by `. ` or `) `.
    static func isListItem(_ line: String) -> Bool {
        if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ") { return true }
        let digits = line.prefix(while: \.isASCIIDigit)
        guard !digits.isEmpty else { return false }
        let rest = line.dropFirst(digits.count)
        return rest.hasPrefix(". ") || rest.hasPrefix(") ")
    }

    /// True when the line has a CommonMark-style code span: a run of N backticks, some
    /// non-blank text, then a run of exactly N backticks.
    static func hasCodeSpan(_ line: String) -> Bool {
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            guard chars[i] == "`" else { i += 1; continue }
            var openEnd = i
            while openEnd < chars.count, chars[openEnd] == "`" { openEnd += 1 }
            let width = openEnd - i
            var j = openEnd
            while j < chars.count {
                guard chars[j] == "`" else { j += 1; continue }
                var closeEnd = j
                while closeEnd < chars.count, chars[closeEnd] == "`" { closeEnd += 1 }
                if closeEnd - j == width {
                    let content = String(chars[openEnd..<j])
                    if !content.trimmingCharacters(in: .whitespaces).isEmpty { return true }
                    break
                }
                j = closeEnd
            }
            i = openEnd
        }
        return false
    }

    static func checkRuledOut(_ line: String, lineNumber: Int, ledger: DecisionLedger) -> [HandoffFinding] {
        let ids = DecisionID.citations(in: line)
        guard !ids.isEmpty else { return [.ruledOutWithoutID(line: lineNumber)] }
        var findings: [HandoffFinding] = ids
            .filter { ledger.decision($0) == nil }
            .map { .ruledOutUnknownID($0, line: lineNumber) }
        let recorded = ids.contains { id in
            guard let entry = ledger.decision(id) else { return false }
            return entry.kind == .ruledOut && entry.isActive
        }
        if !recorded { findings.append(.ruledOutNotRecorded(line: lineNumber)) }
        return findings
    }
}
