import Fluent
import Vapor
import VaporToOpenAPI

struct SettlementController: RouteCollection, Sendable {
    private let service = SettlementService()
    private let adjustments = SettlementAdjustmentService()

    func boot(routes: any RoutesBuilder) throws {
        routes.post("settlements", ":settlementID", "transfer", use: transfer)
            .openAPI(
                summary: "Tandai settlement sudah ditransfer",
                description: "Dipanggil oleh pihak yang berutang setelah transfer uang dilakukan.",
                response: .type(SettlementActionResponse.self),
                auth: .bearer()
            )

        routes.post("settlements", ":settlementID", "confirm", use: confirm)
            .openAPI(
                summary: "Konfirmasi settlement diterima",
                description: "Dipanggil oleh pihak yang menerima setelah memverifikasi uang masuk.",
                response: .type(SettlementActionResponse.self),
                auth: .bearer()
            )

        routes.post("settlement-adjustments", ":adjustmentID", "transfer", use: transferAdjustment)
            .openAPI(
                summary: "Tandai adjustment settlement sudah ditransfer",
                description: "Sama seperti transfer biasa, tapi untuk penyesuaian (adjustment) setelah expense di-edit.",
                response: .type(SettlementActionResponse.self),
                auth: .bearer()
            )

        routes.post("settlement-adjustments", ":adjustmentID", "confirm", use: confirmAdjustment)
            .openAPI(
                summary: "Konfirmasi adjustment settlement diterima",
                response: .type(SettlementActionResponse.self),
                auth: .bearer()
            )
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
