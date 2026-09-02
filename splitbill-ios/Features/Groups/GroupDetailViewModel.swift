import Foundation
import Observation

@MainActor
@Observable
final class GroupDetailViewModel {
    private(set) var group: GroupDetail?
    private(set) var expenses: [ExpenseSummary] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    var friendEmail = ""
    var guestName = ""

    let groupID: UUID
    private let client: any GroupClient
    private let expenseClient: any ExpenseClient

    init(groupID: UUID, client: any GroupClient, expenseClient: any ExpenseClient) {
        self.groupID = groupID
        self.client = client
        self.expenseClient = expenseClient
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

    func addFriend() async -> Bool {
        guard friendEmail.contains("@") else { return false }
        do {
            _ = try await client.addMember(groupID: groupID, email: friendEmail)
            friendEmail = ""
            group = try await client.group(id: groupID)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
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
}
