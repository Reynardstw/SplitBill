# ADR 0004: JWT access and rotating refresh tokens

- Status: Accepted
- Date: 2026-09-02

## Decision

- Authenticate with normalized email and password.
- Hash passwords through Vapor's asynchronous bcrypt API using the production default cost unless performance testing requires an explicit documented change.
- Issue short-lived signed access JWTs.
- Issue high-entropy opaque refresh tokens and store only a cryptographic hash.
- Rotate refresh tokens on every successful refresh. Reuse of a revoked/replaced token revokes its token family.
- Scope logout to the current device token family; retain schema support for revoking every family belonging to a user.
- Rate-limit registration, login, and refresh with a concurrency-safe in-process actor for the single-instance MVP.
- Before scaling the API beyond one replica, replace the limiter storage with Redis or an equivalent shared atomic store so limits apply across every instance.

## Security constraints

Tokens and passwords never enter logs, audit payloads, URLs, or analytics. JWT signing keys and environment secrets are injected at runtime. API responses return DTOs, never authentication persistence models.

## Consequences

Clients store refresh/access tokens in Keychain. Backend tests use isolated keys and deterministic clocks without weakening production hashing configuration outside test scope. The current limiter deliberately keeps the MVP operational without making Redis availability part of authentication, but it is not a distributed production control.
