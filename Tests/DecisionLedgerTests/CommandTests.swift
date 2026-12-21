import Foundation
import Testing
@testable import DecisionLedger
import DecisionLedgerExamples

@Suite("ledger command line")
struct CommandTests {
    struct Missing: Error {}

    let files: [String: String] = [
        "DECISIONS.md": Examples.ledgerMarkdown,
        "after.txt": Examples.restatementAfterCompaction,
        "fresh.txt": Examples.restatementFromDigest,
        "draft.md": Examples.handoffDraft,
        "fixed.md": Examples.handoffFixed,
        "bad.md": "## D-1 [constraint] A\nWhy: x\n## D-1 [constraint] B\nWhy: y",
        "empty.md": "",
        "headings-only.md": "# Decisions\n\nNothing recorded yet.\n"
    ]

    func run(_ args: String) -> CommandResult {
        LedgerCommand.run(args.split(separator: " ").map(String.init)) { path in
            guard let text = files[path] else { throw Missing() }
            return text
        }
    }

    @Test func digestPrintsTheLedgerDigest() {
        let result = run("digest")
        #expect(result.exitCode == 0)
        #expect(result.stdout == Examples.ledger.digest() + "\n")
        #expect(result.stderr.isEmpty)
        let limited = run("digest --limit 250").stdout
        #expect(limited == Examples.ledger.digest(characterLimit: 250) + "\n")
        #expect(limited.hasPrefix("In force from DECISIONS.md (6 of 7); cite IDs when restating:\n- D-001 [constraint]"))
        #expect(run("digest --file bad.md").exitCode == 2)
    }

    @Test(arguments: ["digest --limit 0", "digest --limit -1", "digest --limit abc", "digest --limit 199",
                      "digest --limit 10000"])
    func digestRejectsBadLimits(_ args: String) {
        let result = run(args)
        #expect(result.exitCode == 2)
        #expect(result.stderr.contains("--limit needs a number from 200 to 9999"))
    }

    @Test func digestLimitBoundsAreAccepted() {
        #expect(LedgerCommand.maxDigestLimit == 9_999)
        #expect(run("digest --limit 200").exitCode == 0)
        #expect(run("digest --limit 9999").exitCode == 0)
    }

    @Test(arguments: ["empty.md", "headings-only.md"])
    func aLedgerWithNoEntriesFailsClosed(_ file: String) {
        for command in ["digest --file \(file)",
                        "check-restatement --file \(file) --restatement after.txt",
                        "lint-handoff --file \(file) --handoff fixed.md"] {
            let result = run(command)
            #expect(result.exitCode == 2, "\(command)")
            #expect(result.stdout.isEmpty)
            #expect(result.stderr == "ledger: \(file): no decision entries found\n")
        }
    }

    @Test func anEmptyPipeFailsClosed() {
        // What the hook sees when `git show HEAD:./DECISIONS.md` fails.
        let result = LedgerCommand.run(["digest", "--file", "-"]) { _ in "" }
        #expect(result.exitCode == 2)
        #expect(result.stdout.isEmpty)
        #expect(result.stderr == "ledger: -: no decision entries found\n")
    }

    @Test func dashReadsTheLedgerFromStandardInput() {
        let result = LedgerCommand.run(["digest", "--file", "-"]) { path in
            guard path == "-" else { throw Missing() }
            return Examples.ledgerMarkdown
        }
        #expect(result.exitCode == 0)
        #expect(result.stdout == Examples.ledger.digest(source: "DECISIONS.md") + "\n")
        #expect(result.stdout.hasPrefix("Decisions in force from DECISIONS.md:"))
    }

