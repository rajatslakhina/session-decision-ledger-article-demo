import Testing
@testable import DecisionLedger
import DecisionLedgerExamples

@Suite("Digest for the SessionStart compact hook")
struct DigestTests {
    let ledger = Examples.ledger

    var fullForm: String { ledger.digest(characterLimit: 100_000) }
    var shortForm: String {
        let lines = fullForm.split(separator: "\n").map(String.init)
        let header = lines[0]
        return ([header] + ledger.digestOrder.map(DecisionLedger.shortLine)).joined(separator: "\n")
    }

    @Test func fullFormListsInForceEntriesConstraintsFirst() {
        let text = ledger.digest()
        #expect(text.hasPrefix("Decisions in force from DECISIONS.md: 6 of 7 entries (superseded ones left out)."))
        #expect(text.count == 1_175, "the README and the demo quote this number")
        let ids = DecisionID.citations(in: text).map(\.description)
        #expect(ids == ["D-001", "D-002", "D-006", "D-004", "D-007", "D-005"])
        #expect(!text.contains("D-003"))
        #expect(text.contains("Why: the module is shared with the watchOS target."))
        #expect(text.contains(#"Check: `! grep -rl "import UIKit" Sources/PaymentsKit`"#))
        #expect(text == fullForm, "the sample fits the default 4,000-character limit")
        #expect(text.count < 4_000)
    }

    @Test func fullFormUpToItsExactLength() {
        #expect(ledger.digest(characterLimit: fullForm.count) == fullForm)
        let oneShort = ledger.digest(characterLimit: fullForm.count - 1)
        #expect(oneShort == shortForm)
        #expect(!oneShort.contains("Why:"))
    }

    @Test func shortFormUpToItsExactLengthThenStageThree() {
        #expect(ledger.digest(characterLimit: shortForm.count) == shortForm)
        let compact = ledger.digest(characterLimit: shortForm.count - 1)
        // All six entries still fit under the one-line header, so there's no last line.
        #expect(compact == ([compactHeader] + ledger.digestOrder.map(DecisionLedger.shortLine)).joined(separator: "\n"))
        #expect(!compact.contains("read the file"))
    }

    let compactHeader = "In force from DECISIONS.md (6 of 7); cite IDs when restating:"

