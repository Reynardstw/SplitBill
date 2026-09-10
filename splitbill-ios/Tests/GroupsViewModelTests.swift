@testable import SplitBill
import Foundation
import Testing

@MainActor
@Suite("Groups view model")
struct GroupsViewModelTests {
    @Test("Load exposes groups returned by a mock client")
    func loadSuccess() async {
        let group = GroupSummary(id: UUID(), name: "Dinner", role: .admin, createdAt: nil)
        let model = GroupsViewModel(client: MockGroupClient(groupsResult: .success([group])))

        await model.load()

        #expect(model.groups == [group])
        #expect(model.errorMessage == nil)
    }

    @Test("Load exposes typed errors")
    func loadError() async {
        let model = GroupsViewModel(client: MockGroupClient(groupsResult: .failure(.invalidResponse)))

        await model.load()

        #expect(model.groups.isEmpty)
        #expect(model.errorMessage == APIError.invalidResponse.localizedDescription)
    }
}

private struct MockGroupClient: GroupClient {
    let groupsResult: Result<[GroupSummary], APIError>

    func groups() async throws -> [GroupSummary] { try groupsResult.get() }
    func createGroup(name: String) async throws -> GroupDetail { throw APIError.invalidResponse }
    func group(id: UUID) async throws -> GroupDetail { throw APIError.invalidResponse }
    func addMember(groupID: UUID, email: String) async throws -> GroupParticipant { throw APIError.invalidResponse }
    func addGuest(groupID: UUID, name: String) async throws -> GroupParticipant { throw APIError.invalidResponse }
    func leaveGroup(groupID: UUID) async throws { throw APIError.invalidResponse }
    func pendingGroupInvitations() async throws -> [GroupInvitation] { [] }
    func acceptGroupInvitation(membershipID: UUID) async throws -> GroupDetail { throw APIError.invalidResponse }
    func rejectGroupInvitation(membershipID: UUID) async throws { throw APIError.invalidResponse }
    func removeMember(groupID: UUID, membershipID: UUID) async throws { throw APIError.invalidResponse }
}