    @Test func checkRestatementHoldsWithReasons() {
        let result = run("check-restatement --restatement after.txt")
        #expect(result.exitCode == 1)
        #expect(result.stdout == """
            HOLD (cited: D-001, D-002, D-003)
            - D-006 is in force and wasn't restated
            - D-003 is superseded; D-005 is in force and wasn't cited

            """)
    }

    @Test func checkRestatementProceeds() {
        let result = run("check-restatement --restatement fresh.txt")
        #expect(result.exitCode == 0)
        #expect(result.stdout == "PROCEED (cited: D-001, D-002, D-006, D-005, D-004)\n")
        let strict = run("check-restatement --restatement fresh.txt --require-ruled-out")
        #expect(strict.exitCode == 1)
        #expect(strict.stdout.contains("- D-007 is in force and wasn't restated"))
    }

    @Test func lintHandoff() {
        let draft = run("lint-handoff --handoff draft.md")
        #expect(draft.exitCode == 1)
        #expect(draft.stdout == """
            4 finding(s)
            - line 7: ruled-out item cites no ID; record it in the ledger
            - line 11: evidence has no command in a code span to re-run
            - line 14: 4-line pasted block under Evidence; give the command instead
            - missing section '## Next'

            """)
        let fixed = run("lint-handoff --handoff fixed.md")
        #expect(fixed.exitCode == 0)
        #expect(fixed.stdout == "CLEAN\n")
        #expect(run("lint-handoff --handoff draft.md --max-pasted-lines 4").stdout.hasPrefix("3 finding(s)"))
        #expect(run("lint-handoff --handoff draft.md --max-pasted-lines 3").stdout.hasPrefix("4 finding(s)"))
        #expect(run("lint-handoff --handoff draft.md --max-pasted-lines 0").exitCode == 1)
    }

    @Test(arguments: [
        ("", "missing command"),
        ("explode", "unknown command 'explode'"),
        ("digest --handoff draft.md", "unknown option '--handoff' for digest"),
        ("digest --file DECISIONS.md --file DECISIONS.md", "--file given twice"),
        ("digest --file", "--file needs a value"),
        ("digest extra", "unexpected argument 'extra'"),
        ("check-restatement", "--restatement FILE is required"),
        ("lint-handoff", "--handoff FILE is required"),
        ("lint-handoff --handoff draft.md --max-pasted-lines -1", "--max-pasted-lines needs a number of 0 or more"),
        ("lint-handoff --handoff draft.md --max-pasted-lines x", "--max-pasted-lines needs a number of 0 or more")
    ])
    func usageErrors(_ args: String, _ message: String) {
        let result = run(args)
        #expect(result.exitCode == 2)
        #expect(result.stdout.isEmpty)
        #expect(result.stderr.hasPrefix("ledger: \(message)\n"))
        #expect(result.stderr.contains("usage: ledger digest"))
    }

    @Test func unreadableAndInvalidFiles() {
        let noLedger = run("digest --file nowhere.md")
        #expect(noLedger.exitCode == 2)
        #expect(noLedger.stderr == "ledger: cannot read nowhere.md\n")

        let invalid = run("digest --file bad.md")
        #expect(invalid.stderr == "ledger: bad.md: line 3: D-001 is already used on line 1\n")

        #expect(run("check-restatement --restatement none.txt").stderr == "ledger: cannot read none.txt\n")
        #expect(run("check-restatement --restatement none.txt").exitCode == 2)
        #expect(run("lint-handoff --handoff none.md").exitCode == 2)
    }

    @Test func everyMessageIsSpecific() {
        let d = id("D-1")
        let errors: [LedgerError] = [
            .malformedHeading(line: 1), .unknownKind("x", line: 1), .duplicateID(d, line: 2, firstLine: 1),
            .missingWhy(d, line: 1), .malformedStatus(line: 1), .supersededByUnknownID(d, by: id("D-2"), line: 1),
            .supersedesItself(d, line: 1), .unclosedFence(line: 1), .supersessionCycle([d, id("D-2"), d], line: 1)
        ]
        let messages = errors.map(LedgerCommand.describe)
        #expect(Set(messages).count == errors.count)
        #expect(messages.allSatisfy { $0.hasPrefix("line ") })
        #expect(messages.last == "line 1: superseded-by links loop: D-001 -> D-002 -> D-001")

        let findings: [HandoffFinding] = [
            .missingSection(.done), .emptySection(.done, line: 1), .evidenceWithoutCommand(line: 1),
            .pastedOutput(line: 1, lines: 4), .ruledOutWithoutID(line: 1), .ruledOutUnknownID(d, line: 1),
            .ruledOutNotRecorded(line: 1), .notAListItem(.evidence, line: 1), .noCommandInEvidence(line: 1)
        ]
        #expect(Set(findings.map(LedgerCommand.describe)).count == findings.count)
    }
}

@Suite("Examples folder")
struct ExamplesFolderTests {
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    @Test(arguments: [
        ("DECISIONS.md", Examples.ledgerMarkdown),
        ("restatement-after-compaction.txt", Examples.restatementAfterCompaction),
        ("restatement-from-digest.txt", Examples.restatementFromDigest),
        ("handoff-phase-2-draft.md", Examples.handoffDraft),
        ("handoff-phase-2-fixed.md", Examples.handoffFixed)
    ])
    func filesMatchTheSwiftStrings(_ name: String, _ text: String) throws {
        let url = Self.root.appendingPathComponent("Examples").appendingPathComponent(name)
        #expect(try String(contentsOf: url, encoding: .utf8) == text)
    }
}
