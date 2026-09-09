// swift-tools-version:6.3
import PackageDescription

let package = Package(
    name: "SplitbillBackend",
    platforms: [
       .macOS(.v13)
    ],
    products: [
        .executable(name: "SplitbillBackend", targets: ["App"]),
    ],
    dependencies: [
        // 💧 A server-side Swift web framework.
        .package(url: "https://github.com/vapor/vapor.git", from: "4.122.1"),
        // 🗄 An ORM for SQL and NoSQL databases.
        .package(url: "https://github.com/vapor/fluent.git", from: "4.13.0"),
        // 🐘 Fluent driver for Postgres.
        .package(url: "https://github.com/vapor/fluent-postgres-driver.git", from: "2.12.0"),
        // 🔐 JWT integration maintained by Vapor.
        .package(url: "https://github.com/vapor/jwt.git", from: "5.1.2"),
        // 📨 Durable Vapor Queues driver.
        .package(url: "https://github.com/vapor/queues-redis-driver.git", from: "1.1.2"),
        .package(url: "https://github.com/vapor/queues.git", from: "1.18.0"),
        // 🔏 Constant-time hashing for opaque refresh and guest tokens.
        .package(url: "https://github.com/apple/swift-crypto.git", from: "4.5.1"),
        // 🧱 PostgreSQL-specific constraints and indexes not expressible in Fluent.
        .package(url: "https://github.com/vapor/sql-kit.git", from: "3.36.0"),
        // 🔵 Non-blocking, event-driven networking for Swift. Used for custom executors
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.101.0"),
        // 📘 Auto-generate OpenAPI/Swagger docs dari route yang sudah ada.
        .package(url: "https://github.com/dankinsoid/VaporToOpenAPI.git", from: "4.8.1"),
    ],
    targets: [
        .executableTarget(
            name: "App",
            dependencies: [
                .product(name: "Fluent", package: "fluent"),
                .product(name: "FluentPostgresDriver", package: "fluent-postgres-driver"),
                .product(name: "JWT", package: "jwt"),
                .product(name: "QueuesRedisDriver", package: "queues-redis-driver"),
                .product(name: "Queues", package: "queues"),
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "SQLKit", package: "sql-kit"),
                .product(name: "Vapor", package: "vapor"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "VaporToOpenAPI", package: "VaporToOpenAPI"),
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "AppTests",
            dependencies: [
                .target(name: "App"),
                .product(name: "VaporTesting", package: "vapor"),
            ],
            swiftSettings: swiftSettings
        )
    ]
)

var swiftSettings: [SwiftSetting] { [
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("ImmutableWeakCaptures"),
    .unsafeFlags(["-warnings-as-errors"]),
] }
