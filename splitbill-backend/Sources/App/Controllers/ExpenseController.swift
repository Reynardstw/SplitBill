import Fluent
import Vapor

struct ExpenseController: RouteCollection, Sendable {
    private let creation = ExpenseCreationService()
    private let claims = ItemClaimService()
    private let reader = ExpenseReadService()
    private let editor = FinalExpenseEditService()

    func boot(routes: any RoutesBuilder) throws {
        routes.post("groups", ":groupID", "expenses", use: create)
        routes.get("groups", ":groupID", "expenses", use: list)
        routes.get("expenses", ":expenseID", use: detail)
        routes.post("expense-items", ":itemID", "claims", use: claim)
        routes.post("expenses", ":expenseID", "no-items", use: noItems)
        routes.post("expenses", ":expenseID", "participants", ":participantID", "respond", use: respond)
        routes.put("expenses", ":expenseID", use: edit)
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
