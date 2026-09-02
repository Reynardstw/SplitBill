# ADR 0003: Redis-backed Vapor Queues

- Status: Accepted
- Date: 2026-09-02

## Decision

Use PostgreSQL/Fluent for product data and the officially supported Redis driver for Vapor Queues. Run timeout workers as a separate process in deployed environments.

The queue job is only an invocation mechanism. A testable finalization service owns timeout eligibility and performs the transaction. Repeated or concurrent jobs must become no-ops after the first successful finalization.

## Rationale

The official Vapor Queues documentation supports Redis as its maintained production driver. An in-memory queue is not durable, while a community Fluent driver adds avoidable maintenance risk.

## Consequences

- Local and hosted backend environments require PostgreSQL and Redis.
- Rate-limit counters may reuse Redis with isolated key prefixes and expirations.
- Integration tests can call the timeout service directly and separately test queue registration.

