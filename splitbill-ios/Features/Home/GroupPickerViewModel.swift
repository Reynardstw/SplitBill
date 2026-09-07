import Foundation
import Observation
import SwiftUI

/// View model untuk sheet "pilih grup" — dipakai baik dari `HomeScreen`
/// (tombol "+" langsung) maupun `NewBillFlowScreen` (setelah user menekan
/// "Add Participant" di form bill baru). Diekstrak terpisah dari
/// `HomeViewModel` supaya tidak menyeret properti ringkasan Home
/// (displayName, total owed/owe, recent bills) ke tempat yang tidak
/// membutuhkannya.
@MainActor
@Observable
final class GroupPickerViewModel {
    private(set) var groupsForPicker: [GroupSummary] = []
    private(set) var isLoadingGroups = false
    private(set) var isLoadingSelectedGroup = false
    var pickerErrorMessage: String?

    private let groupClient: any GroupClient

    init(groupClient: any GroupClient) {
        self.groupClient = groupClient
    }

    /// Dipanggil setiap kali sheet pilih-grup dibuka, supaya daftarnya tetap up to date.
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

    /// Ambil detail lengkap grup yang dipilih (dibutuhkan `ManualExpenseScreen`
    /// karena butuh daftar member, bukan cuma nama+role dari `GroupSummary`).
    func loadGroupDetail(id: UUID) async -> GroupDetail? {
        isLoadingSelectedGroup = true
        pickerErrorMessage = nil
        defer { isLoadingSelectedGroup = false }
        do {
            return try await groupClient.group(id: id)
        } catch {
            pickerErrorMessage = error.localizedDescription
            return nil
        }
    }
}

/// Sheet pilih grup, dipakai dari `HomeScreen` maupun `NewBillFlowScreen`.
/// `ManualExpenseScreen` yang sudah ada butuh `GroupDetail` (bukan sekadar
/// `GroupSummary`) karena perlu daftar member untuk memilih pembayar &
/// peserta, jadi sheet ini mengambil detail lengkap begitu satu grup dipilih.
struct GroupPickerSheet: View {
    let model: GroupPickerViewModel
    let onSelect: @MainActor (GroupDetail) -> Void
    /// Aksi tombol "Batal". Default `nil` berarti pakai `dismiss()` bawaan
    /// (dipakai saat `GroupPickerSheet` ditampilkan sebagai sheet mandiri).
    /// `NewBillFlowScreen` mengisi ini untuk kembali ke step form bill,
    /// karena di sana `GroupPickerSheet` bukan sheet terpisah melainkan
    /// salah satu "step" dari satu sheet yang sama — `dismiss()` di situ
    /// akan menutup seluruh alur, bukan mundur satu langkah.
    var onCancel: (@MainActor () -> Void)?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let error = model.pickerErrorMessage {
                    Text(error).foregroundStyle(.red)
                }
                ForEach(model.groupsForPicker) { group in
                    Button {
                        Task {
                            if let detail = await model.loadGroupDetail(id: group.id) {
                                onSelect(detail)
                            }
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.name).font(.headline)
                                Text(group.role == .admin ? "Admin" : "Member")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if model.isLoadingSelectedGroup {
                                ProgressView()
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(model.isLoadingSelectedGroup)
                }
            }
            .overlay {
                if model.isLoadingGroups && model.groupsForPicker.isEmpty {
                    ProgressView()
                }
                if !model.isLoadingGroups && model.groupsForPicker.isEmpty {
                    ContentUnavailableView(
                        "Belum ada grup",
                        systemImage: "person.3",
                        description: Text("Buat grup dulu di tab Groups sebelum menambah bill.")
                    )
                }
            }
            .navigationTitle("Pilih Grup")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") {
                        if let onCancel { onCancel() } else { dismiss() }
                    }
                }
            }
        }
        // Sengaja tidak diberi `.presentationDetents` supaya sheet tampil
        // full-height langsung (perilaku default `.sheet`), sama seperti pola
        // "tambah alarm" di app Clock — bukan medium-detent yang cuma
        // menutup separuh layar.
    }
}
