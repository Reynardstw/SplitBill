# API contract

The backend is the source of truth for all financial results. The iOS client may preview calculations, but it never submits trusted participant totals or settlements.

## Conventions

- Base path: `/api/v1`
- Authentication: `Authorization: Bearer <access JWT>` unless an endpoint is explicitly public.
- IDs: UUID strings.
- Dates: ISO 8601.
- Money: signed JSON integer containing whole IDR rupiah; never a floating-point value.
- Percentages: integer basis points (`10000` = 100%).
- Growing collections: Fluent `Page<T>` with `items` and `metadata`.
- Error body:

```json
{
  "error": {
    "code": "machine_readable_code",
    "message": "Safe user-facing message"
  }
}
```

Fluent models are internal persistence types and are never API response types.

## Authentication

| Method | Path | Auth | Purpose |
|---|---|---:|---|
| `POST` | `/auth/register` | No | Register with email, password, and display name. |
| `POST` | `/auth/login` | No | Issue access JWT and opaque refresh token. |
| `POST` | `/auth/refresh` | No | Atomically rotate a refresh token. Reuse revokes its token family. |
| `POST` | `/auth/logout` | Yes | Revoke the supplied current-device refresh token. |
| `POST` | `/auth/logout-all` | Yes | Revoke all active refresh tokens for the user. |
| `GET` | `/auth/me` | Yes | Return the current `UserResponse`. |

Access tokens default to 15 minutes. Refresh tokens default to 30 days and are stored only as SHA-256 hashes.

## Friendship and groups

| Method | Path | Purpose |
|---|---|---|
| `POST` | `/friends/requests` | Request friendship by email. |
| `GET` | `/friends?page=1&per=20&status=accepted` | Paginated friendship list. |
| `POST` | `/friends/{friendshipID}/accept` | Accept an incoming pending request. |
| `POST` | `/friends/{friendshipID}/reject` | Reject an incoming pending request. |
| `POST` | `/friends/{friendshipID}/block` | Block either side of a friendship. |
| `POST` | `/groups` | Create a group; creator becomes the immutable MVP admin. |
| `GET` | `/groups` | Paginated groups for the current participant. |
| `GET` | `/groups/{groupID}` | Group detail and account/guest participants. |
| `POST` | `/groups/{groupID}/members` | Admin adds an accepted friend by email. |
| `POST` | `/groups/{groupID}/guests` | Admin creates and adds a named guest. |

## Expenses and claiming

| Method | Path | Purpose |
|---|---|---|
| `POST` | `/groups/{groupID}/expenses` | Create an IDR expense with items and an optional participant subset. |
| `GET` | `/groups/{groupID}/expenses?page=1&per=20` | Paginated persistent expense history for the group. |
| `GET` | `/expenses/{expenseID}` | Expense detail, claims, settlements, and adjustments. |
| `POST` | `/expense-items/{itemID}/claims` | Self-claim, or assign a guest as a group member. |
| `POST` | `/expenses/{expenseID}/no-items` | Mark the account participant as having acted with no items. |
| `PUT` | `/expenses/{expenseID}` | Replace a final expense's financial snapshot as creator/admin. |

`CreateExpenseRequest` accepts optional discount, tax, and service objects. Input kinds are `nominal` or `percentage`; percentage values use basis points. Discount modes are `proportional`, `equal`, `item_specific`, and `manual`. Item-specific input addresses item positions in the submitted array. Manual discount allocations address participant IDs and must sum exactly to the resolved discount.

Each expense participant response includes `participantID`, optional `userID`, `displayName`, `kind` (`user` or `guest`), stable `position`, and `hasActed`. This lets the client enforce self-claim presentation and clearly label guest assignment without exposing persistence models.

An expense finalizes when every item is claimed and every account participant has acted. At 48 hours the timeout path assigns each unclaimed item to all expense participants, including guests, and bypasses the account-action wait. Finalization uses a PostgreSQL transaction advisory lock, recomputes all money, rejects imbalance, and writes simplified settlements once.

## Settlement state machines

| Method | Path | Transition |
|---|---|---|
| `POST` | `/settlements/{settlementID}/transfer` | `pending → awaiting_confirmation` |
| `POST` | `/settlements/{settlementID}/confirm` | `awaiting_confirmation → confirmed` |
| `POST` | `/settlement-adjustments/{adjustmentID}/transfer` | `pending → awaiting_confirmation` |
| `POST` | `/settlement-adjustments/{adjustmentID}/confirm` | `awaiting_confirmation → confirmed` |

Retries are idempotent. A final-expense edit removes and recalculates unconfirmed obligations. Confirmed obligations are immutable; their applied cash flow is subtracted from the new target balance and the remainder is emitted as a versioned `settlement_adjustment`.

## Guest reports

| Method | Path | Auth | Purpose |
|---|---|---:|---|
| `POST` | `/expenses/{expenseID}/guest-report-tokens` | Admin | Create a 1–90 day opaque token. |
| `DELETE` | `/guest-report-tokens/{tokenID}` | Admin | Revoke a token. |
| `GET` | `/guest-reports/{token}` | Public token | View the guest-scoped report. |

Only the token hash is persisted. Public lookups return the same not-found response for unknown, expired, and revoked tokens.
