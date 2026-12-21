import Testing
@testable import DecisionLedger
import DecisionLedgerExamples

func id(_ text: String) -> DecisionID {
    guard let value = DecisionID(text) else { fatalError("bad test ID \(text)") }
    return value
}

@Suite("Parsing DECISIONS.md")
struct LedgerParseTests {
    @Test func parsesTheSampleLedger() throws {
        let ledger = try DecisionLedger.parse(Examples.ledgerMarkdown)
        #expect(ledger.decisions.map(\.id.description) == ["D-001", "D-002", "D-003", "D-004", "D-005", "D-006", "D-007"])
        #expect(ledger.active.map(\.id.description) == ["D-001", "D-002", "D-004", "D-005", "D-006", "D-007"])
        #expect(ledger.decisions.map(\.kind) == [.constraint, .constraint, .decision, .ruledOut, .decision, .constraint, .ruledOut])
        let d3 = try #require(ledger.decision(id("D-3")))
        #expect(d3.status == .superseded(by: id("D-005")))
        #expect(d3.check == nil)
        #expect(d3.why == "it matched the legacy API.")
        #expect(ledger.decision(id("D-001"))?.check == #"`! grep -rl "import UIKit" Sources/PaymentsKit`"#)
        #expect(ledger.decisions.map(\.line) == [5, 9, 13, 17, 20, 24, 28])
    }

    @Test func crlfFilesParseTheSame() throws {
        let crlf = Examples.ledgerMarkdown.replacingOccurrences(of: "\n", with: "\r\n")
        #expect(try DecisionLedger.parse(crlf) == DecisionLedger.parse(Examples.ledgerMarkdown))
    }

    @Test func textOutsideEntriesAndUnknownLinesAreIgnored() throws {
        let text = """
            # Title
            Why: this preamble line is not an entry.
            ## D-1 [decision] Keep it
            A free note under the entry.
            Why: kept
            Status: active
            """
        let ledger = try DecisionLedger.parse(text)
        #expect(ledger.decisions.count == 1)
        #expect(ledger.decisions.first?.why == "kept")
        #expect(ledger.decisions.first?.status == .active)
    }

    @Test func anotherHeadingEndsTheEntry() throws {
        // A Status line under "## Notes" must not retire the entry above it.
        let text = """
            ## D-1 [constraint] Keep it
            Why: kept
            ## Notes
            Status: superseded by D-2
            Why: overwritten?
            ### History
            Check: `false`
            ## D-2 [decision] Other
            Why: y
            """
        let ledger = try DecisionLedger.parse(text)
        let d1 = try #require(ledger.decision(id("D-1")))
        #expect(d1.status == .active)
        #expect(d1.why == "kept")
        #expect(d1.check == nil)
    }

