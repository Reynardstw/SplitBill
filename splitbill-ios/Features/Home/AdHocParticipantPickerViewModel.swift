import Foundation
import Observation

@MainActor
@Observable
final class AdHocParticipantPickerViewModel {
    private(set) var groupsForPicker: [GroupSummary] = []
    private(set) var isLoadingGroups = false
    private(set) var friendships: [Friendship] = []
    private(set) var isLoadingFriends = false
    private(set) var isSendingFriendRequest = false
    private(set) var isCreatingGroup = false
    var pickerErrorMessage: String?

    private(set) var selectedGroupIDs: Set<UUID> = []

    private(set) var selectedFriendshipIDs: Set<UUID> = []

    private(set) var guestNames: [String] = []

    private let groupClient: any GroupClient
    private let friendshipClient: any FriendshipClient

    init(groupClient: any GroupClient, friendshipClient: any FriendshipClient) {
        self.groupClient = groupClient
        self.friendshipClient = friendshipClient
    }

    var acceptedFriendships: [Friendship] {
        friendships.filter { $0.status == .accepted }
    }

    var hasSelection: Bool {
        !selectedGroupIDs.isEmpty || !selectedFriendshipIDs.isEmpty || !guestNames.isEmpty
    }

    func loadGroupsForPicker() async {
        isLoadingGroups = true
        pickerErrorMessage = nil
        defer { isLoadingGroups = false }
        do {
            groupsForPicker = try await groupClient.groups()
        } catch {
            pickerErrorMessage = error.localizedDescription
        }
    }

    func loadFriendships() async {
        isLoadingFriends = true
        pickerErrorMessage = nil
        defer { isLoadingFriends = false }
        do {
            friendships = try await friendshipClient.friendships()
        } catch {
            pickerErrorMessage = error.localizedDescription
        }
    }

    func toggleGroup(_ group: GroupSummary) {
        if selectedGroupIDs.contains(group.id) {
            selectedGroupIDs.remove(group.id)
        } else {
            selectedGroupIDs.insert(group.id)
        }
    }

    func toggleFriend(_ friendship: Friendship) {
        if selectedFriendshipIDs.contains(friendship.id) {
            selectedFriendshipIDs.remove(friendship.id)
        } else {
            selectedFriendshipIDs.insert(friendship.id)
        }
    }

    func addGuest(named rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        guestNames.append(name)
    }

    func removeGuest(at offsets: IndexSet) {
        guestNames.remove(atOffsets: offsets)
    }

    func sendFriendRequest(email rawEmail: String) async -> Bool {
        let email = rawEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard email.contains("@") else {
            pickerErrorMessage = "Masukkan email yang valid."
            return false
        }
        isSendingFriendRequest = true
        pickerErrorMessage = nil
        defer { isSendingFriendRequest = false }
        do {
            _ = try await friendshipClient.sendRequest(email: email)
            friendships = try await friendshipClient.friendships()
            return true
        } catch {
            pickerErrorMessage = error.localizedDescription
            return false
        }
    }

    func createStandaloneGroup(name rawName: String) async -> Bool {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            pickerErrorMessage = "Masukkan nama grup."
            return false
        }
        isCreatingGroup = true
        pickerErrorMessage = nil
        defer { isCreatingGroup = false }
        do {
            let group = try await groupClient.createGroup(name: name)
            groupsForPicker = try await groupClient.groups()
            selectedGroupIDs.insert(group.id)
            return true
        } catch {
            pickerErrorMessage = error.localizedDescription
            return false
        }
    }

    func buildDraft() -> (draft: AdHocParticipantDraft, previewNames: [String]) {
        let selectedGroups = groupsForPicker.filter { selectedGroupIDs.contains($0.id) }
        let selectedFriends = friendships.filter { selectedFriendshipIDs.contains($0.id) }
        let draft = AdHocParticipantDraft(
            groupIDs: selectedGroupIDs,
            friendEmails: Set(selectedFriends.map { $0.user.email }),
            guestNames: guestNames
        )
        let previewNames = selectedGroups.map { "Grup: \($0.name)" }
            + selectedFriends.map(\.user.displayName)
            + guestNames
        return (draft, previewNames)
    }
}
