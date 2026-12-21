import Testing
@testable import DecisionLedger
import DecisionLedgerExamples

@Suite("Handoff note lint")
struct HandoffLintTests {
    let ledger = Examples.ledger

    func note(ruledOut: String = "- Cart on TCA (D-004).", evidence: String = "- `swift test`") -> String {
        "## Done\n- a\n## Ruled out\n\(ruledOut)\n## Evidence\n\(evidence)\n## Next\n- b"
    }

    func fence(_ lines: Int) -> String {
        (["```"] + Array(repeating: "output", count: lines) + ["```"]).joined(separator: "\n")
    }

    @Test func sampleDraftHasFourFindings() {
        let report = HandoffLint.lint(Examples.handoffDraft, ledger: ledger)
        #expect(report.findings == [
            .ruledOutWithoutID(line: 7),
            .evidenceWithoutCommand(line: 11),
            .pastedOutput(line: 14, lines: 4),
            .missingSection(.next)
        ])
        #expect(!report.isClean)
    }

    @Test func sampleFixedNoteIsClean() {
        #expect(HandoffLint.lint(Examples.handoffFixed, ledger: ledger).isClean)
    }

    @Test func pastedBlockBoundaryAtTheDefaultLimit() {
        #expect(HandoffLint.defaultMaxPastedLines == 3)
        #expect(HandoffLint.lint(note(evidence: "- `x`\n" + fence(3)), ledger: ledger).isClean)
        #expect(HandoffLint.lint(note(evidence: "- `x`\n" + fence(4)), ledger: ledger).findings
                == [.pastedOutput(line: 7, lines: 4)])
    }

    @Test func pastedBlockBoundaryWithACustomLimit() {
        #expect(HandoffLint.lint(note(evidence: "- `x`\n" + fence(1)), ledger: ledger, maxPastedLines: 1).isClean)
        #expect(HandoffLint.lint(note(evidence: "- `x`\n" + fence(2)), ledger: ledger, maxPastedLines: 1).findings
                == [.pastedOutput(line: 7, lines: 2)])
        #expect(HandoffLint.lint(note(evidence: "- `x`\n" + fence(0)), ledger: ledger, maxPastedLines: 0).isClean)
        #expect(HandoffLint.lint(note(evidence: "- `x`\n" + fence(1)), ledger: ledger, maxPastedLines: 0).findings
                == [.pastedOutput(line: 7, lines: 1)])
    }

    @Test func negativeLimitIsTreatedAsZero() {
        let text = note(evidence: "- `x`\n" + fence(1))
        #expect(HandoffLint.lint(text, ledger: ledger, maxPastedLines: -3)
                == HandoffLint.lint(text, ledger: ledger, maxPastedLines: 0))
        #expect(HandoffLint.lint(note(evidence: "- `x`\n" + fence(0)), ledger: ledger, maxPastedLines: -3).isClean)
    }

    @Test func fencedBlocksOutsideEvidenceAreAllowed() {
        let text = "## Done\n" + fence(10) + "\n## Ruled out\n- D-004\n## Evidence\n- `x`\n## Next\n- b"
        #expect(HandoffLint.lint(text, ledger: ledger).isClean)
    }

    @Test func unclosedFenceUnderEvidenceStillCounts() {
        let text = "## Done\n- a\n## Ruled out\n- D-004\n## Next\n- b\n## Evidence\n- `x`\n```\n1\n2\n3\n4"
        #expect(HandoffLint.lint(text, ledger: ledger).findings == [.pastedOutput(line: 9, lines: 4)])
        let atLimit = "## Done\n- a\n## Ruled out\n- D-004\n## Next\n- b\n## Evidence\n- `x`\n```\n1\n2\n3"
        #expect(HandoffLint.lint(atLimit, ledger: ledger).isClean)
    }

    @Test func emptyAndMissingSections() {
        let text = "## Done\n\n## ruled OUT\n- D-004\n## Evidence\n- `x`"
        #expect(HandoffLint.lint(text, ledger: ledger).findings
                == [.emptySection(.done, line: 1), .missingSection(.next)])
    }

    @Test func aFenceCountsAsContentForItsSection() {
        let text = "## Done\n" + fence(1) + "\n## Ruled out\n- D-004\n## Evidence\n- `x`\n## Next\n- b"
        #expect(HandoffLint.lint(text, ledger: ledger).isClean)
    }

    @Test func otherHeadingsEndASection() {
        // Without the "### Scratch" heading ending Evidence, "- Tests pass." would need a command.
        let text = "## Done\n- a\n## Ruled out\n- D-004\n## Evidence\n- `x`\n### Scratch\n- Tests pass.\n## Next\n- b"
        #expect(HandoffLint.lint(text, ledger: ledger).isClean)
    }

    @Test func evidenceBulletsNeedACodeSpan() {
        #expect(HandoffLint.lint(note(evidence: "* Tests pass."), ledger: ledger).findings
                == [.evidenceWithoutCommand(line: 6)])
        #expect(HandoffLint.lint(note(evidence: "- empty `` span"), ledger: ledger).findings
                == [.evidenceWithoutCommand(line: 6)])
        #expect(HandoffLint.lint(note(evidence: "- unclosed `swift test"), ledger: ledger).findings
                == [.evidenceWithoutCommand(line: 6)])
    }

    @Test(arguments: ["+ `x`", "1. `x`", "12) `x`", "- ``swift test``", "- ``a ` b``", "* run `x` then `y`"])
    func listItemStylesAndCodeSpansThatCount(_ evidence: String) {
        #expect(HandoffLint.lint(note(evidence: evidence), ledger: ledger).isClean)
    }

    @Test(arguments: ["- ``a`", "- `a``", "- ` `", "- ```"])
    func codeSpansThatDontCount(_ evidence: String) {
        #expect(HandoffLint.lint(note(evidence: evidence), ledger: ledger).findings
                == [.evidenceWithoutCommand(line: 6)])
    }

    @Test func paragraphsInEvidenceAndRuledOutAreFlagged() {
        #expect(HandoffLint.lint(note(evidence: "Tests pass, trust me."), ledger: ledger).findings
                == [.notAListItem(.evidence, line: 6)])
        #expect(HandoffLint.lint(note(evidence: "1.`x` glued"), ledger: ledger).findings
                == [.notAListItem(.evidence, line: 6)])
        #expect(HandoffLint.lint(note(ruledOut: "We tried TCA (D-004)."), ledger: ledger).findings
                == [.notAListItem(.ruledOut, line: 4)])
        // Done and Next take prose.
        let text = "## Done\nMoved the service.\n## Ruled out\n- D-004\n## Evidence\n- `x`\n## Next\nPhase 3."
        #expect(HandoffLint.lint(text, ledger: ledger).isClean)
    }

    @Test func ruledOutBulletsMustCiteAnInForceRuledOutEntry() {
        func findings(_ line: String) -> [HandoffFinding] {
            HandoffLint.lint(note(ruledOut: line), ledger: ledger).findings
        }
        #expect(findings("- Cart on TCA (D-004); it would break D-001.").isEmpty)
        #expect(findings("- Caching (D-007).").isEmpty)
        #expect(findings("- Caching, no ID.") == [.ruledOutWithoutID(line: 4)])
        #expect(findings("- Breaks D-001.") == [.ruledOutNotRecorded(line: 4)])
        #expect(findings("- See D-042.") == [.ruledOutUnknownID(id("D-042"), line: 4), .ruledOutNotRecorded(line: 4)])
        #expect(findings("- D-004 and D-042.") == [.ruledOutUnknownID(id("D-042"), line: 4)])
    }

    @Test func evidenceWithOnlyAFencedBlockHasNoCommand() {
        #expect(HandoffLint.lint(note(evidence: fence(3)), ledger: ledger).findings
                == [.noCommandInEvidence(line: 5)])
        let unclosed = "## Done\n- a\n## Ruled out\n- D-004\n## Next\n- b\n## Evidence\n```\nok"
        #expect(HandoffLint.lint(unclosed, ledger: ledger).findings == [.noCommandInEvidence(line: 7)])
    }

    @Test func aFencedBlockUnderRuledOutIsFlagged() {
        #expect(HandoffLint.lint(note(ruledOut: fence(1)), ledger: ledger).findings
                == [.notAListItem(.ruledOut, line: 4)])
        let unclosed = "## Done\n- a\n## Evidence\n- `x`\n## Next\n- b\n## Ruled out\n```\nTCA"
        #expect(HandoffLint.lint(unclosed, ledger: ledger).findings == [.notAListItem(.ruledOut, line: 8)])
    }

    @Test func tildeFencesCountToo() {
        let tilde = (["~~~"] + Array(repeating: "output", count: 4) + ["~~~"]).joined(separator: "\n")
        #expect(HandoffLint.lint(note(evidence: "- `x`\n" + tilde), ledger: ledger).findings
                == [.pastedOutput(line: 7, lines: 4)])
        // A ``` line inside a ~~~ block doesn't close it.
        let mixed = "- `x`\n~~~\n```\nlog\n~~~"
        #expect(HandoffLint.lint(note(evidence: mixed), ledger: ledger).isClean)
    }

    @Test func indentedContinuationLinesBelongToTheItem() {
        #expect(HandoffLint.lint(note(evidence: "- `swift test`\n  all 86 passed"), ledger: ledger).isClean)
        #expect(HandoffLint.lint(note(evidence: "- Ran the tests:\n  `swift test`"), ledger: ledger).isClean)
        #expect(HandoffLint.lint(note(ruledOut: "- Cart on TCA,\n\trecorded as D-004"), ledger: ledger).isClean)
        // Not indented: a new paragraph, flagged.
        #expect(HandoffLint.lint(note(evidence: "- `swift test`\nall 86 passed"), ledger: ledger).findings
                == [.notAListItem(.evidence, line: 7)])
        // A blank line ends the item.
        #expect(HandoffLint.lint(note(evidence: "- Ran the tests\n\n  `swift test`"), ledger: ledger).findings
                == [.evidenceWithoutCommand(line: 6), .notAListItem(.evidence, line: 8)])
    }

    @Test(arguments: [". `x`", ") `x`", "1 `x`", "a. `x`"])
    func notListItems(_ evidence: String) {
        #expect(HandoffLint.lint(note(evidence: evidence), ledger: ledger).findings
                == [.notAListItem(.evidence, line: 6)])
    }

    @Test func fenceRulesMatchTheParser() {
        // A ``` line inside a ```` block doesn't end it, so the 4 lines count as one block.
        let nested = "- `x`\n````\n```\nlog\n```\nmore\n````"
        #expect(HandoffLint.lint(note(evidence: nested), ledger: ledger).findings
                == [.pastedOutput(line: 7, lines: 4)])
    }

    @Test func aByteOrderMarkDoesNotHideTheFirstSection() {
        #expect(HandoffLint.lint("\u{FEFF}" + note(), ledger: ledger).isClean)
    }

    @Test func supersededRuledOutEntryDoesNotCount() throws {
        let text = """
            ## D-1 [ruled-out] Old idea
            Status: superseded by D-2
            Why: x
            ## D-2 [decision] We do it after all
            Why: y
            """
        let ledger = try DecisionLedger.parse(text)
        let report = HandoffLint.lint(note(ruledOut: "- Old idea (D-1)."), ledger: ledger)
        #expect(report.findings == [.ruledOutNotRecorded(line: 4)])
    }

    @Test func crlfNotesLintTheSame() {
        let crlf = Examples.handoffDraft.replacingOccurrences(of: "\n", with: "\r\n")
        #expect(HandoffLint.lint(crlf, ledger: ledger) == HandoffLint.lint(Examples.handoffDraft, ledger: ledger))
    }

    @Test func publicReportInit() {
        #expect(HandoffReport(findings: []).isClean)
        #expect(!HandoffReport(findings: [.missingSection(.done)]).isClean)
    }
}
