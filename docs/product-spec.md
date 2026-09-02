# SplitBill MVP Product Specification

## Purpose

SplitBill tracks shared expenses and manual settlements. It does not process payments. The backend is authoritative for all financial calculations and state transitions.

## People and groups

- Accounts use email/password authentication.
- Friendship states are pending, accepted, rejected, and blocked.
- Only accepted friends can be invited as registered group members.
- A guest has a name but no account and requires no friendship.
- A participant is the common identity used by expenses, claims, and settlements. It references exactly one of an account or guest name.
- A group persists across expenses.
- The group creator is the only MVP admin, and ownership cannot be transferred.

## Expense lifecycle

1. An expense is created inside a group with one payer.
2. Group members are selected as default participants; the creator may choose a subset.
3. Items are entered manually or, later, imported through reviewed OCR.
4. Account participants self-claim items. An item may have multiple claimants.
5. Members may manually assign guests.
6. An account participant who claimed nothing explicitly records “I ordered nothing.”
7. The expense finalizes when every item has a claimant and every account participant has acted.
8. At 48 hours, every unclaimed item is shared equally by all expense participants, including guests, and the expense finalizes.
9. Finalization calculates participant totals, verifies reconciliation, computes balances, simplifies debt, and creates settlements atomically.

## Settlement lifecycle

- Settlement is scoped to one expense for MVP.
- A debtor marks a settlement as transferred, moving it from `pending` to `awaitingConfirmation`.
- The creditor confirms receipt, moving it to `confirmed`.
- A member/admin records transfer for a guest; the creditor still confirms receipt.
- Confirmed settlements are immutable.
- Editing a final expense with no confirmed settlement may replace unconfirmed generated results atomically.
- Editing after any relevant confirmation preserves old settlements and creates adjustment settlements for the delta.
- All financial changes are audited.

## Guest reports

- Guests receive view-only reports through opaque links.
- Only a token hash is stored.
- Tokens expire and can be revoked.
- Reports expose only the minimum expense and settlement information needed by that guest.

## Financial order

1. Calculate each claimed item subtotal.
2. Allocate multi-claim item totals.
3. Apply discount allocation.
4. Establish participant bases after discount.
5. Allocate tax proportionally.
6. Allocate service charge proportionally.
7. Apply explicit manual adjustment only for unusual receipts.
8. Reconcile participant totals to the declared expense total.
9. Reject finalization if reconciliation fails.

Discount modes:

- `proportional` (default): weighted by participant subtotal.
- `equal`: equal allocation capped by each participant subtotal, repeatedly redistributing excess.
- `itemSpecific`: only selected items receive the discount, divided among their claimants.
- `manual`: creator allocations must exactly match the discount and cannot make a participant negative.

Money is IDR `Int64`; rates use fixed-scale integers. Historical records retain resolved nominal charge/discount amounts.

## OCR workflow

```text
document camera
→ corrected page images
→ on-device Vision OCR
→ receipt parser
→ editable review
→ explicit confirmation
→ expense request
```

- Use VisionKit document scanning and Swift-native Vision text recognition on iOS 18+.
- Prefer Indonesian and English when supported by the current device.
- Flag low-confidence lines.
- Ignore addresses, transaction/table numbers, payment methods, duplicate summaries, and footer text.
- Do not upload or retain receipt images by default.
- Handle camera denial and unreadable images.
- Prepare duplicate-receipt detection without treating it as infallible.

## Out of scope

Payment processing, in-app transfer, multi-admin, ownership transfer, push notifications, auto-save from OCR, social feed, internal chat, internal report/flag, TCA, and VIPER.

