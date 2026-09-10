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

    @Test("Creator can assign items to others; account holders must self-confirm before finalization")
    func creatorCanAssignItemsButAccountHoldersMustConfirm() async throws {
        let app = try await Application.make(.testing)
        defer { Task { try await app.asyncShutdown() } }
        try await configure(app)
        try await app.autoMigrate()

        let suffix = UUID().uuidString.lowercased()
        let alice = User(email: "alice-assign-\(suffix)@test.local", displayName: "Alice", passwordHash: "unused")
        let bob = User(email: "bob-assign-\(suffix)@test.local", displayName: "Bob", passwordHash: "unused")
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

        let group = BillGroup(name: "Assignment Group", createdBy: aliceID)
        try await group.save(on: app.db)
        let groupID = try group.requireID()
        try await GroupMember(groupID: groupID, participantID: aliceParticipantID, role: .admin).save(on: app.db)
        try await GroupMember(groupID: groupID, participantID: bobParticipantID, role: .member).save(on: app.db)
        try await GroupMember(groupID: groupID, participantID: guestID, role: .member).save(on: app.db)

        let creation = ExpenseCreationService()
        let expense = try await creation.create(
            groupID: groupID,
            input: .init(
                title: "Assigned dinner",
                paidByParticipantID: aliceParticipantID,
                participantIDs: [aliceParticipantID, bobParticipantID, guestID],
                items: [
                    .init(name: "Bob's food", quantity: 1, totalPrice: 15_000),
                    .init(name: "Guest's food", quantity: 1, totalPrice: 9_000)
                ],
                discount: nil,
                tax: nil,
                service: nil,
                declaredTotal: 24_000,
                occurredAt: .init(),
                idempotencyKey: "assign-\(suffix)"
            ),
            actorID: aliceID,
            on: app.db
        )
        let expenseID = try expense.requireID()
        let items = try await ExpenseItem.query(on: app.db)
            .filter(\.$expense.$id == expenseID)
            .sort(\.$position, .ascending)
            .all()
        let bobItemID = try items[0].requireID()
        let guestItemID = try items[1].requireID()

        let claimService = ItemClaimService()

        _ = try await claimService.claim(
            itemID: bobItemID,
            participantID: bobParticipantID,
            actorID: aliceID,
            on: app.db
        )

        _ = try await claimService.claim(
            itemID: guestItemID,
            participantID: guestID,
            actorID: aliceID,
            on: app.db
        )

        let bobClaim = try #require(try await ItemClaim.query(on: app.db)
            .filter(\.$item.$id == bobItemID)
            .filter(\.$participant.$id == bobParticipantID)
            .first())
        #expect(bobClaim.$assignedBy.id == aliceID, "assignedBy must record Alice, not be nil, since this was not a self-claim")

        let bobExpenseParticipant = try #require(try await ExpenseParticipant.query(on: app.db)
            .filter(\.$expense.$id == expenseID)
            .filter(\.$participant.$id == bobParticipantID)
            .first())
        #expect(bobExpenseParticipant.hasActed == false, "Bob has not acted himself yet -- being assigned by Alice must not count as his own confirmation")

        let afterAssignment = try await ExpenseFinalizationService().attempt(
            expenseID: expenseID,
            actorID: aliceID,
            on: app.db
        )
        #expect(afterAssignment.status == ExpenseStatus.pendingClaims.rawValue, "expense must stay pendingClaims until Bob confirms his own assignment")

        _ = try await claimService.claim(
            itemID: bobItemID,
            participantID: bobParticipantID,
            actorID: bobID,
            on: app.db
        )
        let bobClaimsAfterConfirm = try await ItemClaim.query(on: app.db)
            .filter(\.$item.$id == bobItemID)
            .filter(\.$participant.$id == bobParticipantID)
            .all()
        #expect(bobClaimsAfterConfirm.count == 1, "confirming an existing assignment must not create a duplicate claim row")

        let bobExpenseParticipantAfterConfirm = try #require(try await ExpenseParticipant.query(on: app.db)
            .filter(\.$expense.$id == expenseID)
            .filter(\.$participant.$id == bobParticipantID)
            .first())
        #expect(bobExpenseParticipantAfterConfirm.hasActed == true, "Bob's own confirmation must set his own hasActed")

        let finalized = try await ExpenseFinalizationService().attempt(
            expenseID: expenseID,
            actorID: bobID,
            on: app.db
        )
        #expect(finalized.status == ExpenseStatus.final.rawValue, "expense should finalize now that everyone has acted")
    }

    @Test("respond() lets an assigned account holder accept or reject their whole assignment in one call")
    func respondAcceptsOrRejectsWholeAssignment() async throws {
        let app = try await Application.make(.testing)
        defer { Task { try await app.asyncShutdown() } }
        try await configure(app)
        try await app.autoMigrate()

        let suffix = UUID().uuidString.lowercased()
        let alice = User(email: "alice-respond-\(suffix)@test.local", displayName: "Alice", passwordHash: "unused")
        let bob = User(email: "bob-respond-\(suffix)@test.local", displayName: "Bob", passwordHash: "unused")
        let carol = User(email: "carol-respond-\(suffix)@test.local", displayName: "Carol", passwordHash: "unused")
        try await alice.save(on: app.db)
        try await bob.save(on: app.db)
        try await carol.save(on: app.db)
        let aliceID = try alice.requireID()
        let bobID = try bob.requireID()
        let carolID = try carol.requireID()
        let aliceParticipant = Participant(userID: aliceID, createdBy: aliceID)
        let bobParticipant = Participant(userID: bobID, createdBy: bobID)
        let carolParticipant = Participant(userID: carolID, createdBy: carolID)
        try await aliceParticipant.save(on: app.db)
        try await bobParticipant.save(on: app.db)
        try await carolParticipant.save(on: app.db)
        let aliceParticipantID = try aliceParticipant.requireID()
        let bobParticipantID = try bobParticipant.requireID()
        let carolParticipantID = try carolParticipant.requireID()

        let group = BillGroup(name: "Respond Group", createdBy: aliceID)
        try await group.save(on: app.db)
        let groupID = try group.requireID()
        try await GroupMember(groupID: groupID, participantID: aliceParticipantID, role: .admin).save(on: app.db)
        try await GroupMember(groupID: groupID, participantID: bobParticipantID, role: .member).save(on: app.db)
        try await GroupMember(groupID: groupID, participantID: carolParticipantID, role: .member).save(on: app.db)

        let creation = ExpenseCreationService()
        let expense = try await creation.create(
            groupID: groupID,
            input: .init(
                title: "Respond dinner",
                paidByParticipantID: aliceParticipantID,
                participantIDs: [aliceParticipantID, bobParticipantID, carolParticipantID],
                items: [
                    .init(name: "Bob's food", quantity: 1, totalPrice: 15_000),
                    .init(name: "Carol's food", quantity: 1, totalPrice: 9_000)
                ],
                discount: nil,
                tax: nil,
                service: nil,
                declaredTotal: 24_000,
                occurredAt: .init(),
                idempotencyKey: "respond-\(suffix)"
            ),
            actorID: aliceID,
            on: app.db
        )
        let expenseID = try expense.requireID()
        let items = try await ExpenseItem.query(on: app.db)
            .filter(\.$expense.$id == expenseID)
            .sort(\.$position, .ascending)
            .all()
        let bobItemID = try items[0].requireID()
        let carolItemID = try items[1].requireID()

        let claimService = ItemClaimService()

        _ = try await claimService.claim(itemID: bobItemID, participantID: bobParticipantID, actorID: aliceID, on: app.db)
        _ = try await claimService.claim(itemID: carolItemID, participantID: carolParticipantID, actorID: aliceID, on: app.db)

        _ = try await claimService.respond(expenseID: expenseID, participantID: bobParticipantID, decision: .accept, actorID: bobID, on: app.db)
        let bobRow = try #require(try await ExpenseParticipant.query(on: app.db)
            .filter(\.$expense.$id == expenseID)
            .filter(\.$participant.$id == bobParticipantID)
            .first())
        #expect(bobRow.hasActed == true, "accept must set hasActed")
        #expect(bobRow.rejectedAt == nil, "accept must not leave a rejection mark")

        _ = try await claimService.respond(expenseID: expenseID, participantID: carolParticipantID, decision: .reject, actorID: carolID, on: app.db)
        let carolRow = try #require(try await ExpenseParticipant.query(on: app.db)
            .filter(\.$expense.$id == expenseID)
            .filter(\.$participant.$id == carolParticipantID)
            .first())
        #expect(carolRow.hasActed == false, "reject must not count as acting")
        #expect(carolRow.rejectedAt != nil, "reject must be recorded so the creator sees it")

        let carolClaimStillExists = try await ItemClaim.query(on: app.db)
            .filter(\.$item.$id == carolItemID)
            .filter(\.$participant.$id == carolParticipantID)
            .first()
        #expect(carolClaimStillExists != nil, "rejecting must not delete the assignment -- the creator re-assigns manually")

        let attempt = try await ExpenseFinalizationService().attempt(expenseID: expenseID, actorID: aliceID, on: app.db)
        #expect(attempt.status == ExpenseStatus.pendingClaims.rawValue, "a rejection must keep the expense from finalizing until the creator resolves it")

        await #expect(throws: (any Error).self) {
            _ = try await claimService.respond(expenseID: expenseID, participantID: bobParticipantID, decision: .accept, actorID: carolID, on: app.db)
        }
    }

    @Test("Admin can remove a pending invite, pending members are visible in detail, non-admin is forbidden")
    func removeMemberFlow() async throws {
        let app = try await Application.make(.testing)
        defer { Task { try await app.asyncShutdown() } }
        try await configure(app)
        try await app.autoMigrate()

        let suffix = UUID().uuidString.lowercased()
        let alice = User(email: "alice-\(suffix)@test.local", displayName: "Alice", passwordHash: "unused")
        let bob = User(email: "bob-\(suffix)@test.local", displayName: "Bob", passwordHash: "unused")
        let carol = User(email: "carol-\(suffix)@test.local", displayName: "Carol", passwordHash: "unused")
        try await alice.save(on: app.db)
        try await bob.save(on: app.db)
        try await carol.save(on: app.db)
        let aliceID = try alice.requireID()
        let bobID = try bob.requireID()
        let carolID = try carol.requireID()

        let service = GroupService()
        let friendship = FriendshipService()
        let friendshipRequest = try await friendship.sendRequest(from: aliceID, toEmail: bob.email, on: app.db)
        _ = try await friendship.transition(friendshipID: friendshipRequest.requireID(), actorID: bobID, to: .accepted, on: app.db)

        let group = try await service.create(name: "Test Group \(suffix)", creatorID: aliceID, on: app.db)
        let groupID = try group.requireID()

        let bobMembership = try await service.addAccountMember(groupID: groupID, email: bob.email, actorID: aliceID, on: app.db)
        let bobMembershipID = try bobMembership.requireID()
        #expect(bobMembership.status == GroupMemberStatus.pending.rawValue)

        let detailBeforeAccept = try await service.detail(groupID: groupID, actorID: aliceID, on: app.db)
        #expect(detailBeforeAccept.1.contains { $0.id == bobMembershipID }, "pending members must be visible in group detail")

        await #expect(throws: (any Error).self) {
            _ = try await service.removeMember(groupID: groupID, membershipID: bobMembershipID, actorID: carolID, on: app.db)
        }
        let stillExistsAfterForbidden = try await GroupMember.find(bobMembershipID, on: app.db)
        #expect(stillExistsAfterForbidden != nil, "a non-admin's failed removal must not delete the membership")

        try await service.removeMember(groupID: groupID, membershipID: bobMembershipID, actorID: aliceID, on: app.db)
        let removedPending = try await GroupMember.find(bobMembershipID, on: app.db)
        #expect(removedPending == nil, "admin must be able to cancel a pending invite")

        let carolGuest = try await service.addGuest(groupID: groupID, name: "Carol Guest", actorID: aliceID, on: app.db)
        let carolMembershipID = try carolGuest.requireID()
        #expect(carolGuest.status == GroupMemberStatus.accepted.rawValue)

        try await service.removeMember(groupID: groupID, membershipID: carolMembershipID, actorID: aliceID, on: app.db)
        let removedAccepted = try await GroupMember.find(carolMembershipID, on: app.db)
        #expect(removedAccepted == nil, "admin must also be able to remove an accepted member")

        await #expect(throws: (any Error).self) {
            _ = try await service.removeMember(groupID: groupID, membershipID: UUID(), actorID: aliceID, on: app.db)
        }
    }

    @Test("Bill lepas dibuat tanpa grup, hanya pesertanya yang bisa membukanya")
    func standaloneExpenseFlow() async throws {
        let app = try await Application.make(.testing)
        defer { Task { try await app.asyncShutdown() } }
        try await configure(app)
        try await app.autoMigrate()

        let suffix = UUID().uuidString.lowercased()
        let alice = User(email: "solo-alice-\(suffix)@test.local", displayName: "Alice", passwordHash: "unused")
        let bob = User(email: "solo-bob-\(suffix)@test.local", displayName: "Bob", passwordHash: "unused")
        let carol = User(email: "solo-carol-\(suffix)@test.local", displayName: "Carol", passwordHash: "unused")
        try await alice.save(on: app.db)
        try await bob.save(on: app.db)
        try await carol.save(on: app.db)
        let aliceID = try alice.requireID()
        let bobID = try bob.requireID()
        let carolID = try carol.requireID()

        let aliceParticipant = Participant(userID: aliceID, createdBy: aliceID)
        let bobParticipant = Participant(userID: bobID, createdBy: bobID)
        let carolParticipant = Participant(userID: carolID, createdBy: carolID)
        try await aliceParticipant.save(on: app.db)
        try await bobParticipant.save(on: app.db)
        try await carolParticipant.save(on: app.db)
        let aliceParticipantID = try aliceParticipant.requireID()
        let bobParticipantID = try bobParticipant.requireID()
        let carolParticipantID = try carolParticipant.requireID()

        // Alice berteman dengan Bob, tapi tidak dengan Carol.
        let friendshipService = FriendshipService()
        try await Friendship(
            requesterID: aliceID,
            addresseeID: bobID,
            pairKey: friendshipService.pairKey(aliceID, bobID),
            status: .accepted
        ).save(on: app.db)

        // UUID guest dibuat di sisi klien; barisnya baru lahir saat expense disimpan.
        let guestID = UUID()
        #expect(try await Participant.find(guestID, on: app.db) == nil)

        let creation = ExpenseCreationService()
        let expense = try await creation.create(
            groupID: nil,
            input: .init(
                title: "Bill lepas",
                paidByParticipantID: aliceParticipantID,
                participantIDs: [aliceParticipantID, bobParticipantID, guestID],
                guests: [.init(id: guestID, name: "Tamu Mampir")],
                items: [.init(name: "Nasi goreng", quantity: 1, totalPrice: 30_000)],
                discount: nil,
                tax: nil,
                service: nil,
                declaredTotal: 30_000,
                occurredAt: .init(),
                idempotencyKey: "standalone-\(suffix)"
            ),
            actorID: aliceID,
            on: app.db
        )
        let expenseID = try expense.requireID()

        #expect(expense.$group.id == nil, "bill lepas tidak boleh menempel pada grup mana pun")
        let createdGuest = try await Participant.find(guestID, on: app.db)
        #expect(createdGuest?.guestName == "Tamu Mampir", "guest harus dibuat dengan UUID kiriman klien")

        let reader = ExpenseReadService()
        let aliceView = try await reader.detail(expenseID: expenseID, actorID: aliceID, on: app.db)
        #expect(aliceView.groupID == nil)
        #expect(aliceView.participants.count == 3)
        _ = try await reader.detail(expenseID: expenseID, actorID: bobID, on: app.db)

        // Carol bukan peserta dan tidak punya grup penampung, jadi tidak boleh melihat.
        await #expect(throws: (any Error).self) {
            _ = try await reader.detail(expenseID: expenseID, actorID: carolID, on: app.db)
        }

        // Bill lepas butuh minimal dua peserta.
        await #expect(throws: (any Error).self) {
            _ = try await creation.create(
                groupID: nil,
                input: .init(
                    title: "Sendirian",
                    paidByParticipantID: aliceParticipantID,
                    participantIDs: [aliceParticipantID],
                    items: [.init(name: "Kopi", quantity: 1, totalPrice: 10_000)],
                    discount: nil,
                    tax: nil,
                    service: nil,
                    declaredTotal: 10_000,
                    occurredAt: .init(),
                    idempotencyKey: "standalone-solo-\(suffix)"
                ),
                actorID: aliceID,
                on: app.db
            )
        }

        // Menyeret orang yang bukan teman harus ditolak.
        await #expect(throws: (any Error).self) {
            _ = try await creation.create(
                groupID: nil,
                input: .init(
                    title: "Orang asing",
                    paidByParticipantID: aliceParticipantID,
                    participantIDs: [aliceParticipantID, carolParticipantID],
                    items: [.init(name: "Teh", quantity: 1, totalPrice: 5_000)],
                    discount: nil,
                    tax: nil,
                    service: nil,
                    declaredTotal: 5_000,
                    occurredAt: .init(),
                    idempotencyKey: "standalone-stranger-\(suffix)"
                ),
                actorID: aliceID,
                on: app.db
            )
        }
    }
}
