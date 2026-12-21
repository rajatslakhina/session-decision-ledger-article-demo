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
