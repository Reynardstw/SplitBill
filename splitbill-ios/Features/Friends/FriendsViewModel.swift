import Foundation
import Observation

@MainActor
@Observable
final class FriendsViewModel {
    private(set) var friendships: [Friendship] = []
    private(set) var isLoading = false
    private(set) var isMutating = false
    private(set) var errorMessage: String?
    var email = ""

    private let client: any FriendshipClient

    init(client: any FriendshipClient) {
        self.client = client
    }

    var incomingRequests: [Friendship] {
        friendships.filter { $0.status == .pending && $0.direction == "incoming" }
    }

    var otherFriendships: [Friendship] {
        friendships.filter { !($0.status == .pending && $0.direction == "incoming") }
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            friendships = try await client.friendships()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func sendRequest() async -> Bool {
        let normalized = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalized.contains("@") else {
            errorMessage = "Masukkan email yang valid."
            return false
        }
        return await mutate {
            _ = try await client.sendRequest(email: normalized)
            email = ""
        }
    }

    func accept(_ friendship: Friendship) async { _ = await transition(friendship, using: client.accept) }
    func reject(_ friendship: Friendship) async { _ = await transition(friendship, using: client.reject) }

    /// Swipe-to-delete di `FriendsScreen` — unfriend PERMANEN (hapus row
    /// friendship-nya), bukan block. Beda dari `block` yang lama: setelah
    /// ini, kedua pihak bisa saling kirim friend request lagi kalau mau.
    func remove(_ friendship: Friendship) async {
        _ = await mutate { try await client.remove(id: friendship.id) }
    }

    private func transition(
        _ friendship: Friendship,
        using action: @escaping @Sendable (UUID) async throws -> Friendship
    ) async -> Bool {
        await mutate { _ = try await action(friendship.id) }
    }

    private func mutate(_ operation: () async throws -> Void) async -> Bool {
        isMutating = true
        errorMessage = nil
        defer { isMutating = false }
        do {
            try await operation()
            friendships = try await client.friendships()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
