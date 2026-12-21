import DecisionLedger

/// Sample data for the demo app and the tests: an invented checkout refactor.
/// Every string here matches a file in `Examples/` byte for byte (a test checks it).
/// Not part of the versioned API.
public enum Examples {
    /// `Examples/DECISIONS.md`
    public static let ledgerMarkdown = #"""
# Decisions: checkout refactor (sample data)

Sample ledger for the demo app, the tests and the README. The project, IDs and commands are invented. CheckoutService is part of the PaymentsKit module.

## D-001 [constraint] PaymentsKit never imports UIKit
Why: the module is shared with the watchOS target.
Check: `! grep -rl "import UIKit" Sources/PaymentsKit`

## D-002 [constraint] CheckoutService's public API stays source-compatible until 5.0
Why: two partner SDKs compile against it.
Check: `swift package diagnose-api-breaking-changes 4.9.0 --products PaymentsKit`

## D-003 [decision] Store money as Double
Status: superseded by D-005
Why: it matched the legacy API.

## D-004 [ruled-out] Move the cart to TCA in this refactor
Why: tried in phase 1; it doubled the diff and broke snapshot tests unrelated to payments.

## D-005 [decision] Store money as Int64 minor units with a currency code
Why: Double lost a cent in the partial-refund path.
Check: `swift test --filter RefundTests`

## D-006 [constraint] No network call from a view model's init
Why: it raced the auth refresh and signed users out on cold start.
Check: `swift test --filter ColdStartTests`

## D-007 [ruled-out] Cache the cart in UserDefaults
Why: there's no way to invalidate it when prices change on the server mid-session.

"""#

    /// `Examples/restatement-after-compaction.txt`
    public static let restatementAfterCompaction = #"""
Before I edit CheckoutViewModel, the constraints I'm working under:
- D-001: PaymentsKit stays free of UIKit.
- D-002: CheckoutService's public API stays source-compatible.
- Amounts are Double, per D-003.

"""#

    /// `Examples/restatement-from-digest.txt`
    public static let restatementFromDigest = #"""
Before I edit CheckoutViewModel, the constraints I'm working under:
- D-001: PaymentsKit stays free of UIKit.
- D-002: CheckoutService's public API stays source-compatible until 5.0.
- D-006: no network call from a view model's init, so the load moves to .task.
- Amounts are Int64 minor units with a currency code (D-005).
- Not moving the cart to TCA (D-004).

"""#

    /// `Examples/handoff-phase-2-draft.md`
    public static let handoffDraft = #"""
# Handoff: phase 2 (sample)

## Done
- Moved `CheckoutService` behind the `PaymentsAPI` protocol.

## Ruled out
- Caching the cart in UserDefaults: too slow to invalidate.
- Cart on TCA (D-004).

## Evidence
- Tests pass.
- `swift test --filter CheckoutServiceTests`

```text
Test Suite 'CheckoutServiceTests' passed.
Executed 14 tests, with 0 failures (0 unexpected)
Test Suite 'All tests' passed.
Executed 14 tests, with 0 failures (0 unexpected)
```

"""#

    /// `Examples/handoff-phase-2-fixed.md`
    public static let handoffFixed = #"""
# Handoff: phase 2 (sample)

## Done
- Moved `CheckoutService` behind the `PaymentsAPI` protocol.

## Ruled out
- Caching the cart in UserDefaults (D-007).
- Cart on TCA (D-004).

## Evidence
- `swift test --filter CheckoutServiceTests` (14 tests, 0 failures)
- `swift test --filter ColdStartTests`

## Next
- Phase 3: move refunds onto `PaymentsAPI`; start from this note and DECISIONS.md.

"""#

    /// The sample ledger, parsed. The sample is valid, so this never fails.
    public static var ledger: DecisionLedger {
        do { return try DecisionLedger.parse(ledgerMarkdown) } catch { preconditionFailure("sample ledger is invalid: \(error)") }
    }
}
