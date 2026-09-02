import SwiftUI

struct GroupsScreen: View {
    @State private var model: GroupsViewModel
    @State private var showsCreateGroup = false
    @Environment(AppRouter.self) private var router
    let onSignOut: @MainActor () async -> Void

    init(client: any GroupClient, onSignOut: @escaping @MainActor () async -> Void) {
        _model = State(initialValue: .init(client: client))
        self.onSignOut = onSignOut
    }

    var body: some View {
        List {
            if let error = model.errorMessage {
                Text(error).foregroundStyle(.red)
            }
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
            }
        }
        .overlay {
            if model.isLoading && model.groups.isEmpty { ProgressView() }
            if !model.isLoading && model.groups.isEmpty {
                ContentUnavailableView("Belum ada grup", systemImage: "person.3", description: Text("Buat grup untuk mulai mencatat split bill."))
            }
        }
        .navigationTitle("Grup")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Button("Friend", systemImage: "person.2") { router.navigate(to: .friends) }
                    Button("Keluar", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        Task { await onSignOut() }
                    }
                } label: {
                    Label("Akun", systemImage: "person.crop.circle")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Grup Baru", systemImage: "plus") { showsCreateGroup = true }
            }
        }
        .refreshable { await model.load() }
        .task { if model.groups.isEmpty { await model.load() } }
        .sheet(isPresented: $showsCreateGroup) {
            createGroupSheet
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
        .presentationDetents([.medium])
    }
}
