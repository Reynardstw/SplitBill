import Foundation
import Observation

/// View model untuk sheet "Add Participant" di alur bill non-grup (tombol
/// "+" Home). User bisa gabungin tiga sumber participant: grup existing
/// (semua membernya ikut), friend satuan (dari `FriendshipClient`), dan/atau
/// guest baru (nama bebas, belum punya akun) — TANPA harus commit ke satu
/// grup existing.
///
/// PENTING: tekan "Selesai" di sini TIDAK memanggil server sama sekali untuk
/// membuat grup ad-hoc — cuma menghasilkan `AdHocParticipantDraft` (state
/// murni lokal) yang disimpan `ManualExpenseViewModel.setAdHocDraft(_:previewNames:)`.
/// Grup beneran baru dibuat di `ManualExpenseViewModel.create()`, sesaat
/// sebelum expense-nya sendiri disubmit — supaya user yang batal di tengah
/// jalan tidak meninggalkan grup sampah di server. Satu-satunya request yang
/// benar boleh dikirim dari sheet ini sendiri adalah `sendFriendRequest` dan
/// `createStandaloneGroup`, karena keduanya berdiri sendiri (independen dari
/// jadi/tidaknya bill ini dibuat) — user memang berniat menambah friend/grup
/// permanen, bukan sekadar draft.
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

    /// Grup existing yang dicentang — membernya ikut dibawa ke grup ad-hoc.
    private(set) var selectedGroupIDs: Set<UUID> = []
    /// Friend yang dicentang, dikunci ke `Friendship.id` (bukan `User.id`)
    /// supaya konsisten dengan apa yang ditampilkan di list.
    private(set) var selectedFriendshipIDs: Set<UUID> = []
    /// Nama guest yang sudah ditambahkan user (belum tentu sudah di-submit ke server).
    private(set) var guestNames: [String] = []

    private let groupClient: any GroupClient
    private let friendshipClient: any FriendshipClient

    init(groupClient: any GroupClient, friendshipClient: any FriendshipClient) {
        self.groupClient = groupClient
        self.friendshipClient = friendshipClient
    }

    /// Hanya friendship yang sudah `accepted` yang relevan buat dipilih jadi participant.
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

    /// Shortcut "Kirim friend request" langsung dari sheet ini, supaya user
    /// tidak perlu keluar ke tab Friends. Request yang terkirim tetap
    /// berstatus pending sampai diterima pihak sana — TIDAK otomatis
    /// tercentang jadi participant di sheet yang sama, karena `friendships()`
    /// baru mengembalikan status `accepted` setelah pihak sana menerima.
    /// Ini SENGAJA langsung hit server (bukan draft) karena permintaan
    /// pertemanan berdiri sendiri, tidak bergantung pada bill ini jadi
    /// dibuat atau tidak.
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

    /// Shortcut "Buat grup baru" langsung dari sheet ini. Berbeda dari grup
    /// ad-hoc bill (yang draft dulu baru dibuat saat submit), grup dari sini
    /// SENGAJA langsung dibuat permanen di server — user memang berniat
    /// punya grup baru yang bisa dipakai lagi nanti, bukan sekadar sekali
    /// pakai untuk bill ini. Grup baru langsung tercentang di list "Grup"
    /// supaya bisa dipakai sebagai sumber participant tanpa langkah tambahan.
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

    /// Dipanggil sheet saat "Selesai" ditekan — cuma merangkum pilihan lokal
    /// jadi `AdHocParticipantDraft` + daftar nama buat preview, tanpa
    /// menyentuh server. Nama grup existing terpilih diambil dari
    /// `GroupSummary.name` (bukan daftar membernya satu-satu) supaya preview
    /// tetap ringkas.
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
