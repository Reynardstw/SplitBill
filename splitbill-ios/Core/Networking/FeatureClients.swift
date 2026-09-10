import Foundation

protocol AuthClient: Sendable {
    func register(email: String, password: String, displayName: String) async throws -> User
    func login(email: String, password: String) async throws -> User
    func restoreSession() async throws -> User?
    func logout() async throws
}

protocol GroupClient: Sendable {
    func groups() async throws -> [GroupSummary]
    func createGroup(name: String) async throws -> GroupDetail
    func group(id: UUID) async throws -> GroupDetail
    func addMember(groupID: UUID, email: String) async throws -> GroupParticipant
    func addGuest(groupID: UUID, name: String) async throws -> GroupParticipant

    func leaveGroup(groupID: UUID) async throws

    func pendingGroupInvitations() async throws -> [GroupInvitation]
    func acceptGroupInvitation(membershipID: UUID) async throws -> GroupDetail
    func rejectGroupInvitation(membershipID: UUID) async throws

    func removeMember(groupID: UUID, membershipID: UUID) async throws
}

protocol FriendshipClient: Sendable {
    func friendships() async throws -> [Friendship]
    func sendRequest(email: String) async throws -> Friendship
    func accept(id: UUID) async throws -> Friendship
    func reject(id: UUID) async throws -> Friendship
    func block(id: UUID) async throws -> Friendship

    func remove(id: UUID) async throws
}

protocol MeClient: Sendable {
    func recentBills() async throws -> RecentBillsSummary
}

protocol ExpenseClient: Sendable {
    /// `groupID` nil berarti bill lepas -- dikirim ke endpoint tanpa grup.
    func create(groupID: UUID?, request: CreateExpenseRequest) async throws -> ExpenseDetail
    /// Menerjemahkan email teman jadi participant ID asli, dipakai sebelum
    /// layar pembuatan bill lepas dibuka.
    func resolveParticipants(friendEmails: [String]) async throws -> [ResolvedParticipant]
    func expenses(groupID: UUID) async throws -> [ExpenseSummary]
    func expense(id: UUID) async throws -> ExpenseDetail
    func claim(itemID: UUID, participantID: UUID) async throws -> ExpenseMutationResponse
    func markNoItems(expenseID: UUID) async throws -> ExpenseMutationResponse

    func respond(expenseID: UUID, participantID: UUID, decision: AssignmentDecision) async throws -> ExpenseMutationResponse
    func markTransferred(settlementID: UUID, adjustment: Bool) async throws -> SettlementActionResponse
    func confirmReceived(settlementID: UUID, adjustment: Bool) async throws -> SettlementActionResponse
    func createGuestReport(expenseID: UUID, participant: ExpenseParticipant) async throws -> GuestReportLink
    func revokeGuestReportToken(id: UUID) async throws
}

struct LiveAuthClient: AuthClient {
    let api: APIClient

    func register(email: String, password: String, displayName: String) async throws -> User {
        let response: AuthResponse = try await api.send(
            "POST",
            path: "auth/register",
            body: RegisterRequest(email: email, password: password, displayName: displayName),
            authorized: false
        )
        try await api.save(response: response)
        return response.user
    }

    func login(email: String, password: String) async throws -> User {
        let response: AuthResponse = try await api.send(
            "POST",
            path: "auth/login",
            body: LoginRequest(email: email, password: password),
            authorized: false
        )
        try await api.save(response: response)
        return response.user
    }

    func restoreSession() async throws -> User? {
        guard try await api.storedCredentials() != nil else { return nil }
        return try await api.send("GET", path: "auth/me", authorized: true)
    }

    func logout() async throws {
        if let credentials = try await api.storedCredentials() {
            try? await api.sendWithoutResponse(
                "POST",
                path: "auth/logout",
                body: RefreshRequest(refreshToken: credentials.refreshToken),
                authorized: true
            )
        }
        try await api.clearCredentials()
    }
}

struct LiveGroupClient: GroupClient {
    let api: APIClient

    func groups() async throws -> [GroupSummary] {
        let page: Page<GroupSummary> = try await api.send("GET", path: "groups?page=1&per=100", authorized: true)
        return page.items
    }

    func createGroup(name: String) async throws -> GroupDetail {
        try await api.send("POST", path: "groups", body: CreateGroupRequest(name: name), authorized: true)
    }

    func group(id: UUID) async throws -> GroupDetail {
        try await api.send("GET", path: "groups/\(id.uuidString)", authorized: true)
    }

    func addMember(groupID: UUID, email: String) async throws -> GroupParticipant {
        try await api.send(
            "POST",
            path: "groups/\(groupID.uuidString)/members",
            body: AddGroupMemberRequest(email: email),
            authorized: true
        )
    }

    func addGuest(groupID: UUID, name: String) async throws -> GroupParticipant {
        try await api.send(
            "POST",
            path: "groups/\(groupID.uuidString)/guests",
            body: AddGuestRequest(name: name),
            authorized: true
        )
    }

    func leaveGroup(groupID: UUID) async throws {
        try await api.sendNoContent("DELETE", path: "groups/\(groupID.uuidString)/members/me", authorized: true)
    }

    func pendingGroupInvitations() async throws -> [GroupInvitation] {
        let page: Page<GroupInvitation> = try await api.send("GET", path: "groups/invitations?page=1&per=100", authorized: true)
        return page.items
    }

