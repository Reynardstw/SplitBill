import SwiftUI

struct AdHocParticipantPickerSheet: View {
    let model: AdHocParticipantPickerViewModel
    let onDone: @MainActor (AdHocParticipantDraft, [String]) -> Void
    var onCancel: (@MainActor () -> Void)?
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

                Section("Groups") {
                    if model.isLoadingGroups && model.groupsForPicker.isEmpty {
                        ProgressView()
                    } else if model.groupsForPicker.isEmpty {
                        Text("No groups yet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72))], spacing: 12) {
                            ForEach(model.groupsForPicker) { group in
                                ParticipantAvatarButton(
                                    name: group.name,
                                    isGuest: false,
                                    isSelected: model.selectedGroupIDs.contains(group.id)
                                ) {
                                    model.toggleGroup(group)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    Button {
                        showsAddGroup = true
                    } label: {
                        Label("Create new group", systemImage: "person.3.sequence")
                    }
                }

                Section("Friends") {
                    if model.isLoadingFriends && model.acceptedFriendships.isEmpty {
                        ProgressView()
                    } else if model.acceptedFriendships.isEmpty {
                        Text("No friends yet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72))], spacing: 12) {
                            ForEach(model.acceptedFriendships) { friendship in
                                ParticipantAvatarButton(
                                    name: friendship.user.displayName,
                                    isGuest: false,
                                    isSelected: model.selectedFriendshipIDs.contains(friendship.id)
                                ) {
                                    model.toggleFriend(friendship)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    Button {
                        showsAddFriend = true
                    } label: {
                        Label("Send friend request", systemImage: "person.badge.plus")
                    }
                }

                Section("Guests") {
                    ForEach(Array(model.guestNames.enumerated()), id: \.offset) { _, name in
                        Text(name)
                    }
                    .onDelete(perform: model.removeGuest)
                    HStack {
                        TextField("Guest name", text: $newGuestName)
                            .onSubmit(addGuest)
                        Button("Add") { addGuest() }
                            .disabled(newGuestName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .navigationTitle("Add Participant")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if let onCancel { onCancel() } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        // Penutupan diserahkan ke pemanggil: layar ini dipakai
                        // sebagai isi sheet paling luar, jadi menutup sendiri
                        // akan membatalkan seluruh alur.
                        let (draft, previewNames) = model.buildDraft()
                        onDone(draft, previewNames)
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
            .navigationTitle("Send Friend Request")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showsAddFriend = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") {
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
                TextField("Group name", text: $newGroupName)
                if let error = model.pickerErrorMessage { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Create New Group")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showsAddGroup = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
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
