import Foundation
import Observation

@MainActor
@Observable
final class GroupDetailViewModel {
    private(set) var group: GroupDetail?
    private(set) var expenses: [ExpenseSummary] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private(set) var friendships: [Friendship] = []
    private(set) var isLoadingFriends = false
    var friendEmail = ""
    var guestName = ""
    var isAddingFriend = false

    let groupID: UUID
    let currentUserID: UUID?
    private let client: any GroupClient
    private let expenseClient: any ExpenseClient
    private let friendshipClient: any FriendshipClient
    private(set) var isRemovingMember = false

    init(
        groupID: UUID,
        currentUserID: UUID?,
        client: any GroupClient,
        expenseClient: any ExpenseClient,
        friendshipClient: any FriendshipClient
    ) {
        self.groupID = groupID
        self.currentUserID = currentUserID
        self.client = client
        self.expenseClient = expenseClient
        self.friendshipClient = friendshipClient
    }

    var isCurrentUserAdmin: Bool {
        guard let currentUserID, let group else { return false }
        return group.createdBy == currentUserID
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            async let groupRequest = client.group(id: groupID)
            async let expensesRequest = expenseClient.expenses(groupID: groupID)
            group = try await groupRequest
            expenses = try await expensesRequest
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadFriendshipsIfNeeded() async {
        guard friendships.isEmpty else { return }
        await loadFriendships()
    }

    private func loadFriendships() async {
        isLoadingFriends = true
        defer { isLoadingFriends = false }
        do {
            friendships = try await friendshipClient.friendships()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var existingMemberEmails: Set<String> {
        Set((group?.members ?? []).compactMap { $0.user?.email.lowercased() })
    }

    var friendSections: [(letter: String, friendships: [Friendship])] {
        let eligible = friendships.filter {
            $0.status == .accepted && !existingMemberEmails.contains($0.user.email.lowercased())
        }
        let grouped = Dictionary(grouping: eligible) { friendship -> String in
            String(friendship.user.displayName.prefix(1)).uppercased()
        }
        return grouped.keys.sorted().map { letter in
            (letter, grouped[letter]!.sorted { $0.user.displayName < $1.user.displayName })
        }
    }

    func addFriend(email: String) async -> Bool {
        isAddingFriend = true
        defer { isAddingFriend = false }
        do {
            _ = try await client.addMember(groupID: groupID, email: email)
            group = try await client.group(id: groupID)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func addFriend() async -> Bool {
        guard friendEmail.contains("@") else { return false }
        let success = await addFriend(email: friendEmail)
        if success { friendEmail = "" }
        return success
    }

    func addGuest() async -> Bool {
        let name = guestName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return false }
        do {
            _ = try await client.addGuest(groupID: groupID, name: name)
            guestName = ""
            group = try await client.group(id: groupID)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func removeMember(membershipID: UUID) async {
        isRemovingMember = true
        defer { isRemovingMember = false }
        do {
            try await client.removeMember(groupID: groupID, membershipID: membershipID)
            group = try await client.group(id: groupID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
