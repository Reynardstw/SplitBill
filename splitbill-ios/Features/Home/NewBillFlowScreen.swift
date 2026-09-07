import SwiftUI

/// Sheet TUNGGAL yang muncul saat tombol "+" di Home ditekan: satu form
/// (`ManualExpenseScreen`, init tanpa grup) yang terbuka KOSONG sejak awal.
/// Section "Participant" di dalamnya menampilkan tombol "Add Participant" —
/// begitu ditekan, `AdHocParticipantPickerSheet` muncul sebagai sheet
/// SUSULAN (bukan bersamaan) di atas form ini, jadi tidak melanggar batasan
/// SwiftUI "Currently, only presenting a single sheet is supported". User
/// pilih grup existing, friend, dan/atau tambah guest baru di sana; setelah
/// "Selesai", pilihan itu cuma tersimpan sebagai draft lokal
/// (`AdHocParticipantDraft`, lihat `ManualExpenseViewModel`) — grup beneran
/// baru dibuat di server sesaat sebelum expense-nya sendiri disubmit, bukan
/// begitu sheet ditutup, supaya bill yang dibatalkan tidak meninggalkan
/// sampah grup.
///
/// `ManualExpenseScreen`/`ManualExpenseViewModel` yang asli sengaja TIDAK
/// diubah strukturnya untuk alur `GroupDetailScreen` (tetap butuh
/// `GroupDetail` sejak awal) — layar ini murni memakai init kedua yang baru.
struct NewBillFlowScreen: View {
    @State private var adHocPicker: AdHocParticipantPickerViewModel

    private let groupClient: any GroupClient
    private let expenseClient: any ExpenseClient
    private let receiptImporter: any ReceiptImporter
    let onCreated: @MainActor (ExpenseDetail) -> Void

    init(
        groupClient: any GroupClient,
        friendshipClient: any FriendshipClient,
        expenseClient: any ExpenseClient,
        receiptImporter: any ReceiptImporter,
        onCreated: @escaping @MainActor (ExpenseDetail) -> Void
    ) {
        _adHocPicker = State(initialValue: .init(groupClient: groupClient, friendshipClient: friendshipClient))
        self.groupClient = groupClient
        self.expenseClient = expenseClient
        self.receiptImporter = receiptImporter
        self.onCreated = onCreated
    }

    var body: some View {
        ManualExpenseScreen(
            client: expenseClient,
            receiptImporter: receiptImporter,
            groupClient: groupClient,
            adHocPicker: adHocPicker,
            onCreated: onCreated
        )
    }
}
