extension DecisionLedger {
    /// The smallest `characterLimit` a digest honours; smaller values are raised to it.
    public static let minimumDigestLimit = 200

    /// Entries in the order a digest lists them: constraints, then ruled-out approaches,
    /// then decisions, each group in file order. Superseded entries are left out.
    public var digestOrder: [Decision] {
        let order: [DecisionKind] = [.constraint, .ruledOut, .decision]
        return order.flatMap { kind in active.filter { $0.kind == kind } }
    }

    /// Plain text listing the entries still in force, for a `SessionStart` hook with the
    /// `compact` matcher to print after each compaction.
    ///
    /// Only the last path component of `source` is printed (`/Users/me/app/DECISIONS.md`
    /// prints as `DECISIONS.md`), so the digest doesn't carry your home folder into the
    /// agent's context and its length doesn't depend on where the project lives.
    ///
    /// Lengths are counted in UTF-16 code units (`String.utf16.count`), the way JavaScript
    /// counts string length: a single-code-point emoji such as 😀 counts as 2, and flags or
    /// combined emoji count more. So the limit also holds if Claude Code counts characters,
    /// Unicode scalars or JavaScript string length. For ASCII text all of these agree.
    ///
    /// The result is never longer than `characterLimit` (raised to `minimumDigestLimit` if
    /// smaller), and is never cut inside a character. It tries three forms in turn and returns the first
    /// that fits:
    /// 1. every in-force entry with its title, `Why` and `Check`;
    /// 2. every in-force entry with its title only;
    /// 3. a one-line header, as many title-only entries as fit in `digestOrder`, then (unless
    ///    all of them fit) a line saying how many were left out and to read the file.
    ///
    /// At the minimum limit, the sample ledger's stage 3 still lists D-001. An entry whose
    /// title alone is longer than the room left is never cut mid-line: it's counted in the
    /// last line instead.
    public func digest(source: String = "DECISIONS.md", characterLimit: Int = 4_000) -> String {
        let limit = max(characterLimit, Self.minimumDigestLimit)
        let name = Self.fileName(source)
        let entries = digestOrder
        let header = "Decisions in force from \(name): \(entries.count) of \(decisions.count) entries "
            + "(superseded ones left out). Re-read the file before changing code they cover. "
            + "When asked to restate constraints, cite every ID."

        let full = ([header] + entries.map(Self.fullLine)).joined(separator: "\n")
        if Self.length(full) <= limit { return full }

        let short = ([header] + entries.map(Self.shortLine)).joined(separator: "\n")
        if Self.length(short) <= limit { return short }

        // Stage 3: a short header, then the first k entries, where k is the largest count
        // for which header + k lines + footer fits.
        let compactHeader = Self.compactHeader(name: name, inForce: entries.count, total: decisions.count)
        var shown = 0
        var used = Self.length(compactHeader)
        while shown < entries.count {
            let line = Self.shortLine(entries[shown])
            let showsAll = shown + 1 == entries.count
            let footerCost = showsAll
                ? 0 : 1 + Self.length(Self.footer(shown: shown + 1, inForce: entries.count))
            if used + 1 + Self.length(line) + footerCost > limit { break }
            used += 1 + Self.length(line)
            shown += 1
        }
        let body = entries.prefix(shown).map(Self.shortLine)
        let tail = shown == entries.count ? [] : [Self.footer(shown: shown, inForce: entries.count)]
        // With a very long file name, shorten the header so the last line survives.
        let rest = (body + tail).joined(separator: "\n")
        let room = limit - 1 - Self.length(rest)
        let head = Self.length(compactHeader) <= room ? compactHeader : Self.prefix(compactHeader, max(0, room))
        return Self.clip(([head] + body + tail).joined(separator: "\n"), to: limit)
    }

    static func compactHeader(name: String, inForce: Int, total: Int) -> String {
        "In force from \(name) (\(inForce) of \(total)); cite IDs when restating:"
    }

    static func fileName(_ path: String) -> String {
        let last = path.split(separator: "/").last.map(String.init) ?? ""
        return last.isEmpty ? path : last
    }

    static func fullLine(_ d: Decision) -> String {
        var line = "- \(d.id) [\(d.kind.rawValue)] \(d.title). Why: \(d.why)"
        if let check = d.check { line += " Check: \(check)" }
        return line
    }

    static func shortLine(_ d: Decision) -> String {
        "- \(d.id) [\(d.kind.rawValue)] \(d.title)"
    }

    static func footer(shown: Int, inForce: Int) -> String {
        if shown == 0 {
            return inForce == 1
                ? "- The in-force entry doesn't fit here: read the file."
                : "- None of the \(inForce) in-force entries fit here: read the file."
        }
        let left = inForce - shown
        return "- … \(left) more in-force \(left == 1 ? "entry" : "entries") not shown: read the file."
    }

    /// Length in UTF-16 code units.
    static func length(_ text: String) -> Int { text.utf16.count }

    /// The longest run of whole characters from the start of `text` whose UTF-16 length is
    /// at most `limit`.
    static func prefix(_ text: String, _ limit: Int) -> String {
        var result = ""
        var used = 0
        for character in text {
            let size = character.utf16.count
            if used + size > limit { break }
            result.append(character)
            used += size
        }
        return result
    }

    /// Last-resort guard so the limit always holds.
    static func clip(_ text: String, to limit: Int) -> String {
        length(text) <= limit ? text : prefix(text, limit)
    }
}
