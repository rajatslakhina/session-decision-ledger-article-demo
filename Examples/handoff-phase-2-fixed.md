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
