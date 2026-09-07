import Fluent
import Vapor

/// Endpoint agregat "tentang saya" lintas grup — saat ini cuma recent bills
/// (dipakai Home & Activity di iOS), tapi sengaja dikasih nama generik `me`
/// (bukan `home` atau `activity`) supaya endpoint agregat lain yang scope-nya
/// mirip (mis. notifikasi, ringkasan profil) bisa numpang di controller yang
/// sama nanti tanpa perlu controller baru per screen.
struct MeController: RouteCollection, Sendable {
    private let service = MeService()

    func boot(routes: any RoutesBuilder) throws {
        let me = routes.grouped("me")
        me.get("recent-bills", use: recentBills)
    }

    private func recentBills(request: Request) async throws -> RecentBillsResponse {
        let actorID = try request.auth.require(User.self).requireID()
        return try await service.recentBills(actorID: actorID, on: request.db)
    }
}
