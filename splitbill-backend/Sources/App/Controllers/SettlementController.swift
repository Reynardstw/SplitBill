import Fluent
import Vapor

struct SettlementController: RouteCollection, Sendable {
    private let service = SettlementService()
    private let adjustments = SettlementAdjustmentService()

    func boot(routes: any RoutesBuilder) throws {
        routes.post("settlements", ":settlementID", "transfer", use: transfer)
        routes.post("settlements", ":settlementID", "confirm", use: confirm)
        routes.post("settlement-adjustments", ":adjustmentID", "transfer", use: transferAdjustment)
        routes.post("settlement-adjustments", ":adjustmentID", "confirm", use: confirmAdjustment)
    }

    private func transfer(request: Request) async throws -> SettlementActionResponse {
        let settlementID = try request.parameters.require("settlementID", as: UUID.self)
        let actorID = try request.auth.require(User.self).requireID()
        return try .init(settlement: await service.markTransferred(settlementID: settlementID, actorID: actorID, on: request.db))
    }

    private func confirm(request: Request) async throws -> SettlementActionResponse {
        let settlementID = try request.parameters.require("settlementID", as: UUID.self)
        let actorID = try request.auth.require(User.self).requireID()
        return try .init(settlement: await service.confirmReceived(settlementID: settlementID, actorID: actorID, on: request.db))
    }

    private func transferAdjustment(request: Request) async throws -> SettlementActionResponse {
        let adjustmentID = try request.parameters.require("adjustmentID", as: UUID.self)
        let actorID = try request.auth.require(User.self).requireID()
        return try .init(adjustment: await adjustments.markTransferred(adjustmentID: adjustmentID, actorID: actorID, on: request.db))
    }

    private func confirmAdjustment(request: Request) async throws -> SettlementActionResponse {
        let adjustmentID = try request.parameters.require("adjustmentID", as: UUID.self)
        let actorID = try request.auth.require(User.self).requireID()
        return try .init(adjustment: await adjustments.confirmReceived(adjustmentID: adjustmentID, actorID: actorID, on: request.db))
    }
}
