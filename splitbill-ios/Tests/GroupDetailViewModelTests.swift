@testable import SplitBill
import Foundation
import Testing

@MainActor
@Suite("Group detail view model")
struct GroupDetailViewModelTests {
    @Test("isCurrentUserAdmin is true when currentUserID matches group creator")
    func adminWhenCreatorMatches() async {
        let adminID = UUID()
        let group = makeGroup(createdBy: adminID)
        let model = GroupDetailViewModel(
            groupID: group.id,
            currentUserID: adminID,
            client: StubGroupClient(groupResult: .success(group)),
            expenseClient: StubExpenseClient(),
            friendshipClient: StubFriendshipClient()
        )

        await model.load()

        #expect(model.isCurrentUserAdmin)
    }

    @Test("isCurrentUserAdmin is false when currentUserID does not match group creator")
    func notAdminWhenCreatorDiffers() async {
        let group = makeGroup(createdBy: UUID())
        let model = GroupDetailViewModel(
            groupID: group.id,
            currentUserID: UUID(),
            client: StubGroupClient(groupResult: .success(group)),
            expenseClient: StubExpenseClient(),
            friendshipClient: StubFriendshipClient()
        )

        await model.load()

        #expect(!model.isCurrentUserAdmin)
    }

    @Test("isCurrentUserAdmin is false when currentUserID is nil")
    func notAdminWhenCurrentUserIsNil() async {
        let group = makeGroup(createdBy: UUID())
        let model = GroupDetailViewModel(
            groupID: group.id,
            currentUserID: nil,
            client: StubGroupClient(groupResult: .success(group)),
            expenseClient: StubExpenseClient(),
            friendshipClient: StubFriendshipClient()
        )

        await model.load()

        #expect(!model.isCurrentUserAdmin)
    }

    @Test("removeMember reloads the group on success")
    func removeMemberSuccess() async {
        let adminID = UUID()
        let membershipID = UUID()
        let initialGroup = makeGroup(createdBy: adminID)
        let reloadedGroup = makeGroup(id: initialGroup.id, createdBy: adminID, members: [])
        let client = StubGroupClient(groupResult: .success(initialGroup))
        let model = GroupDetailViewModel(
            groupID: initialGroup.id,
            currentUserID: adminID,
            client: client,
            expenseClient: StubExpenseClient(),
            friendshipClient: StubFriendshipClient()
        )
        await model.load()
        client.groupResult = .success(reloadedGroup)

        await model.removeMember(membershipID: membershipID)

        #expect(client.removedMembershipIDs == [membershipID])
        #expect(model.group == reloadedGroup)
        #expect(model.errorMessage == nil)
    }

    @Test("removeMember exposes an error when the client throws")
    func removeMemberFailure() async {
        let adminID = UUID()
        let group = makeGroup(createdBy: adminID)
        let client = StubGroupClient(groupResult: .success(group))
        client.removeMemberError = .invalidResponse
        let model = GroupDetailViewModel(
            groupID: group.id,
            currentUserID: adminID,
            client: client,
            expenseClient: StubExpenseClient(),
            friendshipClient: StubFriendshipClient()
        )
        await model.load()

        await model.removeMember(membershipID: UUID())

        #expect(model.errorMessage == APIError.invalidResponse.localizedDescription)
        #expect(model.group == group)
    }
}

private func makeGroup(
    id: UUID = UUID(),
    createdBy: UUID,
    members: [GroupParticipant] = []
) -> GroupDetail {
    .init(id: id, name: "Test Group", createdBy: createdBy, createdAt: nil, members: members)
}

private final class StubGroupClient: GroupClient, @unchecked Sendable {
    var groupResult: Result<GroupDetail, APIError>
    var removeMemberError: APIError?
    private(set) var removedMembershipIDs: [UUID] = []

    init(groupResult: Result<GroupDetail, APIError>) {
        self.groupResult = groupResult
    }

    func groups() async throws -> [GroupSummary] { [] }
    func createGroup(name: String) async throws -> GroupDetail { try groupResult.get() }
    func group(id: UUID) async throws -> GroupDetail { try groupResult.get() }
    func addMember(groupID: UUID, email: String) async throws -> GroupParticipant { throw APIError.invalidResponse }
    func addGuest(groupID: UUID, name: String) async throws -> GroupParticipant { throw APIError.invalidResponse }
    func leaveGroup(groupID: UUID) async throws { throw APIError.invalidResponse }
    func pendingGroupInvitations() async throws -> [GroupInvitation] { [] }
    func acceptGroupInvitation(membershipID: UUID) async throws -> GroupDetail { throw APIError.invalidResponse }
    func rejectGroupInvitation(membershipID: UUID) async throws { throw APIError.invalidResponse }
    func removeMember(groupID: UUID, membershipID: UUID) async throws {
        if let removeMemberError { throw removeMemberError }
        removedMembershipIDs.append(membershipID)
    }
}

private struct StubExpenseClient: ExpenseClient {
    func create(groupID: UUID?, request: CreateExpenseRequest) async throws -> ExpenseDetail { throw APIError.invalidResponse }
    func resolveParticipants(friendEmails: [String]) async throws -> [ResolvedParticipant] { [] }
    func expenses(groupID: UUID) async throws -> [ExpenseSummary] { [] }
    func expense(id: UUID) async throws -> ExpenseDetail { throw APIError.invalidResponse }
    func claim(itemID: UUID, participantID: UUID) async throws -> ExpenseMutationResponse { throw APIError.invalidResponse }
    func markNoItems(expenseID: UUID) async throws -> ExpenseMutationResponse { throw APIError.invalidResponse }
    func respond(expenseID: UUID, participantID: UUID, decision: AssignmentDecision) async throws -> ExpenseMutationResponse { throw APIError.invalidResponse }
    func markTransferred(settlementID: UUID, adjustment: Bool) async throws -> SettlementActionResponse { throw APIError.invalidResponse }
    func confirmReceived(settlementID: UUID, adjustment: Bool) async throws -> SettlementActionResponse { throw APIError.invalidResponse }
    func createGuestReport(expenseID: UUID, participant: ExpenseParticipant) async throws -> GuestReportLink { throw APIError.invalidResponse }
    func revokeGuestReportToken(id: UUID) async throws { throw APIError.invalidResponse }
}

private struct StubFriendshipClient: FriendshipClient {
    func friendships() async throws -> [Friendship] { [] }
    func sendRequest(email: String) async throws -> Friendship { throw APIError.invalidResponse }
    func accept(id: UUID) async throws -> Friendship { throw APIError.invalidResponse }
    func reject(id: UUID) async throws -> Friendship { throw APIError.invalidResponse }
    func block(id: UUID) async throws -> Friendship { throw APIError.invalidResponse }
    func remove(id: UUID) async throws { throw APIError.invalidResponse }
}