    func acceptGroupInvitation(membershipID: UUID) async throws -> GroupDetail {
        try await api.send("POST", path: "groups/invitations/\(membershipID.uuidString)/accept", authorized: true)
    }

    func rejectGroupInvitation(membershipID: UUID) async throws {
        try await api.sendNoContent("POST", path: "groups/invitations/\(membershipID.uuidString)/reject", authorized: true)
    }

    func removeMember(groupID: UUID, membershipID: UUID) async throws {
        try await api.sendNoContent("DELETE", path: "groups/\(groupID.uuidString)/members/\(membershipID.uuidString)", authorized: true)
    }
}

struct LiveFriendshipClient: FriendshipClient {
    let api: APIClient

    func friendships() async throws -> [Friendship] {
        let page: Page<Friendship> = try await api.send("GET", path: "friends?page=1&per=100", authorized: true)
        return page.items
    }

    func sendRequest(email: String) async throws -> Friendship {
        try await api.send("POST", path: "friends/requests", body: CreateFriendRequest(email: email), authorized: true)
    }

    func accept(id: UUID) async throws -> Friendship {
        try await action(id: id, action: "accept")
    }

    func reject(id: UUID) async throws -> Friendship {
        try await action(id: id, action: "reject")
    }

    func block(id: UUID) async throws -> Friendship {
        try await action(id: id, action: "block")
    }

    private func action(id: UUID, action: String) async throws -> Friendship {
        try await api.send("POST", path: "friends/\(id.uuidString)/\(action)", authorized: true)
    }

    func remove(id: UUID) async throws {
        try await api.sendNoContent("DELETE", path: "friends/\(id.uuidString)", authorized: true)
    }
}

struct LiveMeClient: MeClient {
    let api: APIClient

    func recentBills() async throws -> RecentBillsSummary {
        try await api.send("GET", path: "me/recent-bills", authorized: true)
    }
}

struct LiveExpenseClient: ExpenseClient {
    let api: APIClient

    func create(groupID: UUID?, request: CreateExpenseRequest) async throws -> ExpenseDetail {
        let path = groupID.map { "groups/\($0.uuidString)/expenses" } ?? "expenses"
        return try await api.send(
            "POST",
            path: path,
            body: request,
            authorized: true
        )
    }

    func resolveParticipants(friendEmails: [String]) async throws -> [ResolvedParticipant] {
        try await api.send(
            "POST",
            path: "participants/resolve",
            body: ResolveParticipantsRequest(friendEmails: friendEmails),
            authorized: true
        )
    }

    func expenses(groupID: UUID) async throws -> [ExpenseSummary] {
        let page: Page<ExpenseSummary> = try await api.send(
            "GET",
            path: "groups/\(groupID.uuidString)/expenses?page=1&per=100",
            authorized: true
        )
        return page.items
    }

    func expense(id: UUID) async throws -> ExpenseDetail {
        try await api.send("GET", path: "expenses/\(id.uuidString)", authorized: true)
    }

    func claim(itemID: UUID, participantID: UUID) async throws -> ExpenseMutationResponse {
        try await api.send(
            "POST",
            path: "expense-items/\(itemID.uuidString)/claims",
            body: ClaimItemRequest(participantID: participantID),
            authorized: true
        )
    }

    func markNoItems(expenseID: UUID) async throws -> ExpenseMutationResponse {
        try await api.sendWithoutBody("POST", path: "expenses/\(expenseID.uuidString)/no-items", authorized: true)
    }

    func respond(expenseID: UUID, participantID: UUID, decision: AssignmentDecision) async throws -> ExpenseMutationResponse {
        try await api.send(
            "POST",
            path: "expenses/\(expenseID.uuidString)/participants/\(participantID.uuidString)/respond",
            body: RespondToAssignmentRequest(decision: decision),
            authorized: true
        )
    }

    func markTransferred(settlementID: UUID, adjustment: Bool) async throws -> SettlementActionResponse {
        let resource = adjustment ? "settlement-adjustments" : "settlements"
        return try await api.sendWithoutBody("POST", path: "\(resource)/\(settlementID.uuidString)/transfer", authorized: true)
    }

    func confirmReceived(settlementID: UUID, adjustment: Bool) async throws -> SettlementActionResponse {
        let resource = adjustment ? "settlement-adjustments" : "settlements"
        return try await api.sendWithoutBody("POST", path: "\(resource)/\(settlementID.uuidString)/confirm", authorized: true)
    }

    func createGuestReport(expenseID: UUID, participant: ExpenseParticipant) async throws -> GuestReportLink {
        let response: GuestReportTokenResponse = try await api.send(
            "POST",
            path: "expenses/\(expenseID.uuidString)/guest-report-tokens",
            body: CreateGuestReportTokenRequest(participantID: participant.participantID, expiresInDays: 30),
            authorized: true
        )
        guard let url = await api.absoluteURL(path: "guest-reports/\(response.token)") else {
            throw APIError.invalidResponse
        }
        return .init(id: response.id, participantName: participant.displayName, url: url, expiresAt: response.expiresAt)
    }

    func revokeGuestReportToken(id: UUID) async throws {
        try await api.sendNoContent("DELETE", path: "guest-report-tokens/\(id.uuidString)", authorized: true)
    }
}
