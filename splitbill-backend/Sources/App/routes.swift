import Fluent
import Vapor
import VaporToOpenAPI

func routes(_ app: Application) throws {
    app.get("health") { _ async -> HTTPStatus in
        .ok
    }

    app.get("swagger.json") { req in
        req.application.routes.openAPI(
            info: InfoObject(
                title: "SplitBill API",
                description: "REST API backend SplitBill (Vapor + Fluent)",
                version: "1.0.0"
            )
        )
    }
    .excludeFromOpenAPI()

    let apiV1 = app.grouped("api", "v1")
    try apiV1.register(collection: AuthController(configuration: .fromEnvironment()))
    try apiV1.register(collection: PublicGuestReportController())

    let protected = apiV1.grouped(AccessTokenAuthenticator(), User.guardMiddleware())
    try protected.register(collection: FriendshipController())
    try protected.register(collection: GroupController())
    try protected.register(collection: ExpenseController())
    try protected.register(collection: SettlementController())
    try protected.register(collection: GuestReportController())
    try protected.register(collection: MeController())
}
