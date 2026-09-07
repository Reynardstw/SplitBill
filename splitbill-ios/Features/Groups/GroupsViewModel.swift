import Foundation
import Observation

@MainActor
@Observable
final class GroupsViewModel {
    private(set) var groups: [GroupSummary] = []
    private(set) var isLoading = false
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
            groups = try await client.groups()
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

    /// Swipe-to-delete di `GroupsScreen`. Kalau `group` dipunyai user ini
    /// sebagai admin (creator), backend menghapus grup itu TOTAL (belum ada
    /// transfer ownership) — makanya `GroupsScreen` menampilkan alert
    /// konfirmasi ekstra khusus untuk kasus admin sebelum memanggil ini.
    /// Kalau bukan admin, ini cuma leave (grup tetap ada untuk member lain).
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