    @Test func truncationKeepsConstraintsAndCountsWhatItDropped() {
        let text = ledger.digest(characterLimit: 330)
        #expect(text.count <= 330)
        let lines = text.split(separator: "\n").map(String.init)
        #expect(lines == [
            compactHeader,
            "- D-001 [constraint] PaymentsKit never imports UIKit",
            "- D-002 [constraint] CheckoutService's public API stays source-compatible until 5.0",
            "- D-006 [constraint] No network call from a view model's init",
            "- … 3 more in-force entries not shown: read the file."
        ])
    }

    /// The exact length at which stage 3 shows k entries: header, k short lines, and the
    /// last line unless all six fit.
    func stageThreeLength(_ k: Int) -> Int {
        let body = ledger.digestOrder.prefix(k).map(DecisionLedger.shortLine)
        let tail = k == 6 ? [] : [DecisionLedger.footer(shown: k, inForce: 6)]
        return ([compactHeader] + body + tail).joined(separator: "\n").count
    }

    @Test func footerWording() {
        #expect(DecisionLedger.footer(shown: 0, inForce: 1) == "- The in-force entry doesn't fit here: read the file.")
        #expect(DecisionLedger.footer(shown: 0, inForce: 2) == "- None of the 2 in-force entries fit here: read the file.")
        #expect(DecisionLedger.footer(shown: 1, inForce: 2) == "- … 1 more in-force entry not shown: read the file.")
        #expect(DecisionLedger.footer(shown: 1, inForce: 3) == "- … 2 more in-force entries not shown: read the file.")
    }

    @Test func sampleStageThreeLengths() {
        #expect((0...6).map(stageThreeLength) == [119, 168, 252, 314, 372, 421, 442])
    }

    @Test(arguments: 2...6)
    func stageThreeShowsExactlyAsManyAsFit(_ k: Int) {
        let exact = stageThreeLength(k)
        let atExact = ledger.digest(characterLimit: exact)
        #expect(atExact.count == exact)
        #expect(atExact.split(separator: "\n").count == 1 + k + (k == 6 ? 0 : 1))
        let oneShort = ledger.digest(characterLimit: exact - 1)
        #expect(oneShort.split(separator: "\n").count == 1 + (k - 1) + 1, "one entry fewer at \(exact - 1)")
        let left = 6 - k + 1
        #expect(oneShort.hasSuffix("\(left) more in-force \(left == 1 ? "entry" : "entries") not shown: read the file."))
    }

    @Test func theMinimumLimitStillListsTheFirstConstraint() {
        let text = ledger.digest(characterLimit: DecisionLedger.minimumDigestLimit)
        #expect(text.split(separator: "\n").map(String.init) == [
            compactHeader,
            "- D-001 [constraint] PaymentsKit never imports UIKit",
            "- … 5 more in-force entries not shown: read the file."
        ])
    }

    @Test func zeroToOneEntryBoundary() throws {
        let title = String(repeating: "Long title ", count: 15)
        let one = try DecisionLedger.parse("## D-1 [constraint] \(title)\nWhy: x\n## D-2 [constraint] \(title)\nWhy: y")
        let header = "In force from DECISIONS.md (2 of 2); cite IDs when restating:"
        let line = "- D-001 [constraint] \(title.trimmingCharacters(in: .whitespaces))"
        let withOne = [header, line, "- … 1 more in-force entry not shown: read the file."].joined(separator: "\n")
        #expect(withOne.count > DecisionLedger.minimumDigestLimit)
        #expect(one.digest(characterLimit: withOne.count) == withOne)
        #expect(one.digest(characterLimit: withOne.count - 1)
                == [header, "- None of the 2 in-force entries fit here: read the file."].joined(separator: "\n"))
    }

    @Test func neverLongerThanTheLimit() {
        for limit in DecisionLedger.minimumDigestLimit...(fullForm.count + 5) {
            let text = ledger.digest(characterLimit: limit)
            #expect(text.count <= limit, "limit \(limit)")
            #expect(text.contains("- D-001 [constraint] PaymentsKit never imports UIKit"), "limit \(limit)")
        }
    }

    @Test func limitsCountUTF16UnitsSoEmojiCannotOverflow() throws {
        // Each 😀 is one Character but two UTF-16 units; the limit must hold in UTF-16.
        var text = ""
        for n in 1...30 {
            text += "## D-\(n) [constraint] Keep the 😀😀😀 flow \(n) stable 🚀\nWhy: emoji 😀 everywhere\n"
        }
        let emoji = try DecisionLedger.parse(text)
        for limit in stride(from: DecisionLedger.minimumDigestLimit, through: 3_000, by: 7) {
            let digest = emoji.digest(characterLimit: limit)
            #expect(digest.utf16.count <= limit, "limit \(limit)")
            #expect(digest.contains("- D-001 [constraint]"), "limit \(limit)")
        }
        let full = emoji.digest(characterLimit: 100_000)
        #expect(full.utf16.count > full.count)
        #expect(emoji.digest(characterLimit: full.utf16.count) == full)
        #expect(emoji.digest(characterLimit: full.utf16.count - 1) != full)
    }

    @Test func prefixNeverSplitsACharacter() {
        #expect(DecisionLedger.prefix("a😀b", 1) == "a")
        #expect(DecisionLedger.prefix("a😀b", 2) == "a")
        #expect(DecisionLedger.prefix("a😀b", 3) == "a😀")
        #expect(DecisionLedger.prefix("a😀b", 4) == "a😀b")
        #expect(DecisionLedger.prefix("a😀b", 0) == "")
        #expect(DecisionLedger.clip("a😀b", to: 3) == "a😀")
        #expect(DecisionLedger.clip("a😀b", to: 4) == "a😀b")
    }

    @Test func limitsBelowTheMinimumAreRaised() {
        let atMinimum = ledger.digest(characterLimit: DecisionLedger.minimumDigestLimit)
        #expect(atMinimum.contains("- D-001 [constraint]"))
        #expect(ledger.digest(characterLimit: DecisionLedger.minimumDigestLimit - 1) == atMinimum)
        #expect(ledger.digest(characterLimit: 1) == atMinimum)
        #expect(ledger.digest(characterLimit: -5) == atMinimum)
        #expect(atMinimum.count <= DecisionLedger.minimumDigestLimit)
        #expect(ledger.digest(characterLimit: DecisionLedger.minimumDigestLimit + 1).count
                <= DecisionLedger.minimumDigestLimit + 1)
    }

    @Test func onlyTheFileNameIsPrinted() {
        #expect(ledger.digest(source: "/Users/someone/Projects/checkout-app/DECISIONS.md") == ledger.digest())
        #expect(!ledger.digest(source: "/Users/someone/x/DECISIONS.md").contains("/Users"))
        #expect(DecisionLedger.fileName("a/b/") == "b")
        #expect(DecisionLedger.fileName("") == "")
    }

    @Test func aVeryLongFileNameKeepsTheLastLine() {
        let source = String(repeating: "x", count: 300) + ".md"
        let text = ledger.digest(source: source, characterLimit: 250)
        #expect(text.count == 250)
        #expect(text.hasSuffix("\n- None of the 6 in-force entries fit here: read the file."))
        #expect(text.hasPrefix("In force from xxx"))
    }

    @Test func emptyLedger() throws {
        let empty = try DecisionLedger(decisions: [])
        #expect(empty.digest().hasPrefix("Decisions in force from DECISIONS.md: 0 of 0 entries"))
        #expect(!empty.digest().contains("\n"))
    }

    @Test func entryWithoutCheckHasNoCheckText() throws {
        let ledger = try DecisionLedger.parse("## D-1 [decision] A\nWhy: b")
        #expect(ledger.digest().hasSuffix("- D-001 [decision] A. Why: b"))
    }
}
