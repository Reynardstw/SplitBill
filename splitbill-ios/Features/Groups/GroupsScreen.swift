import SwiftUI

struct GroupsScreen: View {
    @State private var model: GroupsViewModel
    @State private var showsCreateGroup = false

    @State private var groupPendingDeleteConfirmation: GroupSummary?
    @Environment(AppRouter.self) private var router

    init(client: any GroupClient) {
        _model = State(initialValue: .init(client: client))
    }

    var body: some View {
        groupsList
            .refreshable { await model.load() }
            .navigationTitle("Grup")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Grup Baru", systemImage: "plus") {
                        showsCreateGroup = true
                    }
                }
            }
            .task { if model.groups.isEmpty { await model.load() } }
            .sheet(isPresented: $showsCreateGroup) {
                createGroupSheet
            }
    }

    private var visibleGroups: [GroupSummary] {
        model.groups.filter { group in
            !group.name.hasPrefix("Bill: ") && group.name != "Bill Pribadi"
        }
    }

    private var groupsList: some View {
        List {
            if let error = model.errorMessage {
                Text(error).foregroundStyle(.red)
            }
            if !model.invitations.isEmpty {
                Section("Incoming Group Invitation") {
                    ForEach(model.invitations) { invitation in
                        invitationRow(invitation)
                    }
                }
            }
            Section("Group List") {
                ForEach(visibleGroups) { group in
                    Button {
                        router.navigate(to: .group(group.id))
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(group.name).font(.headline)
                            Text(group.role == .admin ? "Admin" : "Member")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button("Hapus", systemImage: "trash", role: .destructive) {
                            if group.role == .admin {
                                groupPendingDeleteConfirmation = group
                            } else {
                                Task { await model.leave(group) }
                            }
                        }
                    }
                }
            }
        }
        .alert(
            "Hapus grup ini?",
            isPresented: Binding(
                get: { groupPendingDeleteConfirmation != nil },
                set: { if !$0 { groupPendingDeleteConfirmation = nil } }
            ),
            presenting: groupPendingDeleteConfirmation
        ) { group in
            Button("Hapus", role: .destructive) {
                Task { await model.leave(group) }
            }
            Button("Batal", role: .cancel) {}
        } message: { group in
            Text("Kamu admin grup \"\(group.name)\". Menghapusnya akan menghapus grup ini untuk SEMUA anggota, bukan cuma kamu.")
        }
        .overlay {
            if model.isLoading && model.groups.isEmpty && model.invitations.isEmpty { ProgressView() }
            if !model.isLoading && visibleGroups.isEmpty && model.invitations.isEmpty {
                ContentUnavailableView("Belum ada grup", systemImage: "person.3", description: Text("Buat grup untuk mulai mencatat split bill."))
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.homeBackground)
    }

    private func invitationRow(_ invitation: GroupInvitation) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(invitation.groupName).font(.headline)
                Text("Diundang oleh \(invitation.invitedBy.displayName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Task { await model.acceptInvitation(invitation) }
            } label: {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.green)
            }
            .buttonStyle(.plain)
            .disabled(model.isRespondingToInvitation)

            Button {
                Task { await model.rejectInvitation(invitation) }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
            .disabled(model.isRespondingToInvitation)
        }
    }

    private var createGroupSheet: some View {
        @Bindable var model = model
        return NavigationStack {
            Form {
                TextField("Nama grup", text: $model.newGroupName)
                if let error = model.errorMessage { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Grup Baru")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { showsCreateGroup = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan") {
                        Task { if await model.createGroup() { showsCreateGroup = false } }
                    }
                    .disabled(model.newGroupName.trimmingCharacters(in: .whitespacesAndNewlines).count < 2)
                }
            }
        }
    }
}