    @Test func aHeadingBeforeWhyLeavesTheEntryWithoutWhy() {
        #expect(throws: LedgerError.missingWhy(id("D-1"), line: 1)) {
            try DecisionLedger.parse("## D-1 [decision] A\n## Notes\nWhy: too late")
        }
    }

    @Test func fencedExamplesAreSkipped() throws {
        let text = """
            ## D-1 [constraint] Real
            Why: real
            ```markdown
            ## D-1 [constraint] Pasted example
            Why: example
            Status: superseded by D-9
            ```
            ~~~
            ## D-2 [decision] Another example
            ~~~
            """
        let ledger = try DecisionLedger.parse(text)
        #expect(ledger.decisions.map(\.title) == ["Real"])
        #expect(ledger.decisions.first?.status == .active)
        #expect(ledger.decisions.first?.why == "real")
    }

    @Test func anUnclosedFenceIsAnError() {
        // Skipping the rest of the file would silently drop D-2.
        #expect(throws: LedgerError.unclosedFence(line: 3)) {
            try DecisionLedger.parse("## D-1 [decision] A\nWhy: x\n```\n## D-2 [constraint] B\nWhy: y")
        }
        #expect(throws: LedgerError.unclosedFence(line: 1)) { try DecisionLedger.parse("~~~\n```") }
    }

    @Test func aFenceClosesOnlyWithItsOwnMarker() throws {
        let text = "## D-1 [decision] A\nWhy: x\n~~~\n```\n## D-2 [constraint] Example\nWhy: y\n~~~"
        let ledger = try DecisionLedger.parse(text)
        #expect(ledger.decisions.map(\.id) == [id("D-1")])
    }

    @Test func longerFencesNeedALongerCloser() throws {
        let text = """
            ## D-1 [decision] A
            Why: x
            ````markdown
            ```swift
            ## D-9 [constraint] Inside the example
            Why: y
            ```
            ````
            """
        #expect(try DecisionLedger.parse(text).decisions.map(\.id) == [id("D-1")])
    }

    @Test func anInfoStringLineDoesNotCloseAFence() throws {
        let text = "## D-1 [decision] A\nWhy: x\n```\n```swift\n## D-9 [constraint] B\nWhy: y\n```"
        #expect(try DecisionLedger.parse(text).decisions.map(\.id) == [id("D-1")])
    }

    @Test func aLongerRunClosesAFence() throws {
        let text = "## D-1 [decision] A\nWhy: x\n~~~\n## D-9 [constraint] B\n~~~~~  \n## D-2 [decision] C\nWhy: z"
        #expect(try DecisionLedger.parse(text).decisions.map(\.id) == [id("D-1"), id("D-2")])
    }

    @Test(arguments: ["### D-007 [constraint] Title", "# D-7 [constraint] Title", "##D-007 [constraint] Title",
                      "#### D-1", "###   D-12 x", "## d-007 [constraint] Title", "## D\u{2013}007 [constraint] T",
                      "## D\u{2011}007 [constraint] T", "## D - 7 [constraint] T", "## D\u{2212}7 x",
                      "## D007 [constraint] T", "## D 007 x", "## D.007 x", "## D_007 x"])
    func decisionHeadingsWithTheWrongShapeAreErrors(_ heading: String) {
        #expect(throws: LedgerError.malformedHeading(line: 3)) {
            try DecisionLedger.parse("## D-1 [decision] A\nWhy: x\n\(heading)\nWhy: y")
        }
    }

    @Test func otherHeadingsStartingWithDAreFine() throws {
        let ledger = try DecisionLedger.parse("# Decisions\n## D-1 [decision] A\nWhy: x\n## Done\n### D-day plan\n## Dependencies\n## D.C. office\n## Day 2")
        #expect(ledger.decisions.count == 1)
    }

    @Test func aByteOrderMarkDoesNotHideTheFirstEntry() throws {
        let ledger = try DecisionLedger.parse("\u{FEFF}## D-1 [constraint] A\nWhy: x")
        #expect(ledger.decisions.map(\.id) == [id("D-1")])
    }

    @Test func emptyCheckIsNil() throws {
        let ledger = try DecisionLedger.parse("## D-1 [constraint] A\nWhy: b\nCheck:   ")
        #expect(ledger.decisions.first?.check == nil)
    }

    @Test(arguments: [
        "## D-001 constraint Title",
        "## D-001 [constraint]",
        "## D-001 [constraint]   ",
        "## D-x [constraint] Title",
        "## D-001[constraint] Title",
        "## D-001 [constraint Title"
    ])
    func malformedHeadings(_ heading: String) {
        #expect(throws: LedgerError.malformedHeading(line: 2)) {
            try DecisionLedger.parse("intro\n" + heading + "\nWhy: x")
        }
    }

    @Test func unknownKind() {
        #expect(throws: LedgerError.unknownKind("rule", line: 1)) {
            try DecisionLedger.parse("## D-1 [rule] Title\nWhy: x")
        }
    }

    @Test func duplicateIDsCompareByNumber() {
        #expect(throws: LedgerError.duplicateID(id("D-001"), line: 3, firstLine: 1)) {
            try DecisionLedger.parse("## D-1 [decision] A\nWhy: x\n## D-001 [decision] B\nWhy: y")
        }
    }

    @Test func missingOrBlankWhy() {
        #expect(throws: LedgerError.missingWhy(id("D-2"), line: 3)) {
            try DecisionLedger.parse("## D-1 [decision] A\nWhy: x\n## D-2 [decision] B\nCheck: `true`")
        }
        #expect(throws: LedgerError.missingWhy(id("D-1"), line: 1)) {
            try DecisionLedger.parse("## D-1 [decision] A\nWhy:    ")
        }
    }

    @Test(arguments: ["Status: retired", "Status: superseded by X-2", "Status: superseded D-2", "Status: Active"])
    func malformedStatus(_ line: String) {
        #expect(throws: LedgerError.malformedStatus(line: 2)) {
            try DecisionLedger.parse("## D-1 [decision] A\n\(line)\nWhy: x\n## D-2 [decision] B\nWhy: y")
        }
    }

    @Test func supersessionLinksMustResolve() {
        #expect(throws: LedgerError.supersededByUnknownID(id("D-1"), by: id("D-9"), line: 1)) {
            try DecisionLedger.parse("## D-1 [decision] A\nStatus: superseded by D-9\nWhy: x")
        }
        #expect(throws: LedgerError.supersedesItself(id("D-1"), line: 1)) {
            try DecisionLedger.parse("## D-1 [decision] A\nStatus: superseded by D-001\nWhy: x")
        }
    }

    @Test func supersessionCyclesAreRejected() {
        let text = """
            ## D-1 [decision] A
            Status: superseded by D-2
            Why: x
            ## D-2 [decision] B
            Status: superseded by D-3
            Why: y
            ## D-3 [decision] C
            Status: superseded by D-1
            Why: z
            """
        #expect(throws: LedgerError.supersessionCycle([id("D-1"), id("D-2"), id("D-3"), id("D-1")], line: 1)) {
            try DecisionLedger.parse(text)
        }
    }

    @Test func currentReplacementFollowsTheChain() throws {
        let text = """
            ## D-1 [decision] A
            Status: superseded by D-2
            Why: x
            ## D-2 [decision] B
            Status: superseded by D-3
            Why: y
            ## D-3 [decision] C
            Why: z
            """
        let ledger = try DecisionLedger.parse(text)
        #expect(ledger.currentReplacement(for: id("D-1"))?.id == id("D-3"))
        #expect(ledger.currentReplacement(for: id("D-2"))?.id == id("D-3"))
        #expect(ledger.currentReplacement(for: id("D-3"))?.id == id("D-3"))
        #expect(ledger.currentReplacement(for: id("D-4")) == nil)
    }

    @Test func publicInitValidatesToo() {
        let a = Decision(id: id("D-1"), kind: .decision, title: "A", why: "x", line: 1)
        let b = Decision(id: id("D-01"), kind: .decision, title: "B", why: "y", line: 2)
        #expect(throws: LedgerError.duplicateID(id("D-1"), line: 2, firstLine: 1)) {
            try DecisionLedger(decisions: [a, b])
        }
        let blank = Decision(id: id("D-2"), kind: .constraint, title: "C", why: "   ", line: 3)
        #expect(throws: LedgerError.missingWhy(id("D-2"), line: 3)) {
            try DecisionLedger(decisions: [a, blank])
        }
        #expect(throws: Never.self) { try DecisionLedger(decisions: []) }
    }
}
