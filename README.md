# SplitBill

SplitBill is a tracking-only native iOS application for splitting receipt items inside persistent groups. Payments happen outside the app; SplitBill records debts, transfer status, receipt confirmation, and financial history.

This repository is a fresh full-stack Swift implementation.

## Repository

```text
splitbill/
├── AGENTS.md
├── README.md
├── docs/
├── splitbill-backend/
└── splitbill-ios/
```

## Technology baseline

- iOS 18+, SwiftUI, Swift 6 strict concurrency, Observation, Swift Package Manager.
- Vapor 4, Fluent, PostgreSQL, JWT, and Vapor Queues.
- Swift Testing for unit and service-level integration tests.
- XCTest/XCUITest for critical UI flows.
- GitHub Actions for backend and Xcode Cloud for iOS.

Exact dependency versions are pinned through `Package.resolved` and are re-verified before upgrades.

## Current status

The backend core is implemented: integer-rupiah financial calculations, PostgreSQL schema, rotating JWT authentication, friendship/groups/guests, manual expenses, claims, atomic finalization, timeout handling, settlements, immutable confirmed history, adjustments, audit logs, and guest reports. The native iOS client includes authentication, friendship/group flows, manual expenses, item claiming, settlement actions, and assisted on-device receipt OCR with mandatory review.

Architecture and financial decisions live in [`docs/adr`](docs/adr), the durable product contract is in [`docs/product-spec.md`](docs/product-spec.md), and the mobile-facing HTTP contract is in [`docs/api-contract.md`](docs/api-contract.md).

Local setup details are in [`splitbill-backend/README.md`](splitbill-backend/README.md) and [`splitbill-ios/README.md`](splitbill-ios/README.md). Xcode Cloud setup is documented in [`docs/xcode-cloud.md`](docs/xcode-cloud.md).

## Configuration policy

No production secret belongs in Git. Copy committed `.env.example` files for local development and inject actual values through the environment or CI secret stores. Apple signing configuration, Team ID, backend URLs, and hosting providers remain replaceable configuration.

## Development milestones

1. Pure financial domain and tests.
2. PostgreSQL schema and authentication.
3. Friends, groups, participants, and guests.
4. Manual expenses, claiming, finalization, settlements, and adjustments.
5. Native iOS manual flow.
6. Assisted receipt scanning and OCR review.
7. Backend and iOS CI/CD.
