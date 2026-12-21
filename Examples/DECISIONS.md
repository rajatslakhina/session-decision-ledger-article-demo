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
