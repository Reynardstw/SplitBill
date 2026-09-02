import Fluent
import Vapor

struct GuestReportController: RouteCollection, Sendable {
    private let service = GuestReportService()

    func boot(routes: any RoutesBuilder) throws {
        routes.post("expenses", ":expenseID", "guest-report-tokens", use: create)
        routes.delete("guest-report-tokens", ":tokenID", use: revoke)
    }

    private func create(request: Request) async throws -> GuestReportTokenResponse {
        let expenseID = try request.parameters.require("expenseID", as: UUID.self)
        let actorID = try request.auth.require(User.self).requireID()
        let input = try request.content.decode(CreateGuestReportTokenRequest.self)
        let result = try await service.createToken(
            expenseID: expenseID,
            participantID: input.participantID,
            expiresInDays: input.expiresInDays,
            actorID: actorID,
            on: request.db
        )
        return try .init(id: result.0.requireID(), token: result.1, expiresAt: result.0.expiresAt)
    }

    private func revoke(request: Request) async throws -> HTTPStatus {
        let tokenID = try request.parameters.require("tokenID", as: UUID.self)
        let actorID = try request.auth.require(User.self).requireID()
        try await service.revoke(tokenID: tokenID, actorID: actorID, on: request.db)
        return .noContent
    }
}

struct PublicGuestReportController: RouteCollection, Sendable {
    private let service = GuestReportService()

    func boot(routes: any RoutesBuilder) throws {
        routes.get("guest-reports", ":token", use: report)
    }

    private func report(request: Request) async throws -> GuestReportResponse {
        let token = try request.parameters.require("token")
        return try await service.report(opaqueToken: token, on: request.db)
    }
}
