/// What the `ledger` tool prints and returns. Kept in the library so it can be tested
/// without spawning a process.
public struct CommandResult: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public init(exitCode: Int32, stdout: String = "", stderr: String = "") {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

/// The `ledger` command line.
///
///     ledger digest            [--file DECISIONS.md] [--limit 4000]   (limit 200...9999)
///     ledger check-restatement [--file DECISIONS.md] --restatement FILE [--require-ruled-out]
///     ledger lint-handoff      [--file DECISIONS.md] --handoff FILE [--max-pasted-lines 3]
///
/// `--file -` reads the ledger from standard input, for example the committed version:
/// `git show HEAD:./DECISIONS.md | ledger digest --file -`. The digest then names it
/// `DECISIONS.md`.
///
/// Exit codes: 0 = clean (digest printed, PROCEED, or no findings); 1 = HOLD or findings;
/// 2 = usage error, unreadable file, invalid ledger, or a ledger with no entries.
public enum LedgerCommand {
    public static let usage = """
        usage: ledger digest [--file DECISIONS.md | --file -] [--limit 200...9999]
               ledger check-restatement [--file DECISIONS.md] --restatement FILE [--require-ruled-out]
               ledger lint-handoff [--file DECISIONS.md] --handoff FILE [--max-pasted-lines N]
        """

    /// The largest `--limit`. Claude Code saves hook output over 10,000 characters to a file
    /// instead of adding it to the context; the digest plus its final newline stays at or
    /// under 10,000. Counted in UTF-16 code units, like JavaScript string length.
    public static let maxDigestLimit = 9_999

    public static func run(_ arguments: [String],
                           readFile: (String) throws -> String) -> CommandResult {
        guard let command = arguments.first else { return usageError("missing command") }
        let options: [String: String]
        do {
            options = try parseOptions(Array(arguments.dropFirst()),
                                       flags: ["--require-ruled-out"])
        } catch {
            return usageError(error.message)
        }
        let ledgerPath = options["--file"] ?? "DECISIONS.md"
        let known: Set<String>
        switch command {
        case "digest": known = ["--file", "--limit"]
        case "check-restatement": known = ["--file", "--restatement", "--require-ruled-out"]
        case "lint-handoff": known = ["--file", "--handoff", "--max-pasted-lines"]
        default: return usageError("unknown command '\(command)'")
        }
        if let extra = options.keys.sorted().first(where: { !known.contains($0) }) {
            return usageError("unknown option '\(extra)' for \(command)")
        }

        let ledger: DecisionLedger
        do {
            ledger = try DecisionLedger.parse(try readFile(ledgerPath))
        } catch let error as LedgerError {
            return CommandResult(exitCode: 2, stderr: "ledger: \(ledgerPath): \(describe(error))\n")
        } catch {
            return CommandResult(exitCode: 2, stderr: "ledger: cannot read \(ledgerPath)\n")
        }
        // Fail closed: an empty ledger usually means the input never arrived (for example
        // `git show HEAD:./DECISIONS.md` failed and the pipe was empty). Printing "0 of 0
        // entries" would tell the agent that nothing is in force.
        guard !ledger.decisions.isEmpty else {
            return CommandResult(exitCode: 2, stderr: "ledger: \(ledgerPath): no decision entries found\n")
        }

        switch command {
        case "digest":
            var limit = 4_000
            if let raw = options["--limit"] {
                // Claude Code saves hook output over 10,000 characters to a file and shows only
                // a preview, so a longer digest wouldn't reach the context whole.
                guard let value = Int(raw), value >= DecisionLedger.minimumDigestLimit, value <= maxDigestLimit else {
                    return usageError("--limit needs a number from \(DecisionLedger.minimumDigestLimit) to \(maxDigestLimit)")
                }
                limit = value
            }
            let source = ledgerPath == "-" ? "DECISIONS.md" : ledgerPath
            return CommandResult(exitCode: 0, stdout: ledger.digest(source: source, characterLimit: limit) + "\n")

        case "check-restatement":
            guard let path = options["--restatement"] else { return usageError("--restatement FILE is required") }
            guard let text = try? readFile(path) else {
                return CommandResult(exitCode: 2, stderr: "ledger: cannot read \(path)\n")
            }
            let required: Set<DecisionKind> = options["--require-ruled-out"] != nil
                ? [.constraint, .ruledOut] : [.constraint]
            let verdict = RestatementCheck.evaluate(text, against: ledger, required: required)
            var out = verdict.outcome == .proceed ? "PROCEED" : "HOLD"
            out += " (cited: \(verdict.cited.map(\.description).joined(separator: ", ")))\n"
            for reason in verdict.reasons { out += "- " + describe(reason) + "\n" }
            return CommandResult(exitCode: verdict.outcome == .proceed ? 0 : 1, stdout: out)

        default: // lint-handoff
            guard let path = options["--handoff"] else { return usageError("--handoff FILE is required") }
            var maxLines = HandoffLint.defaultMaxPastedLines
            if let raw = options["--max-pasted-lines"] {
                guard let value = Int(raw), value >= 0 else {
                    return usageError("--max-pasted-lines needs a number of 0 or more")
                }
                maxLines = value
            }
            guard let text = try? readFile(path) else {
                return CommandResult(exitCode: 2, stderr: "ledger: cannot read \(path)\n")
            }
            let report = HandoffLint.lint(text, ledger: ledger, maxPastedLines: maxLines)
            var out = report.isClean ? "CLEAN\n" : "\(report.findings.count) finding(s)\n"
            for finding in report.findings { out += "- " + describe(finding) + "\n" }
            return CommandResult(exitCode: report.isClean ? 0 : 1, stdout: out)
        }
    }

