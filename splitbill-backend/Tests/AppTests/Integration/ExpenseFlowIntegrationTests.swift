@testable import App
import Fluent
import Foundation
import Testing
import Vapor
import VaporTesting

private let integrationTestsEnabled = ProcessInfo.processInfo.environment["RUN_INTEGRATION_TESTS"] == "1"

@Suite("PostgreSQL expense flow", .serialized, .enabled(if: integrationTestsEnabled))
struct ExpenseFlowIntegrationTests {
    @Test("Claim finalization is atomic, confirmed history survives edit, timeout and guest tokens work")
    func completeExpenseFlow() async throws {
        let app = try await Application.make(.testing)
        defer { Task { try await app.asyncShutdown() } }
        try await configure(app)
        try await app.autoMigrate()

        let suffix = UUID().uuidString.lowercased()
        try await app.testing().test(
            .POST,
            "/api/v1/auth/register",
            beforeRequest: { request in
                try request.content.encode(
                    RegisterRequest(
                        email: "dto-\(suffix)@test.local",
                        password: "integration-password",
                        displayName: "DTO Check"
                    )
                )
            },
            afterResponse: { response in
                #expect(response.status == .ok)
                #expect(!response.body.string.contains("password_hash"))
                #expect(!response.body.string.contains("passwordHash"))
                _ = try response.content.decode(AuthResponse.self)
            }
        )
        let alice = User(email: "alice-\(suffix)@test.local", displayName: "Alice", passwordHash: "unused")
        let bob = User(email: "bob-\(suffix)@test.local", displayName: "Bob", passwordHash: "unused")
        try await alice.save(on: app.db)
        try await bob.save(on: app.db)
        let aliceID = try alice.requireID()
        let bobID = try bob.requireID()
        let aliceParticipant = Participant(userID: aliceID, createdBy: aliceID)
        let bobParticipant = Participant(userID: bobID, createdBy: bobID)
        let guest = Participant(guestName: "Guest", createdBy: aliceID)
        try await aliceParticipant.save(on: app.db)
        try await bobParticipant.save(on: app.db)
        try await guest.save(on: app.db)
        let aliceParticipantID = try aliceParticipant.requireID()
        let bobParticipantID = try bobParticipant.requireID()
        let guestID = try guest.requireID()

        let group = BillGroup(name: "Integration Group", createdBy: aliceID)
        try await group.save(on: app.db)
        let groupID = try group.requireID()
        try await GroupMember(groupID: groupID, participantID: aliceParticipantID, role: .admin).save(on: app.db)
        try await GroupMember(groupID: groupID, participantID: bobParticipantID, role: .member).save(on: app.db)
        try await GroupMember(groupID: groupID, participantID: guestID, role: .member).save(on: app.db)

        let creation = ExpenseCreationService()
        let expense = try await creation.create(
            groupID: groupID,
            input: .init(
                title: "Concurrent dinner",
                paidByParticipantID: aliceParticipantID,
                participantIDs: [aliceParticipantID, bobParticipantID],
                items: [.init(name: "Food", quantity: 1, totalPrice: 20_000)],
                discount: nil,
                tax: nil,
                service: nil,
                declaredTotal: 20_000,
                occurredAt: .init(),
                idempotencyKey: "integration-\(suffix)"
            ),
            actorID: aliceID,
            on: app.db
        )
        let expenseID = try expense.requireID()
        let item = try #require(try await ExpenseItem.query(on: app.db).filter(\.$expense.$id == expenseID).first())
        let itemID = try item.requireID()
        let claimService = ItemClaimService()
        async let aliceClaim = claimService.claim(
            itemID: itemID,
            participantID: aliceParticipantID,
            actorID: aliceID,
            on: app.db
        )
        async let bobClaim = claimService.claim(
            itemID: itemID,
            participantID: bobParticipantID,
            actorID: bobID,
            on: app.db
        )
        _ = try await (aliceClaim, bobClaim)

        async let firstRetry = ExpenseFinalizationService().attempt(expenseID: expenseID, actorID: aliceID, on: app.db)
        async let secondRetry = ExpenseFinalizationService().attempt(expenseID: expenseID, actorID: bobID, on: app.db)
        _ = try await (firstRetry, secondRetry)
        let finalized = try #require(try await Expense.find(expenseID, on: app.db))
        #expect(finalized.status == ExpenseStatus.final.rawValue)
        let expensePage = try await ExpenseReadService().list(
            groupID: groupID,
            actorID: aliceID,
            pageRequest: .init(page: 1, per: 20),
            on: app.db
        )
        #expect(expensePage.items.contains(where: { $0.id == expenseID }))
        var settlements = try await Settlement.query(on: app.db).filter(\.$expense.$id == expenseID).all()
        #expect(settlements.count == 1)
        #expect(settlements.first?.amount == 10_000)

        _ = try await FinalExpenseEditService().edit(
            expenseID: expenseID,
            input: .init(
                title: "Pending settlement edit",
                paidByParticipantID: aliceParticipantID,
                participantIDs: [aliceParticipantID, bobParticipantID],
                items: [
                    .init(
                        name: "Food large",
                        quantity: 1,
                        totalPrice: 30_000,
                        claimantIDs: [aliceParticipantID, bobParticipantID]
                    )
                ],
                discount: nil,
                tax: nil,
                service: nil,
                declaredTotal: 30_000,
                occurredAt: .init()
            ),
            actorID: aliceID,
            on: app.db
        )
        settlements = try await Settlement.query(on: app.db).filter(\.$expense.$id == expenseID).all()
        let recalculatedSettlement = try #require(settlements.first)
        #expect(settlements.count == 1)
        #expect(recalculatedSettlement.amount == 15_000)
        #expect(try await SettlementAdjustment.query(on: app.db).filter(\.$expense.$id == expenseID).count() == 0)

        let settlementService = SettlementService()
        _ = try await settlementService.markTransferred(
            settlementID: recalculatedSettlement.requireID(),
            actorID: bobID,
            on: app.db
        )
        _ = try await settlementService.confirmReceived(
            settlementID: recalculatedSettlement.requireID(),
            actorID: aliceID,
            on: app.db
        )

        _ = try await FinalExpenseEditService().edit(
            expenseID: expenseID,
            input: .init(
                title: "Concurrent dinner edited",
                paidByParticipantID: aliceParticipantID,
                participantIDs: [aliceParticipantID, bobParticipantID],
                items: [
                    .init(
                        name: "Food jumbo",
                        quantity: 1,
                        totalPrice: 40_000,
                        claimantIDs: [aliceParticipantID, bobParticipantID]
                    )
                ],
                discount: nil,
                tax: nil,
                service: nil,
                declaredTotal: 40_000,
                occurredAt: .init()
            ),
            actorID: aliceID,
            on: app.db
        )
        settlements = try await Settlement.query(on: app.db).filter(\.$expense.$id == expenseID).all()
        let unchanged = try #require(settlements.first)
        #expect(settlements.count == 1)
        #expect(unchanged.status == SettlementStatus.confirmed.rawValue)
        #expect(unchanged.amount == 15_000)
        let adjustments = try await SettlementAdjustment.query(on: app.db).filter(\.$expense.$id == expenseID).all()
        #expect(adjustments.count == 1)
        #expect(adjustments.first?.amount == 5_000)

        let timeoutExpense = try await creation.create(
            groupID: groupID,
            input: .init(
                title: "Timeout dinner",
                paidByParticipantID: aliceParticipantID,
                participantIDs: [aliceParticipantID, bobParticipantID, guestID],
                items: [.init(name: "Shared food", quantity: 1, totalPrice: 12_000)],
                discount: nil,
                tax: nil,
                service: nil,
                declaredTotal: 12_000,
                occurredAt: .init(),
                idempotencyKey: "timeout-\(suffix)"
            ),
            actorID: aliceID,
            on: app.db
        )
        timeoutExpense.claimTimeoutAt = Date().addingTimeInterval(-1)
        try await timeoutExpense.update(on: app.db)
        _ = try await ExpenseFinalizationService().attempt(
            expenseID: timeoutExpense.requireID(),
            now: .init(),
            actorID: nil,
            on: app.db
        )
        let timeoutItems = try await ExpenseItem.query(on: app.db)
            .filter(\.$expense.$id == timeoutExpense.requireID())
            .all()
        let timeoutClaims = try await ItemClaim.query(on: app.db)
            .filter(\.$item.$id ~~ timeoutItems.map { try $0.requireID() })
            .all()
        #expect(timeoutClaims.count == 3)

        let guestReports = GuestReportService()
        let valid = try await guestReports.createToken(
            expenseID: timeoutExpense.requireID(),
            participantID: guestID,
            expiresInDays: 1,
            actorID: aliceID,
            on: app.db
        )
        let report = try await guestReports.report(opaqueToken: valid.1, on: app.db)
        #expect(report.guestParticipantID == guestID)
        try await guestReports.revoke(tokenID: valid.0.requireID(), actorID: aliceID, on: app.db)
        await #expect(throws: APIError.self) {
            _ = try await guestReports.report(opaqueToken: valid.1, on: app.db)
        }

        let expired = try await guestReports.createToken(
            expenseID: timeoutExpense.requireID(),
            participantID: guestID,
            expiresInDays: 1,
            actorID: aliceID,
            on: app.db
        )
        expired.0.expiresAt = Date().addingTimeInterval(-1)
        try await expired.0.update(on: app.db)
        await #expect(throws: APIError.self) {
            _ = try await guestReports.report(opaqueToken: expired.1, on: app.db)
        }
    }
}
