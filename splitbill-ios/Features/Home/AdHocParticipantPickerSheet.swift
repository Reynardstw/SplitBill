import SwiftUI

/// Sheet "Add Participant" untuk alur bill non-grup dari Home. Tiga sumber
/// participant di satu layar: centang grup existing (semua membernya ikut),
/// centang friend yang sudah ada, dan/atau ketik nama guest baru berkali-kali
/// — bisa dikombinasikan. Tiap section juga punya shortcut buat menambah
/// sumbernya sendiri (kirim friend request baru, buat grup baru) supaya
/// user tidak perlu keluar dari sheet ini.
///
/// Tekan "Selesai" HANYA merangkum pilihan jadi `AdHocParticipantDraft`
/// lewat `model.buildDraft()` — TIDAK ada request pembuatan grup bill di
/// sini. Grup ad-hoc bill baru benar-benar dibuat di server saat expense-nya
/// sendiri disubmit (lihat `ManualExpenseViewModel.create()`), supaya bill
/// yang dibatalkan tidak meninggalkan grup sampah. Grup existing yang
/// dicentang juga TIDAK berubah sama sekali; cuma dipakai buat narik daftar
/// membernya nanti.
struct AdHocParticipantPickerSheet: View {
    let model: AdHocParticipantPickerViewModel
    let onDone: @MainActor (AdHocParticipantDraft, [String]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var newGuestName = ""
    @State private var newFriendEmail = ""
    @State private var newGroupName = ""
    @State private var showsAddFriend = false
    @State private var showsAddGroup = false

    var body: some View {
        NavigationStack {
            List {
                if let error = model.pickerErrorMessage {
                    Section {
                        Text(error).foregroundStyle(.red)
                    }
                }

                Section("Grup") {
                    if model.isLoadingGroups && model.groupsForPicker.isEmpty {
                        ProgressView()
                    } else if model.groupsForPicker.isEmpty {
                        Text("Belum ada grup.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.groupsForPicker) { group in
                            Button {
                                model.toggleGroup(group)
                            } label: {
                                HStack {
                                    Text(group.name)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if model.selectedGroupIDs.contains(group.id) {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(.tint)
                                    }
                                }
                            }
                            .accessibilityAddTraits(model.selectedGroupIDs.contains(group.id) ? [.isSelected] : [])
                        }
                    }
                    Button {
                        showsAddGroup = true
                    } label: {
                        Label("Buat grup baru", systemImage: "person.3.sequence")
                    }
                }

                Section("Friend") {
                    if model.isLoadingFriends && model.acceptedFriendships.isEmpty {
                        ProgressView()
                    } else if model.acceptedFriendships.isEmpty {
                        Text("Belum ada friend.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.acceptedFriendships) { friendship in
                            Button {
                                model.toggleFriend(friendship)
                            } label: {
                                HStack {
                                    Text(friendship.user.displayName)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if model.selectedFriendshipIDs.contains(friendship.id) {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(.tint)
                                    }
                                }
                            }
                            .accessibilityAddTraits(model.selectedFriendshipIDs.contains(friendship.id) ? [.isSelected] : [])
                        }
                    }
                    Button {
                        showsAddFriend = true
                    } label: {
                        Label("Kirim friend request", systemImage: "person.badge.plus")
                    }
                }

                Section("Guest") {
                    ForEach(Array(model.guestNames.enumerated()), id: \.offset) { _, name in
                        Text(name)
                    }
                    .onDelete(perform: model.removeGuest)
                    HStack {
                        TextField("Nama guest", text: $newGuestName)
                            .onSubmit(addGuest)
                        Button("Tambah") { addGuest() }
                            .disabled(newGuestName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .navigationTitle("Add Participant")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Selesai") {
                        let (draft, previewNames) = model.buildDraft()
                        onDone(draft, previewNames)
                        dismiss()
                    }
                    .disabled(!model.hasSelection)
                }
            }
            .task {
                if model.groupsForPicker.isEmpty { await model.loadGroupsForPicker() }
                if model.friendships.isEmpty { await model.loadFriendships() }
            }
            .sheet(isPresented: $showsAddFriend) { addFriendSheet }
            .sheet(isPresented: $showsAddGroup) { addGroupSheet }
        }
        // Sengaja tidak diberi `.presentationDetents` — full-height, konsisten
        // dengan `GroupPickerSheet` (pola "tambah alarm" Clock).
    }

    private var addFriendSheet: some View {
        NavigationStack {
            Form {
                TextField("Email", text: $newFriendEmail)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if let error = model.pickerErrorMessage { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Kirim Friend Request")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { showsAddFriend = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kirim") {
                        Task {
                            if await model.sendFriendRequest(email: newFriendEmail) {
                                newFriendEmail = ""
                                showsAddFriend = false
                            }
                        }
                    }
                    .disabled(model.isSendingFriendRequest)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var addGroupSheet: some View {
        NavigationStack {
            Form {
                TextField("Nama grup", text: $newGroupName)
                if let error = model.pickerErrorMessage { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Buat Grup Baru")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { showsAddGroup = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Buat") {
                        Task {
                            if await model.createStandaloneGroup(name: newGroupName) {
                                newGroupName = ""
                                showsAddGroup = false
                            }
                        }
                    }
                    .disabled(model.isCreatingGroup)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func addGuest() {
        model.addGuest(named: newGuestName)
        newGuestName = ""
    }
}
