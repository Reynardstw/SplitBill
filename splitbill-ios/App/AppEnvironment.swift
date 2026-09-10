import Foundation
import SwiftUI

struct AppEnvironment: Sendable {
    let auth: any AuthClient
    let friendships: any FriendshipClient
    let groups: any GroupClient
    let expenses: any ExpenseClient
    let me: any MeClient
    let receiptImporter: any ReceiptImporter

    @MainActor
    static func live(bundle: Bundle = .main) -> AppEnvironment {
        let configured = bundle.object(forInfoDictionaryKey: "SPLITBILL_API_BASE_URL") as? String
        let rawURL = configured ?? "https://splitbill-production-ab40.up.railway.app/api/v1"
        guard let baseURL = URL(string: rawURL.hasSuffix("/") ? rawURL : "\(rawURL)/") else {
            preconditionFailure("SPLITBILL_API_BASE_URL is invalid")
        }
        let api = APIClient(baseURL: baseURL, tokenStore: KeychainTokenStore())
        return .init(
            auth: LiveAuthClient(api: api),
            friendships: LiveFriendshipClient(api: api),
            groups: LiveGroupClient(api: api),
            expenses: LiveExpenseClient(api: api),
            me: LiveMeClient(api: api),
            receiptImporter: VisionReceiptImporter()
        )
    }

    static let preview = AppEnvironment(
        auth: PreviewAuthClient(),
        friendships: PreviewFriendshipClient(),
        groups: PreviewGroupClient(),
        expenses: PreviewExpenseClient(),
        me: PreviewMeClient(),
        receiptImporter: PreviewReceiptImporter()
    )
}

private struct PreviewMeClient: MeClient {
    func recentBills() async throws -> RecentBillsSummary {
        .init(youAreOwedTotal: 0, youOweTotal: 0, bills: [])
    }
}

private struct PreviewReceiptImporter: ReceiptImporter {
    func importReceipt(from pages: [Data]) async throws -> ReceiptDraft { throw ReceiptImportError.noText }
}

private struct PreviewFriendshipClient: FriendshipClient {
    func friendships() async throws -> [Friendship] { [] }
    func sendRequest(email: String) async throws -> Friendship { throw APIError.invalidResponse }
    func accept(id: UUID) async throws -> Friendship { throw APIError.invalidResponse }
    func reject(id: UUID) async throws -> Friendship { throw APIError.invalidResponse }
    func block(id: UUID) async throws -> Friendship { throw APIError.invalidResponse }
    func remove(id: UUID) async throws { throw APIError.invalidResponse }
}

private struct AppEnvironmentKey: EnvironmentKey {
    static let defaultValue = AppEnvironment.preview
}

extension EnvironmentValues {
    var appEnvironment: AppEnvironment {
        get { self[AppEnvironmentKey.self] }
        set { self[AppEnvironmentKey.self] = newValue }
    }
}

private struct PreviewAuthClient: AuthClient {
    func register(email: String, password: String, displayName: String) async throws -> User {
        .init(id: UUID(), email: email, displayName: displayName, createdAt: .init())
    }

    func login(email: String, password: String) async throws -> User {
        .init(id: UUID(), email: email, displayName: "Preview", createdAt: .init())
    }

    func restoreSession() async throws -> User? { nil }
    func logout() async throws {}
}

private struct PreviewGroupClient: GroupClient {
    func groups() async throws -> [GroupSummary] { [] }
    func createGroup(name: String) async throws -> GroupDetail {
        .init(id: UUID(), name: name, createdBy: UUID(), createdAt: .init(), members: [])
    }
    func group(id: UUID) async throws -> GroupDetail {
        .init(id: id, name: "Preview Group", createdBy: UUID(), createdAt: .init(), members: [])
    }
    func addMember(groupID: UUID, email: String) async throws -> GroupParticipant { throw APIError.invalidResponse }
    func addGuest(groupID: UUID, name: String) async throws -> GroupParticipant { throw APIError.invalidResponse }
    func leaveGroup(groupID: UUID) async throws { throw APIError.invalidResponse }
    func pendingGroupInvitations() async throws -> [GroupInvitation] { [] }
    func acceptGroupInvitation(membershipID: UUID) async throws -> GroupDetail { throw APIError.invalidResponse }
    func rejectGroupInvitation(membershipID: UUID) async throws { throw APIError.invalidResponse }
    func removeMember(groupID: UUID, membershipID: UUID) async throws { throw APIError.invalidResponse }
}

private struct PreviewExpenseClient: ExpenseClient {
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
