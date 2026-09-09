import Foundation
import Observation

@MainActor
@Observable
final class GroupsViewModel {
    private(set) var groups: [GroupSummary] = []
    private(set) var invitations: [GroupInvitation] = []
    private(set) var isLoading = false
    private(set) var isRespondingToInvitation = false
    private(set) var errorMessage: String?
    var newGroupName = ""

    private let client: any GroupClient

    init(client: any GroupClient) {
        self.client = client
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            async let groupsRequest = client.groups()
            async let invitationsRequest = client.pendingGroupInvitations()
            groups = try await groupsRequest
            invitations = try await invitationsRequest
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func acceptInvitation(_ invitation: GroupInvitation) async {
        isRespondingToInvitation = true
        defer { isRespondingToInvitation = false }
        do {
            _ = try await client.acceptGroupInvitation(membershipID: invitation.membershipID)
            invitations.removeAll { $0.id == invitation.id }
            groups = try await client.groups()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func rejectInvitation(_ invitation: GroupInvitation) async {
        isRespondingToInvitation = true
        defer { isRespondingToInvitation = false }
        do {
            try await client.rejectGroupInvitation(membershipID: invitation.membershipID)
            invitations.removeAll { $0.id == invitation.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func createGroup() async -> Bool {
        let name = newGroupName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count >= 2 else { return false }
        isLoading = true
        defer { isLoading = false }
        do {
            _ = try await client.createGroup(name: name)
            newGroupName = ""
            groups = try await client.groups()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func leave(_ group: GroupSummary) async {
        errorMessage = nil
        do {
            try await client.leaveGroup(groupID: group.id)
            groups.removeAll { $0.id == group.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