    // MARK: - Messages

    public static func describe(_ error: LedgerError) -> String {
        switch error {
        case .malformedHeading(let line):
            return "line \(line): expected '## D-<number> [constraint|decision|ruled-out] Title'"
        case .unknownKind(let kind, let line):
            return "line \(line): unknown kind '\(kind)' (use constraint, decision or ruled-out)"
        case .duplicateID(let id, let line, let first):
            return "line \(line): \(id) is already used on line \(first)"
        case .missingWhy(let id, let line):
            return "line \(line): \(id) has no 'Why:' line"
        case .malformedStatus(let line):
            return "line \(line): Status must be 'active' or 'superseded by D-<number>'"
        case .supersededByUnknownID(let id, let by, let line):
            return "line \(line): \(id) is superseded by \(by), which isn't in the file"
        case .supersedesItself(let id, let line):
            return "line \(line): \(id) is superseded by itself"
        case .unclosedFence(let line):
            return "line \(line): this code block is never closed"
        case .supersessionCycle(let ids, let line):
            return "line \(line): superseded-by links loop: \(ids.map(\.description).joined(separator: " -> "))"
        }
    }

    public static func describe(_ reason: HoldReason) -> String {
        switch reason {
        case .missing(let id): return "\(id) is in force and wasn't restated"
        case .citedSuperseded(let id, let current): return "\(id) is superseded; \(current) is in force and wasn't cited"
        case .unknown(let id): return "\(id) isn't in the ledger"
        }
    }

    public static func describe(_ finding: HandoffFinding) -> String {
        switch finding {
        case .missingSection(let s): return "missing section '## \(s.rawValue)'"
        case .emptySection(let s, let line): return "line \(line): section '\(s.rawValue)' is empty"
        case .evidenceWithoutCommand(let line): return "line \(line): evidence has no command in a code span to re-run"
        case .notAListItem(let s, let line): return "line \(line): '\(s.rawValue)' takes list items, not paragraphs"
        case .pastedOutput(let line, let count): return "line \(line): \(count)-line pasted block under Evidence; give the command instead"
        case .ruledOutWithoutID(let line): return "line \(line): ruled-out item cites no ID; record it in the ledger"
        case .ruledOutUnknownID(let id, let line): return "line \(line): \(id) isn't in the ledger"
        case .ruledOutNotRecorded(let line): return "line \(line): no cited ID is an in-force ruled-out entry"
        case .noCommandInEvidence(let line): return "line \(line): Evidence has no item with a command to re-run"
        }
    }

    // MARK: - Helpers

    struct OptionError: Error { let message: String }

    static func parseOptions(_ args: [String], flags: Set<String>) throws -> [String: String] {
        var result: [String: String] = [:]
        var i = 0
        while i < args.count {
            let name = args[i]
            guard name.hasPrefix("--") else { throw OptionError(message: "unexpected argument '\(name)'") }
            guard result[name] == nil else { throw OptionError(message: "\(name) given twice") }
            if flags.contains(name) {
                result[name] = ""
                i += 1
                continue
            }
            guard i + 1 < args.count else { throw OptionError(message: "\(name) needs a value") }
            result[name] = args[i + 1]
            i += 2
        }
        return result
    }

    static func usageError(_ message: String) -> CommandResult {
        CommandResult(exitCode: 2, stderr: "ledger: \(message)\n\(usage)\n")
    }
}

private extension Error {
    var message: String { (self as? LedgerCommand.OptionError)?.message ?? "\(self)" }
}
