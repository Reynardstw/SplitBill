import Fluent
import Vapor
import VaporToOpenAPI

struct ExpenseController: RouteCollection, Sendable {
    private let creation = ExpenseCreationService()
    private let claims = ItemClaimService()
    private let reader = ExpenseReadService()
    private let editor = FinalExpenseEditService()
    private let standalone = StandaloneParticipantService()

    func boot(routes: any RoutesBuilder) throws {
        routes.post("groups", ":groupID", "expenses", use: create)
            .openAPI(
                summary: "Buat expense baru",
                description: "Pembuat bill assign item ke tiap participant di sini juga (fitur \"siapa makan apa\").",
                body: .type(CreateExpenseRequest.self),
                response: .type(ExpenseDetailResponse.self),
                auth: .bearer()
            )

        routes.post("expenses", use: createStandalone)
            .openAPI(
                summary: "Buat bill lepas (tanpa grup)",
                description: "Untuk bill yang pesertanya rakitan sendiri -- gabungan teman dan tamu yang bukan satu grup utuh. Tidak membuat grup bayangan; hak akses ditarik dari daftar participant bill itu sendiri.",
                body: .type(CreateExpenseRequest.self),
                response: .type(ExpenseDetailResponse.self),
                auth: .bearer()
            )

        routes.post("participants", "resolve", use: resolveParticipants)
            .openAPI(
                summary: "Terjemahkan email teman jadi participant",
                description: "Dipakai sebelum membuat bill lepas: layar pembuatan bill butuh participant ID asli untuk memilih pembayar dan membagi item. Guest tidak lewat sini -- UUID-nya dibuat klien dan barisnya baru dibuat saat expense disimpan.",
                body: .type(ResolveParticipantsRequest.self),
                response: .type([ResolvedParticipantResponse].self),
                auth: .bearer()
            )

        routes.get("groups", ":groupID", "expenses", use: list)
            .openAPI(
                summary: "Daftar expense dalam grup",
                response: .type(Page<ExpenseSummaryResponse>.self),
                auth: .bearer()
            )

        routes.get("expenses", ":expenseID", use: detail)
            .openAPI(
                summary: "Detail expense",
                response: .type(ExpenseDetailResponse.self),
                auth: .bearer()
            )

        routes.post("expense-items", ":itemID", "claims", use: claim)
            .openAPI(
                summary: "Klaim item (guest)",
                description: "Dipakai untuk assign/klaim item ke participant guest -- account holder pakai endpoint respond di bawah.",
                body: .type(ClaimItemRequest.self),
                response: .type(ExpenseMutationResponse.self),
                auth: .bearer()
            )

        routes.post("expenses", ":expenseID", "no-items", use: noItems)
            .openAPI(
                summary: "Tandai expense tanpa item per-item",
                description: "Untuk expense yang dibagi rata, bukan per-item.",
                response: .type(ExpenseMutationResponse.self),
                auth: .bearer()
            )

        routes.post("expenses", ":expenseID", "participants", ":participantID", "respond", use: respond)
            .openAPI(
                summary: "Accept/reject assignment",
                description: "Satu tombol accept atau reject untuk SELURUH assignment milik participant tersebut sekaligus. Reject tidak membatalkan expense, cuma menandai perlu di-assign ulang.",
                body: .type(RespondToAssignmentRequest.self),
                response: .type(ExpenseMutationResponse.self),
                auth: .bearer()
            )

        routes.put("expenses", ":expenseID", use: edit)
            .openAPI(
                summary: "Edit expense yang sudah final",
                body: .type(EditFinalExpenseRequest.self),
                response: .type(ExpenseDetailResponse.self),
                auth: .bearer()
            )
    }

    private func list(request: Request) async throws -> Page<ExpenseSummaryResponse> {
        let groupID = try request.parameters.require("groupID", as: UUID.self)
        let actorID = try request.auth.require(User.self).requireID()
        let pageRequest = try request.query.decode(PageRequest.self)
        return try await reader.list(groupID: groupID, actorID: actorID, pageRequest: pageRequest, on: request.db)
    }

