import Fluent
import Vapor
import VaporToOpenAPI

struct MeController: RouteCollection, Sendable {
    private let service = MeService()

    func boot(routes: any RoutesBuilder) throws {
        let me = routes.grouped("me")

        me.get("recent-bills", use: recentBills)
            .openAPI(
                summary: "Ringkasan tagihan terbaru lintas grup",
                description: "Dipakai layar Home & Activity di iOS -- termasuk total kamu-diutangi, kamu-berutang, dan flag needsAction (assignment yang perlu di-accept).",
                response: .type(RecentBillsResponse.self),
                auth: .bearer()
            )
    }

    private func recentBills(request: Request) async throws -> RecentBillsResponse {
        let actorID = try request.auth.require(User.self).requireID()
        return try await service.recentBills(actorID: actorID, on: request.db)
    }
}
