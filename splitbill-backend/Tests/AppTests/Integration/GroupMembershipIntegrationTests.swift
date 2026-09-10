@testable import App
import Fluent
import Foundation
import Testing
import Vapor
import VaporTesting

private let integrationTestsEnabled = ProcessInfo.processInfo.environment["RUN_INTEGRATION_TESTS"] == "1"

@Suite("PostgreSQL group membership", .serialized, .enabled(if: integrationTestsEnabled))
struct GroupMembershipIntegrationTests {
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
}
