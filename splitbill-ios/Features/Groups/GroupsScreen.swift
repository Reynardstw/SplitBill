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
            .navigationTitle("Groups")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("New Group", systemImage: "plus") {
                        showsCreateGroup = true
                    }
                }
            }
            .task { if model.groups.isEmpty { await model.load() } }
            .sheet(isPresented: $showsCreateGroup) {
                createGroupSheet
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
                ForEach(model.groups) { group in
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
                        Button("Delete", systemImage: "trash", role: .destructive) {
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
            "Delete this group?",
            isPresented: Binding(
                get: { groupPendingDeleteConfirmation != nil },
                set: { if !$0 { groupPendingDeleteConfirmation = nil } }
            ),
            presenting: groupPendingDeleteConfirmation
        ) { group in
            Button("Delete", role: .destructive) {
                Task { await model.leave(group) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { group in
            Text("You're the admin of \"\(group.name)\". Deleting it will remove this group for ALL members, not just you.")
        }
        .overlay {
            if model.isLoading && model.groups.isEmpty && model.invitations.isEmpty { ProgressView() }
            if !model.isLoading && model.groups.isEmpty && model.invitations.isEmpty {
                ContentUnavailableView("No groups yet", systemImage: "person.3", description: Text("Create a group to start tracking split bills."))
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.homeBackground)
    }

    private func invitationRow(_ invitation: GroupInvitation) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(invitation.groupName).font(.headline)
                Text("Invited by \(invitation.invitedBy.displayName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Task { await model.rejectInvitation(invitation) }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.red)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.isRespondingToInvitation)

            Button {
                Task { await model.acceptInvitation(invitation) }
            } label: {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.green)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.isRespondingToInvitation)
        }
    }

    private var createGroupSheet: some View {
        @Bindable var model = model
        return NavigationStack {
            Form {
                TextField("Group name", text: $model.newGroupName)
                if let error = model.errorMessage { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("New Group")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showsCreateGroup = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { if await model.createGroup() { showsCreateGroup = false } }
                    }
                    .disabled(model.newGroupName.trimmingCharacters(in: .whitespacesAndNewlines).count < 2)
                }
            }
        }
    }
}
