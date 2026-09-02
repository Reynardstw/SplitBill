# SplitBill backend

Vapor 4 service using Swift 6 strict concurrency, Fluent PostgreSQL, JWT, Redis-backed Vapor Queues, and integer-only IDR calculations.

## Local development

```sh
cp .env.example .env
docker compose up -d db redis
swift run SplitbillBackend migrate --yes
swift run SplitbillBackend serve
```

The example credentials are local-only. Production refuses the built-in signing key; inject a unique signing key and managed database credentials through the hosting provider.

Authentication rate limiting is process-local in the single-instance MVP. Move its counters to Redis (or another shared atomic store) before running more than one API replica.

Run the scheduled timeout worker separately:

```sh
swift run SplitbillBackend queues --scheduled
```

## Tests

Unit tests do not require infrastructure:

```sh
swift test
```

The PostgreSQL integration suite is opt-in and expects a separate test database plus Redis:

```sh
RUN_INTEGRATION_TESTS=1 \
DATABASE_NAME=splitbill_test \
DATABASE_USERNAME=vapor_username \
DATABASE_PASSWORD=vapor_password \
REDIS_URL=redis://127.0.0.1:6379 \
JWT_SIGNING_KEY=integration-test-signing-key-at-least-32-chars \
swift test
```

The contract consumed by iOS is documented in [`../docs/api-contract.md`](../docs/api-contract.md).
