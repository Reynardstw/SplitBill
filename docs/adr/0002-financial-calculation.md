# ADR 0002: Deterministic financial calculation

- Status: Accepted
- Date: 2026-09-02

## Decision

All monetary values are signed 64-bit integer rupiah. Rates are fixed-scale integers where 10,000 basis points equals 100%. Floating-point arithmetic is forbidden.

Every allocation uses a deterministic largest-remainder method:

1. Validate nonnegative totals and weights.
2. Calculate each floor allocation.
3. Rank fractional remainders descending.
4. Break ties by persisted participant/item position, then stable UUID text.
5. Add one rupiah at a time until the original total is preserved.

Equal allocation uses quotient/remainder with the same stable ordering. Expense participants and items therefore require a persisted `position`.

## Item claiming

An item's canonical monetary value is `totalPrice`, not a derived unit price. `quantity` is a positive integer display/input field. Multi-claim totals are allocated equally among unique claimants. Derived share values are never persisted.

## Discounts

- Proportional uses participant item subtotal as weight.
- Equal uses iterative capped equal allocation. Once a participant reaches their subtotal, remaining discount is redistributed among participants with capacity.
- Item-specific allocates the selected nominal discount among selected items, then among each item's claimants.
- Manual requires exact reconciliation and cannot reduce a participant below zero.
- Zero total weight is an error for proportional allocation; equal allocation remains valid when explicitly requested and capacity exists.

## Tax and service

Percentage inputs resolve to nominal rupiah before financial history is written.

- Excluded charges increase the payable total and are allocated proportional to post-discount participant bases.
- Included charges are reporting components already embedded in item prices and do not increase payable totals.
- When included percentages must be extracted, all simultaneously included rates share one denominator: `gross × rate / (10,000 + sumIncludedRates)`, with deterministic remainder reconciliation.
- Explicit nominal receipt values take precedence over percentage-derived values.

Manual adjustment is a separate, explicit fallback and never silently changes tax/service semantics.

## Overflow and reconciliation

Checked integer operations reject overflow. Final participant totals must exactly match the declared expense total. Finalization fails rather than inserting a balancing mystery amount.

## Consequences

- Backend and iOS preview tests can share identical fixtures.
- Ordering is part of financial history and cannot be casually rewritten after finalization.
- Percentage precision beyond one basis point is outside MVP unless a later ADR expands the fixed scale.