    private func create(request: Request) async throws -> ExpenseDetailResponse {
        let groupID = try request.parameters.require("groupID", as: UUID.self)
        let actorID = try request.auth.require(User.self).requireID()
        let input = try request.content.decode(CreateExpenseRequest.self)
        let expense = try await creation.create(groupID: groupID, input: input, actorID: actorID, on: request.db)
        return try await reader.detail(expenseID: expense.requireID(), actorID: actorID, on: request.db)
    }

    private func createStandalone(request: Request) async throws -> ExpenseDetailResponse {
        let actorID = try request.auth.require(User.self).requireID()
        let input = try request.content.decode(CreateExpenseRequest.self)
        let expense = try await creation.create(groupID: nil, input: input, actorID: actorID, on: request.db)
        return try await reader.detail(expenseID: expense.requireID(), actorID: actorID, on: request.db)
    }

    private func resolveParticipants(request: Request) async throws -> [ResolvedParticipantResponse] {
        let actorID = try request.auth.require(User.self).requireID()
        let input = try request.content.decode(ResolveParticipantsRequest.self)
        let resolved = try await standalone.resolve(friendEmails: input.friendEmails, actorID: actorID, on: request.db)
        let ids = try resolved.map { try $0.requireID() }
        // Dibaca ulang dengan relasi user supaya nama tampil bisa diisi.
        let loaded = try await Participant.query(on: request.db)
            .filter(\.$id ~~ ids)
            .with(\.$user)
            .all()
        let byID = Dictionary(uniqueKeysWithValues: try loaded.map { (try $0.requireID(), $0) })
        return try ids.compactMap { byID[$0] }.map { try ResolvedParticipantResponse(participant: $0) }
    }

    private func detail(request: Request) async throws -> ExpenseDetailResponse {
        let expenseID = try request.parameters.require("expenseID", as: UUID.self)
        let actorID = try request.auth.require(User.self).requireID()
        return try await reader.detail(expenseID: expenseID, actorID: actorID, on: request.db)
    }

    private func claim(request: Request) async throws -> ExpenseMutationResponse {
        let itemID = try request.parameters.require("itemID", as: UUID.self)
        let actorID = try request.auth.require(User.self).requireID()
        let input = try request.content.decode(ClaimItemRequest.self)
        let expense = try await claims.claim(
            itemID: itemID,
            participantID: input.participantID,
            actorID: actorID,
            on: request.db
        )
        return try .init(
            expenseID: expense.requireID(),
            status: ExpenseStatus(rawValue: expense.status) ?? .pendingClaims,
            finalizedAt: expense.finalizedAt
        )
    }

    private func noItems(request: Request) async throws -> ExpenseMutationResponse {
        let expenseID = try request.parameters.require("expenseID", as: UUID.self)
        let actorID = try request.auth.require(User.self).requireID()
        let expense = try await claims.markNoItems(expenseID: expenseID, actorID: actorID, on: request.db)
        return try .init(
            expenseID: expense.requireID(),
            status: ExpenseStatus(rawValue: expense.status) ?? .pendingClaims,
            finalizedAt: expense.finalizedAt
        )
    }

    private func respond(request: Request) async throws -> ExpenseMutationResponse {
        let expenseID = try request.parameters.require("expenseID", as: UUID.self)
        let participantID = try request.parameters.require("participantID", as: UUID.self)
        let actorID = try request.auth.require(User.self).requireID()
        let input = try request.content.decode(RespondToAssignmentRequest.self)
        let expense = try await claims.respond(
            expenseID: expenseID,
            participantID: participantID,
            decision: input.decision,
            actorID: actorID,
            on: request.db
        )
        return try .init(
            expenseID: expense.requireID(),
            status: ExpenseStatus(rawValue: expense.status) ?? .pendingClaims,
            finalizedAt: expense.finalizedAt
        )
    }

    private func edit(request: Request) async throws -> ExpenseDetailResponse {
        let expenseID = try request.parameters.require("expenseID", as: UUID.self)
        let actorID = try request.auth.require(User.self).requireID()
        let input = try request.content.decode(EditFinalExpenseRequest.self)
        _ = try await editor.edit(expenseID: expenseID, input: input, actorID: actorID, on: request.db)
        return try await reader.detail(expenseID: expenseID, actorID: actorID, on: request.db)
    }
}
