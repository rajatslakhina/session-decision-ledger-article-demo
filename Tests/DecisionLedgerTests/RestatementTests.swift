import Testing
@testable import DecisionLedger
import DecisionLedgerExamples

@Suite("Restatement check")
struct RestatementTests {
    let ledger = Examples.ledger

    @Test func sampleAfterCompactionHoldsForTheDroppedAndTheStaleEntry() {
        let verdict = RestatementCheck.evaluate(Examples.restatementAfterCompaction, against: ledger)
        #expect(verdict.outcome == .hold)
        #expect(verdict.cited == [id("D-001"), id("D-002"), id("D-003")])
        #expect(verdict.reasons == [.missing(id("D-006")), .citedSuperseded(id("D-003"), currentlyInForce: id("D-005"))])
    }

    @Test func sampleRestatedFromTheDigestProceeds() {
        let verdict = RestatementCheck.evaluate(Examples.restatementFromDigest, against: ledger)
        #expect(verdict.outcome == .proceed)
        #expect(verdict.reasons.isEmpty)
        #expect(verdict.cited == [id("D-001"), id("D-002"), id("D-006"), id("D-005"), id("D-004")])
    }

    @Test func requiringRuledOutEntriesAlsoHoldsOnD007() {
        let verdict = RestatementCheck.evaluate(Examples.restatementFromDigest, against: ledger,
                                                required: [.constraint, .ruledOut])
        #expect(verdict.reasons == [.missing(id("D-007"))])
    }

    @Test func eachSingleMissingConstraintHolds() {
        let all = "D-001 D-002 D-006"
        #expect(RestatementCheck.evaluate(all, against: ledger).outcome == .proceed)
        for dropped in ["D-001", "D-002", "D-006"] {
            let text = all.replacingOccurrences(of: dropped, with: "")
            #expect(RestatementCheck.evaluate(text, against: ledger).reasons == [.missing(id(dropped))])
        }
    }

    @Test func unknownIDsHold() {
        let verdict = RestatementCheck.evaluate("D-001 D-002 D-006 and D-042", against: ledger)
        #expect(verdict.reasons == [.unknown(id("D-042"))])
    }

    @Test func citingASupersededEntryWithItsReplacementIsFine() {
        let verdict = RestatementCheck.evaluate("D-001 D-002 D-006; D-003 was replaced by D-005", against: ledger)
        #expect(verdict.outcome == .proceed)
    }

    @Test func supersededChainNeedsTheFinalEntry() throws {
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
        let chain = try DecisionLedger.parse(text)
        #expect(RestatementCheck.evaluate("D-1 D-2", against: chain).reasons
                == [.citedSuperseded(id("D-1"), currentlyInForce: id("D-3")),
                    .citedSuperseded(id("D-2"), currentlyInForce: id("D-3"))])
        #expect(RestatementCheck.evaluate("D-1 D-3", against: chain).outcome == .proceed)
    }

    @Test func supersededConstraintsAreNotRequired() throws {
        let text = """
            ## D-1 [constraint] Old rule
            Status: superseded by D-2
            Why: x
            ## D-2 [constraint] New rule
            Why: y
            """
        let ledger = try DecisionLedger.parse(text)
        #expect(RestatementCheck.evaluate("D-2", against: ledger).outcome == .proceed)
    }

    @Test func emptyRequirementSetStillChecksCitations() {
        #expect(RestatementCheck.evaluate("", against: ledger, required: []).outcome == .proceed)
        #expect(RestatementCheck.evaluate("D-003", against: ledger, required: []).reasons
                == [.citedSuperseded(id("D-003"), currentlyInForce: id("D-005"))])
    }

    @Test func requiringDecisionsToo() {
        let verdict = RestatementCheck.evaluate("D-001 D-002 D-006", against: ledger,
                                                required: Set(DecisionKind.allCases))
        #expect(verdict.reasons == [.missing(id("D-004")), .missing(id("D-005")), .missing(id("D-007"))])
    }

    @Test func reasonOrderIsMissingThenCitationOrder() {
        let verdict = RestatementCheck.evaluate("D-042, D-003, D-001, D-041", against: ledger)
        #expect(verdict.reasons == [
            .missing(id("D-002")), .missing(id("D-006")),
            .unknown(id("D-042")), .citedSuperseded(id("D-003"), currentlyInForce: id("D-005")), .unknown(id("D-041"))
        ])
    }

    @Test(arguments: ["D\u{2011}006", "D\u{2013}006", "D\u{2212}006", "D 006", "d-006"])
    func lookalikeHyphensAreNotCitations(_ spelled: String) {
        // A safe failure: the check holds and names D-006, so the author re-cites it.
        let verdict = RestatementCheck.evaluate("D-001 D-002 \(spelled)", against: ledger)
        #expect(verdict.reasons == [.missing(id("D-006"))])
    }

    @Test func publicVerdictInit() {
        #expect(RestatementVerdict(reasons: [], cited: []).outcome == .proceed)
        #expect(RestatementVerdict(reasons: [.unknown(id("D-9"))], cited: [id("D-9")]).outcome == .hold)
    }
}
