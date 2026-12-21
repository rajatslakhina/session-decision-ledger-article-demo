import Testing
@testable import DecisionLedger

@Suite("DecisionID")
struct DecisionIDTests {
    @Test func parsesAndNormalisesLeadingZeros() throws {
        let a = try #require(DecisionID("D-007"))
        #expect(DecisionID("D-7") == a)
        #expect(DecisionID("D-0007") == a)
        #expect(a.description == "D-007")
        #expect(DecisionID("D-1234")?.description == "D-1234")
        #expect(DecisionID("D-000")?.description == "D-000")
        #expect(DecisionID("D-0")?.digits == "0")
    }

    @Test(arguments: ["D-", "D-1a", "d-001", "X-001", "D--1", "D-1 ", " D-1", "D-١٢"])
    func rejectsMalformed(_ text: String) {
        #expect(DecisionID(text) == nil)
    }

    @Test func ordersByNumberNotText() throws {
        let ids = ["D-100", "D-010", "D-9", "D-0011"].compactMap(DecisionID.init)
        #expect(ids.sorted().map(\.description) == ["D-009", "D-010", "D-011", "D-100"])
        #expect(!(try #require(DecisionID("D-5")) < #require(DecisionID("D-005"))))
    }

    @Test func veryLongNumbersDoNotOverflow() throws {
        let huge = try #require(DecisionID("D-99999999999999999999999999"))
        let small = try #require(DecisionID("D-999"))
        #expect(small < huge)
        #expect(huge.description == "D-99999999999999999999999999")
    }

    @Test func citationsSkipGluedIDsAndKeepFirstAppearanceOrder() {
        let text = "AD-001 xD-002 1D-003 -D-004 ÅD-005 D-006a D-0071 D-8- (D-009), D-6 again D-006. D- D-x"
        let cited = DecisionID.citations(in: text).map(\.description)
        #expect(cited == ["D-071", "D-008", "D-009", "D-006"])
    }

    @Test func citationAtStartAndEndOfText() {
        #expect(DecisionID.citations(in: "D-1").map(\.description) == ["D-001"])
        #expect(DecisionID.citations(in: "see D-12").map(\.description) == ["D-012"])
        #expect(DecisionID.citations(in: "D-").isEmpty)
        #expect(DecisionID.citations(in: "").isEmpty)
    }
}
