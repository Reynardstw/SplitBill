import NIOSSL
import Fluent
import FluentPostgresDriver
import JWT
import Queues
import QueuesRedisDriver
import Vapor

/// configures your application
func configure(_ app: Application) async throws {
    // uncomment to serve files from /Public folder
    // app.middleware.use(FileMiddleware(publicDirectory: app.directory.publicDirectory))

    // Managed Postgres providers (e.g. Neon) issue a single connection URL rather than
    // separate host/port/user/password fields. Prefer DATABASE_URL when it is set; fall back
    // to the discrete fields for local docker-compose development.
    if let databaseURL = Environment.get("DATABASE_URL") {
        app.databases.use(try DatabaseConfigurationFactory.postgres(url: databaseURL), as: .psql)
    } else {
        app.databases.use(DatabaseConfigurationFactory.postgres(configuration: .init(
            hostname: Environment.get("DATABASE_HOST") ?? "localhost",
            port: Environment.get("DATABASE_PORT").flatMap(Int.init(_:)) ?? SQLPostgresConfiguration.ianaPortNumber,
            username: Environment.get("DATABASE_USERNAME") ?? "vapor_username",
            password: Environment.get("DATABASE_PASSWORD") ?? "vapor_password",
            database: Environment.get("DATABASE_NAME") ?? "vapor_database",
            tls: .prefer(try .init(configuration: .clientDefault)))
        ), as: .psql)
    }

    let developmentSigningKey = "development-only-change-me-please"
    let jwtSigningKey = Environment.get("JWT_SIGNING_KEY") ?? developmentSigningKey
    if app.environment == .production,
       jwtSigningKey.count < 32 || jwtSigningKey == developmentSigningKey
    {
        throw Abort(.internalServerError, reason: "Production requires a unique JWT_SIGNING_KEY of at least 32 characters")
    }
    await app.jwt.keys.add(hmac: .init(from: jwtSigningKey), digestAlgorithm: .sha256)

    let redisURL = Environment.get("REDIS_URL") ?? "redis://localhost:6379"
    try app.queues.use(.redis(url: redisURL))
    app.queues.schedule(FinalizeTimedOutExpensesJob()).minutely().at(0)

    app.middleware.use(APIErrorMiddleware())

    app.migrations.add(CreateUsers())
    app.migrations.add(CreateRefreshTokens())
    app.migrations.add(CreateFriendships())
    app.migrations.add(CreateParticipants())
    app.migrations.add(CreateGroups())
    app.migrations.add(CreateGroupMembers())
    app.migrations.add(CreateExpenses())
    app.migrations.add(CreateExpenseParticipants())
    app.migrations.add(CreateExpenseItems())
    app.migrations.add(CreateItemClaims())
    app.migrations.add(CreateExpenseDiscountAllocations())
    app.migrations.add(CreateSettlements())
    app.migrations.add(CreateSettlementAdjustments())
    app.migrations.add(AddSettlementAdjustmentLifecycle())
    app.migrations.add(CreateExpenseEditLog())
    app.migrations.add(AddExpenseEditLogActorKind())
    app.migrations.add(CreateGuestReportTokens())
    app.migrations.add(AddExpenseParticipantRejection())

    // register routes
    try routes(app)
}
