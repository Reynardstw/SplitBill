# ADR 0001: Monorepo and application architecture

- Status: Accepted
- Date: 2026-09-02

## Decision

Use one Git repository with independently buildable `splitbill-backend` and `splitbill-ios` projects.

The backend follows transport → service → persistence boundaries:

- Controllers decode/validate DTOs and translate service results to HTTP.
- Services own authorization, state machines, transactions, and business logic.
- Fluent models only represent persistence and are never API responses.
- Pure financial modules do not import Vapor or Fluent.

The iOS application uses feature-first lightweight MVVM:

- SwiftUI views render and forward interactions.
- `@MainActor @Observable` view models own feature state.
- Protocol-backed clients perform networking, persistence, and OCR.
- Shared mutable clients use actor isolation where appropriate.

## Rationale

The boundaries keep calculations independently testable, prevent persistence fields from leaking through APIs, and allow mobile previews/mocks without introducing a generic repository layer or TCA.

## Consequences

- Backend and iOS have separate CI/CD pipelines.
- API DTO changes require explicit mapping on both sides.
- Shared algorithms may be duplicated initially; backend results remain authoritative and cross-platform fixtures verify parity.

